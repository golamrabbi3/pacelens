"""Synthetic decoded source/appearance archive scope regressions."""
import copy
import json
import shutil
import subprocess
import tempfile
import unittest
from fractions import Fraction
from pathlib import Path

from compare_preview_timestamps import decoded_times
from generate_frame_preview_fixtures import generate_clip
from probe_native_capture import probe_command, run_probe
from test_verify_preview_archive_source import identity, fixture
from test_verify_preview_scene_archive import archive, entry
from test_verify_preview_scene_pixels import png, Raster
from verify_preview_archive_source import comparison_exit_code, verify_source


def decoded_pngs(clip):
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(clip),
                                   "-vf", "extractplanes=y", "-frames:v", "4",
                                   "-f", "rawvideo", "-pix_fmt", "gray", "-"])
    size = 320 * 180
    if len(raw) != 4 * size:
        raise ValueError("Synthetic fixture decode incomplete")
    return [png(Raster(320, 180, raw[i:i + size])) for i in range(0, len(raw), size)]


def frame_record(pts, data):
    return {**identity(pts, data), "previewSize": [320, 180],
            "geometry": {"kind": "iosDecodedLumaV1", "decodedSize": [320, 180],
                         "cropLTWH": [0, 0, 320, 180], "sampleSize": [320, 180],
                         "rotationDegrees": 0, "trackPixelAspect": None, "decoderPixelAspect": None}}


def review(seed, target):
    return {"kind": "reciprocalPatchV1", "seed": copy.deepcopy(seed),
            "target": copy.deepcopy(target), "seedPreviewPoint": [40, 40],
            "proposedPreviewPoint": [41, 40], "reviewedPreviewPoint": [42, 40],
            "reviewStatus": "rejected", "seedIncludedInRecheck": True,
            "targetIncludedInRecheck": False,
            "reciprocal": {"forwardCorrelation": 0.95, "forwardMargin": 0.1,
                           "reverseCorrelation": 0.95, "reverseMargin": 0.1,
                           "reverseResidualPixels": 1}}


def report_for(records):
    calibration, first, extra, last = records
    return {"schemaVersion": 1, "reportType": "debugPreviewValidation",
            "experimental": True, "physicalValidation": False, "profile": "automatic",
            "videoMetadata": {"durationUs": 300000},
            "trajectory": {"rateStatus": None}, "calibration": calibration,
            "window": {"startUs": first["timestampUs"], "endUs": last["timestampUs"]},
            "acceptedPoints": [{**first, "previewPoint": [40, 40]},
                               {**last, "previewPoint": [45, 40]}],
            "recheckedUniquePreviews": 3, "appearanceReviews": [review(calibration, extra)],
            "archiveAppearanceFrames": [extra]}


def appearance_fixture(clip, path, *, altered=False, absent_pts=False, corrupt=False):
    times = decoded_times(run_probe(probe_command(clip)))[:4]
    frames = decoded_pngs(clip)
    if absent_pts:
        times[2] = Fraction(17, 1000)
    if altered:
        frames[2] = png(Raster(320, 180, bytes(320 * 180)))
    records = [frame_record(t, data) for t, data in zip(times, frames)]
    report = report_for(records)
    if corrupt:
        frames[2] = b"corrupt"
    path.write_bytes(archive([entry("report.json", json.dumps(report).encode()),
                              *[entry(f'{p["timestampUs"]}.png', data)
                                for p, data in zip(records, frames)]]))


@unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "FFmpeg required")
class ArchiveSourceAppearanceTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.clip = Path(temp.name) / "source.mp4"
        self.path = Path(temp.name) / "preview.tar"
        generate_clip(self.clip)

    def test_expanded_scope_matches_exact_source_without_measurement_admission(self):
        appearance_fixture(self.clip, self.path)
        default = verify_source(self.path, self.clip)
        result = verify_source(self.path, self.clip, include_appearance=True)
        appearance = result.pop("appearanceComparison")
        self.assertEqual(result, default)
        self.assertEqual([row["decodedIndex"] for row in result["frames"]], [0, 1, 3])
        self.assertEqual(appearance["status"], "exactLumaAgreement")
        self.assertEqual(appearance["frames"][0]["decodedIndex"], 2)
        self.assertTrue(appearance["frames"][0]["sourcePlaneChecksumVerified"])
        self.assertEqual(comparison_exit_code({**result, "appearanceComparison": appearance}, "luma"), 0)
        self.assertFalse(result["physicalValidation"])
        self.assertFalse(result["sourceVideoAuthenticated"])

    def test_disagreement_and_unavailable_pts_do_not_change_measurement_status(self):
        for options, expected in (({"altered": True}, "lumaDisagreement"),
                                  ({"absent_pts": True}, "missingOrAmbiguousPts")):
            with self.subTest(options=options):
                appearance_fixture(self.clip, self.path, **options)
                result = verify_source(self.path, self.clip, include_appearance=True)
                self.assertEqual(result["status"], "exactLumaAgreement")
                self.assertEqual(result["appearanceComparison"]["frames"][0]["status"], expected)
                self.assertEqual(comparison_exit_code(result, "luma"), 2)

    def test_corrupt_extra_fails_closed_when_selected(self):
        appearance_fixture(self.clip, self.path, corrupt=True)
        self.assertEqual(verify_source(self.path, self.clip)["status"], "exactLumaAgreement")
        with self.assertRaisesRegex(ValueError, "digest mismatch"):
            verify_source(self.path, self.clip, include_appearance=True)

    def test_requested_extra_scope_requires_nonempty_manifest(self):
        fixture(self.clip, self.path)
        result = verify_source(self.path, self.clip, include_appearance=True)
        self.assertEqual(result["appearanceComparison"]["status"], "notPresent")
        self.assertEqual(comparison_exit_code(result, "luma"), 2)
        self.assertEqual(comparison_exit_code(result, "rgb"), 2)


class AppearanceExitTests(unittest.TestCase):
    def test_rgb_requires_both_scopes_to_match(self):
        measurement = {"rendererRgbSummary": {"status": "exactRgbAgreement"}}
        for status in ("notReported", "partialOrDisagreement", "exactRgbAgreement"):
            result = {**measurement, "appearanceComparison": {"rendererRgbSummary": {"status": status}}}
            self.assertEqual(comparison_exit_code(result, "rgb"), 0 if status == "exactRgbAgreement" else 2)
