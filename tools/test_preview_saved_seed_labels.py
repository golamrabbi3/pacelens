"""Synthetic independent seed/target label comparisons, not device data."""
import unittest

from compare_preview_labels import compare_labels
from test_compare_preview_appearance import explicit_review_geometry, key, proposal_inputs
from test_compare_preview_labels import label


def historical_inputs():
    report, labels, reference = proposal_inputs()
    report["window"]["startUs"] = 100000
    report["acceptedPoints"].pop(0)
    report["calibration"].update(key(1))
    report["trajectory"]["quality"].update(acceptedCount=2, candidateCount=3)
    report["recheckedUniquePreviews"] = 2
    report["appearanceReviews"][0]["seedIncludedInRecheck"] = False
    for frame in reference["frames"]:
        frame.update(width=100, height=100)
    return report, labels, reference


def checked(result):
    return result["appearanceReviewDiagnostics"]["targetRechecked"]


class SavedSeedLabelTests(unittest.TestCase):
    def test_historical_label_only_affects_appearance_scope(self):
        report, labels, reference = historical_inputs()
        result = compare_labels(report, labels, reference)
        group = checked(result)
        self.assertEqual(group["samples"][0]["seedLabelVisibility"], "visible")
        self.assertEqual(group["samples"][0]["seedError"]["squaredErrorCodedPixels"], 0)
        self.assertEqual(group["pairedSeedTargetCount"], 1)
        self.assertEqual(group["pairedSeedLocalization"]["rmseCodedPixels"], 0)
        labels["frames"].pop(0)
        without = compare_labels(report, labels, reference)
        self.assertEqual(result["coverage"], without["coverage"])
        self.assertEqual(result["localization"], without["localization"])
        self.assertEqual(checked(without)["pairedSeedTargetCount"], 0)
        self.assertIsNone(checked(without)["samples"][0]["seedError"])

    def test_uncertain_seed_visibility_is_not_a_position(self):
        report, labels, reference = historical_inputs()
        for state in ("ambiguous", "notVisible"):
            labels["frames"][0] = label(0, state)
            group = checked(compare_labels(report, labels, reference))
            self.assertEqual(group["samples"][0]["seedLabelVisibility"], state)
            self.assertIsNone(group["samples"][0]["seedError"])
            self.assertIsNotNone(group["samples"][0]["proposedError"])
            self.assertEqual(group["pairedSeedTargetCount"], 0)

    def test_wrong_historical_raster_excludes_seed_and_target(self):
        report, labels, reference = historical_inputs()
        reference["frames"][0]["width"] = 98
        group = checked(compare_labels(report, labels, reference))
        self.assertEqual(group["samples"][0]["seedRasterStatus"], "disagreement")
        self.assertIsNone(group["samples"][0]["seedError"])
        self.assertIsNone(group["samples"][0]["proposedError"])
        self.assertEqual(group["pairedSeedTargetCount"], 0)

    def test_conflicting_digest_and_different_reported_geometry_hold_errors(self):
        report, labels, reference = proposal_inputs()
        first = report["appearanceReviews"][0]
        first["seed"]["previewPngSha256"] = "a" * 64
        first["seedIncludedInRecheck"] = False
        row = checked(compare_labels(report, labels, reference))["samples"][0]
        self.assertIsNone(row["seedError"])
        self.assertIsNone(row["proposedError"])
        second = report["appearanceReviews"][1]
        explicit_review_geometry(report, second, rotation=180)
        second["seedIncludedInRecheck"] = False
        result = compare_labels(report, labels, reference)
        row = result["appearanceReviewDiagnostics"]["targetNotRechecked"]["samples"][0]
        self.assertEqual(row["reviewGeometryEvidence"], "differentReportedRaster")
        self.assertIsNone(row["seedError"])

    def test_unrelated_outside_window_label_still_rejected(self):
        report, labels, reference = historical_inputs()
        report["appearanceReviews"].pop(0)
        with self.assertRaisesRegex(ValueError, "Label PTS absent"):
            compare_labels(report, labels, reference)
