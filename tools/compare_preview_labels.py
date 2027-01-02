"""Compare reviewed preview points with independent same-clip target labels.

This is localization diagnostics, not automated tracker or physical validation.
"""
from __future__ import annotations

import argparse
import json
import math
import re
from fractions import Fraction
from pathlib import Path
from typing import NamedTuple

from compare_preview_timestamps import (
    MAX_FRAMES, TimingIndex, decoded_neighbor_flags, decoded_times, load_reference, raster_size,
    reported_candidates, reviewed_times, rounded_us, timing_index, unique_rounded_key, window_bounds,
)
from preview_appearance_records import (AppearanceReview, STATUSES, parse_appearance_reviews,
                                        saved_appearance_conflicts)
from verify_preview_validation import Geometry, coded_pixel, dimensions, integer, load_report, native_time
from verify_preview_validation import compatible_geometry_evidence, recorded_rate, require

PROFILES = {"automatic", "cricket", "football", "tennis", "running", "cycling", "vehicle", "manual"}
VISIBILITY = {"visible", "notVisible", "ambiguous"}
Pixel = tuple[int, int]


class TargetLabel(NamedTuple):
    visibility: str
    point: Pixel | None


def label_clip_matches(labels: dict | None, local_sha256: str | None = None) -> bool | None:
    if labels is None or "clipSha256" not in labels:
        return None
    digest = labels["clipSha256"]
    require(isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest) is not None,
            "Invalid label clip digest")
    if local_sha256 is None:
        return None
    require(digest == local_sha256, "Label clip digest mismatch")
    return True


def label_header(labels: dict, report: dict) -> None:
    require(type(labels["schemaVersion"]) is int and labels["schemaVersion"] == 1
            and labels["reportType"] == "previewTargetLabels", "Unsupported label schema")
    require(labels["profile"] in PROFILES and labels["profile"] == report["profile"],
            "Label/report profile mismatch")
    require(labels["coordinateSpace"] == "unrotatedDecodedPixelIndices",
            "Unsupported label coordinate space")
    label_clip_matches(labels)
    target = labels["targetId"]
    require(isinstance(target, str) and 0 < len(target.strip()) <= 80
            and len(target) <= 80, "Invalid target identity label")


def reference_geometry(report: dict, labels: dict, reference: dict) -> tuple[Geometry, tuple[int, ...]]:
    geometry = Geometry(report["calibration"])
    expected = dimensions(report["calibration"]["geometry"]["decodedSize"], 2, 1, 4096)
    actual = raster_size(reference["streams"][0])
    require(expected == actual == dimensions(labels["decodedSize"], 2, 1, 4096),
            "Decoded raster dimensions disagree")
    return geometry, expected


def reference_window(report: dict, times: list[Fraction]) -> set[Fraction]:
    start, end = window_bounds(report)
    calibration = native_time(report["calibration"])
    require(calibration in set(times), "Calibration PTS missing from reference")
    require(unique_rounded_key(calibration, times), "Calibration has ambiguous rounded timestamp key")
    window = {time for time in times if start <= rounded_us(time) <= end}
    require(bool(window), "Empty decoded window")
    require(len({rounded_us(time) for time in window}) == len(window),
            "Decoded window has ambiguous rounded timestamp keys")
    return window


def has_frame_raster(frames: list[dict]) -> bool:
    return any("width" in frame or "height" in frame for frame in frames)


def reference_raster(reference: dict, times: list[Fraction], required: set[Fraction],
                     expected: tuple[int, ...]) -> dict:
    frames = reference["frames"]
    if not has_frame_raster(frames):
        return {"status": "streamOnly", "checkedFrameCount": 0}
    selected = [frame for time, frame in zip(times, frames) if time in required]
    require(all("width" in frame and "height" in frame for frame in selected),
            "Frame raster dimensions missing")
    require(all(raster_size(frame) == expected for frame in selected),
            "Frame raster dimensions disagree")
    return {"status": "perFrameAgreement", "checkedFrameCount": len(selected)}


def accepted_points(report: dict, geometry: Geometry, window: set[Fraction]) -> dict[Fraction, Pixel]:
    times = reviewed_times(report, *window_bounds(report))
    require(set(times) <= window, "Reviewed point PTS absent from decoded window")
    return {time: coded_pixel(geometry, point["previewPoint"])
            for time, point in zip(times, report["acceptedPoints"])}


def labelled_point(raw: object, size: tuple[int, ...]) -> Pixel:
    require(isinstance(raw, list) and len(raw) == 2, "Invalid coded target point")
    return integer(raw[0], 0, size[0] - 1), integer(raw[1], 0, size[1] - 1)


def parse_label(frame: dict, size: tuple[int, ...]) -> TargetLabel:
    visibility = frame["visibility"]
    require(visibility in VISIBILITY, "Invalid target visibility")
    point = frame["codedPoint"]
    if visibility == "visible":
        return TargetLabel(visibility, labelled_point(point, size))
    require(point is None, "Nonvisible/ambiguous target has a coordinate")
    return TargetLabel(visibility, None)


def label_points(labels: dict, size: tuple[int, ...], window: set[Fraction]) -> dict[Fraction, TargetLabel]:
    frames = labels["frames"]
    require(isinstance(frames, list) and 1 <= len(frames) <= MAX_FRAMES,
            "Label frame count out of bounds")
    times = [native_time(frame) for frame in frames]
    require(all(left < right for left, right in zip(times, times[1:])),
            "Unordered or duplicate target labels")
    require(set(times) <= window, "Label PTS absent from decoded window")
    return {time: parse_label(frame, size) for time, frame in zip(times, frames)}


def visibility_times(labels: dict[Fraction, TargetLabel], visibility: str) -> set[Fraction]:
    return {time for time, label in labels.items() if label.visibility == visibility}


def coverage(accepted: dict[Fraction, Pixel], labels: dict[Fraction, TargetLabel],
             window: set[Fraction]) -> dict:
    points, annotated = set(accepted), set(labels)
    visible = visibility_times(labels, "visible")
    return {"decodedWindowCount": len(window), "labelledFrameCount": len(annotated),
            "acceptedPointCount": len(points), "visibleLabelCount": len(visible),
            "visibleComparedCount": len(points & visible),
            "visibleLabelsWithoutAcceptedPoint": len(visible - points),
            "acceptedOnNotVisibleLabel": len(points & visibility_times(labels, "notVisible")),
            "acceptedOnAmbiguousLabel": len(points & visibility_times(labels, "ambiguous")),
            "acceptedWithoutLabel": len(points - annotated),
            "unlabelledReferenceFrameCount": len(window - annotated)}


def sample_error(time: Fraction, accepted: Pixel, labelled: Pixel) -> dict:
    dx, dy = accepted[0] - labelled[0], accepted[1] - labelled[1]
    return {"timestampUs": rounded_us(time), "nativePts": [str(time.numerator), time.denominator],
            "dxCodedPixels": dx, "dyCodedPixels": dy, "squaredErrorCodedPixels": dx * dx + dy * dy}


def localization(accepted: dict[Fraction, Pixel], labels: dict[Fraction, TargetLabel]) -> dict | None:
    errors = [sample_error(time, accepted[time], label.point)
              for time, label in labels.items() if time in accepted and label.point is not None]
    summary = summarize_squared([error["squaredErrorCodedPixels"] for error in errors])
    return None if summary is None else {**summary, "samples": errors}


def summarize_squared(squared: list[int]) -> dict | None:
    if not squared:
        return None
    return {"meanErrorCodedPixels": math.fsum(math.sqrt(value) for value in squared) / len(squared),
            "rmseCodedPixels": math.sqrt(sum(squared) / len(squared)),
            "maximumErrorCodedPixels": math.sqrt(max(squared))}


def seed_raster_status(frame: dict, expected: Pixel) -> str:
    if "width" not in frame or "height" not in frame:
        return "missing"
    try:
        return "agreement" if raster_size(frame) == expected else "disagreement"
    except ValueError:
        return "invalid"


def appearance_seed_rasters(reviews: list[AppearanceReview], reference: dict,
                            times: list[Fraction]) -> dict[Fraction, str]:
    seeds = {review.seed.time for review in reviews}
    frames = reference["frames"]
    if not has_frame_raster(frames):
        return dict.fromkeys(seeds, "streamOnly")
    expected = raster_size(reference["streams"][0])
    return {time: seed_raster_status(frame, expected)
            for time, frame in zip(times, frames) if time in seeds}


def appearance_sample(review: AppearanceReview, labels: dict[Fraction, TargetLabel], index: TimingIndex,
                      seed_raster: str, conflicts: set[Fraction]) -> dict:
    time = review.target.time
    adjacent, unique = decoded_neighbor_flags(review.seed.time, time, index)
    affected = [key.time for key in (review.seed, review.target) if key.time in conflicts]
    eligible = adjacent and unique and not affected and seed_raster in ("agreement", "streamOnly")
    label, seed_label = labels.get(time), labels.get(review.seed.time)
    point = label.point if eligible and label and review.proposed is not None else None
    seed_point = seed_label.point if eligible and seed_label and review.seed_point is not None else None
    return {"timestampUs": rounded_us(time), "nativePts": [str(time.numerator), time.denominator],
            "reviewStatus": review.status, "seedIncludedInRecheck": review.seed_rechecked,
            "seedNativePts": [str(review.seed.time.numerator), review.seed.time.denominator],
            "targetIncludedInRecheck": review.target_rechecked, "positionEdited": review.position_edited,
            "labelVisibility": "unlabelled" if label is None else label.visibility,
            "seedLabelVisibility": "unlabelled" if seed_label is None else seed_label.visibility,
            "seedError": (None if seed_point is None
                          else sample_error(review.seed.time, review.seed_point, seed_point)),
            "proposedError": None if point is None else sample_error(time, review.proposed, point),
            "acceptedError": (sample_error(time, review.reviewed, point)
                              if point is not None and review.status == "accepted" else None),
            "reciprocal": review.scores, "targetIsImmediateDecodedSuccessor": adjacent,
            "roundedKeysUnique": unique, "seedRasterStatus": seed_raster,
            "reviewGeometryEvidence": review.geometry_evidence,
            "conflictingPreviewPts": [[str(t.numerator), t.denominator] for t in affected]}


def error_values(samples: list[dict], field: str) -> list[int]:
    return [sample[field]["squaredErrorCodedPixels"] for sample in samples if sample[field] is not None]


def displacement_error(seed: dict | None, target: dict | None) -> dict | None:
    if seed is None or target is None:
        return None
    start, end = (Fraction(int(e["nativePts"][0]), e["nativePts"][1]) for e in (seed, target))
    interval = end - start
    if interval <= 0:
        return None
    dx = target["dxCodedPixels"] - seed["dxCodedPixels"]
    dy = target["dyCodedPixels"] - seed["dyCodedPixels"]
    return {"intervalSeconds": [str(interval.numerator), interval.denominator],
            "dxCodedPixels": dx, "dyCodedPixels": dy, "squaredErrorCodedPixels": dx * dx + dy * dy}


def add_displacement_diagnostics(samples: list[dict], fields: dict[str, str]) -> dict:
    for sample in samples:
        sample["displacementErrors"] = {
            name: displacement_error(sample["seedError"], sample[field])
            for name, field in fields.items()}
    return {name: displacement_summary(samples, name) for name in fields}


def displacement_summary(samples: list[dict], name: str) -> dict:
    errors = error_values([s["displacementErrors"] for s in samples], name)
    return {"comparedCount": len(errors), "error": summarize_squared(errors)}


def seed_target_summary(samples: list[dict]) -> dict:
    paired = [s for s in samples if s["seedError"] is not None and s["proposedError"] is not None]
    return {"seedLabelVisibilityCounts": {status: sum(s["seedLabelVisibility"] == status for s in samples)
                                          for status in ("visible", "notVisible", "ambiguous", "unlabelled")},
            "seedLocalization": summarize_squared(error_values(samples, "seedError")),
            "pairedSeedTargetCount": len(paired),
            "pairedSeedLocalization": summarize_squared(error_values(paired, "seedError")),
            "pairedTargetProposedLocalization": summarize_squared(error_values(paired, "proposedError"))}


def appearance_group(samples: list[dict]) -> dict:
    paired = [sample for sample in samples if sample["acceptedError"] is not None]
    return {"savedReviewCount": len(samples),
            "timingExcludedCount": sum(not (s["targetIsImmediateDecodedSuccessor"] and s["roundedKeysUnique"]) for s in samples),
            "reviewStatusCounts": {status: sum(s["reviewStatus"] == status for s in samples)
                                   for status in STATUSES},
            "labelVisibilityCounts": {status: sum(s["labelVisibility"] == status for s in samples)
                                      for status in ("visible", "notVisible", "ambiguous", "unlabelled")},
            "editedPositionCount": sum(sample["positionEdited"] for sample in samples),
            "proposedLocalization": summarize_squared(error_values(samples, "proposedError")),
            "acceptedPairCount": len(paired),
            "acceptedPairProposedLocalization": summarize_squared(error_values(paired, "proposedError")),
            "acceptedPairReviewedLocalization": summarize_squared(error_values(paired, "acceptedError")),
            **seed_target_summary(samples),
            "displacementDiagnostics": add_displacement_diagnostics(
                samples, {"proposed": "proposedError", "acceptedReview": "acceptedError"}),
            "samples": samples}


def appearance_diagnostics(reviews: list[AppearanceReview] | None,
                           labels: dict[Fraction, TargetLabel], times: list[Fraction],
                           reference: dict, report: dict) -> dict | None:
    if reviews is None:
        return None
    index = timing_index(times)
    rasters = appearance_seed_rasters(reviews, reference, times)
    conflicts = saved_appearance_conflicts(report, reviews)
    samples = [appearance_sample(review, labels, index, rasters[review.seed.time], conflicts)
               for review in reviews]
    return {"scope": "savedAppearanceReviewsOnly",
            "targetRechecked": appearance_group([s for s in samples if s["targetIncludedInRecheck"]]),
            "targetNotRechecked": appearance_group([s for s in samples if not s["targetIncludedInRecheck"]]),
            "completeAttemptLog": False, "confidenceCalibrated": False}


def compare_labels(report: dict, labels: dict, reference: dict) -> dict:
    trajectory = recorded_rate(report)
    evidence = compatible_geometry_evidence(report)
    label_header(labels, report)
    times = decoded_times(reference)
    geometry, size = reference_geometry(report, labels, reference)
    window = reference_window(report, times)
    accepted = accepted_points(report, geometry, window)
    candidates = reported_candidates(trajectory, len(accepted))
    require(candidates is None or candidates == len(window), "Candidate count disagrees with decoded window")
    reviews = parse_appearance_reviews(report, geometry, set(times), window)
    seed_times = {review.seed.time for review in reviews or []}
    annotated = label_points(labels, size, window | seed_times)
    required = window | {native_time(report["calibration"])}
    raster = reference_raster(reference, times, required, size)
    return {**label_diagnostics(report, labels["targetId"], accepted, annotated, window, reviews, times, reference),
            "referenceRaster": raster, "reportedCandidateCount": candidates,
            "previewGeometryEvidence": evidence}


def label_diagnostics(report: dict, target: str, accepted: dict[Fraction, Pixel],
                      annotated: dict[Fraction, TargetLabel], window: set[Fraction],
                      reviews: list[AppearanceReview] | None, times: list[Fraction], reference: dict) -> dict:
    measurement_labels = {time: label for time, label in annotated.items() if time in window}
    return {"status": "labelDiagnosticsOnly", "profile": report["profile"],
            "targetId": target, "coverage": coverage(accepted, measurement_labels, window),
            "localization": localization(accepted, measurement_labels),
            "appearanceReviewDiagnostics": appearance_diagnostics(reviews, annotated, times, reference, report),
            "physicalValidation": False, "automatedTrackerValidated": False,
            "authenticatedClipBinding": False, "labelClipSha256Matches": None}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("labels", type=Path)
    parser.add_argument("ffprobe_json", type=Path)
    args = parser.parse_args()
    try:
        result = compare_labels(load_report(args.report), load_report(args.labels),
                                load_reference(args.ffprobe_json))
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        parser.exit(1, f"Invalid label evidence: {error}\n")
    print(json.dumps(result, allow_nan=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
