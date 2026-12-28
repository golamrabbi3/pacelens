"""Reproduction checks against actual generated media; not device/human evidence."""
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from export_preview_label_frames import export_bundle
from generate_frame_preview_fixtures import generate_clip
from preview_label_bundles import bundle_reference, read_bundle
from probe_native_capture import probe_local_clip
from verify_preview_label_bundle_reproduction import reproduce_frame, verify_local
from test_author_preview_labels import synthetic_bundle


class BundleReproductionTests(unittest.TestCase):
    def test_reproduction_uses_exact_reference_time_and_raster(self):
        reference, frames = synthetic_bundle()
        data = b"synthetic bytes"
        metadata = {**frames[1], "sha256": hashlib.sha256(data).hexdigest()}
        snapshot = Path("snapshot.mp4")
        with patch("verify_preview_label_bundle_reproduction.decode_verified_png", return_value=data) as decode:
            row = reproduce_frame(snapshot, 1, metadata, reference)
        decode.assert_called_once_with(snapshot, 1, reference.times[1], reference.size)
        self.assertTrue(row["exactPngBytesAgree"])
        self.assertEqual(row["nativePts"], frames[1]["nativePts"])
        with patch("verify_preview_label_bundle_reproduction.decode_verified_png", return_value=b"other"):
            row = reproduce_frame(snapshot, 1, metadata, reference)
        self.assertFalse(row["exactPngBytesAgree"])

    def test_decode_failure_is_not_a_reproduction_disagreement(self):
        reference, frames = synthetic_bundle()
        with patch("verify_preview_label_bundle_reproduction.decode_verified_png",
                   side_effect=ValueError("PTS disagreement")):
            with self.assertRaisesRegex(ValueError, "PTS disagreement"):
                reproduce_frame(Path("snapshot.mp4"), 1, frames[1], reference)

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg/FFprobe")
    def test_actual_rotated_vfr_bundle_reproduces_exact_png_bytes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            clip, rotated, bundle = root / "clip.mp4", root / "rotated.mp4", root / "bundle"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            subprocess.run(["ffmpeg", "-v", "error", "-display_rotation", "90", "-i", str(clip),
                            "-c", "copy", str(rotated)], check=True)
            export_bundle(rotated, bundle, 3, 4)
            original = {p.name: p.read_bytes() for p in bundle.iterdir()}
            result = verify_local(rotated, bundle)
            self.assertEqual(result["status"], "exactPngReproduction")
            self.assertEqual(result["decodedSize"], [320, 180])
            self.assertEqual(result["exactPngAgreementCount"], 4)
            self.assertTrue(all(f["exactPngBytesAgree"] for f in result["frames"]))
            self.assertEqual(original, {p.name: p.read_bytes() for p in bundle.iterdir()})
            self.assertFalse(result["authenticatedReportBinding"])
            self.assertFalse(result["physicalValidation"])

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg/FFprobe")
    def test_consistent_but_wrong_image_hash_fails_reproduction_not_manifest_validation(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            clip, bundle = root / "clip.mp4", root / "bundle"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            export_bundle(clip, bundle, 0, 2)
            manifest_path = bundle / "manifest.json"
            manifest = json.loads(manifest_path.read_text())
            first, second = manifest["frames"]
            wrong = (bundle / second["file"]).read_bytes()
            self.assertNotEqual(first["sha256"], second["sha256"])
            (bundle / first["file"]).write_bytes(wrong)
            first["sha256"] = hashlib.sha256(wrong).hexdigest()
            manifest_path.write_text(json.dumps(manifest))
            decoded, identity = probe_local_clip(clip)
            self.assertEqual(len(read_bundle(bundle, bundle_reference(decoded, identity))), 2)
            command = [sys.executable, str(Path(__file__).with_name("verify_preview_label_bundle_reproduction.py")),
                       str(clip), str(bundle)]
            process = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(process.returncode, 2)
            result = json.loads(process.stdout)
            self.assertEqual(result["status"], "pngReproductionDisagreement")
            self.assertEqual(result["exactPngAgreementCount"], 1)
            self.assertFalse(result["frames"][0]["exactPngBytesAgree"])
            self.assertFalse(result["pixelEquivalenceOnDisagreementEstablished"])
            first["sha256"] = "a" * 64
            manifest_path.write_text(json.dumps(manifest))
            process = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(process.returncode, 1)
            self.assertEqual(process.stdout, "")


if __name__ == "__main__":
    unittest.main()
