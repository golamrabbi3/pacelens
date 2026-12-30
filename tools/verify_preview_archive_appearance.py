"""Reproduce saved reciprocal proposal arithmetic from local archive PNGs.

This does not authenticate source video, prove decoded adjacency or assess
target identity, confidence or physical accuracy. Unavailable pairs stay so.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
import tarfile
import tempfile
from fractions import Fraction
from pathlib import Path
from typing import NamedTuple

from compare_preview_timestamps import MAX_REVIEWED, reviewed_times, rounded_us, window_bounds
from preview_appearance_records import (FrameKey, check_decision, conflicting_frame_times,
                                        frame_key, frame_records, parse_scores, recheck_flag,
                                        rechecked_frames, review_geometry)
from preview_reciprocal_patch import Reciprocal, replay
from preview_archive_members import archive_records
from verify_preview_scene_archive import archive_report
from verify_preview_scene_pixels import read_raster
from verify_preview_validation import (has_geometry_fields, integer, rational, raster_signature,
                                       require)

SCORE_TOLERANCE = 1e-9


class Review(NamedTuple):
    target: FrameKey
    seed: FrameKey
    seed_point: tuple[float, float]
    proposal: tuple[float, float]
    scores: dict[str, float]
    pair_rechecked: bool
    signature: tuple | None


def position(raw: object) -> tuple[float, float]:
    require(isinstance(raw, list) and len(raw) == 2, "Invalid preview point")
    values = tuple(rational(v) for v in raw)
    require(all(0 <= v < 640 for v in values), "Preview point outside maximum raster")
    return float(values[0]), float(values[1])


def review_pair(row: dict, bounds: tuple[int, int]) -> tuple[FrameKey, FrameKey]:
    require(row["kind"] == "reciprocalPatchV1", "Unsupported appearance review kind")
    target, seed = frame_key(row["target"]), frame_key(row["seed"])
    require(bounds[0] <= rounded_us(target.time) <= bounds[1], "Review outside window")
    require(0 < target.time - seed.time <= Fraction(1, 10)
            and rounded_us(seed.time) < rounded_us(target.time), "Invalid appearance seed gap")
    return target, seed


def parse_row(row: dict, bounds: tuple[int, int], accepted: dict,
              records: dict[FrameKey, dict]) -> Review:
    target, seed = review_pair(row, bounds)
    status = check_decision(row, target, accepted)
    signature = review_geometry(row)
    target_checked = recheck_flag(row, "target", target, records)
    seed_checked = recheck_flag(row, "seed", seed, records)
    require(status != "accepted" or target_checked, "Accepted review geometry disagrees")
    position(row["reviewedPreviewPoint"])
    return Review(target, seed, position(row["seedPreviewPoint"]),
                  position(row["proposedPreviewPoint"]), parse_scores(row["reciprocal"]),
                  target_checked and seed_checked, signature)


def parse_rows(report: dict) -> list[Review] | None:
    if "appearanceReviews" not in report:
        return None
    rows = report["appearanceReviews"]
    require(isinstance(rows, list) and len(rows) <= MAX_REVIEWED, "Invalid appearance review count")
    if not rows:
        return []
    require(report["profile"] != "manual", "Manual profile cannot contain appearance reviews")
    bounds = window_bounds(report)
    reviewed_times(report, *bounds)
    accepted, _ = rechecked_frames(report)
    records = frame_records(report)
    reviews = [parse_row(row, bounds, accepted, records) for row in rows]
    validate_rows(report, rows, reviews, len(accepted))
    return reviews


def validate_rows(report: dict, rows: list[dict], reviews: list[Review], accepted: int) -> None:
    times = [rounded_us(review.target.time) for review in reviews]
    require(all(a < b for a, b in zip(times, times[1:])), "Unordered or duplicate appearance reviews")
    nonaccepted = integer(report["window"]["nonacceptedPointCount"], 0, MAX_REVIEWED)
    require(accepted + nonaccepted <= MAX_REVIEWED
            and sum(row["reviewStatus"] != "accepted" for row in rows) <= nonaccepted,
            "Contradictory review counts")


def score_values(match: Reciprocal) -> dict[str, float]:
    return {"forwardCorrelation": match.forward.peak.score,
            "forwardMargin": match.forward.margin,
            "reverseCorrelation": match.reverse.peak.score,
            "reverseMargin": match.reverse.margin,
            "reverseResidualPixels": match.residual}


def match_result(review: Review, match: Reciprocal | None) -> dict:
    if match is None:
        return {"status": "noReproducedMatch"}
    scores = score_values(match)
    proposal = (match.forward.peak.x + 0.5, match.forward.peak.y + 0.5)
    differences = {key: scores[key] - review.scores[key] for key in scores}
    agrees = (proposal == review.proposal and
              all(abs(delta) <= SCORE_TOLERANCE for delta in differences.values()))
    return {"status": "reproduced" if agrees else "disagreement",
            "reproducedProposal": proposal, "reproducedScores": scores,
            "scoreDifferences": differences}


def replay_pair(directory: Path, review: Review, seed: dict, target: dict) -> dict:
    if not (has_geometry_fields(seed) and has_geometry_fields(target)):
        return {"status": "geometryNotReported"}
    signature = raster_signature(seed)
    if signature != raster_signature(target):
        return {"status": "geometryDisagreement"}
    size = signature[0]
    for x, y in (review.seed_point, review.proposal):
        require(x < size[0] and y < size[1], "Review point outside reported raster")
    previous = read_raster(directory, seed, size)
    current = read_raster(directory, target, size)
    match = replay(previous, current, math.floor(review.seed_point[0]), math.floor(review.seed_point[1]))
    return match_result(review, match)


def archive_pair_matches(review: Review, seed: dict, target: dict) -> bool:
    if review.signature is None:
        return review.pair_rechecked
    return all(has_geometry_fields(frame) and raster_signature(frame) == review.signature
               for frame in (seed, target))


def compare_review(directory: Path, review: Review, records: dict[FrameKey, dict],
                   conflicts: set[Fraction]) -> dict:
    row = {"targetTimestampUs": rounded_us(review.target.time),
           "seedTimestampUs": rounded_us(review.seed.time), "reportedProposal": review.proposal,
           "reportedScores": review.scores}
    if review.target.time in conflicts or review.seed.time in conflicts:
        return {**row, "status": "conflictingPreviewDigests"}
    if review.seed not in records or review.target not in records:
        return {**row, "status": "pairNotArchived",
                "seedArchived": review.seed in records, "targetArchived": review.target in records}
    seed, target = records[review.seed], records[review.target]
    if not archive_pair_matches(review, seed, target):
        return {**row, "status": "geometryIdentityDisagreement"}
    return {**row, **replay_pair(directory, review, seed, target)}


def compare_rows(directory: Path, report: dict, reviews: list[Review]) -> list[dict]:
    records = archive_records(report)
    keys = set(records) | {key for review in reviews for key in (review.seed, review.target)}
    conflicts = conflicting_frame_times(keys)
    return [compare_review(directory, review, records, conflicts) for review in reviews]


def summarize(rows: list[dict] | None) -> dict:
    status = "notReported" if rows is None else "noReviews"
    rows = rows or []
    counts = {key: sum(row["status"] == key for row in rows)
              for key in sorted({row["status"] for row in rows})}
    if rows:
        status = "allReproduced" if counts.get("reproduced") == len(rows) else "partialOrDisagreement"
    return {"schemaVersion": 1, "reportType": "previewArchiveAppearanceComparison",
            "status": status, "reviewCount": len(rows), "statusCounts": counts, "reviews": rows,
            "scoreAbsoluteTolerance": SCORE_TOLERANCE, "completeAttemptLog": False,
            "sourceVideoAuthenticated": False, "decodedAdjacencyVerified": False,
            "identityValidated": False, "confidenceCalibrated": False, "physicalValidation": False}


def verify_appearance(archive: Path) -> dict:
    with tempfile.TemporaryDirectory(prefix="pacelens-appearance-") as tmp:
        directory = Path(tmp)
        report = archive_report(archive, directory)
        reviews = parse_rows(report)
        return summarize(None if reviews is None else compare_rows(directory, report, reviews))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    args = parser.parse_args()
    try:
        result = verify_appearance(args.archive)
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError, tarfile.TarError) as error:
        print(f"Cannot reproduce archive appearance: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result, allow_nan=False))
    return 0 if result["status"] == "allReproduced" else 2


if __name__ == "__main__":
    raise SystemExit(main())
