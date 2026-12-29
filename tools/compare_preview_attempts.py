"""Compare debug seeded attempt timing and raster metadata to decoded reference.

Not tracker accuracy, image identity, sensor timing, or physical validation.
"""
from __future__ import annotations

import argparse
import json
import sys
from collections import Counter, defaultdict
from fractions import Fraction
from pathlib import Path
from typing import NamedTuple

from compare_preview_labels import label_clip_matches
from compare_preview_timestamps import decoded_times, load_reference, rounded_us
from preview_attempt_label_diagnostics import compare_attempt_labels
from preview_attempt_records import Attempt, AttemptFrame, OUTCOMES, REVIEW_KINDS, REVIEW_STATUSES, parse_attempts
from probe_native_capture import probe_local_clip
from probe_preview_validation import local_identity, raster_size
from verify_preview_validation import load_report, require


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


def attempt_frames(attempt: Attempt) -> tuple[AttemptFrame, ...]:
    return (attempt.seed,) if attempt.target is None else (attempt.seed, attempt.target)


def conflicting_digest_times(attempts: list[Attempt]) -> set[Fraction]:
    digests: dict[Fraction, set[str]] = defaultdict(set)
    for attempt in attempts:
        for frame in attempt_frames(attempt):
            digests[frame.key.time].add(frame.key.digest)
    return {time for time, values in digests.items() if len(values) > 1}


def attempt_rows(attempts: list[Attempt], reference: DecodedReference) -> list[dict]:
    conflicts = conflicting_digest_times(attempts)
    return [attempt_evidence(attempt, reference,
                             [f.key.time for f in attempt_frames(attempt) if f.key.time in conflicts])
            for attempt in attempts]


def attempt_evidence(attempt: Attempt, reference: DecodedReference, conflicts: list[Fraction]) -> dict:
    timing = timing_evidence(attempt, reference)
    seed_raster = raster_status(attempt.seed, reference)
    target_raster = raster_status(attempt.target, reference)
    ok = timing_agrees(timing) and not conflicts
    return {"seedNativePts": rational_payload(attempt.seed.key.time),
            "requestedNativePts": rational_payload(attempt.requested),
            "targetNativePts": None if attempt.target is None else rational_payload(attempt.target.key.time),
            "outcome": attempt.outcome, "interruptionReason": attempt.reason, "timing": timing,
            "seedRasterStatus": seed_raster, "targetRasterStatus": target_raster,
            "seedCodedPoint": mapped_point(attempt.seed, attempt.seed_point, seed_raster, ok),
            "proposedCodedPoint": mapped_point(attempt.target, attempt.proposed, target_raster, ok),
            "reciprocal": attempt.scores, "conflictingPreviewDigestPts": list(map(rational_payload, conflicts))}


def mapping_allowed(row: dict) -> bool:
    return timing_agrees(row["timing"]) and not row["conflictingPreviewDigestPts"]


def vetoed_evidence(attempt: Attempt, row: dict) -> dict | None:
    match = attempt.vetoed
    if match is None:
        return None
    point = mapped_point(attempt.target, match.point, row["targetRasterStatus"], mapping_allowed(row))
    return {"codedPoint": point, "reciprocal": match.scores}


def disposition_evidence(attempt: Attempt, row: dict) -> dict | None:
    saved = attempt.disposition
    if saved is None:
        return None
    point = mapped_point(attempt.target, saved.point, row["targetRasterStatus"], mapping_allowed(row))
    return {"kind": saved.kind, "status": saved.status, "codedPoint": point,
            "positionEdited": saved.point != attempt.proposed if saved.kind == "proposalPoint" else None}


def review_status(attempt: Attempt) -> str:
    saved = attempt.disposition
    if saved is None:
        return "notRecorded"
    return saved.status if saved.status is not None else "unresolved"


def review_status_counts(attempts: list[Attempt]) -> dict:
    counts = Counter(map(review_status, attempts))
    return {key: counts[key] for key in (*REVIEW_STATUSES, "unresolved", "notRecorded")}


def add_dispositions(attempts: list[Attempt], rows: list[dict], result: dict) -> None:
    for attempt, row in zip(attempts, rows):
        row["humanDisposition"] = disposition_evidence(attempt, row)
    kinds = Counter(a.disposition.kind if a.disposition else "notRecorded" for a in attempts)
    result["humanDispositionCounts"] = {kind: kinds[kind] for kind in (*REVIEW_KINDS, "notRecorded")}
    result["humanReviewStatusCounts"] = review_status_counts(attempts)
    result["humanReviewStatusByOutcome"] = {
        outcome: review_status_counts([a for a in attempts if a.outcome == outcome]) for outcome in OUTCOMES}


def row_status(row: dict) -> str:
    rasters = (row["seedRasterStatus"], row["targetRasterStatus"])
    if not timing_agrees(row["timing"]) or "disagreement" in rasters:
        return "disagreement"
    if row["conflictingPreviewDigestPts"] or rasters != ("agreement", "agreement"):
        return "partial"
    return "agreement"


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


def compare_parsed_attempts(report: dict, attempts: list[Attempt], reference: dict,
                            labels: dict | None = None) -> dict:
    index = reference_index(reference)
    rows = attempt_rows(attempts, index)
    result = summarize(report, rows)
    if report["schemaVersion"] >= 2:
        for attempt, row in zip(attempts, rows):
            row["continuityVetoedMatch"] = vetoed_evidence(attempt, row)
        result["continuityVetoedMatchCount"] = sum(a.vetoed is not None for a in attempts)
    if report["schemaVersion"] == 3:
        add_dispositions(attempts, rows, result)
    if labels is not None:
        result["labelDiagnostics"] = compare_attempt_labels(report, labels, index.sizes, attempts, rows)
    return result


def compare_attempts(report: dict, reference: dict, labels: dict | None = None) -> dict:
    return compare_parsed_attempts(report, parse_attempts(report), reference, labels)


def compare_local_attempts(report: dict, clip: Path, labels: dict | None = None) -> dict:
    attempts = parse_attempts(report)
    reference, identity = probe_local_clip(clip)
    label_match = label_clip_matches(labels, identity.sha256)
    result = compare_parsed_attempts(report, attempts, reference, labels)
    if labels is not None:
        result["labelDiagnostics"]["labelClipSha256Matches"] = label_match
    return {**result, "localClip": local_identity(identity)}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--reference", type=Path, help="Supplied ffprobe decoded-frame JSON")
    source.add_argument("--clip", type=Path, help="Bounded local MP4 decoded by FFprobe")
    parser.add_argument("--labels", type=Path, help="Independent previewTargetLabels JSON")
    return parser.parse_args()


def load_labels(path: Path | None) -> dict | None:
    if path is None:
        return None
    labels = load_report(path)
    require(isinstance(labels, dict), "Invalid label object")
    return labels


def main() -> int:
    args = parse_args()
    try:
        report = load_report(args.report)
        labels = load_labels(args.labels)
        result = (compare_attempts(report, load_reference(args.reference), labels) if args.reference is not None
                  else compare_local_attempts(report, args.clip, labels))
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        print(f"Invalid attempt evidence: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result, allow_nan=False))
    return 0 if result["status"] == "retainedReferenceAgreement" else 2


if __name__ == "__main__":
    raise SystemExit(main())
