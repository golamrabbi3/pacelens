"""Exact sparse local frame selection using synthetic MP4s, not device data."""
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from fractions import Fraction
from pathlib import Path

from compare_preview_timestamps import decoded_times
from export_preview_label_frames import export_bundle, parse_native_pts, selected_native_frames
from generate_frame_preview_fixtures import generate_clip
from preview_label_bundles import bundle_reference, read_bundle
from probe_native_capture import probe_local_clip
from test_export_preview_label_frames import reference
from verify_preview_label_bundle_reproduction import verify_local


def export_cli(clip, bundle, times):
    command = [sys.executable, str(Path(__file__).with_name("export_preview_label_frames.py")),
               str(clip), str(bundle)]
    for time in times:
        command.extend(["--native-pts", f"{time.numerator}/{time.denominator}"])
    subprocess.run(command, check=True)


class NativePtsExportTests(unittest.TestCase):
    def test_sparse_rational_selection_is_sorted_by_decoded_index(self):
        requested = [parse_native_pts("14/250"), parse_native_pts("0/125")]
        self.assertEqual(selected_native_frames(reference(), requested), ([0, 4], (320, 180)))

    def test_invalid_exact_requests_never_fall_back_to_nearest(self):
        for text in ("1.0", "-1/125", "1/0", "1/2147483648", "9223372036854775808/1"):
            with self.subTest(text=text), self.assertRaises(ValueError):
                parse_native_pts(text)
        for requested in ([], [Fraction(2, 125)], [Fraction(0)] * 2, [Fraction(0)] * 5):
            with self.subTest(requested=requested), self.assertRaises(ValueError):
                selected_native_frames(reference(), requested)

    def test_rounded_collision_and_selected_raster_change_rejected(self):
        changed = reference()
        changed["streams"][0]["time_base"] = "1/10000000"
        with self.assertRaisesRegex(ValueError, "Ambiguous rounded"):
            selected_native_frames(changed, [Fraction(0)])
        changed = reference()
        changed["frames"][4]["height"] = 179
        with self.assertRaisesRegex(ValueError, "raster changes"):
            selected_native_frames(changed, [Fraction(7, 125)])

    def test_selection_forms_mutually_exclusive_before_creating_directory(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "bundle"
            with self.assertRaisesRegex(ValueError, "cannot include offset/count"):
                export_bundle(Path("unused"), output, 0, native_pts=[Fraction(0)])
            self.assertFalse(output.exists())

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg/FFprobe")
    def test_sparse_bundle_exports_and_reproduces_selected_vfr_frames(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            clip, bundle = root / "clip.mp4", root / "bundle"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            decoded, identity = probe_local_clip(clip)
            times = decoded_times(decoded)
            export_cli(clip, bundle, [times[7], times[2]])
            ref = bundle_reference(decoded, identity)
            self.assertEqual(list(read_bundle(bundle, ref)), [2, 7])
            self.assertEqual(verify_local(clip, bundle)["exactPngAgreementCount"], 2)
            self.assert_sparse_schema(bundle, ref)

    def assert_sparse_schema(self, bundle, reference):
        path = bundle / "manifest.json"
        manifest = json.loads(path.read_text())
        self.assertEqual(manifest["schemaVersion"], 2)
        for version, frames in ((1, manifest["frames"]), (2, list(reversed(manifest["frames"]))),
                                (2, [manifest["frames"][0]] * 2)):
            path.write_text(json.dumps(dict(manifest, schemaVersion=version, frames=frames)))
            with self.subTest(version=version, frames=frames), self.assertRaises(ValueError):
                read_bundle(bundle, reference)
        path.write_text(json.dumps(manifest))
        reference.rounded_counts[manifest["frames"][0]["timestampUs"]] = 2
        with self.assertRaisesRegex(ValueError, "Ambiguous rounded"):
            read_bundle(bundle, reference)

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg/FFprobe")
    def test_absent_timestamp_cleans_new_directory(self):
        with tempfile.TemporaryDirectory() as directory:
            clip = Path(directory) / "clip.mp4"
            output = Path(directory) / "bundle"
            generate_clip(clip)
            with self.assertRaisesRegex(ValueError, "absent"):
                export_bundle(clip, output, native_pts=[Fraction(1, 999999)])
            self.assertFalse(output.exists())
