"""Synthetic math fixtures only; no measured video or physical reference."""
import unittest

from verify_preview_validation import verify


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
        self.assertEqual(verify(report)["signedMetresPerSecond"], 10)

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

    def test_outside_preview(self):
        report = fixture()
        report["acceptedPoints"][1]["previewPoint"] = [-0.1, 10]
        with self.assertRaises(ValueError):
            verify(report)


if __name__ == "__main__":
    unittest.main()
