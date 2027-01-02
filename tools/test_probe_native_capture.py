import hashlib
import io
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path

from compare_preview_timestamps import MAX_REFERENCE_BYTES
from generate_frame_preview_fixtures import generate_clip
from probe_native_capture import (
    BUFFER_BYTES, MAX_CLIP_BYTES, ClipIdentity, compare_local_clip, compare_snapshot,
    run_probe, snapshot_clip, stream_snapshot, identity_display_matrix,
)
from test_compare_native_capture import (android_report, continuous_report, four_frame_sequence, ios_report,
                                         ios_sequence_report, reference)


def local_reference():
    probe = reference()
    probe["format"] = {"nb_streams": 1}
    probe["streams"][0]["codec_name"] = "h264"
    return probe


class NativeCaptureProbeTest(unittest.TestCase):
    def test_snapshot_exact_bytes_and_fingerprint(self):
        data = bytes(range(251)) * (BUFFER_BYTES // 251 + 5)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "original.mp4"
            target = Path(directory) / "snapshot.mp4"
            path.write_bytes(data)
            identity = snapshot_clip(path, target)
            self.assertEqual(identity, ClipIdentity(len(data), hashlib.sha256(data).hexdigest()))
            self.assertEqual(target.read_bytes(), data)
            self.assertEqual(path.read_bytes(), data)

    def test_snapshot_rejects_empty_oversized_and_nonregular_sources(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "source.mp4"
            target = Path(directory) / "snapshot.mp4"
            path.touch()
            with self.assertRaises(ValueError):
                snapshot_clip(path, target)
            with path.open("wb") as stream:
                stream.truncate(MAX_CLIP_BYTES + 1)
            with self.assertRaises(ValueError):
                snapshot_clip(path, target)
            with self.assertRaises(ValueError):
                snapshot_clip(Path(directory), target)
            self.assertFalse(target.exists())

    def test_snapshot_rejects_source_metadata_change_during_copy(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "source.mp4"
            target = Path(directory) / "snapshot.mp4"
            path.write_bytes(b"abc")

            def change_source(source, destination, size):
                identity = stream_snapshot(source, destination, size)
                path.write_bytes(b"abcd")
                return identity

            with patch("probe_native_capture.stream_snapshot", side_effect=change_source):
                with self.assertRaisesRegex(ValueError, "changed during"):
                    snapshot_clip(path, target)

    def test_snapshot_rejects_truncation_growth_and_short_write(self):
        for data, size in ((b"abc", 4), (b"abcd", 3)):
            with self.subTest(size=size), self.assertRaises(ValueError):
                stream_snapshot(io.BytesIO(data), io.BytesIO(), size)
        with self.assertRaises(ValueError):
            stream_snapshot(io.BytesIO(b"abc"), ShortWriter(), 3)

    def test_size_mismatch_vetoes_ios_agreement_but_not_authentication_claim(self):
        identity = ClipIdentity(1024, "a" * 64)
        agreed = compare_snapshot(ios_report(), local_reference(), identity)
        self.assertEqual(agreed["status"], "encodedSummaryAgreement")
        self.assertTrue(agreed["localClip"]["reportedFileBytesMatches"])
        self.assertEqual(agreed["localCaptureFormat"], {
            "singleStream": True, "h264Codec": True, "identityDisplayMatrix": True,
            "streamCount": 1, "codecName": "h264",
        })
        self.assertFalse(agreed["localClip"]["authenticatedReportBinding"])
        disagreement = compare_snapshot(ios_report(), local_reference(), ClipIdentity(1025, "b" * 64))
        self.assertEqual(disagreement["status"], "localClipSizeDisagreement")
        self.assertEqual(disagreement["summaryStatus"], "encodedSummaryAgreement")
        self.assertFalse(disagreement["localClip"]["reportedFileBytesMatches"])

    def test_local_ios_reference_requires_every_frame_raster(self):
        probe = local_reference()
        del probe["frames"][0]["width"], probe["frames"][0]["height"]
        with self.assertRaises(ValueError):
            compare_snapshot(ios_report(), probe, ClipIdentity(1024, "a" * 64))

    def test_local_ios_format_missing_or_malformed_evidence_is_invalid(self):
        identity = ClipIdentity(1024, "a" * 64)
        for probe in (reference(), local_reference()):
            if "format" in probe:
                probe["format"]["nb_streams"] = True
            with self.assertRaises((ValueError, KeyError)):
                compare_snapshot(ios_report(), probe, identity)

    def test_full_display_matrix_not_just_rotation_angle(self):
        identity = "\n00000000: 65536 0 0\n00000001: 0 65536 0\n00000002: 0 0 1073741824\n"
        stream = {"side_data_list": [{"side_data_type": "Display Matrix", "displaymatrix": identity}]}
        self.assertTrue(identity_display_matrix(stream))
        stream["side_data_list"][0]["displaymatrix"] = identity.replace("0 65536 0", "0 -65536 0")
        self.assertFalse(identity_display_matrix(stream))
        stream["side_data_list"][0]["displaymatrix"] = "invalid"
        with self.assertRaises(ValueError):
            identity_display_matrix(stream)

    def test_missing_independent_file_size_stays_null(self):
        for report in (android_report(), {**ios_report(), "iosCaptureEvidence": None}):
            result = compare_snapshot(report, local_reference(), ClipIdentity(1, "a" * 64))
            self.assertIsNone(result["localClip"]["reportedFileBytesMatches"])
            self.assertIs(result["physicalValidation"], False)
            if report["platform"] == "ios":
                self.assertIsNone(result["localCaptureFormat"])

    def test_android_format_available_without_capture_results(self):
        report = {**android_report(), "androidCaptureResults": None}
        result = compare_snapshot(report, local_reference(), ClipIdentity(1, "a" * 64))
        self.assertEqual(result["status"], "captureEvidenceUnavailable")
        self.assertEqual(result["localCaptureFormat"], {
            "singleStream": True, "h264Codec": True, "streamCount": 1, "codecName": "h264",
        })

    def test_local_android_requires_valid_stream_count_and_codec(self):
        for field in ("nb_streams", "codec_name"):
            with self.subTest(field=field):
                probe = local_reference()
                target = probe["format"] if field == "nb_streams" else probe["streams"][0]
                target[field] = False
                with self.assertRaises(ValueError):
                    compare_snapshot(android_report(), probe, ClipIdentity(1, "a" * 64))

    def test_local_android_missing_frame_raster_is_not_assumed(self):
        probe = reference()
        del probe["frames"][1]["width"], probe["frames"][1]["height"]
        with self.assertRaisesRegex(ValueError, "Missing decoded frame raster"):
            compare_snapshot(android_report(), probe, ClipIdentity(1, "a" * 64))

    def test_probe_rejects_oversized_output(self):
        command = [sys.executable, "-c",
                   f"import sys; sys.stdout.buffer.write(b'x' * {MAX_REFERENCE_BYTES + 1})"]
        with self.assertRaisesRegex(ValueError, "exceeds"):
            run_probe(command)

    def test_probe_kills_timed_out_process(self):
        command = [sys.executable, "-c", "import time; time.sleep(10)"]
        with self.assertRaisesRegex(ValueError, "timed out"):
            run_probe(command, timeout=0.1)

    def test_probe_rejects_error_log_or_nonzero_exit(self):
        for code in ("import sys; print('{}'); sys.exit(1)",
                     "import sys; print('{}'); print('decode error', file=sys.stderr)"):
            with self.assertRaises(ValueError):
                run_probe([sys.executable, "-c", code])

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"),
                         "Requires local FFmpeg and FFprobe")
    def test_android_exact_offsets_against_actual_cfr_pts_stay_descriptive(self):
        with tempfile.TemporaryDirectory() as directory:
            clip = Path(directory) / "three.mp4"
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i",
                            "testsrc2=size=640x480:rate=125", "-frames:v", "3",
                            "-c:v", "libx264", "-threads", "1", "-bf", "0",
                            "-video_track_timescale", "12500000", str(clip)], check=True)
            report = continuous_report(minimumIntervalNs="8000000", maximumIntervalNs="8000000",
                                       continuousElapsedNs="16000000",
                                       continuousResultOffsetsNs=["0", "8000000", "16000000"])
            result = compare_local_clip(report, clip)
            self.assertEqual(result["status"], "resultMetadataComparisonOnly")
            self.assertTrue(result["androidContainerComparison"]["streamSizeMatches"])
            self.assertEqual(result["decodedFrameRaster"]["status"], "agreement")
            self.assert_android_format_checks(result, None)
            self.assertEqual(result["androidContainerComparison"]["roundedReferenceDurationMinusReportedUs"], "-1000")
            self.assertEqual(result["resultOffsetComparison"]["status"], "agreement")
            self.assertEqual(result["resultOffsetQuantizationHypothesis"]["status"], "compatible")
            self.assertFalse(result["resultOffsetComparison"]["sensorAlignmentEstablished"])
            self.assertFalse(result["physicalValidation"])

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"),
                         "Requires local FFmpeg and FFprobe")
    def test_actual_incompatible_container_formats(self):
        with tempfile.TemporaryDirectory() as directory:
            original = Path(directory) / "original.mp4"
            create_format_fixture(original)
            for name, before, after, field in incompatible_formats():
                with self.subTest(name=name):
                    clip = original.with_name(f"{name}.mp4")
                    subprocess.run(["ffmpeg", "-v", "error", *before, "-i", str(original),
                                    *after, "-video_track_timescale", "12000000", str(clip)], check=True)
                    self.assert_ios_format(clip, field)
                    self.assert_android_format(clip, field)

    def assert_ios_format(self, clip, field):
        report = ios_sequence_report()
        report["iosCaptureEvidence"]["encoded"]["fileBytes"] = str(clip.stat().st_size)
        result = compare_local_clip(report, clip)
        self.assertTrue(all(result["encodedMatchesDecodedReference"].values()))
        self.assertEqual(result["writerPtsComparison"]["status"], "agreement")
        self.assertEqual(result["status"], "localClipFormatDisagreement")
        self.assertFalse(result["localCaptureFormat"][field])
        self.assertFalse(result["physicalValidation"])

    def assert_android_format(self, clip, field):
        result = compare_local_clip(android_report(), clip)
        self.assertEqual(result["status"], "resultMetadataComparisonOnly")
        self.assert_android_format_checks(result, field)
        self.assertFalse(result["physicalValidation"])

    def assert_android_format_checks(self, result, field):
        checks = result["localCaptureFormat"]
        self.assertNotIn("identityDisplayMatrix", checks)
        self.assertEqual(checks["singleStream"], field != "singleStream")
        self.assertEqual(checks["h264Codec"], field != "h264Codec")

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"),
                         "Requires local FFmpeg and FFprobe")
    def test_actual_cfr_mp4_ios_synthetic_summary_and_byte_mismatch(self):
        with tempfile.TemporaryDirectory() as directory:
            clip = Path(directory) / "three.mp4"
            report = Path(directory) / "report.json"
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i",
                            "testsrc2=size=640x480:rate=120", "-frames:v", "3",
                            "-c:v", "libx264", "-threads", "1", "-pix_fmt", "yuv420p",
                            "-video_track_timescale", "12000000", str(clip)], check=True)
            synthetic = ios_sequence_report()
            encoded = synthetic["iosCaptureEvidence"]["encoded"]
            encoded["fileBytes"] = str(clip.stat().st_size)
            command = [sys.executable, str(Path(__file__).with_name("probe_native_capture.py")),
                       str(report), str(clip)]
            report.write_text(json.dumps(synthetic))
            output = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(output.returncode, 0, output.stderr)
            self.assertEqual(json.loads(output.stdout)["status"], "encodedSummaryAgreement")
            self.assertEqual(json.loads(output.stdout)["writerPtsComparison"]["status"], "agreement")
            encoded["fileBytes"] = str(clip.stat().st_size + 1)
            report.write_text(json.dumps(synthetic))
            output = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(output.returncode, 2, output.stderr)
            self.assertEqual(json.loads(output.stdout)["status"], "localClipSizeDisagreement")
            encoded["fileBytes"] = str(clip.stat().st_size)
            delivered = synthetic["iosCaptureEvidence"]["delivered"]
            delivered.update(dropNotifications="1", continuousElapsed=None)
            report.write_text(json.dumps(synthetic))
            output = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(output.returncode, 0, output.stderr)
            self.assertIsNone(json.loads(output.stdout)["deliveredCadenceMatchesDecodedReference"])
            delivered.update(minimumInterval=["1", 240], maximumInterval=["1", 240])
            report.write_text(json.dumps(synthetic))
            output = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(output.returncode, 1, output.stderr)

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"),
                         "Requires local FFmpeg and FFprobe")
    def test_actual_vfr_mp4_distinguishes_writer_sequence_from_summary(self):
        with tempfile.TemporaryDirectory() as directory:
            clip = Path(directory) / "four.mp4"
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i",
                            "testsrc2=size=640x480:rate=120", "-frames:v", "4",
                            "-vf", "select='not(eq(n,1))'", "-fps_mode", "vfr",
                            "-c:v", "libx264", "-threads", "1", "-bf", "0",
                            "-video_track_timescale", "12000000", str(clip)], check=True)
            synthetic, _ = four_frame_sequence()
            evidence = synthetic["iosCaptureEvidence"]
            evidence["encoded"]["fileBytes"] = str(clip.stat().st_size)
            result = compare_local_clip(synthetic, clip)
            self.assertEqual(result["status"], "writerPtsDisagreement")
            self.assertEqual(result["writerPtsComparison"]["mismatchedCount"], 1)
            self.assertTrue(all(result["encodedMatchesDecodedReference"].values()))
            self.assertTrue(all(result["deliveredCadenceMatchesDecodedReference"].values()))
            evidence["nativeContractVersion"] = 1
            del evidence["writer"]["acceptedPts"]
            self.assertEqual(compare_local_clip(synthetic, clip)["status"], "encodedSummaryAgreement")

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"),
                         "Requires local FFmpeg and FFprobe")
    def test_actual_mp4_with_changing_decoded_raster_is_not_agreement(self):
        with tempfile.TemporaryDirectory() as directory:
            clip = changed_raster_clip(Path(directory))
            synthetic = ios_report()
            synthetic["iosCaptureEvidence"]["encoded"]["fileBytes"] = str(clip.stat().st_size)
            result = compare_local_clip(synthetic, clip)
            self.assertEqual(result["status"], "decodedRasterDisagreement")
            self.assertTrue(all(result["encodedMatchesDecodedReference"].values()))
            self.assertEqual(result["decodedFrameRaster"]["mismatchedFrameCount"], 1)
            self.assertFalse(result["physicalValidation"])

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"),
                         "Requires local FFmpeg and FFprobe")
    def test_actual_vfr_mp4_probe_and_cli(self):
        with tempfile.TemporaryDirectory() as directory:
            clip = Path(directory) / "vfr sample.mp4"
            report = Path(directory) / "report.json"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            report.write_text(json.dumps(android_report()))
            result = compare_local_clip(android_report(), clip)
            self.assertEqual(result["decodedFrameCount"], 25)
            self.assertFalse(result["androidContainerComparison"]["streamSizeMatches"])
            self.assertEqual(result["decodedFrameRaster"]["mismatchedFrameCount"], 25)
            self.assertEqual(result["status"], "resultMetadataComparisonOnly")
            self.assertEqual(result["decodedPtsCadence"]["minimumIntervalSeconds"], ["1", "125"])
            self.assertEqual(result["decodedPtsCadence"]["maximumIntervalSeconds"], ["2", "125"])
            self.assertEqual(result["localClip"]["sha256"], hashlib.sha256(clip.read_bytes()).hexdigest())
            command = [sys.executable, str(Path(__file__).with_name("probe_native_capture.py")),
                       str(report), str(clip)]
            output = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(output.returncode, 2, output.stderr)
            self.assertEqual(json.loads(output.stdout), result)
            clip.write_bytes(b"not an mp4")
            output = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(output.returncode, 1)
            self.assertEqual(output.stdout, "")


def create_format_fixture(original: Path) -> None:
    subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i",
                    "testsrc2=size=640x480:rate=120", "-frames:v", "3",
                    "-c:v", "libx264", "-threads", "1",
                    "-video_track_timescale", "12000000", str(original)], check=True)


def incompatible_formats():
    return (
        ("rotated", ["-display_rotation", "90"], ["-c", "copy"], "identityDisplayMatrix"),
        ("flipped", ["-display_vflip"], ["-c", "copy"], "identityDisplayMatrix"),
        ("wrongCodec", [], ["-c:v", "mpeg4"], "h264Codec"),
        ("extraStream", [], ["-f", "lavfi", "-i", "anullsrc=r=48000:cl=mono",
                             "-map", "0:v", "-map", "1:a", "-c:v", "copy",
                             "-c:a", "aac", "-shortest"], "singleStream"),
    )


def changed_raster_clip(directory: Path) -> Path:
    parts = [directory / "first.h264", directory / "last.h264"]
    for part, size, count in zip(parts, ("640x480", "320x240"), ("2", "1")):
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i",
                        f"testsrc2=size={size}:rate=120", "-frames:v", count,
                        "-c:v", "libx264", "-threads", "1", "-bf", "0",
                        "-x264-params", "repeat-headers=1", "-f", "h264", str(part)], check=True)
    joined, clip = directory / "joined.h264", directory / "changed.mp4"
    joined.write_bytes(b"".join(part.read_bytes() for part in parts))
    subprocess.run(["ffmpeg", "-v", "error", "-r", "120", "-i", str(joined),
                    "-c:v", "copy", "-video_track_timescale", "12000000", str(clip)], check=True)
    return clip


class ShortWriter(io.BytesIO):
    def write(self, data):
        return super().write(data[:-1])


if __name__ == "__main__":
    unittest.main()
