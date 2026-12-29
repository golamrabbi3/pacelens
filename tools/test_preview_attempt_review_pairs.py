"""Paired diagnostic tests use synthetic attempts and labels, not real reviews."""
import math
import shutil
import tempfile
import unittest
from fractions import Fraction
from pathlib import Path

from compare_preview_attempts import compare_attempts, compare_local_attempts
from compare_preview_timestamps import decoded_times
from generate_frame_preview_fixtures import generate_clip
from probe_native_capture import probe_local_clip
from test_compare_preview_attempts import actual_report, attempt, inputs
from test_preview_attempt_human_dispositions import reviewed, version_three
from test_preview_attempt_label_diagnostics import basic_labels, label, labels_for
from test_preview_attempt_vetoed_matches import vetoed_row, version_two


def result_for(rows, labels=None):
    _, reference = inputs()
    return compare_attempts(version_three(rows), reference, basic_labels() if labels is None else labels)


def manual_recovery(vetoed=True, kind="manualPoint"):
    row = vetoed_row() if vetoed else attempt(Fraction(0), Fraction(1, 100), "interrupted")
    if not vetoed:
        row["continuityVetoedMatch"] = None
    row["humanDisposition"] = reviewed(kind=kind)["humanDisposition"]
    return row


class ReviewPairTests(unittest.TestCase):
    def test_conflicting_preview_digests_withhold_all_affected_attempt_errors(self):
        offered = reviewed()
        recovery = manual_recovery()
        recovery["target"]["previewPngSha256"] = "b" * 64
        result = result_for([offered, recovery])
        self.assertEqual(result["status"], "partialReferenceAgreement")
        self.assertEqual(result["referenceCounts"], {"agreement": 0, "partial": 2, "disagreement": 0})
        for row in result["attempts"]:
            self.assertEqual(row["conflictingPreviewDigestPts"], [["1", 100]])
            self.assertIsNone(row["seedCodedPoint"])
            self.assertIsNone(row["humanDisposition"]["codedPoint"])
        self.assertIsNone(result["attempts"][0]["proposedCodedPoint"])
        self.assertIsNone(result["attempts"][1]["continuityVetoedMatch"]["codedPoint"])
        evidence = result["labelDiagnostics"]
        for field in ("seedLocalization", "proposedLocalization", "vetoedMatchLocalization",
                      "acceptedReviewLocalization"):
            self.assertEqual(evidence[field]["comparedCount"], 0)
        groups = evidence["pairedReviewDiagnostics"]["groups"]
        self.assertEqual(groups["offeredProposalReview"]["notComparableCount"], 1)
        self.assertEqual(groups["continuityVetoedRecovery"]["notComparableCount"], 1)

    def test_signed_change_and_identical_comparison_subset(self):
        rows = [reviewed(), reviewed(point=[21.5, 32.5]), reviewed(point=[25.5, 35.5]),
                dict(reviewed(), humanDisposition=None)]
        result = result_for(rows)["labelDiagnostics"]
        pairs = result["pairedReviewDiagnostics"]
        group = pairs["groups"]["offeredProposalReview"]
        self.assertEqual(group["candidateCount"], 3)
        self.assertEqual(group["comparedCount"], 3)
        self.assertEqual(group["comparisonCounts"], {"improved": 1, "unchanged": 1, "worsened": 1})
        self.assertAlmostEqual(group["rawLocalization"]["rmseCodedPixels"], math.sqrt(5))
        self.assertAlmostEqual(group["acceptedReviewLocalization"]["rmseCodedPixels"], math.sqrt(55 / 3))
        self.assertAlmostEqual(group["meanSignedRadialErrorChangeCodedPixels"],
                               (math.sqrt(50) - 2 * math.sqrt(5)) / 3)
        self.assertEqual(result["proposedLocalization"]["comparedCount"], 4)
        per_row = [s["pairedReview"] for s in result["samples"]]
        self.assertEqual([s["comparison"] for s in per_row[:3]], ["improved", "unchanged", "worsened"])
        self.assertAlmostEqual(per_row[0]["signedRadialErrorChangeCodedPixels"], -math.sqrt(5))
        self.assertIsNone(per_row[3])

    def test_vetoed_and_alternative_recovery_not_mixed_with_offer_review(self):
        rows = [reviewed(), reviewed(kind="manualPoint"), reviewed(kind="motionPoint"),
                manual_recovery(), manual_recovery(vetoed=False)]
        result = result_for(rows)["labelDiagnostics"]
        pairs = result["pairedReviewDiagnostics"]
        self.assertEqual(pairs["acceptedReviewCount"], 5)
        self.assertEqual(pairs["acceptedReviewWithRawMatchCount"], 4)
        self.assertEqual(pairs["acceptedReviewWithoutRawMatchCount"], 1)
        groups = pairs["groups"]
        self.assertEqual(groups["offeredProposalReview"]["comparedCount"], 1)
        self.assertEqual(groups["offeredAlternativeReview"]["comparedCount"], 2)
        self.assertEqual(groups["continuityVetoedRecovery"]["comparedCount"], 1)
        self.assertEqual(result["samples"][3]["pairedReview"]["rawErrorField"], "vetoedMatchError")
        self.assertIsNone(result["samples"][4]["pairedReview"])

    def test_no_visible_label_never_creates_zero_or_improvement(self):
        for state in ("ambiguous", "notVisible", "unlabelled"):
            labels = [label(Fraction(0), [37, 60])]
            if state != "unlabelled":
                labels.append(label(Fraction(1, 100), visibility=state))
            with self.subTest(state=state):
                result = result_for([reviewed()], labels_for(labels))["labelDiagnostics"]
                pair = result["samples"][0]["pairedReview"]
                group = result["pairedReviewDiagnostics"]["groups"]["offeredProposalReview"]
                self.assertEqual(pair["comparison"], "notComparable")
                self.assertIsNone(pair["signedRadialErrorChangeCodedPixels"])
                self.assertEqual(group["notComparableCount"], 1)
                self.assertEqual(group["comparedCount"], 0)
                self.assertIsNone(group["rawLocalization"])
                self.assertIsNone(group["acceptedReviewLocalization"])
                self.assertIsNone(group["meanSignedRadialErrorChangeCodedPixels"])

    def test_reference_disagreement_withholds_pair_even_when_label_visible(self):
        row = reviewed()
        row["seed"]["geometry"] = row["target"]["geometry"] = None
        result = result_for([row])
        self.assertEqual(result["status"], "partialReferenceAgreement")
        sample = result["labelDiagnostics"]["samples"][0]
        self.assertEqual(sample["requestedLabelVisibility"], "visible")
        self.assertEqual(sample["pairedReview"]["comparison"], "notComparable")
        self.assertIsNone(sample["proposedError"])
        self.assertIsNone(sample["acceptedReviewError"])

    def test_nonaccepted_and_absent_dispositions_stay_distinct_by_outcome(self):
        unresolved = manual_recovery()
        unresolved["humanDisposition"] = {"kind": "unresolved", "status": None, "previewPoint": None}
        unavailable = attempt(Fraction(0), Fraction(1, 100), "unavailable", retained=False)
        unavailable.update(continuityVetoedMatch=None, humanDisposition=None)
        rows = [reviewed(status="uncertain"), reviewed(status="rejected"),
                dict(reviewed(), humanDisposition=None), unresolved, unavailable]
        result = result_for(rows)
        counts = result["humanReviewStatusCounts"]
        self.assertEqual(counts, {"accepted": 0, "uncertain": 1, "rejected": 1,
                                  "unresolved": 1, "notRecorded": 2})
        by_outcome = result["humanReviewStatusByOutcome"]
        self.assertEqual(by_outcome["proposed"]["notRecorded"], 1)
        self.assertEqual(by_outcome["interrupted"]["unresolved"], 1)
        self.assertEqual(by_outcome["unavailable"]["notRecorded"], 1)
        self.assertTrue(all(s["pairedReview"] is None for s in result["labelDiagnostics"]["samples"]))

    def test_legacy_and_no_labels_do_not_claim_paired_diagnostics(self):
        report, reference = inputs()
        for legacy in (report, version_two([vetoed_row()])):
            result = compare_attempts(legacy, reference, basic_labels())
            self.assertNotIn("humanReviewStatusCounts", result)
            self.assertNotIn("pairedReviewDiagnostics", result["labelDiagnostics"])
        result = compare_attempts(version_three([reviewed()]), reference)
        self.assertNotIn("labelDiagnostics", result)
        self.assertEqual(result["humanReviewStatusCounts"]["accepted"], 1)

    def test_omissions_and_retries_preserve_retained_denominator(self):
        _, reference = inputs()
        rows = [reviewed()] * 256
        report = version_three(rows)
        report["ledger"].update(omittedCount=10, allCompletedStartedAttemptsRetained=False)
        result = compare_attempts(report, reference, basic_labels())
        self.assertEqual(result["status"], "partialReferenceAgreement")
        self.assertEqual(result["omittedCount"], 10)
        pairs = result["labelDiagnostics"]["pairedReviewDiagnostics"]
        self.assertEqual(pairs["groups"]["offeredProposalReview"]["comparedCount"], 256)
        self.assertEqual(result["labelDiagnostics"]["uniqueCoverage"]["uniqueRequestedFrameCount"], 1)

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg/FFprobe")
    def test_actual_vfr_decoded_reference_with_synthetic_corrected_review(self):
        with tempfile.TemporaryDirectory() as directory:
            clip = Path(directory) / "fixture.mp4"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            reference, _ = probe_local_clip(clip)
            original = actual_report(reference)
            row = original["attempts"][0]
            row["continuityVetoedMatch"] = None
            row["humanDisposition"] = {"kind": "proposalPoint", "status": "accepted", "previewPoint": [22.5, 32.5]}
            original.update(schemaVersion=3)
            original["ledger"].update(continuityVetoedMatchesIncluded=True, humanDispositionsIncluded=True)
            times = decoded_times(reference)
            size = row["seed"]["geometry"]["decodedSize"]
            labels = labels_for([label(times[1], [22, 32])], size)
            result = compare_local_attempts(original, clip, labels)
            sample = result["labelDiagnostics"]["samples"][0]["pairedReview"]
            self.assertEqual(result["status"], "retainedReferenceAgreement")
            self.assertEqual(sample["comparison"], "improved")
            self.assertEqual(sample["signedRadialErrorChangeCodedPixels"], -1)


if __name__ == "__main__":
    unittest.main()
