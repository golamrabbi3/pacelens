"""Synthetic local H264 archive/source regressions; no device evidence."""
import hashlib
import json
import shutil
import subprocess
import tempfile
import unittest
import zlib
from pathlib import Path

from compare_preview_timestamps import decoded_times, rounded_us
from generate_frame_preview_fixtures import generate_clip
from probe_native_capture import probe_command, run_probe
from test_verify_preview_scene_archive import archive, entry
from test_verify_preview_scene_pixels import png, Raster
from verify_preview_archive_source import (comparison_exit_code, luma_evidence, range_evidence,
                                           renderer_summary, unique_frames, verify_source)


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



def lossless_full_range_clip(path):
    width, height = 960, 540
    ys = [bytes((x * 3 + y * 7 + offset) % 256 for y in range(height) for x in range(width))
          for offset in (0, 37)]
    uv = bytes([128]) * (width * height // 2)
    subprocess.run(["ffmpeg", "-v", "error", "-f", "rawvideo", "-pix_fmt", "yuv420p",
                    "-video_size", "960x540", "-framerate", "25", "-color_range", "pc",
                    "-i", "pipe:0", "-c:v", "libx264", "-qp", "0", "-threads", "1",
                    "-color_range", "pc", "-pix_fmt", "yuv420p", str(path)],
                   input=b"".join(y + uv for y in ys), check=True)
    return ys


def decimated_identity(pts, raw, crop, sample, rotation):
    left, top, width, height = crop
    sw, sh = sample
    # Construct unrotated decimation first; rotate independently of host grid.
    rows = [bytes(raw[(top + y * height // sh) * 960 + left + x * width // sw]
                  for x in range(sw)) for y in range(sh)]
    pixels = b"".join(row[::-1] for row in reversed(rows)) if rotation == 180 else bytes(
        value for column in reversed(list(zip(*rows))) for value in column)
    upright = (sw, sh) if rotation == 180 else (sh, sw)
    data = png(Raster(*upright, pixels))
    record = identity(pts, data)
    record.update(previewSize=list(upright), geometry={"kind": "androidDecodedLumaV1",
                  "decodedSize": [960, 540], "cropLTWH": crop, "sampleSize": sample,
                  "rotationDegrees": rotation, "decoderColorRange": "full"})
    return record, data


def full_range_fixture(clip, path):
    first, second = lossless_full_range_clip(clip)
    times = decoded_times(run_probe(probe_command(clip)))
    calibration, first_png = decimated_identity(times[0], first, [0, 0, 960, 540], [640, 360], 180)
    point, second_png = decimated_identity(times[1], second, [11, 19, 900, 450], [640, 320], 270)
    report = {"schemaVersion": 1, "reportType": "debugPreviewValidation", "experimental": True,
              "physicalValidation": False, "trajectory": {"rateStatus": None},
              "calibration": calibration, "acceptedPoints": [point], "recheckedUniquePreviews": 2}
    path.write_bytes(archive([entry("report.json", json.dumps(report).encode()),
                              entry(f'{calibration["timestampUs"]}.png', first_png),
                              entry(f'{point["timestampUs"]}.png', second_png)]))


def luma_log(data, pixel_format="yuv420p", color_range="unknown"):
    prefix = "[Parsed_showinfo_1 @ 0x123] "
    row = prefix + f"n: 0 pts: 1 fmt:{pixel_format} plane_checksum:[{zlib.adler32(data, 0):08X} ABCDEF00 ABCDEF00]"
    return (row + "\n" + prefix + f"color_range:{color_range} color_space:unknown\n").encode()


@unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "FFmpeg required")
class ArchiveSourceTests(unittest.TestCase):
    def test_full_range_lossless_180_and_270_with_decimation(self):
        with tempfile.TemporaryDirectory() as tmp:
            clip, path = Path(tmp) / "source.mp4", Path(tmp) / "preview.tar"
            full_range_fixture(clip, path)
            result = verify_source(path, clip)
        self.assertEqual(result["status"], "exactLumaAgreement")
        self.assertEqual([row["pixelCount"] for row in result["frames"]], [640 * 360, 640 * 320])
        for row in result["frames"]:
            self.assertEqual(row["sourceColorRange"], "pc")
            self.assertIn(row["sourcePixelFormat"], ("yuv420p", "yuvj420p"))
            self.assertTrue(row["sourcePlaneChecksumVerified"])
            self.assertEqual(row["meanSignedPreviewMinusSourceLuma"], 0)
            self.assertEqual(row["previewLumaDomain"], "rgbDerivedLuma")
            self.assertTrue(row["decoderSourceRangeReportsAgree"])

    def test_real_decoded_pixels_agree_and_altered_image_disagrees(self):
        with tempfile.TemporaryDirectory() as tmp:
            clip, path = Path(tmp) / "source.mp4", Path(tmp) / "preview.tar"
            generate_clip(clip)
            fixture(clip, path)
            result = verify_source(path, clip)
            self.assertEqual(result["status"], "exactLumaAgreement")
            self.assertEqual([row["decodedIndex"] for row in result["frames"]], [0, 1])
            self.assertTrue(result["calibrationGridAppliedToAll"])
            self.assertTrue(all("rendererRgbComparison" not in row for row in result["frames"]))
            self.assertEqual(result["frames"][1]["geometryEvidence"], "calibrationHypothesis")
            self.assertFalse(result["physicalValidation"])
            self.assertFalse(result["sourceVideoAuthenticated"])
            fixture(clip, path, changed=True)
            result = verify_source(path, clip)
            self.assertEqual(result["status"], "partialOrDisagreement")
            self.assertEqual(result["frames"][0]["differentPixels"], 0)
            self.assertGreater(result["frames"][1]["differentPixels"], 0)
            self.assertLess(result["frames"][1]["meanSignedPreviewMinusSourceLuma"], 0)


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


class RendererSummaryTests(unittest.TestCase):
    def test_no_renderer_report_does_not_pass_rgb(self):
        summary = renderer_summary([{"status": "exactLumaAgreement"}])
        self.assertEqual(summary["status"], "notReported")
        result = {"status": "exactLumaAgreement", "rendererRgbSummary": summary}
        self.assertEqual(comparison_exit_code(result, "luma"), 0)
        self.assertEqual(comparison_exit_code(result, "rgb"), 2)

    def test_reported_but_unavailable_and_legacy_remain_partial(self):
        pending = {"reportedRendererColor": {"matrix": "bt709"}, "status": "missingOrAmbiguousPts"}
        exact = {**pending, "rendererRgbComparison": {"status": "exactRgbAgreement"}}
        for rows in ([pending], [exact, {}], [exact, pending]):
            with self.subTest(rows=rows):
                summary = renderer_summary(rows)
                self.assertEqual(summary["status"], "partialOrDisagreement")
                self.assertEqual(summary["totalFrames"], len(rows))
                self.assertEqual(summary["uncomparedFrames"], len(rows) - summary["comparedFrames"])

    def test_all_reported_exact_or_disagreement(self):
        exact = {"reportedRendererColor": {"matrix": "bt709"},
                 "rendererRgbComparison": {"status": "exactRgbAgreement"}}
        self.assertEqual(renderer_summary([exact, exact])["status"], "exactRgbAgreement")
        changed = {**exact, "rendererRgbComparison": {"status": "rgbDisagreement"}}
        summary = renderer_summary([exact, changed])
        self.assertEqual(summary["status"], "partialOrDisagreement")
        self.assertEqual(summary["disagreementFrames"], 1)
        self.assertEqual(summary["exactFrames"], 1)
        self.assertEqual(summary["uncomparedFrames"], 0)


class LumaEvidenceTests(unittest.TestCase):
    def test_native_range_agreement_is_descriptive_and_unknown_stays_unknown(self):
        geometry = {"kind": "androidDecodedLumaV1", "decoderColorRange": "limited"}
        self.assertFalse(range_evidence(geometry, "pc")["decoderSourceRangeReportsAgree"])
        self.assertTrue(range_evidence(geometry, "tv")["decoderSourceRangeReportsAgree"])
        self.assertIsNone(range_evidence(geometry, "tv", False)["reportedDecoderColorRange"])
        geometry["decoderColorRange"] = "unknown"
        self.assertIsNone(range_evidence(geometry, "tv")["decoderSourceRangeReportsAgree"])
        geometry = {"kind": "iosDecodedLumaV1"}
        self.assertEqual(range_evidence(geometry, "pc")["previewLumaDomain"], "grayscalePngLuma")
        self.assertIsNone(range_evidence(geometry, "pc")["reportedDecoderColorRange"])

    def test_renderer_evidence_is_not_inferred_for_legacy_points(self):
        color = {"matrix": "bt601", "matrixSource": "fallback", "range": "limited"}
        geometry = {"kind": "androidDecodedLumaV1", "decoderColorRange": "unknown",
                    "rendererColor": color}
        self.assertEqual(range_evidence(geometry, "tv")["reportedRendererColor"], color)
        self.assertIsNone(range_evidence(geometry, "tv", False)["reportedRendererColor"])
        color["range"] = "full"
        with self.assertRaisesRegex(ValueError, "Invalid renderer range"):
            range_evidence(geometry, "tv")

    def test_checksum_protects_raw_extracted_plane(self):
        data = bytes([0, 16, 235, 255])
        evidence = luma_evidence(luma_log(data), data)
        self.assertEqual(evidence.color_range, "unknown")
        self.assertEqual(evidence.pixels, data)
        with self.assertRaisesRegex(ValueError, "checksum"):
            luma_evidence(luma_log(data), bytes([16, 16, 235, 235]))

    def test_unsupported_format_or_ambiguous_logs_fail_closed(self):
        data = bytes([1, 2, 3])
        for log in (luma_log(data, "yuv420p10le"), luma_log(data) * 2, b""):
            with self.subTest(log=log), self.assertRaises(ValueError):
                luma_evidence(log, data)
