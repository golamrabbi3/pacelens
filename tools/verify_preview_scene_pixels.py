"""Reproduce draft scene diagnostics from locally supplied digest-matched PNGs."""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
import tempfile
from collections import defaultdict
from pathlib import Path
from typing import NamedTuple

from export_preview_label_frames import run_decode, verify_png
from preview_label_bundles import bounded_bytes, bounded_json
from verify_preview_validation import (MAX_BYTES, dimensions, native_time, preview_digest,
                                       rechecked_identity_count, require, verify)

MAX_SCENE_FRAMES = 64
MAX_PREVIEW_PNG = 4 * 1024 * 1024
PATCH_COUNT = 49


class Raster(NamedTuple):
    width: int
    height: int
    pixels: bytes

    def centred(self, x: int, y: int) -> tuple[int, ...]:
        values = [self.pixels[row * self.width + column]
                  for row in range(y - 3, y + 4) for column in range(x - 3, x + 4)]
        total = sum(values)
        return tuple(PATCH_COUNT * value - total for value in values)


class Patch(NamedTuple):
    x: int
    y: int
    quadrant: int
    values: tuple[int, ...]

    def difference(self, frame: Raster, dx: int, dy: int) -> int:
        candidate = frame.centred(self.x + dx, self.y + dy)
        return sum(abs(a - b) for a, b in zip(self.values, candidate))


def decode_rgba(path: Path) -> bytes:
    data, _ = run_decode(["ffmpeg", "-hide_banner", "-nostdin", "-v", "error", "-xerror",
                          "-max_alloc", str(16 * 1024 * 1024), "-protocol_whitelist", "file",
                          "-f", "png_pipe", "-threads", "1", "-max_pixels", str(640 * 640),
                          "-i", str(path), "-map", "0:v:0", "-frames:v", "1",
                          "-c:v", "rawvideo", "-threads", "1", "-pix_fmt", "rgba",
                          "-f", "rawvideo", "pipe:1"])
    return data


def read_rgba(directory: Path, identity: dict, size: tuple[int, int]) -> bytes:
    native_time(identity)
    data = bounded_bytes(directory / f'{identity["timestampUs"]}.png', MAX_PREVIEW_PNG)
    require(hashlib.sha256(data).hexdigest() == preview_digest(identity), "Preview PNG digest mismatch")
    verify_png(data, size)
    with tempfile.TemporaryDirectory(prefix="pacelens-scene-") as tmp:
        path = Path(tmp) / "preview.png"
        path.write_bytes(data)
        rgba = decode_rgba(path)
    require(len(rgba) == size[0] * size[1] * 4 and all(a == 255 for a in rgba[3::4]),
            "Expected opaque bounded RGBA preview")
    return rgba


def grayscale_raster(rgba: bytes, size: tuple[int, int]) -> Raster:
    return Raster(*size, bytes((77*r + 150*g + 29*b) >> 8 for r, g, b in
                               zip(rgba[::4], rgba[1::4], rgba[2::4])))


def read_raster(directory: Path, identity: dict, size: tuple[int, int]) -> Raster:
    return grayscale_raster(read_rgba(directory, identity, size), size)


def reference_patches(frame: Raster) -> list[Patch]:
    if min(frame.width, frame.height) < 32:
        return []
    patches = []
    for row in range(4):
        for col in range(4):
            x, y = (2*col + 1)*frame.width//8, (2*row + 1)*frame.height//8
            values = frame.centred(x, y)
            if sum(v*v for v in values) >= 64 * PATCH_COUNT**3:
                patches.append(Patch(x, y, row//2*2 + col//2, values))
    return patches


def distributed(patches: list[Patch]) -> bool:
    return len(patches) >= 6 and len({p.quadrant for p in patches}) >= 3


def patch_vote(patch: Patch, frame: Raster) -> tuple[int, int] | None:
    if not (6 <= patch.x < frame.width - 6 and 6 <= patch.y < frame.height - 6):
        return None
    minima = sorted((patch.difference(frame, dx, dy), dx, dy)
                    for dy in range(-3, 4) for dx in range(-3, 4))
    best, dx, dy = minima[0]
    margin = minima[1][0] - best
    if best > 12 * PATCH_COUNT**2 or margin < 4 * PATCH_COUNT**2 or max(abs(dx), abs(dy)) == 3:
        return None
    return dx, dy


def coherent_shift(patches: list[Patch], frame: Raster) -> tuple[int, int] | None:
    votes = defaultdict(list)
    for patch in patches:
        shift = patch_vote(patch, frame)
        if shift is not None:
            votes[shift].append(patch)
    for shift, group in votes.items():
        if 3 * len(group) >= 2 * len(patches) and distributed(group):
            return shift
    return None


def compare_frame(patches: list[Patch], frame: Raster, timestamp: int) -> dict:
    changed = sum(p.difference(frame, 0, 0) > 12 * PATCH_COUNT**2 for p in patches)
    shift = coherent_shift(patches, frame)
    return {"timestampUs": timestamp, "changedPatches": changed,
            "coherentShiftPreviewPixels": None if shift is None else list(shift)}


def scene_inputs(report: dict) -> tuple[dict, list[dict], tuple[int, int], str]:
    result = verify(report)
    require(result["status"] == "mathReproduced" and
            result.get("availableReportGates", {}).get("sceneProvenance") == "reportedConsistent",
            "Require available rate with complete scene provenance")
    count = rechecked_identity_count(report)
    require(count <= MAX_SCENE_FRAMES, "Scene exceeds 64 unique preview budget")
    calibration = report["calibration"]
    points = [p for p in report["acceptedPoints"] if p["timestampUs"] != calibration["timestampUs"]]
    return calibration, points, dimensions(calibration["previewSize"], 2, 1, 640), result["previewGeometryEvidence"]


def summarize_scene(patches: list[Patch], rows: list[dict]) -> dict:
    if not rows:
        return {"referencePatchCount": len(patches), "comparedFrames": 0,
                "maximumChangedPatches": None, "worstTimeUs": None, "coherentFrames": None,
                "largestShiftPreviewPixels": None, "largestShiftTimeUs": None}
    return compared_summary(patches, rows)


def compared_summary(patches: list[Patch], rows: list[dict]) -> dict:
    maximum = max(rows, key=lambda row: row["changedPatches"])
    coherent = [row for row in rows if row["coherentShiftPreviewPixels"] is not None]
    largest = max(coherent, key=lambda row: sum(x*x for x in row["coherentShiftPreviewPixels"]),
                  default=None)
    return {"referencePatchCount": len(patches), "comparedFrames": len(rows),
            "maximumChangedPatches": maximum["changedPatches"],
            "worstTimeUs": maximum["timestampUs"] if maximum["changedPatches"] else None,
            "coherentFrames": len(coherent),
            "largestShiftPreviewPixels": largest["coherentShiftPreviewPixels"] if largest else None,
            "largestShiftTimeUs": largest["timestampUs"] if largest else None}


def compare_previews(directory: Path, points: list[dict], size: tuple[int, int],
                     patches: list[Patch]) -> list[dict]:
    rows = []
    for point in points:
        frame = read_raster(directory, point, size)
        if distributed(patches):
            rows.append(compare_frame(patches, frame, point["timestampUs"]))
    return rows


def reproduce(report: dict, directory: Path) -> dict:
    calibration, points, size, evidence = scene_inputs(report)
    patches = reference_patches(read_raster(directory, calibration, size))
    rows = compare_previews(directory, points, size, patches)
    summary = summarize_scene(patches, rows)
    agrees = distributed(patches) and all(report["scene"][k] == v for k, v in summary.items())
    return {"schemaVersion": 1, "reportType": "previewScenePixelReproduction",
            "status": "sceneMathReproduced" if agrees else "sceneMathDisagreement",
            "referenceTextureDistributed": distributed(patches), "summary": summary, "frames": rows,
            "digestMatchedPngs": len(points) + 1, "previewGeometryEvidence": evidence,
            "sourceVideoAuthenticated": False,
            "physicalValidation": False}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("preview_directory", type=Path)
    args = parser.parse_args()
    try:
        result = reproduce(bounded_json(args.report, MAX_BYTES), args.preview_directory)
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        print(f"Cannot reproduce preview scene: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result, allow_nan=False))
    return 0 if result["status"] == "sceneMathReproduced" else 2


if __name__ == "__main__":
    raise SystemExit(main())
