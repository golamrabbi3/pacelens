"""Bounded, checksum-verified planar 8-bit YUV and Android renderer hypothesis."""
from __future__ import annotations

import math
import re
import zlib
from array import array
from fractions import Fraction
from pathlib import Path
from typing import NamedTuple

from export_preview_label_frames import SHOWINFO, run_decode, selected_decode_command, verified_decode
from verify_preview_validation import require

MATRICES = {"bt601": (0.299, 0.114), "bt709": (0.2126, 0.0722), "bt2020": (0.2627, 0.0593)}


class DecodedYuv(NamedTuple):
    y: memoryview
    u: memoryview
    v: memoryview
    pixel_format: str
    color_range: str | None


def plane_sizes(size: tuple[int, int]) -> tuple[int, int]:
    w, h = size
    require(1 <= w <= 4096 and 1 <= h <= 4096, "YUV raster exceeds bounds")
    return w * h, ((w + 1) // 2) * ((h + 1) // 2)


def split_planes(data: bytes, size: tuple[int, int]) -> tuple[memoryview, ...]:
    y, c = plane_sizes(size)
    require(len(data) == y + 2*c, "Decoded YUV plane size disagrees")
    view = memoryview(data)
    return view[:y], view[y:y+c], view[y+c:]


def yuv_evidence(log: bytes, data: bytes, size: tuple[int, int]) -> DecodedYuv:
    info = log.decode("utf-8", errors="replace")
    rows = re.findall(SHOWINFO + r"n:\s*\d+\s+pts:\s*\d+[^\n]*?\bfmt:(\S+)"
                      r"[^\n]*?\bplane_checksum:\[([0-9A-Fa-f]{8}) ([0-9A-Fa-f]{8}) ([0-9A-Fa-f]{8})\]",
                      info, re.MULTILINE)
    require(len(rows) == 1, "Missing or ambiguous decoded YUV checksums")
    pixel_format, *checksums = rows[0]
    require(pixel_format in ("yuv420p", "yuvj420p"), "Require decoded 8-bit planar 4:2:0")
    planes = split_planes(data, size)
    require(all(zlib.adler32(p, 0) == int(c, 16) for p, c in zip(planes, checksums)),
            "Extracted YUV differs from decoded plane checksum")
    ranges = re.findall(SHOWINFO + r"color_range:(\S+)", info, re.MULTILINE)
    require(len(ranges) <= 1, "Ambiguous decoded color range")
    return DecodedYuv(*planes, pixel_format, ranges[0] if ranges else None)


def decode_yuv(snapshot: Path, index: int, pts: Fraction, size: tuple[int, int]) -> DecodedYuv:
    y, c = plane_sizes(size)
    command = selected_decode_command(snapshot, index, "showinfo",
                                      ["-c:v", "rawvideo", "-threads", "1",
                                       "-pix_fmt", "+", "-f", "rawvideo", "pipe:1"])
    data, log = run_decode(command, max_output_bytes=y+2*c)
    verified_decode(log, pts, size)
    return yuv_evidence(log, data, size)


def channel(value: float) -> int:
    return max(0, min(255, math.floor(value + 0.5)))


def rgb_pixel(y: int, u: int, v: int, color: dict) -> tuple[int, int, int]:
    kr, kb = MATRICES[color["matrix"]]
    full = color["range"] == "full"
    luma = float(y) if full else (y - 16) * (255.0 / 219)
    scale = 1.0 if full else 255.0 / 224
    cb, cr = (u - 128) * scale, (v - 128) * scale
    red = luma + 2 * (1 - kr) * cr
    blue = luma + 2 * (1 - kb) * cb
    green = (luma - kr * red - kb * blue) / (1 - kr - kb)
    return channel(red), channel(green), channel(blue)


def sampled_rgb(source: DecodedYuv, width: int, offset: int, color: dict) -> tuple[int, int, int]:
    y, x = divmod(offset, width)
    chroma = (y // 2) * ((width + 1) // 2) + x // 2
    return rgb_pixel(source.y[offset], source.u[chroma], source.v[chroma], color)


def rgb_metrics(rgba: bytes, source: DecodedYuv, width: int, offsets: array, color: dict) -> dict:
    require(len(rgba) == 4 * len(offsets) and len(offsets) > 0, "Preview/grid size mismatch")
    total = changed = maximum = 0
    for i, offset in enumerate(offsets):
        expected = sampled_rgb(source, width, offset, color)
        distances = [abs(rgba[4*i+c] - expected[c]) for c in range(3)]
        changed += any(distances)
        total += sum(distances)
        maximum = max(maximum, *distances)
    return {"status": "exactRgbAgreement" if not changed else "rgbDisagreement",
            "differentPixels": changed, "pixelCount": len(offsets),
            "meanAbsoluteChannelDifference": total / (3 * len(offsets)),
            "maximumAbsoluteChannelDifference": maximum}
