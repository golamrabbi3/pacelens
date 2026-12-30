"""Synthetic local H264 archive/source regressions; no device evidence."""
import hashlib
import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from compare_preview_timestamps import decoded_times, rounded_us
from generate_frame_preview_fixtures import generate_clip
from probe_native_capture import probe_command, run_probe
from test_verify_preview_scene_archive import archive, entry
from test_verify_preview_scene_pixels import png, Raster
from verify_preview_archive_source import unique_frames, verify_source


def identity(pts, data):
    return {"timestampUs": rounded_us(pts), "nativePts": [str(pts.numerator), pts.denominator],
            "previewPngSha256": hashlib.sha256(data).hexdigest()}


def rotated_crop(raw):
    # Independently construct a clockwise 90-degree rotation of a 90x60 crop.
    pixels = bytes(raw[(20 + 59 - x) * 320 + 10 + y]
                   for y in range(90) for x in range(60))
    return png(Raster(60, 90, pixels))


def rotated_geometry():
    return {"previewSize": [60, 90], "geometry": {"kind": "androidDecodedLumaV1",
            "decodedSize": [320, 180], "cropLTWH": [10, 20, 90, 60],
            "sampleSize": [90, 60], "rotationDegrees": 90}}


def fixture(clip, path, changed=False, mode="legacy"):
    # Fixture assembly deliberately exceeds 13 lines to keep the actual
    # decoded raster, report and archive members visibly paired.
    reference = run_probe(probe_command(clip))
    pts = decoded_times(reference)[:2]
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(clip), "-vf", "extractplanes=y",
                                   "-frames:v", "2", "-f", "rawvideo", "-pix_fmt", "gray", "-"])
    size = 320 * 180
    frames = [png(Raster(320, 180, raw[:size])),
              png(Raster(320, 180, bytes(size) if changed else raw[size:]))]
    if mode == "rotated":
        frames[1] = rotated_crop(raw[size:])
    calibration, point = [identity(t, data) for t, data in zip(pts, frames)]
    calibration.update(previewSize=[320, 180], geometry={"kind": "iosDecodedLumaV1",
                       "decodedSize": [320, 180], "cropLTWH": [0, 0, 320, 180],
                       "sampleSize": [320, 180], "rotationDegrees": 0})
    if mode == "rotated":
        point.update(rotated_geometry())
    elif mode == "unmapped":
        point.update(previewSize=[320, 180], geometry=None)
    elif mode == "incomplete":
        point.update(previewSize=[320, 180])
    report = {"schemaVersion": 1, "reportType": "debugPreviewValidation", "experimental": True,
              "physicalValidation": False, "trajectory": {"rateStatus": None},
              "calibration": calibration, "acceptedPoints": [point], "recheckedUniquePreviews": 2}
    path.write_bytes(archive([entry("report.json", json.dumps(report).encode()),
                              *[entry(f'{p["timestampUs"]}.png', data)
                                for p, data in zip([calibration, point], frames)]]))


@unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "FFmpeg required")
class ArchiveSourceTests(unittest.TestCase):
    def test_real_decoded_pixels_agree_and_altered_image_disagrees(self):
        with tempfile.TemporaryDirectory() as tmp:
            clip, path = Path(tmp) / "source.mp4", Path(tmp) / "preview.tar"
            generate_clip(clip)
            fixture(clip, path)
            result = verify_source(path, clip)
            self.assertEqual(result["status"], "exactLumaAgreement")
            self.assertEqual([row["decodedIndex"] for row in result["frames"]], [0, 1])
            self.assertTrue(result["calibrationGridAppliedToAll"])
            self.assertEqual(result["frames"][1]["geometryEvidence"], "calibrationHypothesis")
            self.assertFalse(result["physicalValidation"])
            self.assertFalse(result["sourceVideoAuthenticated"])
            fixture(clip, path, changed=True)
            result = verify_source(path, clip)
            self.assertEqual(result["status"], "partialOrDisagreement")
            self.assertEqual(result["frames"][0]["differentPixels"], 0)
            self.assertGreater(result["frames"][1]["differentPixels"], 0)


    def test_reported_rotated_crop_uses_its_own_grid(self):
        with tempfile.TemporaryDirectory() as tmp:
            clip, path = Path(tmp) / "source.mp4", Path(tmp) / "preview.tar"
            generate_clip(clip)
            fixture(clip, path, mode="rotated")
            result = verify_source(path, clip)
        self.assertEqual(result["status"], "exactLumaAgreement")
        self.assertFalse(result["calibrationGridAppliedToAll"])
        self.assertEqual(result["frames"][1]["geometryEvidence"], "reported")
        self.assertEqual(result["frames"][1]["pixelCount"], 60 * 90)

    def test_explicit_unmapped_is_not_a_calibration_hypothesis(self):
        with tempfile.TemporaryDirectory() as tmp:
            clip, path = Path(tmp) / "source.mp4", Path(tmp) / "preview.tar"
            generate_clip(clip)
            fixture(clip, path, mode="unmapped")
            result = verify_source(path, clip)
        self.assertEqual(result["status"], "partialOrDisagreement")
        self.assertFalse(result["calibrationGridAppliedToAll"])
        self.assertEqual(result["frames"][1]["geometryEvidence"], "reported")
        self.assertEqual(result["frames"][1]["status"], "geometryUnavailable")

    def test_incomplete_geometry_fails_closed(self):
        with tempfile.TemporaryDirectory() as tmp:
            clip, path = Path(tmp) / "source.mp4", Path(tmp) / "preview.tar"
            generate_clip(clip)
            fixture(clip, path, mode="incomplete")
            with self.assertRaisesRegex(ValueError, "Incomplete preview geometry"):
                verify_source(path, clip)


class FrameGeometryTests(unittest.TestCase):
    def test_duplicate_legacy_calibration_does_not_erase_geometry(self):
        calibration = {"timestampUs": 0, **rotated_geometry()}
        report = {"calibration": calibration, "acceptedPoints": [{"timestampUs": 0}]}
        self.assertEqual(unique_frames(report), [calibration])

    def test_duplicate_conflicting_geometry_is_rejected(self):
        calibration = {"timestampUs": 0, **rotated_geometry()}
        point = {"timestampUs": 0, "previewSize": [60, 90], "geometry": None}
        with self.assertRaisesRegex(ValueError, "Conflicting geometry"):
            unique_frames({"calibration": calibration, "acceptedPoints": [point]})
