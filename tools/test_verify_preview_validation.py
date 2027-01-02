"""Synthetic math fixtures only; no measured video or physical reference."""
import copy
import math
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



def report_point_geometry(report):
    calibration = report["calibration"]
    for point in report["acceptedPoints"]:
        point.update(previewSize=copy.deepcopy(calibration["previewSize"]),
                     geometry=copy.deepcopy(calibration["geometry"]))
    return report


def shape_fixture(reverse):
    report = fixture()
    trajectory = report["trajectory"]
    trajectory.update(rateStatus="mathematicalIssues",
                      debugSignedProjectedMetresPerSecond=None, debugProjectedKph=None)
    for point, (x, y) in zip(report["acceptedPoints"], [(79, 10), (69, 10), (74, 12), (59, 10)]):
        point["previewPoint"] = [158 - x if reverse else x, y]
    trajectory["quality"]["shape"] = {"maximumBacktrackMetres": 0.5,
                                      "perpendicularSpanMetres": 0.4,
                                      "fitResidualMetres": math.sqrt(0.16875)}
    return report


def grid_fixture():
    report = fixture()
    calibration = report["calibration"]
    calibration.update(pointA=[0, 0], pointB=[40, 0])
    calibration["geometry"].update(rotationDegrees=0, trackPixelAspect=[1, 1],
                                   decoderPixelAspect=[1, 1])
    for point, x in zip(report["acceptedPoints"], (0, 10, 20, 40)):
        point["previewPoint"] = [x, 0]
    trajectory = report["trajectory"]
    trajectory.update(rateStatus="ambiguousDisplacement",
                      debugSignedProjectedMetresPerSecond=None, debugProjectedKph=None)
    trajectory["quality"].update(projectedSampleStepMetres=0.05, oneBinEditScenario={
        "calibrationEdits": 24, "invalidCalibrationEdits": 12,
        "scaleFactorRange": [40 / math.sqrt(1682), 1],
        "signedEndpointMetresRange": [3114 / 1682, 82 / 40]})
    return report


def filter_fixture(xs, excluded):
    report = grid_fixture()
    report["acceptedPoints"] = [
        {"timestampUs": i * 50000, "nativePts": [str(i), 20], "previewPoint": [x, 0]}
        for i, x in enumerate(xs)]
    report["window"]["endUs"] = (len(xs) - 1) * 50000
    quality = report["trajectory"]["quality"]
    quality.pop("oneBinEditScenario")
    quality.update(acceptedCount=len(xs), candidateCount=len(xs),
                   retainedCount=len(xs) - len(excluded),
                   excludedTimesUs=[i * 50000 for i in excluded])
    return report


def zero_shape():
    return {"maximumBacktrackMetres": 0, "perpendicularSpanMetres": 0,
            "fitResidualMetres": 0}


def set_quality(report, span, gap, issues, shape):
    report["trajectory"]["quality"].update(retainedSpanSeconds=span, longestGapSeconds=gap,
                                           issues=issues, shape=shape)


def available_evidence_fixture():
    report = fixture()
    report["videoMetadata"] = {"stableTimestampMetadata": True, "likelyReencoded": False,
                               "localSourceStampPresent": True, "durationUs": 400000}
    report["window"].update(nonacceptedPointCount=0, unresolvedSampleCount=0)
    for i, point in enumerate(report["acceptedPoints"]):
        point["previewPngSha256"] = str(i) * 64
    report["calibration"].update(timestampUs=0, nativePts=["0", 1], previewPngSha256="0" * 64)
    report["recheckedUniquePreviews"] = 4
    report["scene"] = {"status": "compared", "comparedFrames": 3, "maximumChangedPatches": 0,
                       "coherentFrames": 3, "largestShiftPreviewPixels": [0, 0]}
    return report


class VerificationTests(unittest.TestCase):
    def test_geometry_evidence_distinguishes_full_partial_legacy(self):
        report = fixture()
        self.assertEqual(verify(report)["previewGeometryEvidence"], "notReported")
        report_point_geometry(report)
        self.assertEqual(verify(report)["previewGeometryEvidence"], "reportedConsistent")
        for key in ("geometry", "previewSize"):
            del report["acceptedPoints"][0][key]
        self.assertEqual(verify(report)["previewGeometryEvidence"], "partiallyReported")

    def test_conflicting_geometry_or_aspect_cannot_reproduce_rate(self):
        for field, value in (("rotationDegrees", 180), ("trackPixelAspect", [1, 1]),
                             ("decoderPixelAspect", None), ("kind", "androidDecodedLumaV1")):
            report = report_point_geometry(fixture())
            report["acceptedPoints"][1]["geometry"][field] = value
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, "geometry disagrees"):
                verify(report)

    def test_reported_decoder_range_is_part_of_compatible_geometry(self):
        report = fixture()
        report["calibration"]["geometry"]["decoderColorRange"] = "limited"
        report_point_geometry(report)
        self.assertEqual(verify(report)["previewGeometryEvidence"], "reportedConsistent")
        del report["acceptedPoints"][1]["geometry"]["decoderColorRange"]
        with self.assertRaisesRegex(ValueError, "geometry disagrees"):
            verify(report)
        report["acceptedPoints"][1]["geometry"]["decoderColorRange"] = "full"
        with self.assertRaisesRegex(ValueError, "Invalid iOS decoder color range"):
            verify(report)

    def test_renderer_evidence_must_agree_across_frames(self):
        report = fixture()
        geometry = report["calibration"]["geometry"]
        geometry.update(kind="androidDecodedLumaV1", decoderColorRange="unknown",
                        rendererColor={"matrix": "bt601", "matrixSource": "fallback", "range": "limited"})
        report_point_geometry(report)
        self.assertEqual(verify(report)["previewGeometryEvidence"], "reportedConsistent")
        color = report["acceptedPoints"][1]["geometry"]["rendererColor"]
        color.update(matrix="bt709", matrixSource="reported")
        with self.assertRaisesRegex(ValueError, "geometry disagrees"):
            verify(report)
        color["matrixSource"] = "fallback"
        with self.assertRaisesRegex(ValueError, "Invalid renderer fallback"):
            verify(report)

    def test_explicit_null_and_incomplete_evidence_are_not_legacy(self):
        for field, value in (("geometry", None), ("previewSize", [99, 100])):
            report = report_point_geometry(fixture())
            report["acceptedPoints"][1][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                verify(report)
        report = report_point_geometry(fixture())
        del report["acceptedPoints"][1]["geometry"]
        with self.assertRaisesRegex(ValueError, "Incomplete preview geometry"):
            verify(report)

    def test_withheld_unmapped_preserves_reported_null(self):
        report = fixture()
        report["calibration"]["geometry"] = None
        report_point_geometry(report)
        report["trajectory"].update(rateStatus="unsupportedGeometry",
                                    debugSignedProjectedMetresPerSecond=None, debugProjectedKph=None)
        self.assertEqual(verify(report)["previewGeometryEvidence"], "reportedUnmapped")

    def test_aspect_equivalent_ratios_are_compatible(self):
        report = report_point_geometry(fixture())
        report["acceptedPoints"][2]["geometry"]["trackPixelAspect"] = [4, 2]
        self.assertEqual(verify(report)["previewGeometryEvidence"], "reportedConsistent")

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
        report["trajectory"]["quality"]["shape"] = {
            "maximumBacktrackMetres": 0, "perpendicularSpanMetres": 1.2, "fitResidualMetres": 0}
        result = verify(report)
        self.assertAlmostEqual(result["projectedKph"], 28.8)
        self.assertAlmostEqual(result["retainedShape"]["perpendicularSpanMetres"], 1.2)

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
        self.assertEqual(verify(report), {"status": "withheld", "rateStatus": "sceneUnverified",
                                          "previewGeometryEvidence": "notReported"})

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

    def test_available_retained_shape_reproduction(self):
        report = fixture()
        shape = {"maximumBacktrackMetres": 0, "perpendicularSpanMetres": 0,
                 "fitResidualMetres": 0}
        report["trajectory"]["quality"]["shape"] = shape
        self.assertEqual(verify(report)["retainedShape"], shape)
        shape["fitResidualMetres"] = 0.25
        with self.assertRaisesRegex(ValueError, "fitResidualMetres"):
            verify(report)

    def test_withheld_shape_negative_and_positive_directions(self):
        for reverse in (False, True):
            report = shape_fixture(reverse)
            result = verify(report)
            self.assertEqual(result["status"], "withheld")
            shape = result["retainedShape"]
            self.assertAlmostEqual(shape["maximumBacktrackMetres"], 0.5)
            self.assertAlmostEqual(shape["perpendicularSpanMetres"], 0.4)
            self.assertAlmostEqual(shape["fitResidualMetres"], math.sqrt(0.16875))

    def test_shape_uses_declared_retained_subset(self):
        report = shape_fixture(False)
        report["trajectory"]["quality"].update(
            retainedCount=3, excludedTimesUs=[200000],
            shape={"maximumBacktrackMetres": 0, "perpendicularSpanMetres": 0,
                   "fitResidualMetres": 0})
        # The remaining points have positions 0, 1, 2 at 0, .1, .3 s;
        # use a linear last point to isolate the excluded outlier.
        report["acceptedPoints"][-1]["previewPoint"] = [49, 10]
        self.assertEqual(verify(report)["retainedShape"],
                         {"maximumBacktrackMetres": 0, "perpendicularSpanMetres": 0,
                          "fitResidualMetres": 0})

    def test_shape_null_requires_fewer_than_two_retained_points(self):
        report = shape_fixture(False)
        quality = report["trajectory"]["quality"]
        quality["shape"] = None
        with self.assertRaisesRegex(ValueError, "shape"):
            verify(report)
        quality.update(retainedCount=1, excludedTimesUs=[0, 100000, 200000])
        self.assertIsNone(verify(report)["retainedShape"])
        quality["shape"] = {"maximumBacktrackMetres": 0}
        with self.assertRaisesRegex(ValueError, "shape"):
            verify(report)

    def test_shape_rejects_malformed_or_contradictory_components(self):
        for field, value in (("maximumBacktrackMetres", -0.5),
                             ("perpendicularSpanMetres", 0.6), ("fitResidualMetres", True)):
            report = shape_fixture(False)
            report["trajectory"]["quality"]["shape"][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                verify(report)

    def test_grid_scenario_at_raster_edges_and_calibration_threshold(self):
        report = grid_fixture()
        result = verify(report)
        self.assertEqual(result["status"], "withheld")
        self.assertEqual(result["projectedSampleStepMetres"], 0.05)
        expected = report["trajectory"]["quality"]["oneBinEditScenario"]
        scenario = result["oneBinEditScenario"]
        self.assertEqual(scenario["calibrationEdits"], 24)
        self.assertEqual(scenario["invalidCalibrationEdits"], 12)
        for field in ("scaleFactorRange", "signedEndpointMetresRange"):
            for actual, value in zip(scenario[field], expected[field]):
                self.assertAlmostEqual(actual, value)

    def test_grid_scenario_with_excluded_boundary_has_no_endpoint_range(self):
        report = filter_fixture([80, 10, 20, 30, 40, 50, 60], [0])
        quality = report["trajectory"]["quality"]
        quality["oneBinEditScenario"] = grid_fixture()["trajectory"]["quality"]["oneBinEditScenario"]
        quality["oneBinEditScenario"]["signedEndpointMetresRange"] = None
        result = verify(report)
        self.assertIsNone(result["oneBinEditScenario"]["signedEndpointMetresRange"])

    def test_grid_scenario_rejects_wrong_counts_range_and_sample_step(self):
        for change in ({"calibrationEdits": 25}, {"invalidCalibrationEdits": 0},
                       {"scaleFactorRange": [0.9, 1]}, {"signedEndpointMetresRange": None}):
            report = grid_fixture()
            report["trajectory"]["quality"]["oneBinEditScenario"].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                verify(report)
        report = grid_fixture()
        report["trajectory"]["quality"]["projectedSampleStepMetres"] = 0.06
        with self.assertRaisesRegex(ValueError, "projectedSampleStepMetres"):
            verify(report)

    def test_sample_step_respects_cropped_decimated_non_square_axis(self):
        report = fixture()
        calibration = report["calibration"]
        calibration.update(previewSize=[640, 320], pointA=[0, 0], pointB=[10, 10])
        calibration["geometry"].update(kind="androidDecodedLumaV1", decodedSize=[1500, 800],
                                       cropLTWH=[10, 20, 1280, 640], sampleSize=[640, 320],
                                       rotationDegrees=0)
        for i, point in enumerate(report["acceptedPoints"]):
            point["previewPoint"] = [i * 5, 0]
        report["trajectory"].update(debugSignedProjectedMetresPerSecond=8, debugProjectedKph=28.8)
        report["trajectory"]["quality"]["projectedSampleStepMetres"] = 0.2
        self.assertAlmostEqual(verify(report)["projectedSampleStepMetres"], 0.2)

    def test_filter_reproduces_even_and_odd_long_baseline_exclusions(self):
        for xs, excluded in (([0, 10, 20, 30, 40, 90], [5]),
                             ([0, 10, 20, 80, 40, 50, 60], [3])):
            with self.subTest(xs=xs):
                result = verify(filter_fixture(xs, excluded))
                self.assertEqual(result["retainedFilter"]["excludedTimesUs"],
                                 [i * 50000 for i in excluded])
                self.assertEqual(result["status"], "withheld")

    def test_filter_floor_boundary_and_mad_scaling(self):
        for xs, excluded in (([0, 10, 20, 32, 40, 50, 60], []),
                             ([0, 10, 20, 33, 40, 50, 60], [3]),
                             ([0, 13, 17, 38, 40, 53, 57, 78], [])):
            with self.subTest(xs=xs):
                result = verify(filter_fixture(xs, excluded))
                self.assertEqual(result["retainedFilter"]["excludedTimesUs"],
                                 [i * 50000 for i in excluded])

    def test_filter_threshold_disagreement_is_explicit_not_exact_agreement(self):
        report = filter_fixture([0, 10, 20, 32, 40, 50, 60], [3])
        evidence = verify(report)["retainedFilter"]
        self.assertEqual(evidence["status"], "boundarySensitiveDisagreement")
        self.assertEqual(evidence["excludedTimesUs"], [])
        self.assertEqual(evidence["boundarySensitiveTimesUs"], [150000])

    def test_filter_rejects_consistent_counts_with_wrong_membership(self):
        for xs, excluded in (([0, 10, 20, 30], [1]),
                             ([0, 10, 20, 80, 40, 50, 60], [4]),
                             ([0, 10, 20, 80, 40, 50, 60], [])):
            with self.subTest(xs=xs, excluded=excluded), self.assertRaisesRegex(ValueError, "filter"):
                verify(filter_fixture(xs, excluded))

    def test_mathematically_matching_available_rate_cannot_hide_filter_exclusion(self):
        report = filter_fixture([0, 10, 20, 80, 40, 50, 60], [])
        trajectory = report["trajectory"]
        points = report["acceptedPoints"]
        rate = float(slope([native_time(p) for p in points], project(report["calibration"], points)))
        trajectory.update(rateStatus="available", debugSignedProjectedMetresPerSecond=rate,
                          debugProjectedKph=abs(rate) * 3.6)
        with self.assertRaisesRegex(ValueError, "filter"):
            verify(report)

    def test_quality_issues_reproduce_exact_time_boundaries(self):
        report = filter_fixture([0, 10, 20, 30], [])
        set_quality(report, 0.03, 0.01, [], zero_shape())
        for i, point in enumerate(report["acceptedPoints"]):
            point.update(timestampUs=i * 10000, nativePts=[str(i), 100])
        report["window"]["endUs"] = 30000
        self.assertEqual(verify(report)["qualityIssues"]["issues"], [])
        point = report["acceptedPoints"][-1]
        point.update(timestampUs=30000, nativePts=["299999", 10000000])
        report["trajectory"]["quality"].update(retainedSpanSeconds=0.0299999, issues=["tooShort"])
        # Tiny retiming makes a small nonzero fit residual, so supply precise shape.
        report["trajectory"]["quality"]["shape"]["fitResidualMetres"] = 1.3693105016903124e-06
        self.assertEqual(verify(report)["qualityIssues"]["issues"], ["tooShort"])

    def test_quality_issues_reproduce_geometry(self):
        report = shape_fixture(False)
        report["acceptedPoints"][2]["previewPoint"] = [74, 13]
        quality = report["trajectory"]["quality"]
        quality["projectedSampleStepMetres"] = 0.1
        quality["shape"]["perpendicularSpanMetres"] = 0.6
        issues = ["directionReversal", "sidewaysDeviation", "highFitResidual"]
        set_quality(report, 0.3, 0.1, issues, quality["shape"])
        self.assertEqual(verify(report)["qualityIssues"]["issues"], issues)
        quality["issues"] = ["directionReversal", "highFitResidual"]
        with self.assertRaisesRegex(ValueError, "quality issues"):
            verify(report)

    def test_quality_issues_low_count_short_span_and_displacement(self):
        report = filter_fixture([0, 1], [])
        point = report["acceptedPoints"][-1]
        point.update(timestampUs=10000, nativePts=["1", 100])
        report["window"]["endUs"] = 10000
        issues = ["tooFewRetained", "tooShort", "insufficientDisplacement"]
        set_quality(report, 0.01, 0.01, issues, zero_shape())
        self.assertEqual(verify(report)["qualityIssues"]["issues"], issues)

    def test_quality_issues_boundary_rejected_and_long_gap(self):
        report = filter_fixture([80, 10, 20, 30, 40, 50, 60], [0])
        set_quality(report, 0.25, 0.05, ["boundaryRejected"], zero_shape())
        self.assertEqual(verify(report)["qualityIssues"]["issues"], ["boundaryRejected"])
        report = filter_fixture([0, 10, 20, 30], [])
        for i, point in enumerate(report["acceptedPoints"]):
            point.update(timestampUs=i * 110000, nativePts=[str(i * 11), 100])
        report["window"]["endUs"] = 330000
        set_quality(report, 0.33, 0.11, ["longGap"], zero_shape())
        self.assertEqual(verify(report)["qualityIssues"]["issues"], ["longGap"])

    def test_quality_issues_reject_unknown_duplicate_and_missing_flags(self):
        for flags in ([], ["longGap", "longGap"], ["invented"]):
            report = filter_fixture([0, 1], [])
            set_quality(report, 0.05, 0.05, flags, zero_shape())
            with self.subTest(flags=flags), self.assertRaisesRegex(ValueError, "quality issues"):
                verify(report)

    def test_quality_near_boundary_disagreement_is_not_exact(self):
        report = shape_fixture(False)
        quality = report["trajectory"]["quality"]
        quality["projectedSampleStepMetres"] = 0.1
        set_quality(report, 0.3, 0.1, ["directionReversal", "sidewaysDeviation", "highFitResidual"],
                    quality["shape"])
        result = verify(report)["qualityIssues"]
        self.assertEqual(result["status"], "boundarySensitiveDisagreement")
        self.assertEqual(result["boundarySensitiveIssues"], ["sidewaysDeviation"])

    def test_available_rate_with_missing_quality_veto_is_rejected(self):
        report = filter_fixture([0, 10], [])
        trajectory = report["trajectory"]
        trajectory.update(rateStatus="available", debugSignedProjectedMetresPerSecond=10,
                          debugProjectedKph=36)
        set_quality(report, 0.05, 0.05, [], zero_shape())
        with self.assertRaisesRegex(ValueError, "quality issues"):
            verify(report)

    def test_available_report_checks_reported_gates_without_claiming_validation(self):
        result = verify(available_evidence_fixture())
        gates = result["availableReportGates"]
        self.assertEqual(gates["timingMetadata"], "reportedConsistent")
        self.assertEqual(gates["reviewCounts"], "reportedConsistent")
        self.assertEqual(gates["recheckedIdentities"], "reportedConsistent")
        self.assertEqual(gates["sceneSummary"], "reportedConsistent")
        self.assertEqual(gates["directionScenario"], "notReported")

    def test_available_report_rejects_conflicting_metadata_and_counts(self):
        for group, key, value in (("videoMetadata", "stableTimestampMetadata", False),
                                  ("videoMetadata", "likelyReencoded", True),
                                  ("videoMetadata", "localSourceStampPresent", False),
                                  ("videoMetadata", "durationUs", 300000),
                                  ("window", "nonacceptedPointCount", 1),
                                  ("window", "unresolvedSampleCount", True)):
            report = available_evidence_fixture()
            report[group][key] = value
            with self.subTest(key=key), self.assertRaises(ValueError):
                verify(report)

    def test_available_report_rejects_scene_and_recheck_contradictions(self):
        for key, value in (("status", "insufficientTexture"), ("comparedFrames", 4),
                           ("coherentFrames", 2), ("maximumChangedPatches", 1),
                           ("largestShiftPreviewPixels", [False, 0]), ("largestShiftPreviewPixels", [0, 1])):
            report = available_evidence_fixture()
            report["scene"][key] = value
            with self.subTest(key=key, value=value), self.assertRaises(ValueError):
                verify(report)
        report = available_evidence_fixture()
        report["recheckedUniquePreviews"] = 5
        with self.assertRaises(ValueError):
            verify(report)

    def test_available_report_rejects_identity_conflict_at_calibration_timestamp(self):
        report = available_evidence_fixture()
        report["calibration"]["previewPngSha256"] = "a" * 64
        with self.assertRaises(ValueError):
            verify(report)
        report = available_evidence_fixture()
        report["calibration"].update(timestampUs=350000, nativePts=["7", 20])
        report["recheckedUniquePreviews"] = 5
        report["scene"].update(comparedFrames=4, coherentFrames=4)
        self.assertEqual(verify(report)["availableReportGates"]["recheckedIdentities"], "reportedConsistent")

    def test_scene_provenance_checks_first_comparison(self):
        for calibration_key, first in ((0, 100000), (100000, 0), (350000, 0)):
            report = available_evidence_fixture()
            calibration = report["calibration"]
            digest = {0: "0", 100000: "1", 350000: "a"}[calibration_key]
            calibration.update(timestampUs=calibration_key, nativePts=[str(calibration_key), 1000000],
                               previewPngSha256=digest * 64)
            count = 4 if calibration_key == 350000 else 3
            report["recheckedUniquePreviews"] = count + 1
            report["scene"].update(comparedFrames=count, coherentFrames=count,
                                   referencePatchCount=16, worstTimeUs=None, largestShiftTimeUs=first)
            gates = verify(report)["availableReportGates"]
            self.assertEqual(gates["sceneProvenance"], "reportedConsistent")

    def test_scene_provenance_rejects_impossible_fields(self):
        for field, value in (("referencePatchCount", 5), ("referencePatchCount", 17),
                             ("referencePatchCount", True), ("worstTimeUs", 100000),
                             ("largestShiftTimeUs", 0), ("largestShiftTimeUs", 200000),
                             ("largestShiftTimeUs", None)):
            report = available_evidence_fixture()
            report["scene"].update(referencePatchCount=16, worstTimeUs=None, largestShiftTimeUs=100000)
            report["scene"][field] = value
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                verify(report)

    def test_scene_provenance_rejects_partial_fields(self):
        report = available_evidence_fixture()
        report["scene"]["referencePatchCount"] = 16
        with self.assertRaisesRegex(ValueError, "Incomplete scene provenance"):
            verify(report)

    def test_scene_provenance_legacy_is_explicitly_unchecked(self):
        self.assertEqual(verify(available_evidence_fixture())["availableReportGates"]
                         ["sceneProvenance"], "notReported")

    def test_scene_search_capacity_rejects_impossible_coherent_votes(self):
        report = available_evidence_fixture()
        calibration = report["calibration"]
        calibration.update(previewSize=[32, 64], pointA=[0, 0], pointB=[20, 0])
        calibration["geometry"].update(decodedSize=[32, 64], cropLTWH=[0, 0, 32, 64],
                                       sampleSize=[32, 64], rotationDegrees=0,
                                       trackPixelAspect=[1, 1], decoderPixelAspect=[1, 1])
        for point, x in zip(report["acceptedPoints"], (0, 10, 20, 30)):
            point["previewPoint"] = [x, 0]
        report["scene"].update(referencePatchCount=12, worstTimeUs=None, largestShiftTimeUs=100000)
        self.assertEqual(verify(report)["availableReportGates"]["sceneProvenance"], "reportedConsistent")
        report["scene"]["referencePatchCount"] = 13
        with self.assertRaisesRegex(ValueError, "Scene search capacity"):
            verify(report)

    def test_available_rate_rejects_direction_scenario_with_invalid_edits(self):
        report = grid_fixture()
        points = report["acceptedPoints"]
        rate = float(slope([native_time(p) for p in points], project(report["calibration"], points)))
        report["trajectory"].update(rateStatus="available", debugSignedProjectedMetresPerSecond=rate,
                                    debugProjectedKph=abs(rate) * 3.6)
        with self.assertRaisesRegex(ValueError, "direction"):
            verify(report)

    def test_available_rate_checks_positive_and_negative_resolved_direction(self):
        for reverse in (False, True):
            report = grid_fixture()
            report["calibration"]["pointB"] = [60, 0]
            trajectory = report["trajectory"]
            rate = (-1 if reverse else 1) * 20 / 3
            trajectory.update(rateStatus="available", debugSignedProjectedMetresPerSecond=rate,
                              debugProjectedKph=abs(rate) * 3.6)
            for i, point in enumerate(report["acceptedPoints"]):
                point["previewPoint"] = [60 - 20 * i if reverse else 20 * i, 0]
            endpoint_range = [2 * (58 * 61 - 1) / 3722, 2 * 61 / 58]
            quality = trajectory["quality"]
            quality.update(projectedSampleStepMetres=1 / 30, oneBinEditScenario={
                "calibrationEdits": 24, "invalidCalibrationEdits": 0,
                "scaleFactorRange": [60 / math.sqrt(3722), 60 / 58],
                "signedEndpointMetresRange": [-v for v in endpoint_range[::-1]] if reverse else endpoint_range})
            self.assertEqual(verify(report)["availableReportGates"]["directionScenario"], "reportedConsistent")

    def test_outside_preview(self):
        report = fixture()
        report["acceptedPoints"][1]["previewPoint"] = [-0.1, 10]
        with self.assertRaises(ValueError):
            verify(report)


if __name__ == "__main__":
    unittest.main()
