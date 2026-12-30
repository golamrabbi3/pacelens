"""Synthetic reference checks; no Android device or sensor validation."""
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from compare_native_capture import ANDROID_PACKET_FIELD, compare
from probe_native_capture import compare_local_clip, with_packet_reference
from test_compare_native_capture import android_report, ios_report, reference


def report_with_packets(**overrides):
    report = android_report()
    report[ANDROID_PACKET_FIELD] = {
        "source": "mediaExtractorCompressedSamplePtsUs",
        "sampleCount": "3", "minimumPtsUs": "0", "maximumPtsUs": "16000",
        "nonIncreasingTransitions": "1", **overrides,
    }
    return report


def packet_reference(pts=(0, 200, 100), scale="1/12500"):
    ref = reference()
    ref["streams"][0].update(time_base=scale, duration_ts=300)
    ref["frames"] = [{"stream_index": 0, "pts": n} for n in (0, 100, 200)]
    ref["packets"] = [{"stream_index": 0, "pts": n} for n in pts]
    return ref


class AndroidCompressedPacketTest(unittest.TestCase):
    def test_reordered_packet_summary_does_not_sort_or_compare_decoded_order(self):
        result = compare(report_with_packets(), packet_reference())
        observed = result["androidCompressedPacketComparison"]
        self.assertEqual(observed["status"], "packetSummaryAgreement")
        self.assertTrue(all(observed["matches"].values()))
        self.assertFalse(observed["extractorOrderEstablished"])
        self.assertFalse(observed["sensorAlignmentEstablished"])
        self.assertEqual(result["status"], "resultMetadataComparisonOnly")

    def test_mismatch_and_missing_packet_reference_stay_explicit(self):
        report = report_with_packets(nonIncreasingTransitions="0")
        observed = compare(report, packet_reference())["androidCompressedPacketComparison"]
        self.assertEqual(observed["status"], "packetSummaryDisagreement")
        self.assertFalse(observed["matches"]["nonIncreasingTransitions"])
        self.assertEqual(compare(report, reference())["androidCompressedPacketComparison"]
                         ["status"], "packetReferenceUnavailable")
        self.assertNotIn("androidCompressedPacketComparison", compare(android_report(), reference()))

    def test_fractional_reference_quantization_is_not_verified(self):
        report = report_with_packets(maximumPtsUs="16667")
        probe = packet_reference(scale="1/12000")
        observed = compare(report, probe)["androidCompressedPacketComparison"]
        self.assertEqual(observed["status"], "packetMicrosecondQuantizationUnverified")
        self.assertEqual(observed["fractionalMicrosecondPacketCount"], 2)
        self.assertTrue(all(observed["matches"].values()))

    def test_invalid_native_payload_and_mixed_platform_rejected(self):
        for changes in ({"sampleCount": "12001"}, {"minimumPtsUs": "16001"},
                        {"maximumPtsUs": "25000"}, {"nonIncreasingTransitions": "3"},
                        {"maximumPtsUs": "0"}, {"source": "sensor"}, {"sampleCount": 3}):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                compare(report_with_packets(**changes), reference())
        report = ios_report()
        report[ANDROID_PACKET_FIELD] = report_with_packets()[ANDROID_PACKET_FIELD]
        with self.assertRaises(ValueError):
            compare(report, reference())

    def test_invalid_packet_reference_rejected(self):
        for packets in ([{"stream_index": 0, "pts": 0}],
                        [{"stream_index": 1, "pts": 0}] * 3,
                        [{"stream_index": 0, "dts": 0}] * 3,
                        [{"stream_index": 0, "pts": -1}] * 3):
            probe = packet_reference()
            probe["packets"] = packets
            with self.assertRaises((KeyError, ValueError)):
                compare(report_with_packets(), probe)

    def test_separate_probe_requires_same_stream_and_time_base(self):
        probe = reference()
        packets = {"streams": [{"index": 0, "time_base": "1/1000"}], "packets": []}
        with self.assertRaises(ValueError):
            with_packet_reference(probe, packets)

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg")
    def test_actual_local_h264_packet_probe(self):
        with tempfile.TemporaryDirectory() as directory:
            clip = Path(directory) / "three.mp4"
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i",
                            "testsrc2=size=640x480:rate=125", "-frames:v", "3",
                            "-c:v", "libx264", "-threads", "1", "-bf", "0",
                            "-video_track_timescale", "12500000", str(clip)], check=True)
            result = compare_local_clip(report_with_packets(nonIncreasingTransitions="0"), clip)
            self.assertEqual(result["androidCompressedPacketComparison"]["status"],
                             "packetSummaryAgreement")
            self.assertFalse(result["localClip"]["authenticatedReportBinding"])
            self.assertFalse(result["physicalValidation"])
