"""Synthetic planar/chroma integrity and renderer comparisons (not device data)."""
import hashlib
import json
import shutil
import struct
import subprocess
import tempfile
import unittest
import zlib
from pathlib import Path

from compare_preview_timestamps import decoded_times, rounded_us
from preview_source_yuv import rgb_pixel, yuv_evidence
from probe_native_capture import probe_command, run_probe
from test_verify_preview_scene_archive import archive, entry
from test_verify_preview_scene_pixels import chunk
from verify_preview_archive_source import verify_source


def evidence_log(planes, fmt="yuv420p"):
    checks = " ".join(f"{zlib.adler32(p, 0):08X}" for p in planes)
    return f"[Parsed_showinfo_0 @ 0xa] n: 0 pts: 0 fmt:{fmt} plane_checksum:[{checks}]\n".encode()


class YuvEvidenceTests(unittest.TestCase):
    def test_odd_dimensions_and_every_plane_checked(self):
        planes = (bytes(range(15)), bytes(range(6)), bytes(range(6, 12)))
        data = b"".join(planes)
        log = evidence_log(planes)
        yuv = yuv_evidence(log, data, (5, 3))
        self.assertEqual(tuple(bytes(p) for p in yuv[:3]), planes)
        for i in (0, 15, 21):
            corrupt = data[:i] + bytes([data[i] ^ 1]) + data[i+1:]
            with self.subTest(i=i), self.assertRaisesRegex(ValueError, "plane checksum"):
                yuv_evidence(log, corrupt, (5, 3))
        with self.assertRaisesRegex(ValueError, "plane size"):
            yuv_evidence(log, data[:-1], (5, 3))

    def test_unsupported_and_ambiguous_evidence(self):
        planes = (b"abcd", b"e", b"f")
        for log in (evidence_log(planes, "yuv420p10le"), evidence_log(planes)*2, b""):
            with self.subTest(log=log), self.assertRaises(ValueError):
                yuv_evidence(log, b"".join(planes), (2, 2))

    def test_renderer_black_white_and_saturated_chroma(self):
        self.assertEqual(rgb_pixel(16, 128, 128, {"matrix": "bt2020", "range": "limited"}), (0, 0, 0))
        self.assertEqual(rgb_pixel(235, 128, 128, {"matrix": "bt2020", "range": "limited"}), (255, 255, 255))
        self.assertEqual(rgb_pixel(100, 90, 240, {"matrix": "bt601", "range": "full"}), (255, 33, 33))
        self.assertEqual(rgb_pixel(100, 240, 90, {"matrix": "bt709", "range": "limited"}), (30, 94, 255))


def colored_clip(path, full):
    # Alternating chroma columns distinguish absolute source positions, not crop-relative bins.
    y = bytes([100]) * (320*180)
    u = bytes([90, 240]) * (160*90//2)
    v = bytes([240, 90]) * (160*90//2)
    color_range = "pc" if full else "tv"
    subprocess.run(["ffmpeg", "-v", "error", "-f", "rawvideo", "-pix_fmt", "yuv420p",
                    "-video_size", "320x180", "-framerate", "25", "-color_range", color_range,
                    "-i", "pipe:0", "-c:v", "libx264", "-qp", "0", "-threads", "1",
                    "-color_range", color_range, "-pix_fmt", "yuv420p", str(path)],
                   input=y+u+v, check=True)


def colored_png(full, altered=False):
    palette = ((255, 33, 33), (47, 89, 255)) if full else ((255, 46, 18), (30, 94, 255))
    # 90-degree rotated 7x5 crop at (1,3); horizontal coded x is upright y.
    rows = [b"\0" + bytes((*palette[((1+y)//2)%2], 255))*5 for y in range(7)]
    if altered:
        rows[0] = b"\0" + b"\x00\x00\x00\xff" + rows[0][5:]
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 5, 7, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(b"".join(rows))) + chunk(b"IEND", b""))


def make_archive(path, pts, full, altered=False):
    data = colored_png(full, altered)
    color = {"matrix": "bt601" if full else "bt709", "matrixSource": "reported",
             "range": "full" if full else "limited"}
    geometry = {"kind": "androidDecodedLumaV1", "decodedSize": [320, 180],
                "cropLTWH": [1, 3, 7, 5], "sampleSize": [7, 5], "rotationDegrees": 90,
                "decoderColorRange": color["range"], "rendererColor": color}
    point = {"timestampUs": rounded_us(pts), "nativePts": [str(pts.numerator), pts.denominator],
             "previewPngSha256": hashlib.sha256(data).hexdigest(), "geometry": geometry, "previewSize": [5, 7]}
    report = {"schemaVersion": 1, "reportType": "debugPreviewValidation", "experimental": True,
              "physicalValidation": False, "calibration": point, "acceptedPoints": [],
              "trajectory": {"rateStatus": None}, "recheckedUniquePreviews": 1}
    path.write_bytes(archive([entry("report.json", json.dumps(report).encode()),
                              entry(f'{point["timestampUs"]}.png', data)]))


@unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "FFmpeg required")
class RendererIntegrationTests(unittest.TestCase):
    def test_full_and_limited_rotated_odd_crop_rgb_reproduction(self):
        for full in (True, False):
            with self.subTest(full=full), tempfile.TemporaryDirectory() as tmp:
                clip, path = Path(tmp)/"clip.mp4", Path(tmp)/"preview.tar"
                colored_clip(clip, full)
                pts = decoded_times(run_probe(probe_command(clip)))[0]
                make_archive(path, pts, full)
                row = verify_source(path, clip)["frames"][0]
                self.assertTrue(row["sourceChromaPlaneChecksumsVerified"])
                self.assertEqual(row["rendererRgbComparison"]["status"], "exactRgbAgreement")
                self.assertEqual(row["rendererRgbComparison"]["differentPixels"], 0)
                make_archive(path, pts, full, altered=True)
                changed = verify_source(path, clip)["frames"][0]["rendererRgbComparison"]
                self.assertEqual(changed["differentPixels"], 1)
                self.assertEqual(changed["status"], "rgbDisagreement")
