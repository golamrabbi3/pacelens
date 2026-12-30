"""Compare private archive PNG luma with independently decoded local source PTS.

The reported calibration grid is a hypothesis for all preview identities.
Equality or disagreement is descriptive, not device identity or physical validation.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import tarfile
import tempfile
from array import array
from fractions import Fraction
from pathlib import Path

from compare_preview_timestamps import TimingIndex, decoded_times, raster_size, timing_index
from export_preview_label_frames import SHOWINFO, run_decode, selected_decode_command, verified_decode
from probe_native_capture import probe_command, run_probe, snapshot_clip
from probe_preview_validation import local_identity
from verify_preview_scene_archive import archive_report
from verify_preview_scene_pixels import read_raster
from verify_preview_validation import PreviewRaster, native_time, require


def decode_luma(snapshot: Path, index: int, pts: Fraction, size: tuple[int, int]) -> bytes:
    command = selected_decode_command(snapshot, index, "showinfo,extractplanes=y",
                                      ["-c:v", "rawvideo", "-threads", "1",
                                       "-pix_fmt", "gray", "-f", "rawvideo", "pipe:1"])
    data, log = run_decode(command)
    verified_decode(log, pts, size)
    formats = re.findall(SHOWINFO + r"n:\s*\d+\s+pts:\s*\d+[^\n]*?\bfmt:(\S+)",
                         log.decode("utf-8", errors="replace"), re.MULTILINE)
    require(formats == ["yuv420p"], "Require independently decoded 8-bit yuv420p source")
    require(len(data) == size[0] * size[1], "Decoded luma plane size disagrees")
    return data


def grid_offsets(grid: PreviewRaster) -> array:
    offsets = array("I")
    width, height = grid.upright
    for y in range(height):
        for x in range(width):
            sx, sy = grid.coded_bin(x, y)
            offsets.append(sy * grid.decoded_size[0] + sx)
    return offsets


def luma_metrics(actual: bytes, source: bytes, offsets: array) -> dict:
    require(len(actual) == len(offsets), "Preview/grid size mismatch")
    total = changed = maximum = 0
    for value, offset in zip(actual, offsets):
        difference = abs(value - source[offset])
        total += difference
        changed += difference != 0
        maximum = max(maximum, difference)
    return {"pixelCount": len(actual), "differentPixels": changed,
            "meanAbsoluteLumaDifference": total / len(actual),
            "maximumAbsoluteLumaDifference": maximum}


def compare_frame(snapshot: Path, directory: Path, identity: dict, grid: PreviewRaster,
                  offsets: array, reference: dict, index: TimingIndex) -> dict:
    actual = read_raster(directory, identity, grid.upright)
    pts = native_time(identity)
    position = index.positions.get(pts)
    row = {"timestampUs": identity["timestampUs"], "decodedIndex": position}
    if position is None or index.rounded_counts.get(identity["timestampUs"]) != 1:
        return {**row, "status": "missingOrAmbiguousPts"}
    if raster_size(reference["frames"][position]) != grid.decoded_size:
        return {**row, "status": "decodedRasterDisagreement"}
    source = decode_luma(snapshot, position, pts, grid.decoded_size)
    metrics = luma_metrics(actual.pixels, source, offsets)
    return {**row, **metrics, "status": "exactLumaAgreement" if not metrics["differentPixels"]
            else "lumaDisagreement"}


def compare_snapshot(snapshot: Path, directory: Path, report: dict, reference: dict) -> list[dict]:
    grid = PreviewRaster(report["calibration"])
    index = timing_index(decoded_times(reference))
    offsets = grid_offsets(grid)
    frames = {p["timestampUs"]: p for p in [report["calibration"], *report["acceptedPoints"]]}
    return [compare_frame(snapshot, directory, p, grid, offsets, reference, index)
            for p in frames.values()]


def verify_source(archive: Path, clip: Path) -> dict:
    with tempfile.TemporaryDirectory(prefix="pacelens-archive-source-") as tmp:
        directory = Path(tmp)
        report = archive_report(archive, directory)
        snapshot = directory / "source.mp4"
        identity = snapshot_clip(clip, snapshot)
        rows = compare_snapshot(snapshot, directory, report, run_probe(probe_command(snapshot)))
    agrees = all(row["status"] == "exactLumaAgreement" for row in rows)
    return {"schemaVersion": 1, "reportType": "previewArchiveSourceLumaComparison",
            "status": "exactLumaAgreement" if agrees else "partialOrDisagreement",
            "frames": rows, "calibrationGridAppliedToAll": True, "localClip": local_identity(identity),
            "sourceVideoAuthenticated": False, "physicalValidation": False}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("clip", type=Path)
    args = parser.parse_args()
    try:
        result = verify_source(args.archive, args.clip)
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError, tarfile.TarError) as error:
        print(f"Cannot compare preview archive source: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result, allow_nan=False))
    return 0 if result["status"] == "exactLumaAgreement" else 2


if __name__ == "__main__":
    raise SystemExit(main())
