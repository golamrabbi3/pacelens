"""Compare preview validation evidence with one bounded local MP4 snapshot.

Exact decoded PTS and raster sizes only; no clip authentication or accuracy claim.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from compare_preview_labels import compare_labels, label_clip_matches
from compare_preview_timestamps import check_timing, decoded_times, rounded_us, window_bounds
from probe_native_capture import ClipIdentity, probe_local_clip
from verify_preview_validation import dimensions, integer, load_report, native_time, recorded_rate, require


def raster_size(frame: dict) -> tuple[int, int]:
    return integer(frame["width"], 1, 4096), integer(frame["height"], 1, 4096)


def raster_evidence(report: dict, reference: dict) -> dict:
    geometry = report["calibration"]["geometry"]
    if geometry is None:
        return {"status": "unavailable", "checkedFrameCount": 0}
    expected = dimensions(geometry["decodedSize"], 2, 1, 4096)
    start, end = window_bounds(report)
    calibration = native_time(report["calibration"])
    frames = [frame for time, frame in zip(decoded_times(reference), reference["frames"])
              if time == calibration or start <= rounded_us(time) <= end]
    mismatches = sum(raster_size(frame) != expected for frame in frames)
    stream_matches = raster_size(reference["streams"][0]) == expected
    return {"status": raster_status(frames, mismatches, stream_matches),
            "checkedFrameCount": len(frames), "mismatchedFrameCount": mismatches,
            "streamSizeMatches": stream_matches, "reportedDecodedSize": list(expected)}


def raster_status(frames: list[dict], mismatches: int, stream_matches: bool) -> str:
    if mismatches or not stream_matches:
        return "disagreement"
    return "agreement" if frames else "unavailable"


def label_evidence(report: dict, labels: dict | None, reference: dict,
                   timing: dict, raster: dict) -> tuple[str, dict | None]:
    if labels is None:
        return "notRequested", None
    if (raster["status"] != "agreement" or timing["status"] == "disagreement"
            or not timing["referenceWindowKeysUnique"]):
        return "withheldReferenceDisagreement", None
    return "computed", compare_labels(report, labels, reference)


def compare_snapshot(report: dict, reference: dict, identity: ClipIdentity,
                     labels: dict | None = None) -> dict:
    label_match = label_clip_matches(labels, identity.sha256)
    timing = check_timing(report, reference)
    raster = raster_evidence(report, reference)
    label_status, diagnostics = label_evidence(report, labels, reference, timing, raster)
    if diagnostics is not None:
        diagnostics["labelClipSha256Matches"] = label_match
    return {"status": result_status(timing, raster, label_status),
            "timing": timing, "rasterSize": raster,
            "labelStatus": label_status, "labelDiagnostics": diagnostics,
            "localClip": local_identity(identity),
            "physicalValidation": False, "automatedTrackerValidated": False}


def local_identity(identity: ClipIdentity) -> dict:
    return {"byteCount": str(identity.byte_count), "sha256": identity.sha256,
            "authenticatedReportBinding": False}


def result_status(timing: dict, raster: dict, label_status: str) -> str:
    if (timing["status"] == "completeReferenceAgreement" and raster["status"] == "agreement"
            and label_status != "withheldReferenceDisagreement"):
        return "decodedReferenceAgreement"
    return "partialOrDisagreement"


def compare_local_preview(report: dict, path: Path, labels: dict | None = None) -> dict:
    recorded_rate(report)
    reference, identity = probe_local_clip(path)
    return compare_snapshot(report, reference, identity, labels)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("clip", type=Path)
    parser.add_argument("--labels", type=Path)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        labels = None if args.labels is None else load_report(args.labels)
        require(args.labels is None or isinstance(labels, dict), "Invalid label document")
        result = compare_local_preview(load_report(args.report), args.clip, labels)
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        print(f"Invalid local preview evidence: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result, allow_nan=False))
    return 0 if result["status"] == "decodedReferenceAgreement" else 2


if __name__ == "__main__":
    raise SystemExit(main())
