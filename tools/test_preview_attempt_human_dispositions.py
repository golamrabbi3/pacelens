"""Synthetic saved reviews; no real human or device observations."""
import unittest
from fractions import Fraction

from compare_preview_attempts import compare_attempts
from preview_attempt_records import parse_attempts
from test_compare_preview_attempts import attempt, inputs
from test_preview_attempt_label_diagnostics import basic_labels
from test_preview_attempt_vetoed_matches import vetoed_row, version_two


def version_three(rows):
    report = version_two(rows)
    report["schemaVersion"] = 3
    report["ledger"]["humanDispositionsIncluded"] = True
    return report


def reviewed(kind="proposalPoint", status="accepted", point=None):
    row = attempt(Fraction(0), Fraction(1, 100))
    row["continuityVetoedMatch"] = None
    row["humanDisposition"] = {"kind": kind, "status": status,
                               "previewPoint": [20.5, 30.5] if point is None else point}
    return row


class HumanDispositionTests(unittest.TestCase):
    def test_corrected_point_separate_from_proposal_and_same_attempt(self):
        _, reference = inputs()
        rows = [reviewed(), dict(reviewed(), humanDisposition=None)]
        result = compare_attempts(version_three(rows), reference, basic_labels())
        offered, retry = result["attempts"]
        self.assertEqual(offered["proposedCodedPoint"], (42, 63))
        self.assertEqual(offered["humanDisposition"]["codedPoint"], (40, 64))
        self.assertTrue(offered["humanDisposition"]["positionEdited"])
        self.assertIsNone(retry["humanDisposition"])
        self.assertEqual(result["humanDispositionCounts"]["proposalPoint"], 1)
        self.assertEqual(result["humanDispositionCounts"]["notRecorded"], 1)
        diagnostics = result["labelDiagnostics"]
        self.assertTrue(diagnostics["humanDispositionsIncluded"])
        self.assertEqual(diagnostics["acceptedReviewLocalization"]["comparedCount"], 1)
        self.assertEqual(diagnostics["acceptedReviewLocalization"]["error"]["rmseCodedPixels"], 0)
        self.assertEqual(diagnostics["proposedLocalization"]["comparedCount"], 2)

    def test_nonaccepted_review_coordinates_never_become_accepted_error(self):
        _, reference = inputs()
        rows = [reviewed(status="uncertain"), reviewed(status="rejected")]
        result = compare_attempts(version_three(rows), reference, basic_labels())
        self.assertEqual(result["attempts"][0]["humanDisposition"]["status"], "uncertain")
        self.assertEqual(result["attempts"][1]["humanDisposition"]["status"], "rejected")
        self.assertEqual(result["labelDiagnostics"]["acceptedReviewLocalization"],
                         {"comparedCount": 0, "error": None})

    def test_unresolved_and_manual_recovery_are_distinct_from_vetoed_match(self):
        _, reference = inputs()
        gap = vetoed_row()
        gap["humanDisposition"] = {"kind": "unresolved", "status": None, "previewPoint": None}
        manual = vetoed_row()
        manual["humanDisposition"] = {"kind": "manualPoint", "status": "accepted", "previewPoint": [20.5, 30.5]}
        result = compare_attempts(version_three([gap, manual]), reference, basic_labels())
        self.assertIsNone(result["attempts"][0]["humanDisposition"]["codedPoint"])
        self.assertIsNone(result["attempts"][1]["proposedCodedPoint"])
        self.assertIsNone(result["attempts"][1]["humanDisposition"]["positionEdited"])
        self.assertEqual(result["labelDiagnostics"]["vetoedMatchLocalization"]["comparedCount"], 2)
        self.assertEqual(result["labelDiagnostics"]["acceptedReviewLocalization"]["comparedCount"], 1)

    def test_invalid_dispositions_rejected(self):
        invalid = [reviewed(kind="unknown"), reviewed(status="guessed"), reviewed(point=[-1, 2]),
                   reviewed(kind="unresolved"), dict(reviewed(), outcome="cancelled",
                       proposedPreviewPoint=None, reciprocal=None)]
        interrupted = vetoed_row()
        interrupted["humanDisposition"] = reviewed()["humanDisposition"]
        invalid.append(interrupted)
        raster = reviewed()
        raster["target"]["geometry"]["cropLTWH"][0] -= 1
        invalid.append(raster)
        for row in invalid:
            with self.subTest(row=row), self.assertRaises(ValueError):
                parse_attempts(version_three([row]))

    def test_legacy_and_missing_fields_fail_closed(self):
        with self.assertRaises(ValueError):
            parse_attempts(version_two([reviewed()]))
        row = reviewed()
        del row["humanDisposition"]
        with self.assertRaises(KeyError):
            parse_attempts(version_three([row]))
        report = version_three([reviewed()])
        report["ledger"]["humanDispositionsIncluded"] = False
        with self.assertRaises(ValueError):
            parse_attempts(report)
        _, reference = inputs()
        legacy = compare_attempts(version_two([vetoed_row()]), reference, basic_labels())
        self.assertFalse(legacy["labelDiagnostics"]["humanDispositionsIncluded"])
        self.assertNotIn("humanDispositionCounts", legacy)

    def test_mapping_disagreement_withholds_review_error_not_saved_status(self):
        _, reference = inputs()
        reference["frames"].pop(1)
        result = compare_attempts(version_three([reviewed()]), reference,
                                  dict(basic_labels(), frames=basic_labels()["frames"][:1]))
        self.assertEqual(result["status"], "referenceDisagreement")
        self.assertIsNone(result["attempts"][0]["humanDisposition"]["codedPoint"])
        self.assertEqual(result["attempts"][0]["humanDisposition"]["status"], "accepted")
        self.assertIsNone(result["labelDiagnostics"]["acceptedReviewLocalization"]["error"])


if __name__ == "__main__":
    unittest.main()
