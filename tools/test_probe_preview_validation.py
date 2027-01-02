"""Host regressions; synthetic reviewed points/labels are not physical evidence."""
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from compare_preview_timestamps import decoded_times, rounded_us
from generate_frame_preview_fixtures import generate_clip
from probe_native_capture import ClipIdentity, probe_local_clip
from probe_preview_validation import compare_local_preview, compare_snapshot
from test_compare_preview_labels import labelled_inputs

IDENTITY = ClipIdentity(99, "a" * 64)


def inputs():
    report, labels, reference = labelled_inputs()
    for frame in reference["frames"]:
        frame.update(width=100, height=100)
    return report, labels, reference


def update_time(point, time):
    point.update(timestampUs=rounded_us(time), nativePts=[str(time.numerator), time.denominator])


def synthetic_report_and_labels(reference):
    report, labels, _ = inputs()
    times = decoded_times(reference)
    size = [reference["streams"][0][key] for key in ("width", "height")]
    geometry = report["calibration"]["geometry"]
    geometry.update(decodedSize=size, cropLTWH=[0, 0, *size], sampleSize=size,
                    rotationDegrees=0, trackPixelAspect=[1, 1], decoderPixelAspect=[1, 1])
    report["calibration"]["previewSize"] = size
    update_time(report["calibration"], times[0])
    for point, time in zip(report["acceptedPoints"], times):
        update_time(point, time)
    report["window"].update(startUs=rounded_us(times[0]), endUs=rounded_us(times[3]))
    report["trajectory"].update(rateStatus=None, debugSignedProjectedMetresPerSecond=None,
                                debugProjectedKph=None, quality=None)
    update_labels(labels, report, size, times)
    return report, labels


def update_labels(labels, report, size, times):
    labels["decodedSize"] = size
    for frame, point, time in zip(labels["frames"], report["acceptedPoints"], times):
        update_time(frame, time)
        if frame["visibility"] == "visible":
            frame["codedPoint"] = point["previewPoint"].copy()


class PreviewLocalProbeTests(unittest.TestCase):
    def test_complete_reference_and_optional_labels(self):
        report, labels, reference = inputs()
        result = compare_snapshot(report, reference, IDENTITY, labels)
        self.assertEqual(result["status"], "decodedReferenceAgreement")
        self.assertEqual(result["rasterSize"]["checkedFrameCount"], 4)
        self.assertEqual(result["labelStatus"], "computed")
        self.assertEqual(result["labelDiagnostics"]["localization"]["maximumErrorCodedPixels"], 5)
        self.assertIsNone(result["labelDiagnostics"]["labelClipSha256Matches"])
        self.assertFalse(result["localClip"]["authenticatedReportBinding"])
        self.assertFalse(result["physicalValidation"])
        self.assertFalse(result["automatedTrackerValidated"])
        without = compare_snapshot(report, reference, IDENTITY)
        self.assertEqual(without["labelStatus"], "notRequested")
        self.assertIsNone(without["labelDiagnostics"])

    def test_label_digest_mismatch_refuses_local_diagnostics(self):
        report, labels, reference = inputs()
        labels["clipSha256"] = IDENTITY.sha256
        result = compare_snapshot(report, reference, IDENTITY, labels)
        self.assertTrue(result["labelDiagnostics"]["labelClipSha256Matches"])
        self.assertFalse(result["localClip"]["authenticatedReportBinding"])
        labels["clipSha256"] = "b" * 64
        with self.assertRaisesRegex(ValueError, "Label clip digest mismatch"):
            compare_snapshot(report, reference, IDENTITY, labels)

    def test_interior_frame_size_mismatch_despite_stream_size_agreement(self):
        report, labels, reference = inputs()
        reference["frames"][1]["width"] = 98
        result = compare_snapshot(report, reference, IDENTITY, labels)
        self.assertEqual(result["timing"]["status"], "completeReferenceAgreement")
        self.assertEqual(result["status"], "partialOrDisagreement")
        self.assertEqual(result["rasterSize"]["mismatchedFrameCount"], 1)
        self.assertTrue(result["rasterSize"]["streamSizeMatches"])
        self.assertEqual(result["labelStatus"], "withheldReferenceDisagreement")
        self.assertIsNone(result["labelDiagnostics"])

    def test_calibration_outside_window_is_checked(self):
        report, labels, reference = inputs()
        report["calibration"].update(timestampUs=400000, nativePts=["12", 30])
        reference["frames"].append({"stream_index": 0, "pts": 12, "width": 100, "height": 98})
        result = compare_snapshot(report, reference, IDENTITY, labels)
        self.assertEqual(result["timing"]["status"], "completeReferenceAgreement")
        self.assertEqual(result["rasterSize"]["checkedFrameCount"], 5)
        self.assertEqual(result["rasterSize"]["mismatchedFrameCount"], 1)

    def test_calibration_key_collision_withholds_labels(self):
        report, labels, reference = inputs()
        report["calibration"].update(timestampUs=400000, nativePts=["4", 10])
        reference["streams"][0]["time_base"] = "1/10000000"
        reference["frames"] = [{"stream_index": 0, "pts": t, "width": 100, "height": 100}
                               for t in (0, 1000000, 2000000, 3000000, 4000000, 4000001)]
        result = compare_snapshot(report, reference, IDENTITY, labels)
        self.assertEqual(result["status"], "partialOrDisagreement")
        self.assertEqual(result["labelStatus"], "withheldReferenceDisagreement")
        self.assertIsNone(result["labelDiagnostics"])
        reference["frames"].pop()
        self.assertEqual(compare_snapshot(report, reference, IDENTITY, labels)["status"],
                         "decodedReferenceAgreement")

    def test_unreviewed_frames_outside_window_not_size_checked(self):
        report, _, reference = inputs()
        reference["frames"].append({"stream_index": 0, "pts": 12, "width": 98, "height": 98})
        result = compare_snapshot(report, reference, IDENTITY)
        self.assertEqual(result["status"], "decodedReferenceAgreement")
        self.assertEqual(result["rasterSize"]["checkedFrameCount"], 4)

    def test_stream_size_mismatch_and_missing_geometry_withhold_labels(self):
        report, labels, reference = inputs()
        reference["streams"][0]["height"] = 98
        result = compare_snapshot(report, reference, IDENTITY, labels)
        self.assertFalse(result["rasterSize"]["streamSizeMatches"])
        self.assertEqual(result["labelStatus"], "withheldReferenceDisagreement")
        report["calibration"]["geometry"] = None
        result = compare_snapshot(report, reference, IDENTITY, labels)
        self.assertEqual(result["rasterSize"]["status"], "unavailable")
        self.assertEqual(result["status"], "partialOrDisagreement")

    def test_missing_frame_size_not_assumed_from_stream(self):
        report, _, reference = inputs()
        reference["frames"][1].pop("width")
        with self.assertRaises(KeyError):
            compare_snapshot(report, reference, IDENTITY)

    def test_exact_pts_disagreement_withholds_label_comparison(self):
        report, labels, reference = inputs()
        report["acceptedPoints"][1]["nativePts"] = ["1000001", 10000000]
        result = compare_snapshot(report, reference, IDENTITY, labels)
        self.assertEqual(result["status"], "partialOrDisagreement")
        self.assertEqual(result["labelStatus"], "withheldReferenceDisagreement")
        self.assertIsNone(result["labelDiagnostics"])

    def test_decoded_candidate_count_disagreement_withholds_labels(self):
        report, labels, reference = inputs()
        reference["frames"].insert(1, {"stream_index": 0, "pts": 1,
                                      "width": 100, "height": 100})
        result = compare_snapshot(report, reference, IDENTITY, labels)
        self.assertEqual(result["timing"]["status"], "disagreement")
        self.assertEqual(result["labelStatus"], "withheldReferenceDisagreement")
        self.assertIsNone(result["labelDiagnostics"])
        report["trajectory"]["quality"]["candidateCount"] = 5
        result = compare_snapshot(report, reference, IDENTITY, labels)
        self.assertEqual(result["labelStatus"], "computed")
        self.assertEqual(result["labelDiagnostics"]["reportedCandidateCount"], 5)

    def test_partial_coverage_still_computes_label_diagnostics(self):
        report, labels, reference = inputs()
        report["acceptedPoints"].pop(1)
        report["trajectory"]["quality"]["acceptedCount"] = 3
        result = compare_snapshot(report, reference, IDENTITY, labels)
        self.assertEqual(result["timing"]["status"], "partialReferenceAgreement")
        self.assertEqual(result["status"], "partialOrDisagreement")
        self.assertEqual(result["labelStatus"], "computed")
        self.assertEqual(result["labelDiagnostics"]["coverage"]["visibleLabelsWithoutAcceptedPoint"], 1)

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"),
                         "Requires local FFmpeg and FFprobe")
    def test_actual_cfr_and_vfr_mp4_clip_diagnostics(self):
        for selection in (None, "select='not(eq(mod(n,3),1))'"):
            with self.subTest(selection=selection), tempfile.TemporaryDirectory() as directory:
                clip = Path(directory) / "fixture.mp4"
                generate_clip(clip, selection)
                reference, identity = probe_local_clip(clip)
                report, labels = synthetic_report_and_labels(reference)
                result = compare_local_preview(report, clip, labels)
                self.assertEqual(result["status"], "decodedReferenceAgreement")
                self.assertEqual(result["rasterSize"]["checkedFrameCount"], 4)
                self.assertEqual(result["localClip"]["sha256"], hashlib.sha256(clip.read_bytes()).hexdigest())
                self.assertEqual(result["localClip"]["byteCount"], str(identity.byte_count))
                self.assertEqual(result["labelDiagnostics"]["localization"]["maximumErrorCodedPixels"], 0)
                self.assertEqual(result["labelDiagnostics"]["referenceRaster"],
                                 {"status": "perFrameAgreement", "checkedFrameCount": 4})
                self.assert_cli(directory, clip, report, labels)

    def assert_cli(self, directory, clip, report, labels):
        report_path, label_path = (Path(directory) / name for name in ("report.json", "labels.json"))
        report_path.write_text(json.dumps(report))
        label_path.write_text(json.dumps(labels))
        command = [sys.executable, str(Path(__file__).with_name("probe_preview_validation.py")),
                   str(report_path), str(clip), "--labels", str(label_path)]
        output = subprocess.run(command, capture_output=True, text=True, check=False)
        self.assertEqual(output.returncode, 0, output.stderr)
        self.assertEqual(json.loads(output.stdout)["labelStatus"], "computed")
        report["calibration"]["geometry"]["decodedSize"][0] -= 1
        report_path.write_text(json.dumps(report))
        output = subprocess.run(command, capture_output=True, text=True, check=False)
        self.assertEqual(output.returncode, 2, output.stderr)
        self.assertEqual(json.loads(output.stdout)["labelStatus"], "withheldReferenceDisagreement")
        label_path.write_text("null")
        output = subprocess.run(command, capture_output=True, text=True, check=False)
        self.assertEqual(output.returncode, 1)
        self.assertIn("Invalid label document", output.stderr)
        label_path.write_text(json.dumps(labels))
        clip.write_bytes(b"invalid media")
        output = subprocess.run(command, capture_output=True, text=True, check=False)
        self.assertEqual(output.returncode, 1)
        self.assertEqual(output.stdout, "")


if __name__ == "__main__":
    unittest.main()
