"""Independent raw-pixel diagnostics for retained seeded executions."""
from __future__ import annotations

from collections import Counter
from fractions import Fraction

from compare_preview_labels import TargetLabel, error_values, label_header, label_points
from compare_preview_labels import add_displacement_diagnostics, sample_error, summarize_squared
from preview_attempt_records import Attempt, OUTCOMES
from preview_attempt_review_pairs import paired_review_diagnostics
from verify_preview_validation import dimensions, require

VISIBILITIES = ("visible", "notVisible", "ambiguous", "unlabelled")


def validated_labels(report: dict, labels: dict,
                     sizes: dict[Fraction, tuple[int, int]]) -> dict[Fraction, TargetLabel]:
    label_header(labels, report)
    size = dimensions(labels["decodedSize"], 2, 1, 4096)
    points = label_points(labels, size, set(sizes))
    require(all(sizes[time] == size for time in points), "Label/decoded frame raster mismatch")
    return points


def visibility(label: TargetLabel | None) -> str:
    return "unlabelled" if label is None else label.visibility


def point_error(time: Fraction, point: tuple[int, int] | None,
                label: TargetLabel | None) -> dict | None:
    if point is None or label is None or label.point is None:
        return None
    return sample_error(time, point, label.point)


def attempt_sample(attempt: Attempt, row: dict, labels: dict[Fraction, TargetLabel]) -> dict:
    seed_time = attempt.seed.key.time
    seed, requested = labels.get(seed_time), labels.get(attempt.requested)
    return {"seedNativePts": row["seedNativePts"], "requestedNativePts": row["requestedNativePts"],
            "outcome": attempt.outcome, "targetRetained": attempt.target is not None,
            "seedLabelVisibility": visibility(seed), "requestedLabelVisibility": visibility(requested),
            "seedError": point_error(seed_time, row["seedCodedPoint"], seed),
            "proposedError": point_error(attempt.requested, row["proposedCodedPoint"], requested)}


def vetoed_error(attempt: Attempt, row: dict, labels: dict[Fraction, TargetLabel]) -> dict | None:
    match = row.get("continuityVetoedMatch")
    if match is None:
        return None
    return point_error(attempt.requested, match["codedPoint"], labels.get(attempt.requested))


def visibility_counts(samples: list[dict], field: str) -> dict[str, int]:
    counts = Counter(sample[field] for sample in samples)
    return {key: counts[key] for key in VISIBILITIES}


def localization_summary(samples: list[dict], field: str) -> dict:
    errors = error_values(samples, field)
    return {"comparedCount": len(errors), "error": summarize_squared(errors)}


def unique_coverage(attempts: list[Attempt], labels: dict[Fraction, TargetLabel]) -> dict:
    requested = {attempt.requested for attempt in attempts}
    seed = {attempt.seed.key.time for attempt in attempts}
    return {"labelledReferenceFrameCount": len(labels), "uniqueSeedFrameCount": len(seed),
            "uniqueLabelledSeedFrameCount": len(seed.intersection(labels)),
            "uniqueRequestedFrameCount": len(requested),
            "uniqueLabelledRequestedFrameCount": len(requested.intersection(labels))}


def summarize_samples(samples: list[dict]) -> dict:
    paired = [s for s in samples if s["seedError"] is not None and s["proposedError"] is not None]
    return {"seedLabelVisibilityCounts": visibility_counts(samples, "seedLabelVisibility"),
            "requestedLabelVisibilityCounts": visibility_counts(samples, "requestedLabelVisibility"),
            "seedLocalization": localization_summary(samples, "seedError"),
            "proposedLocalization": localization_summary(samples, "proposedError"),
            "pairedSeedLocalization": localization_summary(paired, "seedError"),
            "pairedProposedLocalization": localization_summary(paired, "proposedError"),
            "requestedVisibilityByOutcome": {
                outcome: visibility_counts([s for s in samples if s["outcome"] == outcome],
                                           "requestedLabelVisibility") for outcome in OUTCOMES}}


def add_review_errors(attempts: list[Attempt], rows: list[dict], samples: list[dict],
                      labels: dict[Fraction, TargetLabel]) -> dict:
    for attempt, row, sample in zip(attempts, rows, samples):
        decision = row["humanDisposition"]
        point = decision["codedPoint"] if decision and decision["status"] == "accepted" else None
        sample["acceptedReviewError"] = point_error(attempt.requested, point, labels.get(attempt.requested))
    return localization_summary(samples, "acceptedReviewError")


def add_veto_errors(attempts: list[Attempt], rows: list[dict], samples: list[dict],
                    labels: dict[Fraction, TargetLabel]) -> dict:
    for attempt, row, sample in zip(attempts, rows, samples):
        sample["vetoedMatchError"] = vetoed_error(attempt, row, labels)
    return localization_summary(samples, "vetoedMatchError")


def evidence_scope(report: dict) -> dict:
    return {"physicalValidation": False, "automatedTrackerValidated": False,
            "authenticatedReportBinding": False, "confidenceCalibrated": False,
            "labelClipSha256Matches": None,
            "humanDispositionsIncluded": report["schemaVersion"] == 3,
            "continuityVetoedMatchesIncluded": report["schemaVersion"] >= 2}


def displacement_fields(version: int) -> dict[str, str]:
    fields = {"proposed": "proposedError"}
    if version >= 2:
        fields["vetoedMatch"] = "vetoedMatchError"
    if version == 3:
        fields["acceptedReview"] = "acceptedReviewError"
    return fields


def compare_attempt_labels(report: dict, labels: dict, sizes: dict[Fraction, tuple[int, int]],
                           attempts: list[Attempt], rows: list[dict]) -> dict:
    points = validated_labels(report, labels, sizes)
    samples = [attempt_sample(a, row, points) for a, row in zip(attempts, rows)]
    result = {"status": "labelDiagnosticsOnly", "scope": "retainedStartedAttempts",
            "targetId": labels["targetId"], "uniqueCoverage": unique_coverage(attempts, points),
            **summarize_samples(samples), "samples": samples,
            **evidence_scope(report)}
    if report["schemaVersion"] >= 2:
        result["vetoedMatchLocalization"] = add_veto_errors(attempts, rows, samples, points)
    if report["schemaVersion"] == 3:
        result["acceptedReviewLocalization"] = add_review_errors(attempts, rows, samples, points)
        result["pairedReviewDiagnostics"] = paired_review_diagnostics(attempts, samples)
    result["displacementDiagnostics"] = add_displacement_diagnostics(
        samples, displacement_fields(report["schemaVersion"]))
    return result
