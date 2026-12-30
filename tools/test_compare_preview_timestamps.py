"""Synthetic reference comparisons, not native device or physical observations."""
import unittest

from compare_preview_timestamps import check_timing
from test_verify_preview_validation import fixture, report_point_geometry


def inputs():
    report = fixture()
    report["calibration"].update(timestampUs=0, nativePts=["0", 30])
    reference = {"streams": [{"index": 0, "time_base": "1/30"}],
                 "frames": [{"stream_index": 0, "pts": i * 3} for i in range(4)]}
    return report, reference


class TimestampComparisonTests(unittest.TestCase):
    def test_complete(self):
        self.assertEqual(check_timing(*inputs())["status"], "completeReferenceAgreement")

    def test_timing_does_not_hide_contradictory_reported_geometry(self):
        report, reference = inputs()
        report_point_geometry(report)
        self.assertEqual(check_timing(report, reference)["previewGeometryEvidence"], "reportedConsistent")
        report["acceptedPoints"][1]["geometry"]["rotationDegrees"] = 180
        with self.assertRaisesRegex(ValueError, "geometry disagrees"):
            check_timing(report, reference)

    def test_partial_window(self):
        report, reference = inputs()
        report["acceptedPoints"].pop(1)
        report["trajectory"]["quality"]["acceptedCount"] = 3
        result = check_timing(report, reference)
        self.assertEqual(result["status"], "partialReferenceAgreement")
        self.assertEqual(result["unreviewedReferencePts"], 1)

    def test_rounded_key_not_exact_reference(self):
        report, reference = inputs()
        point = report["acceptedPoints"][1]
        point["nativePts"] = ["1000001", 10000000]
        result = check_timing(report, reference)
        self.assertEqual(result["status"], "disagreement")
        self.assertEqual(result["reviewedPtsMissingFromReference"], 1)

    def test_calibration_outside_window(self):
        report, reference = inputs()
        report["calibration"].update(timestampUs=400000, nativePts=["12", 30])
        reference["frames"].append({"stream_index": 0, "pts": 12})
        self.assertEqual(check_timing(report, reference)["status"], "completeReferenceAgreement")
        reference["frames"].pop()
        self.assertEqual(check_timing(report, reference)["status"], "disagreement")

    def test_reference_count_disagreement(self):
        report, reference = inputs()
        reference["frames"].insert(1, {"stream_index": 0, "pts": 1})
        result = check_timing(report, reference)
        self.assertFalse(result["candidateCountMatchesDecodedWindow"])
        self.assertEqual(result["status"], "disagreement")

    def test_duplicate_frame(self):
        report, reference = inputs()
        reference["frames"].insert(1, reference["frames"][0])
        with self.assertRaises(ValueError):
            check_timing(report, reference)

    def test_missing_pts_not_guessed(self):
        report, reference = inputs()
        reference["frames"][0] = {"stream_index": 0, "best_effort_timestamp": 0}
        with self.assertRaises(KeyError):
            check_timing(report, reference)

    def test_mixed_stream(self):
        report, reference = inputs()
        reference["frames"][0]["stream_index"] = 1
        with self.assertRaises(ValueError):
            check_timing(report, reference)

    def test_unknown_report_native_pts(self):
        report, reference = inputs()
        report["acceptedPoints"][0]["nativePts"] = None
        with self.assertRaises(ValueError):
            check_timing(report, reference)

    def test_rounded_reference_collision(self):
        report, reference = inputs()
        reference["streams"][0]["time_base"] = "1/10000000"
        reference["frames"] = [{"stream_index": 0, "pts": t}
                               for t in (0, 1, 1000000, 2000000, 3000000)]
        report["trajectory"]["quality"] = None
        result = check_timing(report, reference)
        self.assertFalse(result["referenceWindowKeysUnique"])
        self.assertEqual(result["status"], "partialReferenceAgreement")


if __name__ == "__main__":
    unittest.main()
