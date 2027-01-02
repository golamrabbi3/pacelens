"""Synthetic target labels and generated video, never physical reference evidence."""
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from fractions import Fraction
from pathlib import Path

from compare_preview_attempts import compare_attempts
from compare_preview_timestamps import decoded_times
from generate_frame_preview_fixtures import generate_clip
from probe_native_capture import probe_local_clip
from test_compare_preview_attempts import actual_report, attempt, inputs, report_for, time_fields


def label(time, point=None, visibility="visible"):
    return {**time_fields(time), "visibility": visibility, "codedPoint": point}


def labels_for(frames, size=(120, 100)):
    return {"schemaVersion": 1, "reportType": "previewTargetLabels", "profile": "cricket",
            "coordinateSpace": "unrotatedDecodedPixelIndices", "targetId": "fixture-target",
            "decodedSize": list(size), "frames": frames}


def basic_labels():
    return labels_for([label(Fraction(0), [37, 60]), label(Fraction(1, 100), [40, 64])])


def diagnostics(report, reference, labels):
    return compare_attempts(report, reference, labels)["labelDiagnostics"]


class AttemptLabelTests(unittest.TestCase):
    def test_raw_rotated_crop_seed_and_proposal_errors(self):
        result = diagnostics(*inputs(), basic_labels())
        self.assertEqual(result["status"], "labelDiagnosticsOnly")
        sample = result["samples"][0]
        self.assertEqual(sample["seedError"]["squaredErrorCodedPixels"], 25)
        self.assertEqual(sample["proposedError"]["dxCodedPixels"], 2)
        self.assertEqual(sample["proposedError"]["dyCodedPixels"], -1)
        self.assertEqual(result["pairedSeedLocalization"]["error"]["rmseCodedPixels"], 5)
        self.assertEqual(result["pairedProposedLocalization"]["comparedCount"], 1)
        for flag in ("physicalValidation", "automatedTrackerValidated", "authenticatedReportBinding",
                     "confidenceCalibrated", "humanDispositionsIncluded", "continuityVetoedMatchesIncluded"):
            self.assertFalse(result[flag])

    def test_retried_requests_count_executions_and_unique_frames_separately(self):
        _, reference = inputs()
        rows = [attempt(Fraction(1, 100), Fraction(2, 100)),
                attempt(Fraction(0), Fraction(1, 100), "unavailable", retained=False),
                attempt(Fraction(0), Fraction(1, 100))]
        result = diagnostics(report_for(rows), reference, basic_labels())
        self.assertEqual(result["uniqueCoverage"]["uniqueRequestedFrameCount"], 2)
        self.assertEqual(result["uniqueCoverage"]["uniqueLabelledRequestedFrameCount"], 1)
        self.assertEqual(result["requestedLabelVisibilityCounts"]["visible"], 2)
        self.assertEqual(result["requestedVisibilityByOutcome"]["unavailable"]["visible"], 1)
        missing = result["samples"][1]
        self.assertFalse(missing["targetRetained"])
        self.assertEqual(missing["requestedLabelVisibility"], "visible")
        self.assertIsNone(missing["proposedError"])
        self.assertEqual(result["seedLocalization"]["comparedCount"], 3)
        self.assertEqual(result["pairedSeedLocalization"]["comparedCount"], 1)

    def test_nonvisible_ambiguous_and_missing_labels_have_no_error(self):
        report, reference = inputs()
        for state in ("notVisible", "ambiguous", "unlabelled"):
            frames = [label(Fraction(0), [40, 64])]
            if state != "unlabelled":
                frames.append(label(Fraction(1, 100), visibility=state))
            with self.subTest(state=state):
                result = diagnostics(report, reference, labels_for(frames))
                self.assertEqual(result["requestedLabelVisibilityCounts"][state], 1)
                self.assertIsNone(result["proposedLocalization"]["error"])
                self.assertEqual(result["pairedSeedLocalization"]["comparedCount"], 0)

    def test_proposal_error_does_not_require_visible_seed(self):
        result = diagnostics(*inputs(), labels_for([label(Fraction(1, 100), [42, 63])]))
        self.assertEqual(result["proposedLocalization"]["error"]["rmseCodedPixels"], 0)
        self.assertEqual(result["seedLocalization"]["comparedCount"], 0)
        self.assertIsNone(result["pairedProposedLocalization"]["error"])

    def test_reference_disagreement_and_unknown_geometry_withhold_mapping(self):
        report, reference = inputs()
        report = report_for([attempt(Fraction(0), Fraction(2, 100))])
        labels = labels_for([label(Fraction(0), [40, 64]), label(Fraction(2, 100), [42, 63])])
        result = diagnostics(report, reference, labels)
        self.assertIsNone(result["seedLocalization"]["error"])
        self.assertIsNone(result["proposedLocalization"]["error"])
        report, reference = inputs()
        for key in ("seed", "target"):
            report["attempts"][0][key]["geometry"] = None
        result = diagnostics(report, reference, basic_labels())
        self.assertIsNone(result["proposedLocalization"]["error"])

    def test_labels_check_actual_raster_not_stream_or_unlabelled_frame(self):
        report, reference = inputs()
        reference["streams"][0]["width"] = 200
        reference["frames"][2]["width"] = 121
        self.assertEqual(diagnostics(report, reference, basic_labels())["proposedLocalization"]["comparedCount"], 1)
        reference["frames"][1]["width"] = 121
        with self.assertRaisesRegex(ValueError, "raster mismatch"):
            diagnostics(report, reference, basic_labels())

    def test_rounded_collision_does_not_create_localization(self):
        report, reference = inputs()
        reference["streams"][0]["time_base"] = "1/10000000"
        for row in reference["frames"]:
            row["pts"] *= 100000
        reference["frames"].insert(1, dict(reference["frames"][0], pts=1))
        result = compare_attempts(report, reference, basic_labels())
        self.assertEqual(result["status"], "referenceDisagreement")
        self.assertEqual(result["labelDiagnostics"]["requestedLabelVisibilityCounts"]["visible"], 1)
        self.assertIsNone(result["labelDiagnostics"]["seedLocalization"]["error"])
        self.assertIsNone(result["labelDiagnostics"]["proposedLocalization"]["error"])

    def test_omissions_keep_only_retained_execution_counts(self):
        report, reference = inputs()
        full = report_for(report["attempts"] * 256, omitted=9)
        result = compare_attempts(full, reference, basic_labels())
        self.assertEqual(result["status"], "partialReferenceAgreement")
        self.assertEqual(result["omittedCount"], 9)
        evidence = result["labelDiagnostics"]
        self.assertEqual(len(evidence["samples"]), 256)
        self.assertEqual(evidence["uniqueCoverage"]["uniqueRequestedFrameCount"], 1)
        self.assertEqual(evidence["proposedLocalization"]["comparedCount"], 256)
        self.assertNotIn("labelDiagnostics", compare_attempts(report, reference))

    def test_bad_labels_rejected(self):
        report, reference = inputs()
        for field, value in (("profile", "football"), ("targetId", ""), ("coordinateSpace", "preview"),
                             ("schemaVersion", True), ("decodedSize", [121, 100]),
                             ("frames", [label(Fraction(3, 100), [1, 1])]),
                             ("frames", [label(Fraction(0), [120, 1])]),
                             ("frames", [label(Fraction(0), [1, 1], "ambiguous")]),
                             ("frames", [label(Fraction(0), [1, 1])] * 2)):
            labels = basic_labels()
            labels[field] = value
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                diagnostics(report, reference, labels)

    def test_invalidated_history_does_not_create_proposal_or_success(self):
        report, reference = inputs()
        report = report_for([*report["attempts"],
                             attempt(Fraction(0), Fraction(1, 100), "sourceInvalidated", retained=False)],
                            invalidated=True)
        result = compare_attempts(report, reference, basic_labels())
        self.assertEqual(result["status"], "partialReferenceAgreement")
        self.assertIsNone(result["labelDiagnostics"]["samples"][1]["proposedError"])
        self.assertFalse(result["authenticatedReportBinding"])

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg/FFprobe")
    def test_actual_vfr_cli_labels_and_exit_codes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            clip = root / "fixture.mp4"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            reference, _ = probe_local_clip(clip)
            report = actual_report(reference)
            times = decoded_times(reference)
            size = report["attempts"][0]["seed"]["geometry"]["decodedSize"]
            labels = labels_for([label(times[0], [20, 30]), label(times[1], [21, 32])], size)
            self.assert_cli(root, clip, report, reference, labels)

    def assert_cli(self, root, clip, report, reference, labels):
        for name, payload in (("report", report), ("reference", reference), ("labels", labels)):
            (root / (name + ".json")).write_text(json.dumps(payload))
        command = [sys.executable, str(Path(__file__).with_name("compare_preview_attempts.py")),
                   str(root / "report.json"), "--labels", str(root / "labels.json")]
        for option, path in (("--clip", clip), ("--reference", root / "reference.json")):
            output = subprocess.run([*command, option, str(path)], capture_output=True, text=True)
            self.assertEqual(output.returncode, 0, output.stderr)
            result = json.loads(output.stdout)["labelDiagnostics"]
            self.assertEqual(result["pairedProposedLocalization"]["error"]["rmseCodedPixels"], 0)
        (root / "labels.json").write_text("null")
        invalid = subprocess.run([*command, "--reference", str(root / "reference.json")], capture_output=True)
        self.assertEqual(invalid.returncode, 1)


if __name__ == "__main__":
    unittest.main()
