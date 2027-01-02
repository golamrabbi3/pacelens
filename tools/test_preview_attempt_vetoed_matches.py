"""Synthetic continuity-vetoed match records, not device observations."""
import shutil
import tempfile
import unittest
from fractions import Fraction
from pathlib import Path

from compare_preview_attempts import compare_attempts, compare_local_attempts
from compare_preview_timestamps import decoded_times
from generate_frame_preview_fixtures import generate_clip
from probe_native_capture import probe_local_clip
from preview_attempt_records import parse_attempts
from test_compare_preview_appearance import SCORES
from test_compare_preview_attempts import actual_report, attempt, inputs, report_for
from test_preview_attempt_label_diagnostics import basic_labels, label, labels_for


def version_two(rows):
    report = report_for(rows)
    report["schemaVersion"] = 2
    report["ledger"]["continuityVetoedMatchesIncluded"] = True
    return report


def vetoed_row(reason="movementConflict"):
    row = attempt(Fraction(0), Fraction(1, 100), "interrupted")
    row["interruptionReason"] = reason
    row["continuityVetoedMatch"] = {"previewPoint": [21.5, 32.5], "reciprocal": dict(SCORES)}
    return row


class VetoedMatchTests(unittest.TestCase):
    def test_v2_keep_vetoed_and_offered_evidence_separate(self):
        report, reference = inputs()
        offered = dict(report["attempts"][0], continuityVetoedMatch=None)
        result = compare_attempts(version_two([vetoed_row(), offered]), reference, basic_labels())
        rejected, accepted = result["attempts"]
        self.assertEqual(result["continuityVetoedMatchCount"], 1)
        self.assertEqual(result["outcomeCounts"]["interrupted"], 1)
        self.assertIsNone(rejected["proposedCodedPoint"])
        self.assertIsNone(rejected["reciprocal"])
        self.assertEqual(rejected["continuityVetoedMatch"]["codedPoint"], (42, 63))
        self.assertEqual(rejected["continuityVetoedMatch"]["reciprocal"], SCORES)
        self.assertIsNone(accepted["continuityVetoedMatch"])
        diagnostics = result["labelDiagnostics"]
        self.assertTrue(diagnostics["continuityVetoedMatchesIncluded"])
        self.assertEqual(diagnostics["proposedLocalization"]["comparedCount"], 1)
        self.assertEqual(diagnostics["vetoedMatchLocalization"]["comparedCount"], 1)
        self.assertEqual(diagnostics["samples"][0]["vetoedMatchError"]["squaredErrorCodedPixels"], 5)
        self.assertIsNone(diagnostics["samples"][0]["proposedError"])

    def test_legacy_movement_interruption_does_not_invent_raw_match(self):
        _, reference = inputs()
        row = vetoed_row()
        del row["continuityVetoedMatch"]
        result = compare_attempts(report_for([row]), reference, basic_labels())
        self.assertNotIn("continuityVetoedMatchCount", result)
        self.assertNotIn("continuityVetoedMatch", result["attempts"][0])
        self.assertFalse(result["labelDiagnostics"]["continuityVetoedMatchesIncluded"])

    def test_v2_requires_match_exactly_for_continuity_interruptions(self):
        for reason in ("movementConflict", "movementUnverified"):
            self.assertIsNotNone(parse_attempts(version_two([vetoed_row(reason)]))[0].vetoed)
        for reason in ("priorGap", "priorUnverified", "ambiguous", "pixelsUnavailable"):
            with self.subTest(reason=reason), self.assertRaises(ValueError):
                parse_attempts(version_two([vetoed_row(reason)]))
        row = dict(vetoed_row(), continuityVetoedMatch=None)
        with self.assertRaises(ValueError):
            parse_attempts(version_two([row]))
        with self.assertRaises(ValueError):
            parse_attempts(report_for([vetoed_row()]))

    def test_invalid_vetoed_point_score_and_target_rejected(self):
        for change in ("point", "score", "size", "missing", "proposal"):
            row = vetoed_row()
            if change == "point":
                row["continuityVetoedMatch"]["previewPoint"] = [-1, 5]
            elif change == "score":
                row["continuityVetoedMatch"]["reciprocal"]["reverseResidualPixels"] = 3
            elif change == "size":
                row["target"]["geometry"]["cropLTWH"][0] -= 1
            elif change == "missing":
                row["target"] = None
            else:
                row["proposedPreviewPoint"] = [21.5, 32.5]
            with self.subTest(change=change), self.assertRaises(ValueError):
                parse_attempts(version_two([row]))

    def test_vetoed_match_still_requires_successful_appearance_thresholds(self):
        row = vetoed_row()
        row["continuityVetoedMatch"]["reciprocal"]["forwardCorrelation"] = 0.84
        with self.assertRaisesRegex(ValueError, "patch score"):
            parse_attempts(version_two([row]))

    def test_v2_scope_and_missing_field_refused(self):
        report = version_two([vetoed_row()])
        report["ledger"]["continuityVetoedMatchesIncluded"] = False
        with self.assertRaises(ValueError):
            parse_attempts(report)
        row = vetoed_row()
        del row["continuityVetoedMatch"]
        with self.assertRaises(KeyError):
            parse_attempts(version_two([row]))

    def test_vetoed_mapping_withheld_when_reference_disagrees(self):
        _, reference = inputs()
        reference["frames"].pop(1)
        result = compare_attempts(version_two([vetoed_row()]), reference)
        self.assertEqual(result["status"], "referenceDisagreement")
        self.assertEqual(result["continuityVetoedMatchCount"], 1)
        self.assertIsNone(result["attempts"][0]["continuityVetoedMatch"]["codedPoint"])

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg/FFprobe")
    def test_actual_local_vfr_reference_with_synthetic_veto(self):
        with tempfile.TemporaryDirectory() as directory:
            clip = Path(directory) / "fixture.mp4"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            reference, _ = probe_local_clip(clip)
            original = actual_report(reference)
            row = original["attempts"][0]
            row["continuityVetoedMatch"] = {"previewPoint": row["proposedPreviewPoint"],
                                           "reciprocal": row["reciprocal"]}
            row.update(outcome="interrupted", interruptionReason="movementConflict",
                       proposedPreviewPoint=None, reciprocal=None)
            original.update(schemaVersion=2)
            original["ledger"]["continuityVetoedMatchesIncluded"] = True
            times = decoded_times(reference)
            size = row["seed"]["geometry"]["decodedSize"]
            labels = labels_for([label(times[1], [21, 32])], size)
            result = compare_local_attempts(original, clip, labels)
            self.assertEqual(result["status"], "retainedReferenceAgreement")
            self.assertEqual(result["labelDiagnostics"]["vetoedMatchLocalization"]["error"]["rmseCodedPixels"], 0)
            self.assertIsNone(result["attempts"][0]["proposedCodedPoint"])

    def test_vetoed_match_without_visible_label_has_no_error(self):
        _, reference = inputs()
        labels = labels_for([label(Fraction(1, 100), visibility="ambiguous")])
        result = compare_attempts(version_two([vetoed_row()]), reference, labels)["labelDiagnostics"]
        self.assertEqual(result["vetoedMatchLocalization"], {"comparedCount": 0, "error": None})
        self.assertIsNone(result["samples"][0]["vetoedMatchError"])


if __name__ == "__main__":
    unittest.main()
