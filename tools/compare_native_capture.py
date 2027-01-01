"""Compare exported debug capture summaries with supplied same-clip decoded PTS.

No clip authentication, sensor validation or physical speed validation.
"""
from __future__ import annotations

import argparse
import json
import re
from fractions import Fraction
from pathlib import Path
from typing import Any, NamedTuple, Optional

from capture_packet_phase import packet_phase_hypothesis
from compare_preview_timestamps import MAX_INT64, decoded_times, frame_time, load_reference, rounded_us, time_base
from verify_preview_validation import integer, load_report, require

Summary = tuple[int, tuple[int, ...], Fraction, Fraction, Optional[Fraction]]


class DeliveredCadence(NamedTuple):
    count: int
    drop_notifications: int
    adjacent: int
    minimum: Optional[Fraction]
    maximum: Optional[Fraction]
    elapsed: Optional[Fraction]


ANDROID_PACKET_FIELD = "androidEncodedSampleInspection"
ANDROID_PACKET_KEYS = ("sampleCount", "minimumPtsUs", "maximumPtsUs", "nonIncreasingTransitions")
MAX_COMPRESSED_SAMPLES = 12000


ANDROID_FAULTS = ("frameDiscontinuities", "nonIncreasingTimestamps", "failedCaptures",
                  "lostBuffers", "abortedSequences")
ANDROID_COUNTS = ("resultCount", "validTimestampCount", *ANDROID_FAULTS, "adjacentIntervals")
ANDROID_INTERVALS = ("minimumIntervalNs", "maximumIntervalNs", "continuousElapsedNs")


def decimal(value: Any, minimum: int = 0) -> int:
    require(isinstance(value, str) and re.fullmatch(r"[0-9]{1,19}", value)
            is not None, "Invalid decimal integer")
    return integer(int(value), minimum, MAX_INT64)


def timestamp(value: Any) -> Fraction:
    require(isinstance(value, list) and len(value) == 2, "Invalid rational timestamp")
    return Fraction(decimal(value[0]), integer(value[1], 1, 2**31 - 1))


def size(section: dict) -> tuple[int, ...]:
    return tuple(integer(section[key], 1, 2**31 - 1) for key in ("width", "height"))


def envelope(report: dict) -> str:
    require(type(report["schemaVersion"]) is int and report["schemaVersion"] == 1
            and report["reportType"] == "debugNativeCapture", "Unsupported report")
    require(report["experimental"] is True and report["physicalValidation"] is False,
            "Not experimental evidence")
    platform = report["platform"]
    require(platform in ("android", "ios"), "Unsupported platform")
    other = "iosCaptureEvidence" if platform == "android" else "androidCaptureResults"
    require(report[other] is None, "Mixed capture platforms")
    size(report["container"])
    decimal(report["container"]["durationUs"], 1)
    if ANDROID_PACKET_FIELD in report:
        android_packet_summary(report)
    return platform


def android_packet_summary(report: dict) -> dict[str, int]:
    evidence = report[ANDROID_PACKET_FIELD]
    require(report["platform"] == "android" and isinstance(evidence, dict)
            and evidence["source"] == "mediaExtractorCompressedSamplePtsUs",
            "Invalid Android compressed sample evidence domain")
    summary = {key: decimal(evidence[key]) for key in ANDROID_PACKET_KEYS}
    count, minimum, maximum, transitions = (summary[key] for key in ANDROID_PACKET_KEYS)
    duration = decimal(report["container"]["durationUs"], 1)
    require(2 <= count <= MAX_COMPRESSED_SAMPLES and minimum <= maximum < duration
            and transitions < count, "Invalid compressed sample bounds")
    require(minimum != maximum or transitions == count - 1, "Invalid equal PTS transitions")
    require(transitions != 0 or maximum - minimum >= count - 1, "Invalid increasing PTS span")
    return summary


def packet_times(reference: dict) -> list[Fraction]:
    packets = reference["packets"]
    require(isinstance(packets, list) and 2 <= len(packets) <= MAX_COMPRESSED_SAMPLES,
            "Reference compressed packet count out of bounds")
    stream = reference["streams"][0]
    index = integer(stream["index"], 0, 2**31 - 1)
    scale = time_base(stream["time_base"])
    return [frame_time(packet, index, scale) for packet in packets]


def packet_summary(times: list[Fraction]) -> dict[str, int]:
    keys = list(map(rounded_us, times))
    return dict(zip(ANDROID_PACKET_KEYS, (
        len(keys), min(keys), max(keys), sum(a >= b for a, b in zip(keys, keys[1:]))
    )))


def packet_comparison(reported: dict, times: list[Fraction]) -> dict:
    observed = packet_summary(times)
    matches = {key: reported[key] == observed[key] for key in ANDROID_PACKET_KEYS}
    fractional = sum((pts * 1000000).denominator != 1 for pts in times)
    status = "packetSummaryAgreement" if all(matches.values()) else "packetSummaryDisagreement"
    if fractional and matches["sampleCount"]:
        status = "packetMicrosecondQuantizationUnverified"
    return {"status": status, "reported": reported, "reference": observed,
            "matches": matches, "referenceRounding": "nearestHalfUp",
            "fractionalMicrosecondPacketCount": fractional,
            "sharedPhaseHypothesis": packet_phase_hypothesis(reported, times),
            "extractorOrderEstablished": False, "sensorAlignmentEstablished": False}


def with_android_packets(result: dict, report: dict, reference: dict) -> dict:
    if ANDROID_PACKET_FIELD not in report:
        return result
    reported = android_packet_summary(report)
    comparison = (packet_comparison(reported, packet_times(reference))
                  if "packets" in reference else {"status": "packetReferenceUnavailable",
                                                  "reported": reported})
    return {**result, "androidCompressedPacketComparison": comparison}


def reference_summary(reference: dict, times: list[Fraction]) -> Summary:
    stream = reference["streams"][0]
    duration = stream.get("duration_ts")
    duration = None if duration is None else (
        integer(duration, 1, MAX_INT64) * time_base(stream["time_base"]))
    require(duration is None or duration > times[-1] - times[0],
            "Reference duration does not contain decoded span")
    return len(times), size(stream), times[0], times[-1], duration


def encoded_summary(evidence: dict, container: dict) -> Summary:
    require(evidence["source"] == "avFoundationDeliveredSamplePts"
            and type(evidence["nativeContractVersion"]) is int
            and evidence["nativeContractVersion"] in (1, 2), "Unsupported iOS evidence")
    encoded = evidence["encoded"]
    count = integer(decimal(encoded["sampleCount"]), 2, 2400)
    integer(decimal(encoded["fileBytes"]), 1, 128 * 1024 * 1024)
    dimensions = size(encoded)
    first, last, duration = (timestamp(encoded[key]) for key in ("firstPts", "lastPts", "duration"))
    require(first == 0 and 0 < last <= 10 and last < duration <= 11, "Invalid encoded span")
    require(dimensions == size(container) and max(dimensions) <= 4096
            and rounded_us(duration) == decimal(container["durationUs"], 1),
            "Encoded/container metadata disagree")
    return count, dimensions, first, last, duration


def compare_encoded(encoded: Summary, reference: Summary) -> dict:
    names = ("sampleCount", "dimensions", "firstPts", "lastPts", "duration")
    matches = {name: (None if actual is None else expected == actual)
               for name, expected, actual in zip(names, encoded, reference)}
    status = "encodedSummaryAgreement"
    if False in matches.values():
        status = "encodedSummaryDisagreement"
    elif None in matches.values():
        status = "encodedSummaryPartial"
    return {"status": status, "encodedMatchesDecodedReference": matches}


def decoded_frame_raster(frames: list[dict], expected: tuple[int, ...]) -> dict:
    checked = mismatched = 0
    for frame in frames:
        if "width" not in frame and "height" not in frame:
            continue
        checked += 1
        mismatched += size(frame) != expected
    missing = len(frames) - checked
    status = "agreement" if not missing else ("partial" if checked else "unavailable")
    return {"status": "disagreement" if mismatched else status,
            "checkedFrameCount": checked, "missingFrameCount": missing,
            "mismatchedFrameCount": mismatched, "reportedSize": list(expected)}


def with_decoded_raster(result: dict, frames: list[dict], expected: tuple[int, ...]) -> dict:
    raster = decoded_frame_raster(frames, expected)
    if result["status"] == "encodedSummaryAgreement":
        if raster["status"] == "disagreement":
            result["status"] = "decodedRasterDisagreement"
        elif raster["status"] == "partial":
            result["status"] = "decodedRasterPartial"
    return {**result, "decodedFrameRaster": raster}


def optional_timestamp(value: Any) -> Fraction | None:
    return None if value is None else timestamp(value)


def validated_delivery(evidence: dict, encoded: Summary) -> DeliveredCadence:
    delivered, writer = evidence["delivered"], evidence["writer"]
    count = encoded[0]
    require(decimal(writer["acceptedCount"]) == decimal(delivered["count"])
            == decimal(delivered["validCount"]) == count, "Delivery/writer/encoded count mismatch")
    require(decimal(delivered["rejectedCount"]) == decimal(delivered["invalidIntervals"]) == 0,
            "Rejected delivery samples or invalid intervals")
    require_delivery_times(delivered, writer, encoded[3])
    cadence = parse_delivered_cadence(delivered, count)
    validate_delivered_cadence(cadence, encoded[3])
    return cadence


def require_delivery_times(delivered: dict, writer: dict, span: Fraction) -> None:
    first, last = (timestamp(delivered[key]) for key in ("firstPts", "lastPts"))
    require(first == timestamp(writer["firstPts"]) and last == timestamp(writer["lastPts"]),
            "Delivery and writer timestamps disagree")
    require(last - first == span, "Writer span disagrees with encoded PTS")


def parse_delivered_cadence(delivered: dict, count: int) -> DeliveredCadence:
    drops = decimal(delivered["dropNotifications"])
    adjacent = integer(decimal(delivered["adjacentIntervals"]), 0, count - 1)
    require(count - 1 - adjacent <= drops, "Unaccounted delivery interval gaps")
    minimum, maximum, elapsed = (optional_timestamp(delivered[key]) for key in
                                 ("minimumInterval", "maximumInterval", "continuousElapsed"))
    return DeliveredCadence(count, drops, adjacent, minimum, maximum, elapsed)


def validate_delivered_cadence(cadence: DeliveredCadence, span: Fraction) -> None:
    n, minimum, maximum = cadence.adjacent, cadence.minimum, cadence.maximum
    if n == 0:
        require(minimum is maximum is cadence.elapsed is None, "Unexpected delivery intervals")
        return
    require(minimum is not None and maximum is not None and 0 < minimum <= maximum,
            "Invalid delivery interval extrema")
    require(n != 1 or minimum == maximum, "Single delivery interval has different extrema")
    require_extrema_fit_span(cadence, span, minimum, maximum)
    require_delivery_continuity(cadence, span)


def require_extrema_fit_span(cadence: DeliveredCadence, span: Fraction,
                             minimum: Fraction, maximum: Fraction) -> None:
    remaining = cadence.adjacent - 1
    lower = minimum * remaining + maximum
    complete = cadence.adjacent == cadence.count - 1
    require(lower <= span if complete else lower < span,
            "Delivery interval extrema cannot fit in writer span")
    require(not complete or span <= maximum * remaining + minimum,
            "Complete delivery intervals cannot span writer endpoints")


def require_delivery_continuity(cadence: DeliveredCadence, span: Fraction) -> None:
    if cadence.drop_notifications:
        require(cadence.elapsed is None, "Dropped delivery cannot have a continuous span")
        return
    require(cadence.adjacent == cadence.count - 1 and cadence.elapsed == span,
            "Continuous delivery span contradicts interval counts or endpoints")


def writer_sequence(evidence: dict, cadence: DeliveredCadence) -> list[Fraction] | None:
    writer = evidence["writer"]
    if evidence["nativeContractVersion"] == 1:
        require("acceptedPts" not in writer, "Unexpected legacy writer sequence")
        return None
    raw = writer["acceptedPts"]
    require(isinstance(raw, list) and len(raw) == cadence.count, "Invalid writer sequence count")
    sequence = [timestamp(value) for value in raw]
    require(sequence[0] == timestamp(writer["firstPts"]) and
            sequence[-1] == timestamp(writer["lastPts"]), "Writer sequence endpoints disagree")
    require(all(a < b for a, b in zip(sequence, sequence[1:])), "Unordered writer sequence")
    validate_writer_intervals(cadence, sequence)
    return sequence


def validate_writer_intervals(cadence: DeliveredCadence, sequence: list[Fraction]) -> None:
    if not cadence.adjacent:
        return
    gaps = [b - a for a, b in zip(sequence, sequence[1:])]
    minimum, maximum = cadence.minimum, cadence.maximum
    require(minimum is not None and maximum is not None and minimum in gaps and maximum in gaps,
            "Observed extrema absent from writer sequence")
    require(sum(minimum <= gap <= maximum for gap in gaps) >= cadence.adjacent,
            "Insufficient writer intervals within delivered extrema")


def compare_writer_pts(sequence: list[Fraction], decoded: list[Fraction]) -> dict:
    count_matches = len(sequence) == len(decoded)
    mismatches = (sum(source - sequence[0] != frame for source, frame in zip(sequence, decoded))
                  if count_matches else None)
    status = "countDisagreement" if not count_matches else ("disagreement" if mismatches else "agreement")
    return {"status": status, "writerSampleCount": len(sequence), "decodedFrameCount": len(decoded),
            "comparedCount": len(sequence) if count_matches else 0, "mismatchedCount": mismatches}


def with_writer_pts(result: dict, evidence: dict, cadence: DeliveredCadence,
                    decoded: list[Fraction]) -> dict:
    sequence = writer_sequence(evidence, cadence)
    comparison = None if sequence is None else compare_writer_pts(sequence, decoded)
    if (result["status"] == "encodedSummaryAgreement" and comparison is not None
            and comparison["status"] != "agreement"):
        result["status"] = "writerPtsDisagreement"
    return {**result, "writerPtsComparison": comparison}


def reported_delivery(cadence: DeliveredCadence) -> dict:
    return {"sampleCount": str(cadence.count), "dropNotifications": str(cadence.drop_notifications),
            "adjacentIntervals": str(cadence.adjacent),
            "minimumIntervalSeconds": optional_seconds(cadence.minimum),
            "maximumIntervalSeconds": optional_seconds(cadence.maximum),
            "elapsedSeconds": optional_seconds(cadence.elapsed)}


def optional_seconds(value: Fraction | None) -> list[str] | None:
    return None if value is None else rational_seconds(value)


def delivery_matches(reported: dict, decoded: dict, encoded_matches: dict) -> dict | None:
    comparable = all(encoded_matches[key] for key in ("sampleCount", "firstPts", "lastPts"))
    if not comparable or reported["elapsedSeconds"] is None or decoded["elapsedSeconds"] is None:
        return None
    return {key: reported[key] == decoded[key] for key in
            ("minimumIntervalSeconds", "maximumIntervalSeconds", "elapsedSeconds")}


def compare_ios(evidence: dict, container: dict, reference: Summary, times: list[Fraction]) -> dict:
    encoded = encoded_summary(evidence, container)
    cadence = validated_delivery(evidence, encoded)
    result = compare_encoded(encoded, reference)
    decoded = decoded_cadence(times)
    reported = reported_delivery(cadence)
    matches = delivery_matches(reported, decoded, result["encodedMatchesDecodedReference"])
    if (result["status"] == "encodedSummaryAgreement"
            and matches is not None and not all(matches.values())):
        result["status"] = "deliveredCadenceDisagreement"
    details = {**result, "reportedDeliveredCadence": reported,
               "decodedPtsCadence": decoded, "deliveredCadenceMatchesDecodedReference": matches}
    return with_writer_pts(details, evidence, cadence, times)


def optional_positive(value: Any) -> int | None:
    return None if value is None else decimal(value, 1)


def validate_result_counts(counts: dict[str, int]) -> None:
    count, valid = counts["resultCount"], counts["validTimestampCount"]
    adjacent, unordered = counts["adjacentIntervals"], counts["nonIncreasingTimestamps"]
    require(valid <= count and counts["frameDiscontinuities"] <= count,
            "Invalid capture result counts")
    require(adjacent + unordered < valid if valid else adjacent == unordered == 0,
            "Invalid adjacent result counts")


def validate_interval_bounds(adjacent: int, minimum: int | None, maximum: int | None) -> None:
    if adjacent == 0:
        require(minimum is None and maximum is None, "Unexpected capture interval extrema")
        return
    require(minimum is not None and maximum is not None and minimum <= maximum,
            "Invalid capture interval extrema")
    require(adjacent != 1 or minimum == maximum, "Single interval has different extrema")


def fault_free(counts: dict[str, int]) -> bool:
    count = counts["resultCount"]
    return (count >= 2 and counts["validTimestampCount"] == count
            and counts["adjacentIntervals"] == count - 1
            and all(counts[key] == 0 for key in ANDROID_FAULTS))


def validate_continuous_span(counts: dict[str, int], minimum: int | None,
                             maximum: int | None, elapsed: int | None) -> None:
    clean = fault_free(counts)
    require(clean == (elapsed is not None), "Continuous result span contradicts faults/counts")
    if elapsed is None:
        return
    require(minimum is not None and maximum is not None, "Missing continuous extrema")
    remaining = counts["adjacentIntervals"] - 1
    require(minimum * remaining + maximum <= elapsed <= maximum * remaining + minimum,
            "Continuous result span cannot contain both extrema")


def validated_results(evidence: dict) -> tuple[dict[str, int], dict[str, int | None]]:
    require(evidence["source"] == "camera2CaptureResult", "Unsupported Android evidence")
    counts = {key: decimal(evidence[key]) for key in ANDROID_COUNTS}
    intervals = {key: optional_positive(evidence[key]) for key in ANDROID_INTERVALS}
    validate_result_counts(counts)
    minimum, maximum, elapsed = (intervals[key] for key in ANDROID_INTERVALS)
    validate_interval_bounds(counts["adjacentIntervals"], minimum, maximum)
    validate_continuous_span(counts, minimum, maximum, elapsed)
    return counts, intervals


def rational_seconds(value: Fraction) -> list[str]:
    return [str(value.numerator), str(value.denominator)]


def decoded_cadence(times: list[Fraction]) -> dict:
    intervals = [right - left for left, right in zip(times, times[1:])]
    if not intervals:
        return {"adjacentIntervals": 0, "minimumIntervalSeconds": None,
                "maximumIntervalSeconds": None, "elapsedSeconds": None}
    return {"adjacentIntervals": len(intervals),
            "minimumIntervalSeconds": rational_seconds(min(intervals)),
            "maximumIntervalSeconds": rational_seconds(max(intervals)),
            "elapsedSeconds": rational_seconds(times[-1] - times[0])}


def result_offsets(evidence: dict, counts: dict, intervals: dict) -> list[int] | None:
    raw = evidence.get("continuousResultOffsetsNs")
    if raw is None:
        return None
    require(fault_free(counts) and isinstance(raw, list) and 2 <= len(raw) <= 2400
            and len(raw) == counts["resultCount"], "Invalid continuous result offset count")
    offsets = [decimal(value) for value in raw]
    require(offsets[0] == 0 and offsets[-1] == intervals["continuousElapsedNs"],
            "Result offset endpoints disagree")
    gaps = [b - a for a, b in zip(offsets, offsets[1:])]
    require(min(gaps) > 0 and min(gaps) == intervals["minimumIntervalNs"]
            and max(gaps) == intervals["maximumIntervalNs"], "Result offset gaps disagree")
    return offsets


def compare_result_offsets(offsets: list[int] | None, decoded: list[Fraction]) -> dict | None:
    if offsets is None:
        return None
    equal = len(offsets) == len(decoded)
    mismatches = (sum(Fraction(offset, 10**9) != pts - decoded[0]
                      for offset, pts in zip(offsets, decoded)) if equal else None)
    status = "countDisagreement" if not equal else ("disagreement" if mismatches else "agreement")
    return {"status": status, "resultCount": len(offsets), "decodedFrameCount": len(decoded),
            "comparedCount": len(offsets) if equal else 0, "mismatchedCount": mismatches,
            "sensorAlignmentEstablished": False}


def result_offset_quantization(offsets: list[int] | None, decoded: list[Fraction],
                               tick: Fraction) -> dict | None:
    """Test only a hypothetical shared-phase, nearest-tick quantization model."""
    if offsets is None or len(offsets) != len(decoded):
        return None
    residuals = [pts - decoded[0] - Fraction(offset, 10**9)
                 for offset, pts in zip(offsets, decoded)]
    # Each absolute nearest-tick error occupies a half-tick interval on
    # either side of the unknown phase. Removing the first PTS translates
    # all errors equally; one phase fits only if their spread is <= a tick.
    lower, upper = min(residuals), max(residuals)
    spread = upper - lower
    status = "compatible" if spread < tick else ("boundaryOnly" if spread == tick else "incompatible")
    return {"status": status, "comparedCount": len(offsets),
            "referenceTickSeconds": rational_seconds(tick),
            "minimumResidualSeconds": rational_seconds(lower),
            "maximumResidualSeconds": rational_seconds(upper),
            "residualSpreadSeconds": rational_seconds(spread),
            "sensorAlignmentEstablished": False}


def compare_results(evidence: dict, times: list[Fraction], tick: Fraction) -> dict:
    counts, intervals = validated_results(evidence)
    count = counts["resultCount"]
    offsets = result_offsets(evidence, counts, intervals)
    return {"status": "resultMetadataComparisonOnly", "reportedResultCount": str(count),
            "reportedValidTimestampCount": str(counts["validTimestampCount"]),
            "decodedFrameCount": len(times), "resultCountMinusDecodedCount": str(count - len(times)),
            "reportedResultCounts": {key: str(value) for key, value in counts.items()},
            "reportedResultIntervalsNs": {key: None if value is None else str(value)
                                          for key, value in intervals.items()},
            "decodedPtsCadence": decoded_cadence(times),
            "resultOffsetComparison": compare_result_offsets(offsets, times),
            "resultOffsetQuantizationHypothesis": result_offset_quantization(offsets, times, tick)}


def android_container_comparison(container: dict, summary: Summary) -> dict:
    _, reference_size, _, _, reference_duration = summary
    reported_size = size(container)
    reported_duration = decimal(container["durationUs"], 1)
    difference = None if reference_duration is None else rounded_us(reference_duration) - reported_duration
    return {"reportedSize": list(reported_size), "referenceStreamSize": list(reference_size),
            "streamSizeMatches": reported_size == reference_size,
            "reportedDurationUs": str(reported_duration),
            "referenceStreamDurationSeconds": optional_seconds(reference_duration),
            "roundedReferenceDurationMinusReportedUs": None if difference is None else str(difference)}


def compare_capture_evidence(report: dict, platform: str, reference: dict,
                             times: list[Fraction], summary: Summary) -> dict:
    evidence = report["iosCaptureEvidence" if platform == "ios" else "androidCaptureResults"]
    container = report["container"]
    if platform == "android":
        result = ({"status": "captureEvidenceUnavailable"} if evidence is None else
                  compare_results(evidence, times, time_base(reference["streams"][0]["time_base"])))
        return {**result, "androidContainerComparison": android_container_comparison(container, summary),
                "decodedFrameRaster": decoded_frame_raster(reference["frames"], size(container))}
    if evidence is None:
        return {"status": "captureEvidenceUnavailable"}
    result = compare_ios(evidence, container, summary, times)
    return with_decoded_raster(result, reference["frames"], size(evidence["encoded"]))


def compare(report: dict, reference: dict) -> dict:
    platform = envelope(report)
    times = decoded_times(reference)
    summary = reference_summary(reference, times)
    result = compare_capture_evidence(report, platform, reference, times, summary)
    result = with_android_packets(result, report, reference)
    return {**result, "platform": platform, "physicalValidation": False}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("ffprobe_json", type=Path)
    args = parser.parse_args()
    try:
        result = compare(load_report(args.report), load_reference(args.ffprobe_json))
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        parser.exit(1, f"Invalid capture evidence: {error}\n")
    print(json.dumps(result, allow_nan=False))
    return 0 if result["status"] == "encodedSummaryAgreement" else 2


if __name__ == "__main__":
    raise SystemExit(main())
