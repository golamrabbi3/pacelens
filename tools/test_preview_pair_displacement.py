"""Synthetic displacement errors, not speed or identity validation."""
import unittest
from fractions import Fraction

from compare_preview_labels import compare_labels, displacement_error, sample_error
from compare_preview_attempts import compare_attempts
from test_preview_saved_seed_labels import checked, historical_inputs
from test_preview_attempt_label_diagnostics import inputs, basic_labels, diagnostics
from test_preview_attempt_human_dispositions import reviewed, version_three
from test_preview_attempt_vetoed_matches import vetoed_row


class PairDisplacementTests(unittest.TestCase):
    def test_fixed_endpoint_bias_cancels_at_exact_fractional_interval(self):
        seed = sample_error(Fraction(1, 3), (5, 7), (2, 3))
        target = sample_error(Fraction(7, 20), (8, 9), (5, 5))
        self.assertEqual(displacement_error(seed, target), {
            "intervalSeconds": ["1", 60], "dxCodedPixels": 0, "dyCodedPixels": 0,
            "squaredErrorCodedPixels": 0})
        self.assertIsNone(displacement_error(target, seed))
        self.assertIsNone(displacement_error(seed, seed))

    def test_saved_historical_seed_and_review_displacements(self):
        group = checked(compare_labels(*historical_inputs()))
        errors = group["samples"][0]["displacementErrors"]
        self.assertEqual(errors["proposed"]["squaredErrorCodedPixels"], 41)
        self.assertEqual(errors["acceptedReview"]["squaredErrorCodedPixels"], 25)
        self.assertEqual(group["displacementDiagnostics"]["proposed"]["comparedCount"], 1)
        self.assertEqual(group["displacementDiagnostics"]["acceptedReview"]["error"]["rmseCodedPixels"], 5)

    def test_saved_missing_seed_does_not_create_displacement(self):
        report, labels, reference = historical_inputs()
        labels["frames"].pop(0)
        group = checked(compare_labels(report, labels, reference))
        self.assertIsNotNone(group["samples"][0]["proposedError"])
        self.assertIsNone(group["samples"][0]["displacementErrors"]["proposed"])
        self.assertEqual(group["displacementDiagnostics"]["acceptedReview"],
                         {"comparedCount": 0, "error": None})

    def test_attempt_signed_displacement_and_legacy_scope(self):
        result = diagnostics(*inputs(), basic_labels())
        self.assertEqual(result["samples"][0]["displacementErrors"]["proposed"], {
            "intervalSeconds": ["1", 100], "dxCodedPixels": -1, "dyCodedPixels": -5,
            "squaredErrorCodedPixels": 26})
        self.assertEqual(set(result["displacementDiagnostics"]), {"proposed"})

    def test_reviewed_and_vetoed_matches_have_distinct_denominators(self):
        _, reference = inputs()
        rows = [reviewed(), dict(vetoed_row(), humanDisposition=None), reviewed(status="rejected")]
        result = compare_attempts(version_three(rows), reference, basic_labels())["labelDiagnostics"]
        summaries = result["displacementDiagnostics"]
        self.assertEqual(summaries["proposed"]["comparedCount"], 2)
        self.assertEqual(summaries["vetoedMatch"]["comparedCount"], 1)
        self.assertEqual(summaries["acceptedReview"]["comparedCount"], 1)
        self.assertIsNone(result["samples"][1]["displacementErrors"]["proposed"])
        self.assertIsNone(result["samples"][2]["displacementErrors"]["acceptedReview"])

    def test_reference_adjacency_failure_withholds_displacement(self):
        report, reference = inputs()
        reference["streams"][0]["time_base"] = "1/1000"
        for frame in reference["frames"]:
            frame["pts"] *= 10
        reference["frames"].insert(1, dict(reference["frames"][0], pts=5))
        result = diagnostics(report, reference, basic_labels())
        self.assertIsNone(result["samples"][0]["displacementErrors"]["proposed"])
        self.assertEqual(result["displacementDiagnostics"]["proposed"],
                         {"comparedCount": 0, "error": None})
