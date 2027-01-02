import copy
import unittest

from compare_native_capture import compare


def reference():
    return {"streams": [{"index": 0, "time_base": "1/12000000", "width": 640,
                         "height": 480, "duration_ts": 300000}],
            "frames": [{"stream_index": 0, "pts": pts, "width": 640, "height": 480}
                       for pts in (0, 100000, 200000)]}


def ios_report():
    return {"schemaVersion": 1, "reportType": "debugNativeCapture", "experimental": True,
            "physicalValidation": False, "platform": "ios", "androidCaptureResults": None,
            "container": {"width": 640, "height": 480, "durationUs": "25000"},
            "iosCaptureEvidence": {"source": "avFoundationDeliveredSamplePts",
                                   "nativeContractVersion": 1,
                                   "delivered": {"count": "3", "validCount": "3", "rejectedCount": "0",
                                                 "dropNotifications": "0", "invalidIntervals": "0",
                                                 "adjacentIntervals": "2",
                                                 "firstPts": ["1200", 120], "lastPts": ["1202", 120],
                                                 "minimumInterval": ["1", 120], "maximumInterval": ["1", 120],
                                                 "continuousElapsed": ["2", 120]},
                                   "writer": {"acceptedCount": "3", "firstPts": ["10", 1],
                                              "lastPts": ["601", 60]},
                                   "encoded": {"sampleCount": "3", "width": 640, "height": 480,
                                               "fileBytes": "1024",
                                               "firstPts": ["0", 120], "lastPts": ["2", 120],
                                               "duration": ["3", 120]}}}


def ios_sequence_report():
    report = ios_report()
    evidence = report["iosCaptureEvidence"]
    evidence["nativeContractVersion"] = 2
    evidence["writer"]["acceptedPts"] = [["1200", 120], ["1201", 120], ["1202", 120]]
    return report


def four_frame_sequence():
    report, probe = ios_sequence_report(), reference()
    evidence = report["iosCaptureEvidence"]
    report["container"]["durationUs"] = "41667"
    evidence["delivered"].update(count="4", validCount="4", adjacentIntervals="3",
                                 lastPts=["1204", 120], maximumInterval=["2", 120],
                                 continuousElapsed=["4", 120])
    evidence["writer"].update(acceptedCount="4", lastPts=["1204", 120],
                               acceptedPts=[[str(n), 120] for n in (1200, 1201, 1203, 1204)])
    evidence["encoded"].update(sampleCount="4", lastPts=["4", 120], duration=["5", 120])
    probe["streams"][0]["duration_ts"] = 500000
    probe["frames"] = [{**probe["frames"][0], "pts": n} for n in (0, 200000, 300000, 400000)]
    return report, probe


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


def quantization_report(offsets):
    gaps = [right - left for left, right in zip(offsets, offsets[1:])]
    return continuous_report(
        resultCount=str(len(offsets)), validTimestampCount=str(len(offsets)),
        adjacentIntervals=str(len(gaps)), minimumIntervalNs=str(min(gaps)),
        maximumIntervalNs=str(max(gaps)), continuousElapsedNs=str(offsets[-1]),
        continuousResultOffsetsNs=list(map(str, offsets)))


def microsecond_reference(keys):
    probe = reference()
    probe["streams"][0].update(time_base="1/1000000", duration_ts=keys[-1] + 10)
    probe["frames"] = [{**probe["frames"][0], "pts": key} for key in keys]
    return probe


def offset_hypothesis(offsets, keys):
    return compare(quantization_report(offsets), microsecond_reference(keys))[
        "resultOffsetQuantizationHypothesis"]


class NativeCaptureComparisonTest(unittest.TestCase):
    def test_agreement_across_timebases(self):
        result = compare(ios_report(), reference())
        self.assertEqual(result["status"], "encodedSummaryAgreement")
        self.assertTrue(all(result["encodedMatchesDecodedReference"].values()))
        self.assertTrue(all(result["deliveredCadenceMatchesDecodedReference"].values()))
        self.assertIs(result["physicalValidation"], False)
        self.assertEqual(result["decodedFrameRaster"]["status"], "agreement")

    def test_writer_sequence_agreement_across_timebases_and_large_absolute_pts(self):
        report = ios_sequence_report()
        evidence = report["iosCaptureEvidence"]
        base = 9000000000000000000
        for section in ("delivered", "writer"):
            evidence[section].update(firstPts=[str(base), 120], lastPts=[str(base + 2), 120])
        evidence["writer"]["acceptedPts"] = [[str(base + i), 120] for i in range(3)]
        result = compare(report, reference())
        self.assertEqual(result["status"], "encodedSummaryAgreement")
        self.assertEqual(result["writerPtsComparison"], {
            "status": "agreement", "writerSampleCount": 3, "decodedFrameCount": 3,
            "comparedCount": 3, "mismatchedCount": 0})

    def test_writer_sequence_detects_interior_retiming_with_equal_extrema(self):
        report, probe = four_frame_sequence()
        summary = compare(report, probe)
        self.assertEqual(summary["status"], "writerPtsDisagreement")
        self.assertTrue(all(summary["encodedMatchesDecodedReference"].values()))
        self.assertTrue(all(summary["deliveredCadenceMatchesDecodedReference"].values()))
        self.assertEqual(summary["writerPtsComparison"]["mismatchedCount"], 1)
        probe["frames"][1]["pts"] = 100000
        self.assertEqual(compare(report, probe)["writerPtsComparison"]["status"], "agreement")

    def test_writer_sequence_does_not_align_ordinals_when_counts_disagree(self):
        probe = reference()
        probe["frames"].pop(1)
        result = compare(ios_sequence_report(), probe)
        self.assertEqual(result["status"], "encodedSummaryDisagreement")
        self.assertEqual(result["writerPtsComparison"], {
            "status": "countDisagreement", "writerSampleCount": 3, "decodedFrameCount": 2,
            "comparedCount": 0, "mismatchedCount": None})

    def test_writer_sequence_remains_comparable_with_drops_without_inferred_cadence(self):
        report, probe = four_frame_sequence()
        delivered = report["iosCaptureEvidence"]["delivered"]
        delivered.update(dropNotifications="1", adjacentIntervals="2",
                         maximumInterval=["1", 120], continuousElapsed=None)
        result = compare(report, probe)
        self.assertEqual(result["status"], "writerPtsDisagreement")
        self.assertIsNone(result["deliveredCadenceMatchesDecodedReference"])
        delivered["maximumInterval"] = ["1", 240]
        with self.assertRaises(ValueError):
            compare(report, probe)

    def test_writer_sequence_rejects_invalid_counts_order_endpoints_and_extrema(self):
        invalid = (None, [], [["1200", 120]], [["1200", 120]] * 2401,
                   [["1200", 120], ["1200", 120], ["1202", 120]],
                   [["1200", 120], ["1203", 120], ["1202", 120]],
                   [["1201", 120], ["1202", 120], ["1203", 120]],
                   [["1200", 120], ["2401", 240], ["1202", 120]])
        for sequence in invalid:
            with self.subTest(length=len(sequence) if sequence else 0), self.assertRaises(ValueError):
                report = ios_sequence_report()
                report["iosCaptureEvidence"]["writer"]["acceptedPts"] = sequence
                compare(report, reference())
        report = ios_sequence_report()
        del report["iosCaptureEvidence"]["writer"]["acceptedPts"]
        with self.assertRaises(KeyError):
            compare(report, reference())

    def test_writer_sequence_legacy_report_has_no_fabricated_comparison(self):
        result = compare(ios_report(), reference())
        self.assertIsNone(result["writerPtsComparison"])
        report = ios_sequence_report()
        report["iosCaptureEvidence"]["nativeContractVersion"] = 1
        with self.assertRaises(ValueError):
            compare(report, reference())

    def test_frame_raster_disagreement_despite_matching_stream_summary(self):
        probe = reference()
        probe["frames"][1]["width"] = 320
        result = compare(ios_report(), probe)
        self.assertEqual(result["status"], "decodedRasterDisagreement")
        self.assertTrue(all(result["encodedMatchesDecodedReference"].values()))
        self.assertEqual(result["decodedFrameRaster"]["mismatchedFrameCount"], 1)
        self.assertEqual(result["decodedFrameRaster"]["checkedFrameCount"], 3)

    def test_legacy_reference_without_frame_rasters_is_summary_only(self):
        probe = reference()
        for frame in probe["frames"]:
            del frame["width"], frame["height"]
        result = compare(ios_report(), probe)
        self.assertEqual(result["status"], "encodedSummaryAgreement")
        self.assertEqual(result["decodedFrameRaster"]["status"], "unavailable")
        self.assertEqual(result["decodedFrameRaster"]["missingFrameCount"], 3)

    def test_partially_missing_or_invalid_frame_rasters_are_not_agreement(self):
        probe = reference()
        del probe["frames"][0]["width"], probe["frames"][0]["height"]
        result = compare(ios_report(), probe)
        self.assertEqual(result["status"], "decodedRasterPartial")
        self.assertEqual(result["decodedFrameRaster"]["missingFrameCount"], 1)
        del probe["frames"][1]["width"]
        with self.assertRaises((KeyError, ValueError)):
            compare(ios_report(), probe)

    def test_interior_pts_disagreement_despite_encoded_summary_agreement(self):
        probe = reference()
        probe["frames"][1]["pts"] += 1
        result = compare(ios_report(), probe)
        self.assertEqual(result["status"], "deliveredCadenceDisagreement")
        self.assertTrue(all(result["encodedMatchesDecodedReference"].values()))
        self.assertEqual(result["deliveredCadenceMatchesDecodedReference"], {
            "minimumIntervalSeconds": False, "maximumIntervalSeconds": False,
            "elapsedSeconds": True})

    def test_drop_notification_withholds_continuous_comparison(self):
        report = ios_report()
        delivered = report["iosCaptureEvidence"]["delivered"]
        delivered.update(dropNotifications="1", adjacentIntervals="1", continuousElapsed=None)
        result = compare(report, reference())
        self.assertEqual(result["status"], "encodedSummaryAgreement")
        self.assertIsNone(result["deliveredCadenceMatchesDecodedReference"])
        self.assertIsNone(result["reportedDeliveredCadence"]["elapsedSeconds"])
        self.assertEqual(result["reportedDeliveredCadence"]["dropNotifications"], "1")

    def test_drop_outside_observed_adjacencies_still_requires_feasible_span(self):
        report = ios_report()
        delivered = report["iosCaptureEvidence"]["delivered"]
        delivered.update(dropNotifications="1", continuousElapsed=None)
        valid = compare(report, reference())
        self.assertIsNone(valid["deliveredCadenceMatchesDecodedReference"])
        delivered.update(minimumInterval=["1", 240], maximumInterval=["1", 240])
        with self.assertRaises(ValueError):
            compare(report, reference())

    def test_unobserved_adjacency_can_account_for_span_above_observed_extrema(self):
        report = ios_report()
        delivered = report["iosCaptureEvidence"]["delivered"]
        delivered.update(dropNotifications="1", adjacentIntervals="1", continuousElapsed=None,
                         minimumInterval=["1", 240], maximumInterval=["1", 240])
        result = compare(report, reference())
        self.assertEqual(result["status"], "encodedSummaryAgreement")
        self.assertIsNone(result["deliveredCadenceMatchesDecodedReference"])

    def test_all_adjacencies_unobserved_are_valid_only_with_drop_evidence(self):
        report = ios_report()
        delivered = report["iosCaptureEvidence"]["delivered"]
        delivered.update(dropNotifications="2", adjacentIntervals="0", continuousElapsed=None,
                         minimumInterval=None, maximumInterval=None)
        result = compare(report, reference())
        self.assertIsNone(result["deliveredCadenceMatchesDecodedReference"])
        delivered["dropNotifications"] = "1"
        with self.assertRaises(ValueError):
            compare(report, reference())

    def test_inconsistent_delivery_and_writer(self):
        cases = (("delivered", "validCount", "2"), ("writer", "acceptedCount", "4"),
                 ("delivered", "rejectedCount", "1"), ("delivered", "invalidIntervals", "1"),
                 ("writer", "firstPts", ["1201", 120]), ("writer", "lastPts", ["1203", 120]),
                 ("encoded", "fileBytes", str(128 * 1024 * 1024 + 1)))
        for section, field, value in cases:
            with self.subTest(section=section, field=field), self.assertRaises(ValueError):
                report = ios_report()
                report["iosCaptureEvidence"][section][field] = value
                compare(report, reference())

    def test_both_absolute_writer_endpoints_must_reconcile_with_encoded_span(self):
        report = ios_report()
        for section in ("delivered", "writer"):
            report["iosCaptureEvidence"][section]["lastPts"] = ["1203", 120]
        with self.assertRaises(ValueError):
            compare(report, reference())

    def test_invalid_delivery_extrema_and_continuity(self):
        cases = (dict(minimumInterval=["0", 120]), dict(maximumInterval=["2", 120]),
                 dict(maximumInterval=["1", 240]), dict(adjacentIntervals="1"),
                 dict(continuousElapsed=None), dict(dropNotifications="1"),
                 dict(minimumInterval=["1", 240], maximumInterval=["1", 240]),
                 dict(adjacentIntervals="1", dropNotifications="1", continuousElapsed=None,
                      minimumInterval=["2", 120], maximumInterval=["2", 120]))
        for overrides in cases:
            with self.subTest(overrides=overrides), self.assertRaises(ValueError):
                report = ios_report()
                report["iosCaptureEvidence"]["delivered"].update(overrides)
                compare(report, reference())

    def test_missing_delivery_field_not_treated_as_null(self):
        report = ios_report()
        del report["iosCaptureEvidence"]["delivered"]["continuousElapsed"]
        with self.assertRaises(KeyError):
            compare(report, reference())

    def test_count_and_size_disagreement(self):
        probe = reference()
        probe["frames"].insert(1, {"stream_index": 0, "pts": 50000})
        probe["streams"][0]["width"] = 320
        result = compare(ios_report(), probe)
        self.assertEqual(result["status"], "encodedSummaryDisagreement")
        self.assertFalse(result["encodedMatchesDecodedReference"]["sampleCount"])
        self.assertFalse(result["encodedMatchesDecodedReference"]["dimensions"])
        self.assertIsNone(result["deliveredCadenceMatchesDecodedReference"])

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

    def test_android_container_diagnostics_are_descriptive(self):
        result = compare(android_report(), reference())
        self.assertEqual(result["androidContainerComparison"], {
            "reportedSize": [640, 480], "referenceStreamSize": [640, 480],
            "streamSizeMatches": True, "reportedDurationUs": "25000",
            "referenceStreamDurationSeconds": ["1", "40"],
            "roundedReferenceDurationMinusReportedUs": "0"})
        self.assertEqual(result["decodedFrameRaster"]["status"], "agreement")
        self.assertEqual(result["status"], "resultMetadataComparisonOnly")

    def test_android_stream_or_interior_raster_can_disagree(self):
        probe = reference()
        probe["streams"][0]["width"] = 320
        probe["frames"][1]["height"] = 240
        probe["streams"][0]["duration_ts"] = 312000
        result = compare(android_report(), probe)
        self.assertFalse(result["androidContainerComparison"]["streamSizeMatches"])
        self.assertEqual(result["androidContainerComparison"]["roundedReferenceDurationMinusReportedUs"], "1000")
        self.assertEqual(result["decodedFrameRaster"]["status"], "disagreement")
        self.assertEqual(result["decodedFrameRaster"]["mismatchedFrameCount"], 1)
        self.assertEqual(result["status"], "resultMetadataComparisonOnly")

    def test_android_missing_container_reference_evidence_remains_unknown(self):
        probe = reference()
        del probe["streams"][0]["duration_ts"]
        del probe["frames"][1]["width"], probe["frames"][1]["height"]
        result = compare(android_report(), probe)
        self.assertIsNone(result["androidContainerComparison"]["referenceStreamDurationSeconds"])
        self.assertIsNone(result["androidContainerComparison"]["roundedReferenceDurationMinusReportedUs"])
        self.assertEqual(result["decodedFrameRaster"]["status"], "partial")
        self.assertEqual(result["decodedFrameRaster"]["missingFrameCount"], 1)

    def test_android_container_diagnostics_do_not_require_camera_results(self):
        report = android_report()
        report["androidCaptureResults"] = None
        result = compare(report, reference())
        self.assertEqual(result["status"], "captureEvidenceUnavailable")
        self.assertTrue(result["androidContainerComparison"]["streamSizeMatches"])
        self.assertEqual(result["decodedFrameRaster"]["status"], "agreement")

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

    def test_android_offsets_exact_relative_comparison_is_descriptive_only(self):
        report = continuous_report(continuousResultOffsetsNs=["0", "8333333", "16666667"])
        result = compare(report, reference())
        self.assertEqual(result["status"], "resultMetadataComparisonOnly")
        self.assertEqual(result["resultOffsetComparison"], {
            "status": "disagreement", "resultCount": 3, "decodedFrameCount": 3,
            "comparedCount": 3, "mismatchedCount": 2, "sensorAlignmentEstablished": False,
        })
        self.assertIsNone(compare(continuous_report(), reference())["resultOffsetComparison"])
        shifted = reference()
        for frame in shifted["frames"]:
            frame["pts"] += 12000000
        self.assertEqual(compare(report, shifted)["resultOffsetComparison"],
                         result["resultOffsetComparison"])
        probe = reference()
        probe["frames"].pop()
        self.assertEqual(compare(report, probe)["resultOffsetComparison"]["comparedCount"], 0)
        self.assertIsNone(compare(report, probe)["resultOffsetComparison"]["mismatchedCount"])

    def test_quantization_compatible_preserves_exact_disagreement(self):
        report = quantization_report([0, 1501, 3002])
        result = compare(report, microsecond_reference([0, 2, 3]))
        self.assertEqual(result["resultOffsetComparison"]["status"], "disagreement")
        self.assertEqual(result["resultOffsetQuantizationHypothesis"], {
            "status": "compatible", "comparedCount": 3,
            "referenceTickSeconds": ["1", "1000000"],
            "minimumResidualSeconds": ["-1", "500000000"],
            "maximumResidualSeconds": ["499", "1000000000"],
            "residualSpreadSeconds": ["501", "1000000000"],
            "sensorAlignmentEstablished": False})

    def test_quantization_disallows_opposing_residuals_despite_each_within_one_tick(self):
        result = offset_hypothesis([0, 1100, 3900], [0, 2, 3])
        self.assertEqual(result["status"], "incompatible")
        self.assertEqual(result["residualSpreadSeconds"], ["9", "5000000"])

    def test_quantization_boundary_not_claimed_compatible(self):
        result = offset_hypothesis([0, 1500, 3500], [0, 2, 3])
        self.assertEqual(result["status"], "boundaryOnly")
        self.assertEqual(result["residualSpreadSeconds"], result["referenceTickSeconds"])

    def test_quantization_is_relative_and_exact_agreement_has_zero_spread(self):
        offsets = [0, 2000, 3000]
        result = offset_hypothesis(offsets, [0, 2, 3])
        self.assertEqual(result["residualSpreadSeconds"], ["0", "1"])
        self.assertEqual(result, offset_hypothesis(offsets, [10**9, 10**9 + 2, 10**9 + 3]))

    def test_quantization_has_no_comparison_without_equal_complete_sequences(self):
        report = quantization_report([0, 1501, 3002])
        result = compare(report, microsecond_reference([0, 2]))
        self.assertIsNone(result["resultOffsetQuantizationHypothesis"])
        result = compare(android_report(), reference())
        self.assertIsNone(result["resultOffsetQuantizationHypothesis"])

    def test_android_offsets_reject_inconsistent_or_unbounded_sequences(self):
        for raw in (["1", "8333333", "16666667"], ["0", "16666667"],
                    ["0", "0", "16666667"], ["0", "8333333", "16666666"],
                    ["0", "8333332", "16666667"], ["0", 8333333, "16666667"],
                    ["0"] * 2401):
            with self.subTest(raw=str(raw)[:80]), self.assertRaises(ValueError):
                compare(continuous_report(continuousResultOffsetsNs=raw), reference())
        with self.assertRaises(ValueError):
            compare(android_report(continuousResultOffsetsNs=["0", "8333333", "16666667"]),
                    reference())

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
