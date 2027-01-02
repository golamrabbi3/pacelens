"""Bounded independent frame export; generated media is not human/device evidence."""
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from fractions import Fraction
from pathlib import Path
from unittest.mock import patch

from compare_preview_timestamps import decoded_times
from export_preview_label_frames import (
    MAX_LOG_BYTES, export_bundle, run_decode, selected_frames, verified_decode, verify_png,
)
from generate_frame_preview_fixtures import generate_clip
from probe_native_capture import probe_local_clip
from verify_preview_validation import native_time


def reference():
    return {"streams": [{"index": 0, "width": 320, "height": 180, "time_base": "1/125"}],
            "frames": [{"stream_index": 0, "pts": pts, "width": 320, "height": 180}
                       for pts in (0, 1, 3, 4, 7)]}


def log(pts=3, width=320, base="1/125"):
    prefix = "[Parsed_showinfo_2 @ 0x123] "
    return (f"{prefix}config in time_base: {base}, frame_rate: 125/1\n"
            f"{prefix}n: 0 pts: {pts} pts_time:0.024 fmt:rgb24 s:{width}x180 i:P\n").encode()


class ExportTests(unittest.TestCase):
    def test_exact_rational_frame_selection(self):
        times, size = selected_frames(reference(), 1, 3)
        self.assertEqual(times, [Fraction(1, 125), Fraction(3, 125), Fraction(4, 125)])
        self.assertEqual(size, (320, 180))

    def test_reject_bounds_and_changed_raster(self):
        for offset, count in [(-1, 1), (0, 0), (0, 5), (4, 2), (True, 1)]:
            with self.subTest(offset=offset, count=count), self.assertRaises(ValueError):
                selected_frames(reference(), offset, count)
        altered = reference()
        altered["frames"][2]["width"] = 319
        with self.assertRaisesRegex(ValueError, "raster changes"):
            selected_frames(altered, 2, 1)
        altered["streams"][0].update(width=4096, height=4096)
        with self.assertRaisesRegex(ValueError, "pixel budget"):
            selected_frames(altered, 0, 1)

    def test_decode_requires_exact_time_and_raster(self):
        verified_decode(log(), Fraction(3, 125), (320, 180))
        verified_decode(log(pts=6, base="1/250"), Fraction(3, 125), (320, 180))
        for evidence in (log(pts=4), log(width=319), b"", log() + log()):
            with self.subTest(evidence=evidence), self.assertRaises(ValueError):
                verified_decode(evidence, Fraction(3, 125), (320, 180))
        with self.assertRaises(ValueError):
            verified_decode(log(), Fraction(240001, 10000000), (320, 180))

    def test_bounded_decode_output_and_timeout(self):
        command = [sys.executable, "-c",
                   f"import sys; sys.stderr.buffer.write(b'x' * {MAX_LOG_BYTES + 1})"]
        with self.assertRaisesRegex(ValueError, "budget"):
            run_decode(command)
        with self.assertRaisesRegex(ValueError, "timed out"):
            run_decode([sys.executable, "-c", "import time; time.sleep(10)"], timeout=0.1)

    def test_existing_directory_is_not_modified_and_failed_export_cleans_up(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            clip, output = root / "clip.mp4", root / "output"
            clip.write_bytes(b"synthetic snapshot")
            output.mkdir()
            kept = output / "keep.txt"
            kept.write_text("keep")
            with self.assertRaises(FileExistsError):
                export_bundle(clip, output, 0, 1)
            self.assertEqual(kept.read_text(), "keep")
            failed = root / "failed"
            with patch("export_preview_label_frames.export_snapshot", side_effect=ValueError("bad")):
                with self.assertRaisesRegex(ValueError, "bad"):
                    export_bundle(clip, failed, 0, 1)
            self.assertFalse(failed.exists())

    def test_reject_incomplete_png(self):
        with self.assertRaisesRegex(ValueError, "header"):
            verify_png(b"invalid", (320, 180))

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg/FFprobe")
    def test_real_rotated_vfr_frames_match_exact_reference(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            clip, rotated, output = root / "clip.mp4", root / "rotated.mp4", root / "bundle"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            subprocess.run(["ffmpeg", "-v", "error", "-display_rotation", "90", "-i", str(clip),
                            "-c", "copy", str(rotated)], check=True)
            rotation = subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "v:0",
                                                "-show_entries", "stream_side_data=rotation",
                                                "-of", "json", str(rotated)])
            self.assertEqual(abs(json.loads(rotation)["streams"][0]["side_data_list"][0]["rotation"]), 90)
            export_bundle(rotated, output, 3, 4)
            manifest = json.loads((output / "manifest.json").read_text())
            decoded, identity = probe_local_clip(rotated)
            times = decoded_times(decoded)[3:7]
            self.assertGreater(len(set(b - a for a, b in zip(times, times[1:]))), 1)
            self.assertEqual([native_time(frame) for frame in manifest["frames"]], times)
            self.assertEqual(manifest["decodedSize"], [320, 180])
            self.assertEqual(manifest["localClip"]["sha256"], identity.sha256)
            self.assertEqual(manifest["decodedFrameCount"], len(decoded["frames"]))
            self.assertEqual(len(list(output.iterdir())), 5)
            hashes = set()
            for index, frame in enumerate(manifest["frames"], 3):
                self.assertEqual(frame["decodedIndex"], index)
                self.assertEqual(set(frame), {"decodedIndex", "timestampUs", "nativePts", "file", "sha256"})
                data = (output / frame["file"]).read_bytes()
                verify_png(data, (320, 180))
                self.assertEqual(hashlib.sha256(data).hexdigest(), frame["sha256"])
                hashes.add(frame["sha256"])
            self.assertEqual(len(hashes), 4)
            unrotated = root / "unrotated"
            export_bundle(clip, unrotated, 3, 4)
            expected = json.loads((unrotated / "manifest.json").read_text())
            self.assertEqual(manifest["frames"], expected["frames"])


if __name__ == "__main__":
    unittest.main()
