"""Validate optional saved reciprocal-patch review provenance, not its truth."""
from __future__ import annotations

from collections import defaultdict
from collections.abc import Iterable
from fractions import Fraction
from typing import NamedTuple

from compare_preview_timestamps import MAX_REVIEWED, rounded_us
from verify_preview_validation import (Geometry, coded_pixel, has_geometry_fields, integer, native_time,
                                       preview_digest, raster_signature, rational, require)

STATUSES = ("accepted", "uncertain", "rejected")
Pixel = tuple[int, int]


class FrameKey(NamedTuple):
    time: Fraction
    digest: str


class AppearanceReview(NamedTuple):
    target: FrameKey
    seed: FrameKey
    status: str
    seed_point: Pixel | None
    proposed: Pixel | None
    reviewed: Pixel | None
    target_rechecked: bool
    seed_rechecked: bool
    position_edited: bool
    scores: dict[str, float]
    geometry_evidence: str


def frame_key(frame: dict) -> FrameKey:
    return FrameKey(native_time(frame), preview_digest(frame))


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


def frame_records(report: dict) -> dict[FrameKey, dict]:
    records = {}
    for frame in [report["calibration"], *report["acceptedPoints"]]:
        key = frame_key(frame)
        old = records.get(key)
        if old is not None and has_geometry_fields(old) and has_geometry_fields(frame):
            require(raster_signature(old) == raster_signature(frame), "Conflicting preview geometry")
        # Never fill omitted point geometry with calibration metadata.
        records[key] = frame
    return records


def review_geometry(review: dict) -> tuple | None:
    seed, target = review["seed"], review["target"]
    explicit = has_geometry_fields(seed)
    require(explicit == has_geometry_fields(target), "Incomplete review geometry evidence")
    if not explicit:
        return None
    signature = raster_signature(seed)
    require(signature == raster_signature(target), "Incompatible review rasters")
    check_reported_positions(review, signature[0])
    return signature


def check_reported_positions(review: dict, size: tuple[int, int]) -> None:
    for field in ("seedPreviewPoint", "proposedPreviewPoint", "reviewedPreviewPoint"):
        point = review[field]
        require(isinstance(point, list) and len(point) == 2 and
                all(0 <= rational(v) < limit for v, limit in zip(point, size)),
                "Review point outside reported raster")


def recheck_flag(review: dict, role: str, key: FrameKey, records: dict[FrameKey, dict]) -> bool:
    value = review[f"{role}IncludedInRecheck"]
    record = records.get(key)
    expected = record is not None
    if expected and has_geometry_fields(review[role]):
        require(has_geometry_fields(record), "Missing rechecked geometry evidence")
        expected = raster_signature(review[role]) == raster_signature(record)
    require(type(value) is bool and value == expected, "Contradictory recheck flag")
    return value


def parse_scores(raw: dict) -> dict[str, float]:
    # Successful forward/reverse reciprocalPatchV1, including movement-vetoed matches.
    limits = {"forwardCorrelation": (0.85, 1), "reverseCorrelation": (0.85, 1),
              "forwardMargin": (0.08, 2), "reverseMargin": (0.08, 2), "reverseResidualPixels": (0, 2)}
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


def review_positions(review: dict, geometry: Geometry, signature: tuple | None,
                     calibration: tuple) -> tuple[Pixel | None, Pixel | None, Pixel | None, str]:
    if signature is not None and signature != calibration:
        return None, None, None, "differentReportedRaster"
    return (coded_pixel(geometry, review["seedPreviewPoint"]),
            coded_pixel(geometry, review["proposedPreviewPoint"]),
            coded_pixel(geometry, review["reviewedPreviewPoint"]),
            "legacyCalibrationHypothesis" if signature is None else "reportedCompatible")


def parse_review(review: dict, geometry: Geometry, target: FrameKey, seed: FrameKey,
                 accepted: dict[Fraction, dict], records: dict[FrameKey, dict],
                 calibration: tuple) -> AppearanceReview:
    status = check_decision(review, target, accepted)
    signature = review_geometry(review)
    target_rechecked = recheck_flag(review, "target", target, records)
    seed_rechecked = recheck_flag(review, "seed", seed, records)
    require(status != "accepted" or target_rechecked, "Accepted review geometry disagrees")
    seed_point, proposed, reviewed, evidence = review_positions(review, geometry, signature, calibration)
    edited = not same_position(review["proposedPreviewPoint"], review["reviewedPreviewPoint"])
    return AppearanceReview(target, seed, status, seed_point, proposed, reviewed, target_rechecked,
                            seed_rechecked, edited, parse_scores(review["reciprocal"]), evidence)


def parse_appearance_reviews(report: dict, geometry: Geometry, available: set[Fraction],
                             window: set[Fraction]) -> list[AppearanceReview] | None:
    if "appearanceReviews" not in report:
        return None
    rows = report["appearanceReviews"]
    require(isinstance(rows, list) and len(rows) <= MAX_REVIEWED, "Invalid appearance review count")
    return parse_present_reviews(report, geometry, available, window, rows) if rows else []


def parse_present_reviews(report: dict, geometry: Geometry, available: set[Fraction],
                          window: set[Fraction], rows: list[dict]) -> list[AppearanceReview]:
    require(report["profile"] != "manual", "Manual profile cannot contain appearance reviews")
    accepted, _ = rechecked_frames(report)
    records = frame_records(report)
    calibration = raster_signature(report["calibration"])
    keys = ordered_review_keys(rows, available, window)
    reviews = [parse_review(row, geometry, target, seed, accepted, records, calibration)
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
