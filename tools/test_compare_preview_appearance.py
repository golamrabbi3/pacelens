"""Synthetic saved proposal decisions and independent labels, never device data."""
import copy
import json
import math
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from compare_preview_labels import compare_labels
from generate_frame_preview_fixtures import generate_clip
from probe_native_capture import ClipIdentity, probe_local_clip
from preview_appearance_records import parse_scores
from probe_preview_validation import compare_snapshot
from test_compare_preview_labels import labelled_inputs, label
from test_probe_preview_validation import synthetic_report_and_labels

SCORES = {"forwardCorrelation": 0.93, "forwardMargin": 0.12,
          "reverseCorrelation": 0.91, "reverseMargin": 0.11, "reverseResidualPixels": 1}


def key(i):
    return {"timestampUs": i * 100000, "nativePts": [str(i), 10],
            "previewPngSha256": str(i) * 64}


def review(i, status, proposed, reviewed, target_rechecked, seed_rechecked):
    return {"kind": "reciprocalPatchV1", "target": key(i), "seed": key(i - 1),
            "seedPreviewPoint": [79 - 10 * (i - 1), 10],
            "proposedPreviewPoint": proposed, "reviewedPreviewPoint": reviewed,
            "reviewStatus": status, "targetIncludedInRecheck": target_rechecked,
            "seedIncludedInRecheck": seed_rechecked, "reciprocal": dict(SCORES)}


def proposal_inputs():
    report, labels, reference = labelled_inputs()
    for i, point in enumerate(report["acceptedPoints"]):
        point["previewPngSha256"] = key(i)["previewPngSha256"]
    report["calibration"]["previewPngSha256"] = key(0)["previewPngSha256"]
    report["acceptedPoints"].pop(2)
    report["trajectory"]["quality"]["acceptedCount"] = 3
    report["window"]["nonacceptedPointCount"] = 1
    report["recheckedUniquePreviews"] = 3
    report["appearanceReviews"] = [
        review(1, "accepted", [61, 18], [69, 10], True, True),
        review(2, "rejected", [55, 10], [59, 10], False, True),
        review(3, "accepted", [49, 10], [49, 10], True, False),
    ]
    return report, labels, reference


def diagnostics(report, labels, reference):
    return compare_labels(report, labels, reference)["appearanceReviewDiagnostics"]


def actual_reference_report(reference):
    report, labels = synthetic_report_and_labels(reference)
    for i, point in enumerate(report["acceptedPoints"]):
        point["previewPngSha256"] = key(i)["previewPngSha256"]
    seed, target = report["acceptedPoints"][:2]
    report["calibration"]["previewPngSha256"] = seed["previewPngSha256"]
    report["window"]["nonacceptedPointCount"] = 0
    report["recheckedUniquePreviews"] = 4
    row = review(1, "accepted", [70, 10], target["previewPoint"], True, True)
    row.update(seed={k: seed[k] for k in key(0)}, target={k: target[k] for k in key(1)})
    row["seedPreviewPoint"] = seed["previewPoint"]
    report["appearanceReviews"] = [row]
    return report, labels


def explicit_review_geometry(report, row, rotation=None):
    from test_verify_preview_validation import report_point_geometry
    report_point_geometry(report)
    for role in ("seed", "target"):
        frame = row[role]
        frame["previewSize"] = copy.deepcopy(report["calibration"]["previewSize"])
        frame["geometry"] = copy.deepcopy(report["calibration"]["geometry"])
        if rotation is not None:
            frame["geometry"]["rotationDegrees"] = rotation


def seed_collision_inputs():
    report, labels, reference = proposal_inputs()
    report["calibration"].update(key(1))
    report["recheckedUniquePreviews"] = 2
    report["window"]["startUs"] = 100000
    report["acceptedPoints"].pop(0)
    report["trajectory"]["quality"].update(acceptedCount=2, candidateCount=3)
    labels["frames"].pop(0)
    add_seed_collision(reference)
    row = report["appearanceReviews"][0]
    row["seed"].update(timestampUs=0, nativePts=["1", 10000000])
    row["seedIncludedInRecheck"] = False
    return report, labels, reference


def add_seed_collision(reference):
    reference["streams"][0]["time_base"] = "1/10000000"
    for frame in reference["frames"]:
        frame["pts"] = frame["pts"] * 1000000 // 3
    reference["frames"].insert(0, {"stream_index": 0, "pts": 0})
    reference["frames"][1]["pts"] = 1


class AppearanceLabelTests(unittest.TestCase):
    def test_explicit_pair_geometry_agrees_with_rechecked_raster(self):
        report, labels, reference = proposal_inputs()
        row = report["appearanceReviews"][0]
        explicit_review_geometry(report, row)
        checked = diagnostics(report, labels, reference)["targetRechecked"]
        self.assertEqual(checked["samples"][0]["reviewGeometryEvidence"], "reportedCompatible")
        self.assertIsNotNone(checked["samples"][0]["proposedError"])
        self.assertEqual(checked["samples"][1]["reviewGeometryEvidence"], "legacyCalibrationHypothesis")
        row["seed"]["geometry"]["rotationDegrees"] = 180
        with self.assertRaisesRegex(ValueError, "Incompatible review rasters"):
            diagnostics(report, labels, reference)

    def test_different_historical_raster_withholds_only_proposal_error(self):
        report, labels, reference = proposal_inputs()
        row = report["appearanceReviews"][1]
        explicit_review_geometry(report, row, rotation=180)
        row["seedIncludedInRecheck"] = False
        labels["frames"][2] = label(2, point=[10, 40])
        result = diagnostics(report, labels, reference)
        unchecked = result["targetNotRechecked"]["samples"][0]
        self.assertEqual(unchecked["reviewGeometryEvidence"], "differentReportedRaster")
        self.assertIsNone(unchecked["proposedError"])
        self.assertIsNotNone(result["targetRechecked"]["samples"][0]["proposedError"])

    def test_geometry_aware_recheck_flag_cannot_claim_same_digest_only(self):
        report, labels, reference = proposal_inputs()
        row = report["appearanceReviews"][1]
        explicit_review_geometry(report, row, rotation=180)
        with self.assertRaisesRegex(ValueError, "Contradictory recheck flag"):
            diagnostics(report, labels, reference)

    def test_historical_seed_raster_status_only_gates_affected_appearance(self):
        for evidence, status in (({"width": 100, "height": 100}, "agreement"),
                                 ({"width": 98, "height": 100}, "disagreement"),
                                 ({"width": 100}, "missing"),
                                 ({"width": True, "height": 100}, "invalid")):
            with self.subTest(status=status):
                report, labels, reference = proposal_inputs()
                report["window"]["startUs"] = 100000
                report["acceptedPoints"].pop(0)
                report["calibration"].update(key(1))
                report["trajectory"]["quality"].update(acceptedCount=2, candidateCount=3)
                report["recheckedUniquePreviews"] = 2
                report["appearanceReviews"][0]["seedIncludedInRecheck"] = False
                labels["frames"].pop(0)
                reference["frames"][0].update(evidence)
                for frame in reference["frames"][1:]:
                    frame.update(width=100, height=100)
                result = compare_labels(report, labels, reference)
                self.assertEqual(result["localization"]["maximumErrorCodedPixels"], 5)
                checked = result["appearanceReviewDiagnostics"]["targetRechecked"]
                row = checked["samples"][0]
                self.assertEqual(row["seedRasterStatus"], status)
                self.assertEqual(checked["samples"][1]["seedRasterStatus"], "agreement")
                self.assertEqual(checked["acceptedPairCount"], int(status == "agreement"))
                self.assertEqual(checked["timingExcludedCount"], 0)
                self.assertEqual(row["proposedError"] is not None, status == "agreement")
                self.assertEqual(row["reciprocal"], SCORES)
                local = compare_snapshot(report, reference, ClipIdentity(42, "1" * 64), labels)
                self.assertEqual(local["labelStatus"], "computed")
                self.assertEqual(local["labelDiagnostics"]["appearanceReviewDiagnostics"],
                                 result["appearanceReviewDiagnostics"])

    def test_legacy_stream_only_seed_raster_remains_explicit(self):
        result = diagnostics(*proposal_inputs())
        checked = result["targetRechecked"]
        self.assertEqual(checked["samples"][0]["seedRasterStatus"], "streamOnly")
        self.assertEqual(checked["acceptedPairCount"], 1)

    def test_skipped_decoded_neighbor_withholds_only_appearance_errors(self):
        report, labels, reference = proposal_inputs()
        reference["frames"].insert(1, {"stream_index": 0, "pts": 1})
        report["trajectory"]["quality"]["candidateCount"] = 5
        result = compare_labels(report, labels, reference)
        self.assertEqual(result["localization"]["maximumErrorCodedPixels"], 5)
        checked = result["appearanceReviewDiagnostics"]["targetRechecked"]
        row = checked["samples"][0]
        self.assertFalse(row["targetIsImmediateDecodedSuccessor"])
        self.assertTrue(row["roundedKeysUnique"])
        self.assertIsNone(row["proposedError"])
        self.assertIsNone(row["acceptedError"])
        self.assertEqual(checked["acceptedPairCount"], 0)
        self.assertEqual(checked["timingExcludedCount"], 1)
        self.assertTrue(checked["samples"][1]["targetIsImmediateDecodedSuccessor"])
        self.assertEqual(row["reciprocal"], SCORES)

    def test_rounded_seed_collision_outside_window_withholds_appearance_errors(self):
        report, labels, reference = seed_collision_inputs()
        result = compare_labels(report, labels, reference)
        sample = result["appearanceReviewDiagnostics"]["targetRechecked"]["samples"][0]
        self.assertTrue(sample["targetIsImmediateDecodedSuccessor"])
        self.assertFalse(sample["roundedKeysUnique"])
        self.assertIsNone(sample["proposedError"])
        self.assertIsNone(sample["acceptedError"])

    def test_paired_accepted_errors_and_unrechecked_rejected_separate(self):
        result = diagnostics(*proposal_inputs())
        checked, unchecked = result["targetRechecked"], result["targetNotRechecked"]
        self.assertEqual(checked["savedReviewCount"], 2)
        self.assertEqual(checked["acceptedPairCount"], 1)
        self.assertEqual(checked["acceptedPairReviewedLocalization"]["rmseCodedPixels"], 5)
        self.assertAlmostEqual(checked["acceptedPairProposedLocalization"]["rmseCodedPixels"], math.sqrt(41))
        self.assertEqual(checked["labelVisibilityCounts"], {"visible": 1, "notVisible": 0,
                                                            "ambiguous": 0, "unlabelled": 1})
        self.assertTrue(checked["samples"][0]["positionEdited"])
        self.assertFalse(checked["samples"][1]["seedIncludedInRecheck"])
        self.assertEqual(checked["samples"][0]["reciprocal"], SCORES)
        self.assertEqual(unchecked["reviewStatusCounts"]["rejected"], 1)
        self.assertIsNone(unchecked["proposedLocalization"])
        self.assertIsNone(unchecked["samples"][0]["acceptedError"])
        self.assertFalse(result["completeAttemptLog"])
        self.assertFalse(result["confidenceCalibrated"])

    def test_visible_unrechecked_proposal_not_evaluated_as_accepted(self):
        report, labels, reference = proposal_inputs()
        labels["frames"][2] = label(2, point=[10, 40])
        group = diagnostics(report, labels, reference)["targetNotRechecked"]
        self.assertEqual(group["proposedLocalization"]["rmseCodedPixels"], 4)
        self.assertEqual(group["acceptedPairCount"], 0)
        self.assertIsNone(group["acceptedPairReviewedLocalization"])

    def test_conflicting_rechecked_seed_digest_withholds_affected_rows(self):
        report, labels, reference = proposal_inputs()
        rows = report["appearanceReviews"]
        rows[1]["seed"]["previewPngSha256"] = "a" * 64
        rows[1]["seedIncludedInRecheck"] = False
        labels["frames"][2] = label(2, point=[10, 40])
        result = compare_labels(report, labels, reference)
        groups = result["appearanceReviewDiagnostics"]
        checked, unchecked = groups["targetRechecked"], groups["targetNotRechecked"]
        self.assertEqual(checked["samples"][0]["conflictingPreviewPts"], [["1", 10]])
        self.assertEqual(unchecked["samples"][0]["conflictingPreviewPts"], [["1", 10]])
        self.assertEqual(checked["samples"][1]["conflictingPreviewPts"], [])
        self.assertIsNone(checked["samples"][0]["acceptedError"])
        self.assertIsNone(unchecked["proposedLocalization"])
        self.assertEqual(result["localization"]["maximumErrorCodedPixels"], 5)

    def test_conflicting_unrechecked_target_and_historical_seed(self):
        report, labels, reference = proposal_inputs()
        rows = report["appearanceReviews"]
        rows[2]["seed"]["previewPngSha256"] = "b" * 64
        labels["frames"][2] = label(2, point=[10, 40])
        groups = diagnostics(report, labels, reference)
        first, last = groups["targetRechecked"]["samples"]
        middle = groups["targetNotRechecked"]["samples"][0]
        self.assertEqual(first["conflictingPreviewPts"], [])
        self.assertIsNotNone(first["acceptedError"])
        self.assertEqual(last["conflictingPreviewPts"], [["1", 5]])
        self.assertEqual(middle["conflictingPreviewPts"], [["1", 5]])
        self.assertIsNone(middle["proposedError"])
        self.assertEqual(middle["reciprocal"], SCORES)

    def test_missing_or_empty_appearance_records_distinct(self):
        report, labels, reference = labelled_inputs()
        self.assertIsNone(diagnostics(report, labels, reference))
        report["appearanceReviews"] = []
        result = diagnostics(report, labels, reference)
        self.assertEqual(result["targetRechecked"]["savedReviewCount"], 0)
        self.assertIsNone(result["targetRechecked"]["proposedLocalization"])
        report["appearanceReviews"] = None
        with self.assertRaises(ValueError):
            diagnostics(report, labels, reference)

    def test_exact_pts_gap_order_and_presence_required(self):
        for mutation in ("nearby", "missingSeed", "overGap", "duplicate", "unordered"):
            report, labels, reference = proposal_inputs()
            rows = report["appearanceReviews"]
            if mutation == "nearby":
                rows[0]["target"]["nativePts"] = ["1000001", 10000000]
            elif mutation == "missingSeed":
                rows[0]["seed"].update(timestampUs=1, nativePts=["1", 1000000])
            elif mutation == "overGap":
                rows[1]["seed"] = key(0)
            elif mutation == "duplicate":
                rows.insert(1, copy.deepcopy(rows[0]))
            else:
                rows.reverse()
            with self.subTest(mutation=mutation), self.assertRaises(ValueError):
                diagnostics(report, labels, reference)

    def test_conflicting_decision_position_and_digest_rejected(self):
        for mutation in ("status", "reviewedPoint", "targetDigest", "invalidDigest"):
            report, labels, reference = proposal_inputs()
            row = report["appearanceReviews"][0]
            if mutation == "status":
                row["reviewStatus"] = "uncertain"
            elif mutation == "reviewedPoint":
                row["reviewedPreviewPoint"] = [69.1, 10]
            elif mutation == "targetDigest":
                row["target"]["previewPngSha256"] = "a" * 64
            else:
                row["seed"]["previewPngSha256"] = "unknown"
            with self.subTest(mutation=mutation), self.assertRaises(ValueError):
                diagnostics(report, labels, reference)

    def test_recheck_flags_and_count_must_match_exact_plan_identities(self):
        for field, value in (("targetIncludedInRecheck", False), ("seedIncludedInRecheck", 1)):
            report, labels, reference = proposal_inputs()
            report["appearanceReviews"][0][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                diagnostics(report, labels, reference)
        report, labels, reference = proposal_inputs()
        report["recheckedUniquePreviews"] += 1
        with self.assertRaises(ValueError):
            diagnostics(report, labels, reference)

    def test_invalid_nonaccepted_count_profile_and_bounds(self):
        report, labels, reference = proposal_inputs()
        report["window"]["nonacceptedPointCount"] = 0
        with self.assertRaises(ValueError):
            diagnostics(report, labels, reference)
        report, labels, reference = proposal_inputs()
        report["profile"] = labels["profile"] = "manual"
        with self.assertRaises(ValueError):
            diagnostics(report, labels, reference)
        report, labels, reference = proposal_inputs()
        report["appearanceReviews"] *= 334
        with self.assertRaises(ValueError):
            diagnostics(report, labels, reference)

    def test_successful_reciprocal_thresholds_are_inclusive(self):
        boundary = dict(SCORES, forwardCorrelation=0.85, reverseCorrelation=0.85,
                        forwardMargin=0.08, reverseMargin=0.08, reverseResidualPixels=2)
        self.assertEqual(parse_scores(boundary), boundary)
        for field, value in (("forwardCorrelation", 0.849), ("reverseCorrelation", 0.849),
                             ("forwardMargin", 0.079), ("reverseMargin", 0.079)):
            report, labels, reference = proposal_inputs()
            report["appearanceReviews"][0]["reciprocal"][field] = value
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, "patch score"):
                diagnostics(report, labels, reference)

    def test_invalid_score_and_outside_preview_refused(self):
        for field, value in (("forwardCorrelation", 1.1), ("reverseMargin", -0.1),
                             ("reverseResidualPixels", float("nan")), ("forwardMargin", True)):
            report, labels, reference = proposal_inputs()
            report["appearanceReviews"][0]["reciprocal"][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                diagnostics(report, labels, reference)
        report, labels, reference = proposal_inputs()
        report["appearanceReviews"][0]["seedPreviewPoint"] = [100, 0]
        with self.assertRaises(ValueError):
            diagnostics(report, labels, reference)

    def test_direct_local_snapshot_reuses_proposal_diagnostics(self):
        report, labels, reference = proposal_inputs()
        for frame in reference["frames"]:
            frame.update(width=100, height=100)
        result = compare_snapshot(report, reference, ClipIdentity(42, "1" * 64), labels)
        self.assertEqual(result["status"], "partialOrDisagreement")
        self.assertEqual(result["labelStatus"], "computed")
        self.assertEqual(result["labelDiagnostics"]["appearanceReviewDiagnostics"],
                         diagnostics(report, labels, reference))
        self.assertFalse(result["automatedTrackerValidated"])


    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"),
                         "Requires local FFmpeg and FFprobe")
    def test_actual_vfr_clip_cli_with_synthetic_review_provenance(self):
        with tempfile.TemporaryDirectory() as directory:
            clip, report_path, labels_path = (Path(directory) / name
                                               for name in ("fixture.mp4", "report.json", "labels.json"))
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            reference, _ = probe_local_clip(clip)
            report, labels = actual_reference_report(reference)
            report_path.write_text(json.dumps(report))
            labels_path.write_text(json.dumps(labels))
            command = [sys.executable, str(Path(__file__).with_name("probe_preview_validation.py")),
                       str(report_path), str(clip), "--labels", str(labels_path)]
            result = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 0, result.stderr)
            diagnostics = json.loads(result.stdout)["labelDiagnostics"]["appearanceReviewDiagnostics"]
            group = diagnostics["targetRechecked"]
            self.assertEqual(group["acceptedPairCount"], 1)
            self.assertEqual(group["acceptedPairProposedLocalization"]["rmseCodedPixels"], 1)
            self.assertEqual(group["acceptedPairReviewedLocalization"]["rmseCodedPixels"], 0)
            self.assertEqual(group["timingExcludedCount"], 0)
            target = report["acceptedPoints"][2]
            row = report["appearanceReviews"][0]
            row["target"] = {k: target[k] for k in key(0)}
            row["reviewedPreviewPoint"] = target["previewPoint"]
            labels["frames"][2].update(visibility="visible", codedPoint=target["previewPoint"])
            report_path.write_text(json.dumps(report))
            labels_path.write_text(json.dumps(labels))
            result = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 0, result.stderr)
            evidence = json.loads(result.stdout)["labelDiagnostics"]
            group = evidence["appearanceReviewDiagnostics"]["targetRechecked"]
            self.assertEqual(group["timingExcludedCount"], 1)
            self.assertEqual(group["acceptedPairCount"], 0)
            self.assertIsNone(group["proposedLocalization"])
            self.assertEqual(evidence["localization"]["maximumErrorCodedPixels"], 0)


if __name__ == "__main__":
    unittest.main()
