"""Compare exported debug capture summaries with supplied same-clip decoded PTS.

No clip authentication, sensor validation or physical speed validation.
"""
from __future__ import annotations

import argparse
import json
import re
from fractions import Fraction
from pathlib import Path
from typing import Any, Optional

from compare_preview_timestamps import MAX_INT64, decoded_times, load_reference, rounded_us, time_base
from verify_preview_validation import integer, load_report, require

Summary = tuple[int, tuple[int, ...], Fraction, Fraction, Optional[Fraction]]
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
    return platform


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
            and evidence["nativeContractVersion"] == 1, "Unsupported iOS evidence")
    encoded = evidence["encoded"]
    count = integer(decimal(encoded["sampleCount"]), 2, 2400)
    dimensions = size(encoded)
    first, last, duration = (timestamp(encoded[key]) for key in ("firstPts", "lastPts", "duration"))
    require(first == 0 and 0 < last <= 10 and last < duration <= 11, "Invalid encoded span")
    require(dimensions == size(container) and max(dimensions) <= 4096
            and rounded_us(duration) == decimal(container["durationUs"], 1),
            "Encoded/container metadata disagree")
    return count, dimensions, first, last, duration


def compare_encoded(evidence: dict, container: dict, reference: Summary) -> dict:
    encoded = encoded_summary(evidence, container)
    names = ("sampleCount", "dimensions", "firstPts", "lastPts", "duration")
    matches = {name: (None if actual is None else expected == actual)
               for name, expected, actual in zip(names, encoded, reference)}
    status = "encodedSummaryAgreement"
    if False in matches.values():
        status = "encodedSummaryDisagreement"
    elif None in matches.values():
        status = "encodedSummaryPartial"
    return {"status": status, "encodedMatchesDecodedReference": matches}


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


def compare_results(evidence: dict, times: list[Fraction]) -> dict:
    counts, intervals = validated_results(evidence)
    count = counts["resultCount"]
    return {"status": "resultMetadataComparisonOnly", "reportedResultCount": str(count),
            "reportedValidTimestampCount": str(counts["validTimestampCount"]),
            "decodedFrameCount": len(times), "resultCountMinusDecodedCount": str(count - len(times)),
            "reportedResultCounts": {key: str(value) for key, value in counts.items()},
            "reportedResultIntervalsNs": {key: None if value is None else str(value)
                                          for key, value in intervals.items()},
            "decodedPtsCadence": decoded_cadence(times)}


def compare(report: dict, reference: dict) -> dict:
    platform = envelope(report)
    times = decoded_times(reference)
    summary = reference_summary(reference, times)
    evidence = report["iosCaptureEvidence" if platform == "ios" else "androidCaptureResults"]
    if evidence is None:
        result = {"status": "captureEvidenceUnavailable"}
    elif platform == "ios":
        result = compare_encoded(evidence, report["container"], summary)
    else:
        result = compare_results(evidence, times)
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
