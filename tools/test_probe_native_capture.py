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
    run_probe, snapshot_clip, stream_snapshot,
)
from test_compare_native_capture import android_report, ios_report, reference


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
        agreed = compare_snapshot(ios_report(), reference(), identity)
        self.assertEqual(agreed["status"], "encodedSummaryAgreement")
        self.assertTrue(agreed["localClip"]["reportedFileBytesMatches"])
        self.assertFalse(agreed["localClip"]["authenticatedReportBinding"])
        disagreement = compare_snapshot(ios_report(), reference(), ClipIdentity(1025, "b" * 64))
        self.assertEqual(disagreement["status"], "localClipSizeDisagreement")
        self.assertEqual(disagreement["summaryStatus"], "encodedSummaryAgreement")
        self.assertFalse(disagreement["localClip"]["reportedFileBytesMatches"])

    def test_missing_independent_file_size_stays_null(self):
        for report in (android_report(), {**ios_report(), "iosCaptureEvidence": None}):
            result = compare_snapshot(report, reference(), ClipIdentity(1, "a" * 64))
            self.assertIsNone(result["localClip"]["reportedFileBytesMatches"])
            self.assertIs(result["physicalValidation"], False)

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
    def test_actual_cfr_mp4_ios_synthetic_summary_and_byte_mismatch(self):
        with tempfile.TemporaryDirectory() as directory:
            clip = Path(directory) / "three.mp4"
            report = Path(directory) / "report.json"
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i",
                            "testsrc2=size=640x480:rate=120", "-frames:v", "3",
                            "-c:v", "libx264", "-threads", "1", "-pix_fmt", "yuv420p",
                            "-video_track_timescale", "12000000", str(clip)], check=True)
            synthetic = ios_report()
            encoded = synthetic["iosCaptureEvidence"]["encoded"]
            encoded["fileBytes"] = str(clip.stat().st_size)
            command = [sys.executable, str(Path(__file__).with_name("probe_native_capture.py")),
                       str(report), str(clip)]
            report.write_text(json.dumps(synthetic))
            output = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(output.returncode, 0, output.stderr)
            self.assertEqual(json.loads(output.stdout)["status"], "encodedSummaryAgreement")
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
    def test_actual_vfr_mp4_probe_and_cli(self):
        with tempfile.TemporaryDirectory() as directory:
            clip = Path(directory) / "vfr sample.mp4"
            report = Path(directory) / "report.json"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            report.write_text(json.dumps(android_report()))
            result = compare_local_clip(android_report(), clip)
            self.assertEqual(result["decodedFrameCount"], 25)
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


class ShortWriter(io.BytesIO):
    def write(self, data):
        return super().write(data[:-1])


if __name__ == "__main__":
    unittest.main()
