"""Compare exported debug capture summaries with supplied same-clip decoded PTS.

No clip authentication, sensor validation or physical speed validation.
"""
import argparse
import json
import re
from fractions import Fraction
from pathlib import Path
from typing import Any

Summary = tuple[int, tuple[int, ...], Fraction, Fraction, Fraction | None]

from compare_preview_timestamps import MAX_INT64, decoded_times, load_reference, rounded_us, time_base
from verify_preview_validation import integer, load_report, require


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


def reference_summary(reference: dict) -> Summary:
    times = decoded_times(reference)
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


def compare_results(evidence: dict, reference: Summary) -> dict:
    require(evidence["source"] == "camera2CaptureResult", "Unsupported Android evidence")
    count = decimal(evidence["resultCount"])
    valid = decimal(evidence["validTimestampCount"])
    require(valid <= count, "Invalid capture result counts")
    return {"status": "resultMetadataComparisonOnly", "reportedResultCount": str(count),
            "reportedValidTimestampCount": str(valid), "decodedFrameCount": reference[0],
            "resultCountMinusDecodedCount": str(count - reference[0])}


def compare(report: dict, reference: dict) -> dict:
    platform = envelope(report)
    summary = reference_summary(reference)
    evidence = report["iosCaptureEvidence" if platform == "ios" else "androidCaptureResults"]
    if evidence is None:
        result = {"status": "captureEvidenceUnavailable"}
    elif platform == "ios":
        result = compare_encoded(evidence, report["container"], summary)
    else:
        result = compare_results(evidence, summary)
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
