"""Synthetic math fixtures only; no measured video or physical reference."""
import unittest

from verify_preview_validation import native_time, project, slope, verify


def fixture() -> dict:
    # A rotated, non-square sample grid. The mapped Y axis travels 30 pixels
    # along a 20-pixel calibration axis (2 m) over 0.3 s.
    pts = [{"timestampUs": i * 100000, "nativePts": [str(i * 3), 30],
            "previewPoint": [79 - i * 10, 10]} for i in range(4)]
    geometry = {"kind": "iosDecodedLumaV1", "decodedSize": [100, 100],
                "cropLTWH": [0, 0, 100, 100], "sampleSize": [100, 100],
                "rotationDegrees": 90, "trackPixelAspect": [2, 1],
                "decoderPixelAspect": [2, 1]}
    return {"schemaVersion": 1, "reportType": "debugPreviewValidation",
            "experimental": True, "physicalValidation": False,
            "calibration": {"geometry": geometry, "previewSize": [100, 100],
                            "pointA": [79, 10], "pointB": [59, 10], "knownDistanceMetres": 2},
            "acceptedPoints": pts, "window": {"startUs": 0, "endUs": 300000},
            "trajectory": {"preparationStatus": "prepared", "rateStatus": "available",
                           "debugSignedProjectedMetresPerSecond": 10, "debugProjectedKph": 36,
                           "quality": {"acceptedCount": 4, "candidateCount": 4, "retainedCount": 4,
                                       "excludedTimesUs": [], "issues": []}}}


class VerificationTests(unittest.TestCase):
    def test_rotated_grid(self):
        self.assertEqual(verify(fixture())["projectedKph"], 36)

    def test_cropped_decimation_and_aspect(self):
        report = fixture()
        calibration = report["calibration"]
        calibration.update(previewSize=[640, 320], pointA=[0, 0], pointB=[10, 10])
        calibration["geometry"].update(kind="androidDecodedLumaV1", decodedSize=[1500, 800],
                                       cropLTWH=[10, 20, 1280, 640], sampleSize=[640, 320],
                                       rotationDegrees=0)
        for i, point in enumerate(report["acceptedPoints"]):
            point["previewPoint"] = [i * 5, 0]
        # Calibration axis (40,20); each frame advances (20,0).
        # 0.8 m per 0.1 s, hence 8 m/s.
        report["trajectory"].update(debugSignedProjectedMetresPerSecond=8, debugProjectedKph=28.8)
        self.assertAlmostEqual(verify(report)["projectedKph"], 28.8)

    def test_large_pts(self):
        report = fixture()
        origin = 9000000000000000
        for point in report["acceptedPoints"]:
            point["timestampUs"] += origin
            point["nativePts"] = [str(point["timestampUs"]), 1000000]
        report["window"] = {"startUs": origin, "endUs": origin + 300000}
        report["trajectory"]["quality"].update(retainedSpanSeconds=0.3, longestGapSeconds=0.1)
        result = verify(report)
        self.assertEqual(result["signedMetresPerSecond"], 10)
        self.assertEqual(result["retainedTiming"]["longestGapSeconds"], 0.1)

    def test_mismatch(self):
        report = fixture()
        report["trajectory"]["debugProjectedKph"] = 40
        with self.assertRaises(ValueError):
            verify(report)

    def test_invalid_pts(self):
        report = fixture()
        report["acceptedPoints"][1]["nativePts"][0] = "4"
        with self.assertRaises(ValueError):
            verify(report)

    def test_conflicting_aspect(self):
        report = fixture()
        report["calibration"]["geometry"]["decoderPixelAspect"] = [1, 1]
        with self.assertRaises(ValueError):
            verify(report)

    def test_withheld(self):
        report = fixture()
        report["trajectory"].update(rateStatus="sceneUnverified",
                                    debugSignedProjectedMetresPerSecond=None, debugProjectedKph=None)
        self.assertEqual(verify(report), {"status": "withheld", "rateStatus": "sceneUnverified"})

    def test_inconsistent_withheld(self):
        report = fixture()
        report["trajectory"]["rateStatus"] = "sceneUnverified"
        with self.assertRaises(ValueError):
            verify(report)

    def test_available_rate_checks_reported_retained_timing(self):
        report = fixture()
        quality = report["trajectory"]["quality"]
        quality.update(retainedSpanSeconds=0.3, longestGapSeconds=0.1)
        self.assertEqual(verify(report)["retainedTiming"],
                         {"retainedSpanSeconds": 0.3, "longestGapSeconds": 0.1})
        for field in ("retainedSpanSeconds", "longestGapSeconds"):
            with self.subTest(field=field):
                previous = quality[field]
                quality[field] = previous + 0.01
                with self.assertRaisesRegex(ValueError, field):
                    verify(report)
                quality[field] = previous

    def test_withheld_rate_checks_actual_retained_subset_without_promoting(self):
        report = fixture()
        trajectory = report["trajectory"]
        trajectory.update(rateStatus="incompleteReview",
                          debugSignedProjectedMetresPerSecond=None, debugProjectedKph=None)
        trajectory["quality"].update(retainedCount=3, excludedTimesUs=[100000],
                                     retainedSpanSeconds=0.3, longestGapSeconds=0.2)
        result = verify(report)
        self.assertEqual(result["status"], "withheld")
        self.assertEqual(result["retainedTiming"]["longestGapSeconds"], 0.2)
        trajectory["quality"]["longestGapSeconds"] = 0.1
        with self.assertRaisesRegex(ValueError, "longestGapSeconds"):
            verify(report)

    def test_retained_timing_rejects_missing_or_contradictory_evidence(self):
        for change in ({"retainedSpanSeconds": None}, {"retainedCount": 3},
                       {"excludedTimesUs": [100000, 100000]},
                       {"excludedTimesUs": [900000]}, {"longestGapSeconds": True}):
            report = fixture()
            trajectory = report["trajectory"]
            trajectory.update(rateStatus="incompleteReview",
                              debugSignedProjectedMetresPerSecond=None, debugProjectedKph=None)
            trajectory["quality"].update(retainedSpanSeconds=0.3, longestGapSeconds=0.1)
            trajectory["quality"].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                verify(report)

    def test_single_retained_sample_has_zero_span_and_gap(self):
        report = fixture()
        trajectory = report["trajectory"]
        trajectory.update(rateStatus="mathematicalIssues",
                          debugSignedProjectedMetresPerSecond=None, debugProjectedKph=None)
        quality = trajectory["quality"]
        quality.update(retainedCount=1, excludedTimesUs=[0, 100000, 200000],
                       retainedSpanSeconds=0, longestGapSeconds=0)
        self.assertEqual(verify(report)["retainedTiming"],
                         {"retainedSpanSeconds": 0, "longestGapSeconds": 0})
        del quality["longestGapSeconds"]
        with self.assertRaisesRegex(ValueError, "Incomplete retained timing summary"):
            verify(report)

    def test_available_rate_rejects_distinct_pts_with_duplicate_rounded_keys(self):
        report = fixture()
        report["acceptedPoints"].insert(1, {"timestampUs": 0, "nativePts": ["1", 10000000],
                                            "previewPoint": [79, 10]})
        report["trajectory"]["quality"].update(acceptedCount=5, candidateCount=5, retainedCount=5)
        points = report["acceptedPoints"]
        rate = float(slope([native_time(p) for p in points], project(report["calibration"], points)))
        report["trajectory"].update(debugSignedProjectedMetresPerSecond=rate,
                                    debugProjectedKph=abs(rate) * 3.6)
        with self.assertRaisesRegex(ValueError, "rounded"):
            verify(report)

    def test_available_rate_rejects_noninteger_count_and_window(self):
        report = fixture()
        report["trajectory"]["quality"]["acceptedCount"] = 4.0
        with self.assertRaises(ValueError):
            verify(report)
        report = fixture()
        report["window"]["startUs"] = False
        with self.assertRaises(ValueError):
            verify(report)

    def test_outside_preview(self):
        report = fixture()
        report["acceptedPoints"][1]["previewPoint"] = [-0.1, 10]
        with self.assertRaises(ValueError):
            verify(report)


if __name__ == "__main__":
    unittest.main()
