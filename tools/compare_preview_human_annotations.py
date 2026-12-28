"""Compare two explicit reviews of the same verified frames, without choosing ground truth."""
from __future__ import annotations

import argparse
import json
import sys
from collections import Counter
from fractions import Fraction
from pathlib import Path
from typing import NamedTuple

from author_preview_labels import compile_labels
from compare_preview_labels import TargetLabel, label_points, sample_error, summarize_squared
from compare_preview_timestamps import rounded_us
from preview_label_bundles import (
    MAX_ANNOTATION_BYTES, MAX_BUNDLES, BundleReference, bounded_json, bundle_reference, collect_bundles,
)
from probe_native_capture import probe_local_clip
from verify_preview_validation import integer, require

STATES = ("visible", "notVisible", "ambiguous", "unlabelled")


class ReviewPair(NamedTuple):
    index: int
    time: Fraction
    first: TargetLabel | None
    second: TargetLabel | None


def state(label: TargetLabel | None) -> str:
    return "unlabelled" if label is None else label.visibility


def label_payload(label: TargetLabel | None) -> dict:
    point = None if label is None or label.point is None else list(label.point)
    return {"visibility": state(label), "codedPoint": point}


def both_reviewed(pair: ReviewPair) -> bool:
    return pair.first is not None and pair.second is not None


def point_difference(pair: ReviewPair) -> dict | None:
    if pair.first is None or pair.second is None:
        return None
    if pair.first.point is None or pair.second.point is None:
        return None
    return sample_error(pair.time, pair.second.point, pair.first.point)


def pair_payload(pair: ReviewPair) -> dict:
    return {"decodedIndex": pair.index, "timestampUs": rounded_us(pair.time),
            "nativePts": [str(pair.time.numerator), pair.time.denominator],
            "first": label_payload(pair.first), "second": label_payload(pair.second),
            "visibilityAgrees": state(pair.first) == state(pair.second) if both_reviewed(pair) else None,
            "secondMinusFirstPoint": point_difference(pair)}


def visibility_matrix(pairs: list[ReviewPair]) -> dict:
    counts = Counter((state(pair.first), state(pair.second)) for pair in pairs)
    return {first: {second: counts[first, second] for second in STATES} for first in STATES}


def coverage(pairs: list[ReviewPair]) -> dict:
    both = [pair for pair in pairs if both_reviewed(pair)]
    agreed = sum(state(pair.first) == state(pair.second) for pair in both)
    return {"exportedFrameCount": len(pairs), "bothReviewedCount": len(both),
            "firstOnlyCount": sum(p.first is not None and p.second is None for p in pairs),
            "secondOnlyCount": sum(p.first is None and p.second is not None for p in pairs),
            "neitherReviewedCount": sum(p.first is None and p.second is None for p in pairs),
            "visibilityAgreementCount": agreed, "visibilityDisagreementCount": len(both) - agreed}


def point_summary(errors: list[dict]) -> dict:
    squared = [error["squaredErrorCodedPixels"] for error in errors]
    return {"comparedCount": len(squared), "exactAgreementCount": squared.count(0),
            "difference": summarize_squared(squared)}


def adjacent_difference(first: ReviewPair, second: ReviewPair) -> dict | None:
    if second.index != first.index + 1:
        return None
    start, end = point_difference(first), point_difference(second)
    if start is None or end is None:
        return None
    dx = end["dxCodedPixels"] - start["dxCodedPixels"]
    dy = end["dyCodedPixels"] - start["dyCodedPixels"]
    interval = second.time - first.time
    return {"startDecodedIndex": first.index, "endDecodedIndex": second.index,
            "intervalSeconds": [str(interval.numerator), interval.denominator],
            "dxCodedPixels": dx, "dyCodedPixels": dy, "squaredErrorCodedPixels": dx * dx + dy * dy}


def adjacent_summary(pairs: list[ReviewPair]) -> dict:
    candidates = [(a, b) for a, b in zip(pairs, pairs[1:]) if b.index == a.index + 1]
    samples = [adjacent_difference(a, b) for a, b in candidates]
    present = [sample for sample in samples if sample is not None]
    return {"adjacentExportedPairCount": len(candidates), **point_summary(present),
            "samples": present}


def review_pairs(first: dict, second: dict, collected: dict[int, dict],
                 reference: BundleReference) -> list[ReviewPair]:
    left = compile_labels(first, collected, reference)
    right = compile_labels(second, collected, reference)
    require(left["profile"] == right["profile"] and left["targetId"] == right["targetId"],
            "Reviews must have the same profile and target ID")
    times = set(reference.times)
    a, b = (label_points(labels, reference.size, times) for labels in (left, right))
    return [ReviewPair(index, reference.times[index], a.get(reference.times[index]), b.get(reference.times[index]))
            for index in sorted(collected)]


def compare_reviews(first: dict, second: dict, collected: dict[int, dict],
                    reference: BundleReference) -> dict:
    pairs = review_pairs(first, second, collected, reference)
    samples = [pair_payload(pair) for pair in pairs]
    errors = [row["secondMinusFirstPoint"] for row in samples if row["secondMinusFirstPoint"] is not None]
    return {"schemaVersion": 1, "reportType": "previewHumanReviewAgreement",
            "status": "reviewAgreementDiagnosticsOnly", "profile": first["profile"],
            "targetId": first["targetId"], "clipSha256": reference.identity.sha256,
            "decodedSize": list(reference.size), "decodedFrameCount": len(reference.times),
            "coverage": coverage(pairs), "visibilityMatrixFirstBySecond": visibility_matrix(pairs),
            "secondMinusFirstPoint": point_summary(errors),
            "secondMinusFirstAdjacentDisplacement": adjacent_summary(pairs), "samples": samples,
            "independentReviewersVerified": False, "groundTruthEstablished": False,
            "automatedTrackerValidated": False, "physicalValidation": False}


def compare_local(clip: Path, first: Path, second: Path, directories: list[Path]) -> dict:
    integer(len(directories), 1, MAX_BUNDLES)
    require(not first.samefile(second), "Supply two distinct annotation files")
    documents = [bounded_json(path, MAX_ANNOTATION_BYTES) for path in (first, second)]
    decoded, identity = probe_local_clip(clip)
    reference = bundle_reference(decoded, identity)
    return compare_reviews(*documents, collect_bundles(directories, reference), reference)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("clip", type=Path)
    parser.add_argument("first", type=Path)
    parser.add_argument("second", type=Path)
    parser.add_argument("--bundle", type=Path, action="append", required=True)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        result = compare_local(args.clip, args.first, args.second, args.bundle)
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        print(f"Cannot compare independent reviews: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result, allow_nan=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
