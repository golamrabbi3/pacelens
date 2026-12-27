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
        report = ios_report()
        report.update(platform="android", iosCaptureEvidence=None,
                      androidCaptureResults={"source": "camera2CaptureResult",
                                             "resultCount": "3", "validTimestampCount": "2"})
        result = compare(report, reference())
        self.assertEqual(result["status"], "resultMetadataComparisonOnly")
        self.assertEqual(result["resultCountMinusDecodedCount"], "0")
        self.assertIs(result["physicalValidation"], False)
        report["androidCaptureResults"]["resultCount"] = "4"
        self.assertEqual(compare(report, reference())["resultCountMinusDecodedCount"], "1")

    def test_large_android_counts_stay_exact(self):
        report = ios_report()
        report.update(platform="android", iosCaptureEvidence=None,
                      androidCaptureResults={"source": "camera2CaptureResult",
                                             "resultCount": str(2**63 - 1), "validTimestampCount": "2"})
        result = compare(report, reference())
        self.assertEqual(result["resultCountMinusDecodedCount"], str(2**63 - 4))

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
