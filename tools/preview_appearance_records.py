"""Validate optional saved reciprocal-patch review provenance, not its truth."""
from __future__ import annotations

import re
from collections import defaultdict
from collections.abc import Iterable
from fractions import Fraction
from typing import NamedTuple

from compare_preview_timestamps import MAX_REVIEWED, rounded_us
from verify_preview_validation import Geometry, coded_pixel, integer, native_time, rational, require

STATUSES = ("accepted", "uncertain", "rejected")
Pixel = tuple[int, int]


class FrameKey(NamedTuple):
    time: Fraction
    digest: str


class AppearanceReview(NamedTuple):
    target: FrameKey
    seed: FrameKey
    status: str
    proposed: Pixel
    reviewed: Pixel
    target_rechecked: bool
    seed_rechecked: bool
    position_edited: bool
    scores: dict[str, float]


def frame_key(frame: dict) -> FrameKey:
    digest = frame["previewPngSha256"]
    require(isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest) is not None,
            "Invalid preview identity digest")
    return FrameKey(native_time(frame), digest)


def conflicting_frame_times(keys: Iterable[FrameKey]) -> set[Fraction]:
    digests: dict[Fraction, set[str]] = defaultdict(set)
    for key in keys:
        digests[key.time].add(key.digest)
    return {time for time, values in digests.items() if len(values) > 1}


def saved_appearance_conflicts(report: dict, reviews: list[AppearanceReview]) -> set[Fraction]:
    if not reviews:
        return set()
    _, rechecked = rechecked_frames(report)
    keys = rechecked | {key for review in reviews for key in (review.seed, review.target)}
    return conflicting_frame_times(keys)


def rechecked_frames(report: dict) -> tuple[dict[Fraction, dict], set[FrameKey]]:
    accepted = {native_time(point): point for point in report["acceptedPoints"]}
    keys = {frame_key(point) for point in accepted.values()} | {frame_key(report["calibration"])}
    require(len({key.time for key in keys}) == len(keys), "Conflicting rechecked frame identities")
    require(integer(report["recheckedUniquePreviews"], 1, MAX_REVIEWED + 1) == len(keys),
            "Contradictory rechecked preview count")
    return accepted, keys


def recheck_flag(review: dict, field: str, key: FrameKey, rechecked: set[FrameKey]) -> bool:
    value = review[field]
    require(type(value) is bool and value == (key in rechecked), "Contradictory recheck flag")
    return value


def parse_scores(raw: dict) -> dict[str, float]:
    limits = {"forwardCorrelation": (-1, 1), "reverseCorrelation": (-1, 1),
              "forwardMargin": (0, 2), "reverseMargin": (0, 2), "reverseResidualPixels": (0, 2)}
    scores = {key: rational(raw[key]) for key in limits}
    require(all(low <= scores[key] <= high for key, (low, high) in limits.items()),
            "Invalid reciprocal patch score")
    return {key: float(value) for key, value in scores.items()}


def same_position(left: list, right: list) -> bool:
    require(isinstance(left, list) and isinstance(right, list) and len(left) == len(right) == 2,
            "Invalid review point")
    return all(rational(a) == rational(b) for a, b in zip(left, right))


def check_decision(review: dict, target: FrameKey, accepted: dict[Fraction, dict]) -> str:
    status = review["reviewStatus"]
    require(status in STATUSES, "Invalid appearance review status")
    point = accepted.get(target.time)
    require((status == "accepted") == (point is not None), "Contradictory accepted review decision")
    if point is not None:
        require(target == frame_key(point)
                and same_position(review["reviewedPreviewPoint"], point["previewPoint"]),
                "Accepted review position or identity disagrees")
    return status


def review_keys(review: dict, available: set[Fraction], window: set[Fraction]) -> tuple[FrameKey, FrameKey]:
    require(review["kind"] == "reciprocalPatchV1", "Unsupported appearance review kind")
    target, seed = frame_key(review["target"]), frame_key(review["seed"])
    require(target.time in window and seed.time in available, "Appearance review PTS absent from reference")
    require(0 < target.time - seed.time <= Fraction(1, 10)
            and rounded_us(seed.time) < rounded_us(target.time), "Invalid appearance seed gap")
    return target, seed


def parse_review(review: dict, geometry: Geometry, target: FrameKey, seed: FrameKey,
                 accepted: dict[Fraction, dict], rechecked: set[FrameKey]) -> AppearanceReview:
    status = check_decision(review, target, accepted)
    target_rechecked = recheck_flag(review, "targetIncludedInRecheck", target, rechecked)
    seed_rechecked = recheck_flag(review, "seedIncludedInRecheck", seed, rechecked)
    geometry.map(review["seedPreviewPoint"])
    proposed, reviewed = review["proposedPreviewPoint"], review["reviewedPreviewPoint"]
    return AppearanceReview(target, seed, status, coded_pixel(geometry, proposed), coded_pixel(geometry, reviewed),
                            target_rechecked, seed_rechecked, not same_position(proposed, reviewed),
                            parse_scores(review["reciprocal"]))


def parse_appearance_reviews(report: dict, geometry: Geometry, available: set[Fraction],
                             window: set[Fraction]) -> list[AppearanceReview] | None:
    if "appearanceReviews" not in report:
        return None
    rows = report["appearanceReviews"]
    require(isinstance(rows, list) and len(rows) <= MAX_REVIEWED, "Invalid appearance review count")
    if not rows:
        return []
    require(report["profile"] != "manual", "Manual profile cannot contain appearance reviews")
    accepted, rechecked = rechecked_frames(report)
    keys = ordered_review_keys(rows, available, window)
    reviews = [parse_review(row, geometry, target, seed, accepted, rechecked)
               for row, (target, seed) in zip(rows, keys)]
    check_review_counts(report, reviews, len(accepted))
    return reviews


def ordered_review_keys(rows: list[dict], available: set[Fraction],
                        window: set[Fraction]) -> list[tuple[FrameKey, FrameKey]]:
    keys = [review_keys(row, available, window) for row in rows]
    times = [target.time for target, _ in keys]
    require(all(a < b for a, b in zip(times, times[1:])), "Unordered or duplicate appearance reviews")
    return keys


def check_review_counts(report: dict, reviews: list[AppearanceReview], accepted_count: int) -> None:
    nonaccepted_count = integer(report["window"]["nonacceptedPointCount"], 0, MAX_REVIEWED)
    require(accepted_count + nonaccepted_count <= MAX_REVIEWED, "Window point count exceeds limit")
    require(sum(review.status != "accepted" for review in reviews) <= nonaccepted_count,
            "Nonaccepted appearance review count disagrees")
