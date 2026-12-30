"""Synthetic local PNG and scene arithmetic regressions; not device evidence."""
import hashlib
import random
import shutil
import struct
import tempfile
import unittest
import zlib
from pathlib import Path

from test_verify_preview_validation import available_evidence_fixture, report_point_geometry
from verify_preview_scene_pixels import Raster, coherent_shift, reference_patches, reproduce, scene_inputs


def textured() -> Raster:
    rng = random.Random(155)
    return Raster(100, 100, bytes(rng.randrange(256) for _ in range(10000)))


def shifted(frame: Raster, dx: int, dy: int) -> Raster:
    return Raster(frame.width, frame.height, bytes(
        frame.pixels[(y-dy) % frame.height * frame.width + (x-dx) % frame.width]
        for y in range(frame.height) for x in range(frame.width)))


def chunk(kind: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def png(frame: Raster, alpha: int = 255) -> bytes:
    rows = [b"\0" + b"".join(bytes((v, v, v, alpha)) for v in
            frame.pixels[y*frame.width:(y+1)*frame.width]) for y in range(frame.height)]
    return (b"\x89PNG\r\n\x1a\n" +
            chunk(b"IHDR", struct.pack(">IIBBBBB", frame.width, frame.height, 8, 6, 0, 0, 0)) +
            chunk(b"IDAT", zlib.compress(b"".join(rows))) + chunk(b"IEND", b""))


def write_fixture(directory: Path, frames: list[Raster], alpha: int = 255) -> dict:
    report = available_evidence_fixture()
    for identity, frame in zip(report["acceptedPoints"], frames):
        data = png(frame, alpha)
        (directory / f'{identity["timestampUs"]}.png').write_bytes(data)
        identity["previewPngSha256"] = hashlib.sha256(data).hexdigest()
    report["calibration"]["previewPngSha256"] = report["acceptedPoints"][0]["previewPngSha256"]
    report["scene"].update(referencePatchCount=16, worstTimeUs=None, largestShiftTimeUs=100000)
    return report


class SceneMathTests(unittest.TestCase):
    def test_reference_patch_and_coherent_shift(self):
        frame = textured()
        patches = reference_patches(frame)
        self.assertEqual(len(patches), 16)
        self.assertEqual(coherent_shift(patches, frame), (0, 0))
        self.assertEqual(coherent_shift(patches, shifted(frame, 2, -1)), (2, -1))
        self.assertIsNone(coherent_shift(patches, shifted(frame, 3, 0)))

    def test_incompatible_geometry_rejected_before_scene_decode(self):
        report = report_point_geometry(available_evidence_fixture())
        report["acceptedPoints"][1]["geometry"]["rotationDegrees"] = 180
        with self.assertRaisesRegex(ValueError, "geometry disagrees"):
            scene_inputs(report)

    def test_missing_provenance_rejects_before_decoding(self):
        with self.assertRaisesRegex(ValueError, "complete scene provenance"):
            scene_inputs(available_evidence_fixture())

    def test_frame_budget_rejects_before_decoding(self):
        report = available_evidence_fixture()
        report["acceptedPoints"] = [{"timestampUs": i*100000, "nativePts": [str(i), 10],
                                     "previewPoint": [79-i, 10], "previewPngSha256": "0"*64}
                                    for i in range(65)]
        report["window"]["endUs"] = 6400000
        report["videoMetadata"]["durationUs"] = 6500000
        report["recheckedUniquePreviews"] = 65
        report["scene"].update(referencePatchCount=16, worstTimeUs=None, largestShiftTimeUs=100000,
                               comparedFrames=64, coherentFrames=64)
        report["trajectory"].update(debugSignedProjectedMetresPerSecond=1, debugProjectedKph=3.6)
        report["trajectory"]["quality"].update(acceptedCount=65, candidateCount=65, retainedCount=65)
        with self.assertRaisesRegex(ValueError, "64 unique preview budget"):
            scene_inputs(report)

    def test_textureless_has_no_patches(self):
        self.assertEqual(reference_patches(Raster(100, 100, bytes(10000))), [])


@unittest.skipUnless(shutil.which("ffmpeg"), "FFmpeg required")
class ScenePixelTests(unittest.TestCase):
    def test_exact_pngs_reproduce_report(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = write_fixture(directory, [textured()] * 4)
            result = reproduce(report, directory)
            self.assertEqual(result["status"], "sceneMathReproduced")
            self.assertEqual(result["digestMatchedPngs"], 4)
            self.assertFalse(result["physicalValidation"])
            self.assertFalse(result["sourceVideoAuthenticated"])

    def test_real_shift_disagrees_with_zero_report(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            frame = textured()
            report = write_fixture(directory, [frame, shifted(frame, 2, -1), frame, frame])
            result = reproduce(report, directory)
            self.assertEqual(result["status"], "sceneMathDisagreement")
            self.assertEqual(result["summary"]["largestShiftPreviewPixels"], [2, -1])
            self.assertEqual(result["summary"]["largestShiftTimeUs"], 100000)

    def test_wrong_bytes_and_missing_file_reject(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = write_fixture(directory, [textured()] * 4)
            path = directory / "100000.png"
            path.write_bytes(b"wrong")
            with self.assertRaisesRegex(ValueError, "digest mismatch"):
                reproduce(report, directory)
            path.unlink()
            with self.assertRaises(FileNotFoundError):
                reproduce(report, directory)

    def test_transparent_png_rejects(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = write_fixture(directory, [textured()] * 4, alpha=254)
            with self.assertRaisesRegex(ValueError, "opaque"):
                reproduce(report, directory)

    def test_textureless_report_disagrees_without_inventing_comparisons(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = write_fixture(directory, [Raster(100, 100, bytes(10000))] * 4)
            result = reproduce(report, directory)
            self.assertEqual(result["status"], "sceneMathDisagreement")
            self.assertEqual(result["summary"]["comparedFrames"], 0)
            self.assertEqual(result["frames"], [])


if __name__ == "__main__":
    unittest.main()
