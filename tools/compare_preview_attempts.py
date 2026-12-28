"""Compare debug seeded attempt timing and raster metadata to decoded reference.

Not tracker accuracy, image identity, sensor timing, or physical validation.
"""
from __future__ import annotations

import argparse
import json
import sys
from collections import Counter
from fractions import Fraction
from pathlib import Path
from typing import NamedTuple

from compare_preview_timestamps import decoded_times, load_reference, rounded_us
from preview_attempt_records import Attempt, AttemptFrame, OUTCOMES, parse_attempts
from probe_native_capture import probe_local_clip
from probe_preview_validation import raster_size
from verify_preview_validation import load_report


class DecodedReference(NamedTuple):
    positions: dict[Fraction, int]
    sizes: dict[Fraction, tuple[int, int]]
    rounded_counts: dict[int, int]


def reference_index(reference: dict) -> DecodedReference:
    times = decoded_times(reference)
    return DecodedReference({time: i for i, time in enumerate(times)},
                            dict(zip(times, map(raster_size, reference["frames"]))),
                            dict(Counter(map(rounded_us, times))))


def rational_payload(time: Fraction) -> list:
    return [str(time.numerator), time.denominator]


def timing_evidence(attempt: Attempt, reference: DecodedReference) -> dict:
    seed = reference.positions.get(attempt.seed.key.time)
    target = reference.positions.get(attempt.requested)
    both = seed is not None and target is not None
    unique = all(reference.rounded_counts.get(rounded_us(time), 0) == 1
                 for time in (attempt.seed.key.time, attempt.requested))
    return {"seedPtsInReference": seed is not None, "requestedPtsInReference": target is not None,
            "targetPtsInReference": None if attempt.target is None else target is not None,
            "requestedIsImmediateDecodedSuccessor": target == seed + 1 if both else None,
            "roundedKeysUnique": unique}


def timing_agrees(timing: dict) -> bool:
    return (timing["seedPtsInReference"] and timing["requestedPtsInReference"]
            and timing["requestedIsImmediateDecodedSuccessor"] is True and timing["roundedKeysUnique"])


def raster_status(frame: AttemptFrame | None, reference: DecodedReference) -> str:
    if frame is None:
        return "notRetained"
    size = reference.sizes.get(frame.key.time)
    if size is None:
        return "ptsMissing"
    if frame.raster is None:
        return "unavailable"
    return "agreement" if frame.raster.decoded_size == size else "disagreement"


def mapped_point(frame: AttemptFrame | None, point: list | None, status: str,
                 timing_ok: bool) -> tuple[int, int] | None:
    if not timing_ok or status != "agreement" or point is None:
        return None
    if frame is None or frame.raster is None:
        raise ValueError("Missing mapped reference raster")
    return frame.raster.coded_pixel(point)


def attempt_evidence(attempt: Attempt, reference: DecodedReference) -> dict:
    timing = timing_evidence(attempt, reference)
    seed_raster = raster_status(attempt.seed, reference)
    target_raster = raster_status(attempt.target, reference)
    ok = timing_agrees(timing)
    return {"seedNativePts": rational_payload(attempt.seed.key.time),
            "requestedNativePts": rational_payload(attempt.requested),
            "targetNativePts": None if attempt.target is None else rational_payload(attempt.target.key.time),
            "outcome": attempt.outcome, "interruptionReason": attempt.reason, "timing": timing,
            "seedRasterStatus": seed_raster, "targetRasterStatus": target_raster,
            "seedCodedPoint": mapped_point(attempt.seed, attempt.seed_point, seed_raster, ok),
            "proposedCodedPoint": mapped_point(attempt.target, attempt.proposed, target_raster, ok),
            "reciprocal": attempt.scores}


def row_status(row: dict) -> str:
    rasters = (row["seedRasterStatus"], row["targetRasterStatus"])
    if not timing_agrees(row["timing"]) or "disagreement" in rasters:
        return "disagreement"
    return "agreement" if rasters == ("agreement", "agreement") else "partial"


def summarize(report: dict, rows: list[dict]) -> dict:
    counts = Counter(row_status(row) for row in rows)
    incomplete = report["ledger"]["omittedCount"] > 0 or report["sourceInvalidatedAtSnapshot"]
    status = "referenceDisagreement" if counts["disagreement"] else (
        "partialReferenceAgreement" if counts["partial"] or incomplete else "retainedReferenceAgreement")
    return {"status": status, "profile": report["profile"],
            "retainedCount": len(rows), "omittedCount": report["ledger"]["omittedCount"],
            "sourceInvalidatedAtSnapshot": report["sourceInvalidatedAtSnapshot"],
            "outcomeCounts": {outcome: sum(row["outcome"] == outcome for row in rows) for outcome in OUTCOMES},
            "referenceCounts": {key: counts[key] for key in ("agreement", "partial", "disagreement")},
            "attempts": rows, "physicalValidation": False, "automatedTrackerValidated": False,
            "authenticatedReportBinding": False}


def compare_parsed_attempts(report: dict, attempts: list[Attempt], reference: dict) -> dict:
    index = reference_index(reference)
    return summarize(report, [attempt_evidence(attempt, index) for attempt in attempts])


def compare_attempts(report: dict, reference: dict) -> dict:
    return compare_parsed_attempts(report, parse_attempts(report), reference)


def compare_local_attempts(report: dict, clip: Path) -> dict:
    attempts = parse_attempts(report)
    reference, identity = probe_local_clip(clip)
    result = compare_parsed_attempts(report, attempts, reference)
    return {**result, "localClip": {"byteCount": str(identity.byte_count), "sha256": identity.sha256,
                                   "authenticatedReportBinding": False}}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--reference", type=Path, help="Supplied ffprobe decoded-frame JSON")
    source.add_argument("--clip", type=Path, help="Bounded local MP4 decoded by FFprobe")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        report = load_report(args.report)
        result = (compare_attempts(report, load_reference(args.reference)) if args.reference is not None
                  else compare_local_attempts(report, args.clip))
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        print(f"Invalid attempt evidence: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result, allow_nan=False))
    return 0 if result["status"] == "retainedReferenceAgreement" else 2


if __name__ == "__main__":
    raise SystemExit(main())
