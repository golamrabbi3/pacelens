"""Synthetic label fixtures, not real object observations or physical reference data."""
import json
import math
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from compare_preview_labels import compare_labels
from test_compare_preview_timestamps import inputs
from test_verify_preview_validation import report_point_geometry


def label(i, visibility="visible", point=None):
    return {"timestampUs": i * 100000, "nativePts": [str(i), 10],
            "visibility": visibility,
            "codedPoint": ([10, 20 + 10 * i] if point is None and visibility == "visible" else point)}


def labelled_inputs():
    report, reference = inputs()
    report["profile"] = "cricket"
    reference["streams"][0].update(width=100, height=100)
    labels = {"schemaVersion": 1, "reportType": "previewTargetLabels",
              "profile": "cricket", "targetId": "synthetic-target",
              "coordinateSpace": "unrotatedDecodedPixelIndices", "decodedSize": [100, 100],
              "frames": [label(0), label(1, point=[13, 34]), label(2, "notVisible")]}
    return report, labels, reference


class PreviewLabelComparisonTests(unittest.TestCase):
    def test_label_mapping_checks_reported_geometry_before_projecting(self):
        report, labels, reference = labelled_inputs()
        report_point_geometry(report)
        self.assertEqual(compare_labels(report, labels, reference)["previewGeometryEvidence"],
                         "reportedConsistent")
        report["acceptedPoints"][0]["geometry"]["rotationDegrees"] = 180
        with self.assertRaisesRegex(ValueError, "geometry disagrees"):
            compare_labels(report, labels, reference)

    def test_optional_digest_is_validated_but_external_reference_is_unbound(self):
        report, labels, reference = labelled_inputs()
        labels["clipSha256"] = "a" * 64
        self.assertIsNone(compare_labels(report, labels, reference)["labelClipSha256Matches"])
        for digest in (None, False, "A" * 64, "a" * 63, "../clip.mp4"):
            labels["clipSha256"] = digest
            with self.assertRaisesRegex(ValueError, "Invalid label clip digest"):
                compare_labels(report, labels, reference)

    def test_raster_evidence_distinguishes_legacy_and_complete(self):
        report, labels, reference = labelled_inputs()
        self.assertEqual(compare_labels(report, labels, reference)["referenceRaster"],
                         {"status": "streamOnly", "checkedFrameCount": 0})
        for frame in reference["frames"]:
            frame.update(width=100, height=100)
        self.assertEqual(compare_labels(report, labels, reference)["referenceRaster"],
                         {"status": "perFrameAgreement", "checkedFrameCount": 4})

    def test_interior_and_calibration_raster_mismatch_refused(self):
        for outside in (False, True):
            report, labels, reference = labelled_inputs()
            for frame in reference["frames"]:
                frame.update(width=100, height=100)
            if outside:
                report["calibration"].update(timestampUs=400000, nativePts=["12", 30])
                reference["frames"].append({"stream_index": 0, "pts": 12, "width": 98, "height": 100})
            else:
                reference["frames"][1]["width"] = 98
            with self.subTest(outside=outside), self.assertRaisesRegex(ValueError, "Frame raster"):
                compare_labels(report, labels, reference)

    def test_partial_and_invalid_frame_raster_refused(self):
        for fields in ({"width": 100}, {"width": 100, "height": 100},
                       {"width": True, "height": 100}, {"width": None, "height": 100}):
            report, labels, reference = labelled_inputs()
            reference["frames"][1].update(fields)
            with self.subTest(fields=fields), self.assertRaises(ValueError):
                compare_labels(report, labels, reference)

    def test_rotated_non_square_pixels_and_coverage(self):
        result = compare_labels(*labelled_inputs())
        self.assertEqual(result["status"], "labelDiagnosticsOnly")
        self.assertEqual(result["coverage"], {
            "decodedWindowCount": 4, "labelledFrameCount": 3, "acceptedPointCount": 4,
            "visibleLabelCount": 2, "visibleComparedCount": 2,
            "visibleLabelsWithoutAcceptedPoint": 0, "acceptedOnNotVisibleLabel": 1,
            "acceptedOnAmbiguousLabel": 0, "acceptedWithoutLabel": 1,
            "unlabelledReferenceFrameCount": 1})
        error = result["localization"]
        self.assertEqual(error["meanErrorCodedPixels"], 2.5)
        self.assertAlmostEqual(error["rmseCodedPixels"], math.sqrt(12.5))
        self.assertEqual(error["maximumErrorCodedPixels"], 5)
        self.assertEqual(error["samples"][1]["dxCodedPixels"], -3)
        self.assertEqual(error["samples"][1]["dyCodedPixels"], -4)
        self.assertEqual(error["samples"][1]["nativePts"], ["1", 10])
        self.assertFalse(result["automatedTrackerValidated"])
        self.assertFalse(result["physicalValidation"])
        self.assertFalse(result["authenticatedClipBinding"])

    def test_crop_and_decimation_map_to_raw_coded_indices(self):
        report, labels, reference = labelled_inputs()
        calibration = report["calibration"]
        calibration["previewSize"] = [640, 320]
        calibration["geometry"].update(kind="androidDecodedLumaV1", decodedSize=[1500, 800],
                                       cropLTWH=[10, 20, 1280, 640], sampleSize=[640, 320],
                                       rotationDegrees=0)
        labels["decodedSize"] = [1500, 800]
        reference["streams"][0].update(width=1500, height=800)
        report["acceptedPoints"][0]["previewPoint"] = [5.9, 4.9]
        labels["frames"] = [label(0, point=[20, 28])]
        result = compare_labels(report, labels, reference)
        self.assertEqual(result["localization"]["maximumErrorCodedPixels"], 0)

    def test_missing_review_and_ambiguous_label_not_treated_as_tracker_fault(self):
        report, labels, reference = labelled_inputs()
        report["acceptedPoints"].pop(1)
        report["trajectory"]["quality"]["acceptedCount"] = 3
        labels["frames"][2] = label(2, "ambiguous")
        result = compare_labels(report, labels, reference)
        self.assertEqual(result["coverage"]["visibleLabelsWithoutAcceptedPoint"], 1)
        self.assertEqual(result["coverage"]["acceptedOnAmbiguousLabel"], 1)
        self.assertEqual(result["coverage"]["visibleComparedCount"], 1)
        self.assertEqual(result["localization"]["maximumErrorCodedPixels"], 0)

    def test_reported_candidate_disagreement_rejects_supplied_reference_scoring(self):
        report, labels, reference = labelled_inputs()
        reference["frames"].insert(1, {"stream_index": 0, "pts": 1})
        with self.assertRaisesRegex(ValueError, "Candidate count"):
            compare_labels(report, labels, reference)

    def test_reported_accepted_count_disagreement_is_invalid(self):
        report, labels, reference = labelled_inputs()
        report["trajectory"]["quality"]["acceptedCount"] = 3
        with self.assertRaisesRegex(ValueError, "accepted count"):
            compare_labels(report, labels, reference)

    def test_missing_quality_does_not_invent_candidate_count(self):
        report, labels, reference = labelled_inputs()
        report["trajectory"]["quality"] = None
        reference["frames"].insert(1, {"stream_index": 0, "pts": 1})
        result = compare_labels(report, labels, reference)
        self.assertIsNone(result["reportedCandidateCount"])
        self.assertEqual(result["coverage"]["decodedWindowCount"], 5)

    def test_no_matched_visible_label_withholds_error(self):
        report, labels, reference = labelled_inputs()
        labels["frames"] = [label(0, "ambiguous"), label(1, "notVisible")]
        result = compare_labels(report, labels, reference)
        self.assertIsNone(result["localization"])
        self.assertEqual(result["coverage"]["acceptedOnAmbiguousLabel"], 1)
        self.assertEqual(result["coverage"]["acceptedOnNotVisibleLabel"], 1)

    def test_nearby_exact_pts_cannot_match_rounded_label(self):
        report, labels, reference = labelled_inputs()
        labels["frames"][1]["nativePts"] = ["1000001", 10000000]
        with self.assertRaisesRegex(ValueError, "Label PTS absent"):
            compare_labels(report, labels, reference)
        report, labels, reference = labelled_inputs()
        report["acceptedPoints"][1]["nativePts"] = ["1000001", 10000000]
        with self.assertRaisesRegex(ValueError, "Reviewed point PTS absent"):
            compare_labels(report, labels, reference)

    def test_reference_collision_and_missing_calibration_rejected(self):
        report, labels, reference = labelled_inputs()
        reference["streams"][0]["time_base"] = "1/10000000"
        reference["frames"] = [{"stream_index": 0, "pts": t}
                               for t in (0, 1, 1000000, 2000000, 3000000)]
        with self.assertRaisesRegex(ValueError, "ambiguous"):
            compare_labels(report, labels, reference)
        report, labels, reference = labelled_inputs()
        report["calibration"].update(timestampUs=400000, nativePts=["4", 10])
        with self.assertRaisesRegex(ValueError, "Calibration"):
            compare_labels(report, labels, reference)

    def test_calibration_key_collision_outside_window_rejected(self):
        report, labels, reference = labelled_inputs()
        report["calibration"].update(timestampUs=400000, nativePts=["4", 10])
        reference["streams"][0]["time_base"] = "1/10000000"
        reference["frames"] = [{"stream_index": 0, "pts": t}
                               for t in (0, 1000000, 2000000, 3000000, 4000000, 4000001)]
        with self.assertRaisesRegex(ValueError, "Calibration has ambiguous"):
            compare_labels(report, labels, reference)

    def test_duplicate_unordered_outside_window_and_empty_labels_rejected(self):
        for frames in ([label(0), label(0)], [label(1), label(0)], [label(4)], []):
            report, labels, reference = labelled_inputs()
            labels["frames"] = frames
            with self.subTest(frames=frames), self.assertRaises(ValueError):
                compare_labels(report, labels, reference)

    def test_label_header_dimensions_and_geometry_mismatch(self):
        for key, invalid in (("profile", "vehicle"), ("coordinateSpace", "previewPixels"),
                             ("decodedSize", [101, 100]), ("targetId", " "),
                             ("schemaVersion", True)):
            report, labels, reference = labelled_inputs()
            labels[key] = invalid
            with self.subTest(key=key), self.assertRaises(ValueError):
                compare_labels(report, labels, reference)
        report, labels, reference = labelled_inputs()
        reference["streams"][0]["width"] = 101
        with self.assertRaises(ValueError):
            compare_labels(report, labels, reference)

    def test_invalid_visibility_and_point_refused(self):
        for visibility, point in (("visible", [100, 0]), ("visible", [0.1, 0]),
                                  ("visible", [True, 0]), ("notVisible", [0, 0]),
                                  ("ambiguous", [0, 0]), ("unknown", None)):
            report, labels, reference = labelled_inputs()
            labels["frames"][0].update(visibility=visibility, codedPoint=point)
            with self.subTest(visibility=visibility, point=point), self.assertRaises(ValueError):
                compare_labels(report, labels, reference)

    def test_cli_returns_diagnostics_or_invalid_evidence_not_validation(self):
        with tempfile.TemporaryDirectory() as directory:
            files = [Path(directory) / name for name in ("report.json", "labels.json", "reference.json")]
            report, labels, reference = labelled_inputs()
            for path, data in zip(files, (report, labels, reference)):
                path.write_text(json.dumps(data))
            command = [sys.executable, str(Path(__file__).with_name("compare_preview_labels.py")),
                       *(str(path) for path in files)]
            result = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(result.stdout)["status"], "labelDiagnosticsOnly")
            self.assertEqual(json.loads(result.stdout)["referenceRaster"]["status"], "streamOnly")
            for frame in reference["frames"]:
                frame.update(width=100, height=100)
            reference["frames"][1]["width"] = 98
            files[2].write_text(json.dumps(reference))
            result = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stdout, "")
            reference["frames"][1]["width"] = 100
            files[2].write_text(json.dumps(reference))
            labels["frames"][0]["codedPoint"] = [-1, 0]
            files[1].write_text(json.dumps(labels))
            result = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stdout, "")


if __name__ == "__main__":
    unittest.main()
