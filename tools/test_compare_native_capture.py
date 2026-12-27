import copy
import unittest

from compare_native_capture import compare


def reference():
    return {"streams": [{"index": 0, "time_base": "1/12000000", "width": 640,
                         "height": 480, "duration_ts": 300000}],
            "frames": [{"stream_index": 0, "pts": pts} for pts in (0, 100000, 200000)]}


def ios_report():
    return {"schemaVersion": 1, "reportType": "debugNativeCapture", "experimental": True,
            "physicalValidation": False, "platform": "ios", "androidCaptureResults": None,
            "container": {"width": 640, "height": 480, "durationUs": "25000"},
            "iosCaptureEvidence": {"source": "avFoundationDeliveredSamplePts",
                                   "nativeContractVersion": 1,
                                   "encoded": {"sampleCount": "3", "width": 640, "height": 480,
                                               "firstPts": ["0", 120], "lastPts": ["2", 120],
                                               "duration": ["3", 120]}}}


def android_report(**overrides):
    report = ios_report()
    evidence = {"source": "camera2CaptureResult", "resultCount": "3",
                "validTimestampCount": "2", "frameDiscontinuities": "0",
                "nonIncreasingTimestamps": "0", "failedCaptures": "0",
                "lostBuffers": "0", "abortedSequences": "0", "adjacentIntervals": "0",
                "minimumIntervalNs": None, "maximumIntervalNs": None, "continuousElapsedNs": None}
    evidence.update(overrides)
    report.update(platform="android", iosCaptureEvidence=None, androidCaptureResults=evidence)
    return report


def continuous_report(**overrides):
    evidence = dict(validTimestampCount="3", adjacentIntervals="2",
                    minimumIntervalNs="8333333", maximumIntervalNs="8333334",
                    continuousElapsedNs="16666667")
    evidence.update(overrides)
    return android_report(**evidence)


class NativeCaptureComparisonTest(unittest.TestCase):
    def test_agreement_across_timebases(self):
        result = compare(ios_report(), reference())
        self.assertEqual(result["status"], "encodedSummaryAgreement")
        self.assertTrue(all(result["encodedMatchesDecodedReference"].values()))
        self.assertIs(result["physicalValidation"], False)

    def test_count_and_size_disagreement(self):
        probe = reference()
        probe["frames"].insert(1, {"stream_index": 0, "pts": 50000})
        probe["streams"][0]["width"] = 320
        result = compare(ios_report(), probe)
        self.assertEqual(result["status"], "encodedSummaryDisagreement")
        self.assertFalse(result["encodedMatchesDecodedReference"]["sampleCount"])
        self.assertFalse(result["encodedMatchesDecodedReference"]["dimensions"])

    def test_exact_endpoint_and_duration_disagreement(self):
        probe = reference()
        probe["frames"][-1]["pts"] += 1
        probe["streams"][0]["duration_ts"] += 1
        result = compare(ios_report(), probe)
        self.assertEqual(result["status"], "encodedSummaryDisagreement")
        self.assertFalse(result["encodedMatchesDecodedReference"]["lastPts"])
        self.assertFalse(result["encodedMatchesDecodedReference"]["duration"])

    def test_missing_duration_is_partial_unless_other_field_disagrees(self):
        probe = reference()
        del probe["streams"][0]["duration_ts"]
        result = compare(ios_report(), probe)
        self.assertEqual(result["status"], "encodedSummaryPartial")
        self.assertIsNone(result["encodedMatchesDecodedReference"]["duration"])
        probe["frames"][0]["pts"] = 1
        self.assertEqual(compare(ios_report(), probe)["status"], "encodedSummaryDisagreement")

    def test_android_count_is_descriptive_even_if_equal(self):
        report = android_report()
        result = compare(report, reference())
        self.assertEqual(result["status"], "resultMetadataComparisonOnly")
        self.assertEqual(result["resultCountMinusDecodedCount"], "0")
        self.assertIs(result["physicalValidation"], False)
        report["androidCaptureResults"]["resultCount"] = "4"
        self.assertEqual(compare(report, reference())["resultCountMinusDecodedCount"], "1")

    def test_large_android_counts_stay_exact(self):
        report = android_report(resultCount=str(2**63 - 1))
        result = compare(report, reference())
        self.assertEqual(result["resultCountMinusDecodedCount"], str(2**63 - 4))

    def test_continuous_result_and_decoded_spans_are_distinct(self):
        result = compare(continuous_report(), reference())
        self.assertEqual(result["status"], "resultMetadataComparisonOnly")
        self.assertEqual(result["reportedResultIntervalsNs"]["continuousElapsedNs"], "16666667")
        self.assertEqual(result["decodedPtsCadence"], {
            "adjacentIntervals": 2, "minimumIntervalSeconds": ["1", "120"],
            "maximumIntervalSeconds": ["1", "120"], "elapsedSeconds": ["1", "60"]})

    def test_faulted_report_keeps_partial_extrema_but_no_continuous_span(self):
        report = continuous_report(lostBuffers="1", continuousElapsedNs=None)
        result = compare(report, reference())
        self.assertEqual(result["reportedResultCounts"]["lostBuffers"], "1")
        self.assertEqual(result["reportedResultIntervalsNs"]["minimumIntervalNs"], "8333333")
        self.assertIsNone(result["reportedResultIntervalsNs"]["continuousElapsedNs"])
        self.assertEqual(result["status"], "resultMetadataComparisonOnly")

    def test_variable_decoded_gap_is_exact(self):
        probe = reference()
        probe["frames"][1]["pts"] += 1
        result = compare(android_report(), probe)["decodedPtsCadence"]
        self.assertEqual(result["minimumIntervalSeconds"], ["33333", "4000000"])
        self.assertEqual(result["maximumIntervalSeconds"], ["100001", "12000000"])
        self.assertEqual(result["elapsedSeconds"], ["1", "60"])

    def test_single_decoded_sample_does_not_imply_cadence(self):
        probe = reference()
        probe["frames"] = probe["frames"][:1]
        result = compare(android_report(), probe)["decodedPtsCadence"]
        self.assertEqual(result, {"adjacentIntervals": 0, "minimumIntervalSeconds": None,
                                  "maximumIntervalSeconds": None, "elapsedSeconds": None})

    def test_invalid_counts_and_intervals(self):
        cases = (dict(validTimestampCount="4"), dict(frameDiscontinuities="4"),
                 dict(adjacentIntervals="2"), dict(nonIncreasingTimestamps="2"),
                 dict(adjacentIntervals="1"), dict(minimumIntervalNs="1"),
                 dict(adjacentIntervals="1", minimumIntervalNs="2", maximumIntervalNs="3"),
                 dict(adjacentIntervals="1", minimumIntervalNs="3", maximumIntervalNs="2"),
                 dict(adjacentIntervals="1", minimumIntervalNs="0", maximumIntervalNs="0"),
                 dict(continuousElapsedNs="1"), dict(failedCaptures=True))
        for override in cases:
            with self.subTest(override=override), self.assertRaises(ValueError):
                compare(android_report(**override), reference())

    def test_invalid_continuity_and_impossible_extrema(self):
        cases = (dict(continuousElapsedNs=None), dict(lostBuffers="1"),
                 dict(continuousElapsedNs="16666666"), dict(continuousElapsedNs="16666668"))
        for override in cases:
            with self.subTest(override=override), self.assertRaises(ValueError):
                compare(continuous_report(**override), reference())

    def test_missing_interval_is_not_absence(self):
        report = android_report()
        del report["androidCaptureResults"]["continuousElapsedNs"]
        with self.assertRaises(KeyError):
            compare(report, reference())

    def test_large_integer_extrema_check(self):
        max_ns = 2**63 - 1
        report = continuous_report(minimumIntervalNs="1", maximumIntervalNs=str(max_ns - 1),
                                   continuousElapsedNs=str(max_ns))
        self.assertEqual(compare(report, reference())["reportedResultIntervalsNs"]["continuousElapsedNs"],
                         str(max_ns))
        report["androidCaptureResults"]["maximumIntervalNs"] = str(max_ns)
        with self.assertRaises(ValueError):
            compare(report, reference())

    def test_absent_evidence(self):
        report = ios_report()
        report["iosCaptureEvidence"] = None
        self.assertEqual(compare(report, reference())["status"], "captureEvidenceUnavailable")

    def test_invalid_envelopes(self):
        for field, value in (("schemaVersion", True), ("physicalValidation", True),
                             ("androidCaptureResults", {}), ("platform", "other")):
            with self.subTest(field=field):
                report = ios_report()
                report[field] = value
                with self.assertRaises(ValueError):
                    compare(report, reference())

    def test_invalid_encoded_summary(self):
        for field, value in (("sampleCount", "0"), ("width", 320), ("firstPts", ["1", 120]),
                             ("lastPts", ["3", 120]), ("duration", ["4", 120]),
                             ("sampleCount", str(2**63)), ("lastPts", ["2", True])):
            with self.subTest(field=field, value=value):
                report = ios_report()
                report["iosCaptureEvidence"]["encoded"][field] = value
                with self.assertRaises(ValueError):
                    compare(report, reference())

    def test_reference_pts_cannot_be_guessed(self):
        for frames in ([{"stream_index": 0, "best_effort_timestamp": 0}],
                       [{"stream_index": 1, "pts": 0}],
                       [{"stream_index": 0, "pts": 0}] * 2):
            probe = reference()
            probe["frames"] = copy.deepcopy(frames)
            with self.assertRaises((KeyError, ValueError)):
                compare(ios_report(), probe)


if __name__ == "__main__":
    unittest.main()
