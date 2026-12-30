"""Compare private archive PNG luma and reported Android RGB with local source PTS.

Legacy point records without geometry use the reported calibration grid as a hypothesis.
Equality or disagreement is descriptive, not device identity or physical validation.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import tarfile
import tempfile
import zlib
from array import array
from fractions import Fraction
from pathlib import Path
from typing import NamedTuple

from compare_preview_timestamps import TimingIndex, decoded_times, raster_size, timing_index
from export_preview_label_frames import SHOWINFO, run_decode, selected_decode_command, verified_decode
from probe_native_capture import probe_command, run_probe, snapshot_clip
from probe_preview_validation import local_identity
from verify_preview_scene_archive import archive_report
from verify_preview_scene_pixels import grayscale_raster, read_rgba, read_raster
from preview_archive_members import FIELD as APPEARANCE_FIELD
from preview_source_yuv import decode_yuv, rgb_metrics
from verify_preview_validation import PreviewRaster, decoder_color_range, dimensions, has_geometry_fields, native_time, renderer_color, require


class DecodedLuma(NamedTuple):
    pixels: bytes | memoryview
    pixel_format: str
    color_range: str | None


def luma_evidence(log: bytes, data: bytes) -> DecodedLuma:
    info = log.decode("utf-8", errors="replace")
    rows = re.findall(SHOWINFO + r"n:\s*\d+\s+pts:\s*\d+[^\n]*?\bfmt:(\S+)"
                      r"[^\n]*?\bplane_checksum:\[([0-9A-Fa-f]{8})\s", info, re.MULTILINE)
    require(len(rows) == 1, "Missing or ambiguous decoded luma checksum")
    pixel_format, checksum = rows[0]
    require(pixel_format in ("yuv420p", "yuvj420p"), "Require independently decoded 8-bit planar 4:2:0 source")
    require(zlib.adler32(data, 0) == int(checksum, 16), "Extracted luma differs from decoded Y plane checksum")
    ranges = re.findall(SHOWINFO + r"color_range:(\S+)", info, re.MULTILINE)
    require(len(ranges) <= 1, "Ambiguous decoded luma color range")
    return DecodedLuma(data, pixel_format, ranges[0] if ranges else None)


def decode_luma(snapshot: Path, index: int, pts: Fraction, size: tuple[int, int]) -> DecodedLuma:
    command = selected_decode_command(snapshot, index, "showinfo,extractplanes=y",
                                      ["-c:v", "rawvideo", "-threads", "1",
                                       "-pix_fmt", "gray", "-f", "rawvideo", "pipe:1"])
    data, log = run_decode(command)
    verified_decode(log, pts, size)
    require(len(data) == size[0] * size[1], "Decoded luma plane size disagrees")
    return luma_evidence(log, data)


def grid_offsets(grid: PreviewRaster) -> array:
    offsets = array("I")
    width, height = grid.upright
    for y in range(height):
        for x in range(width):
            sx, sy = grid.coded_bin(x, y)
            offsets.append(sy * grid.decoded_size[0] + sx)
    return offsets


def luma_metrics(actual: bytes, source: bytes | memoryview, offsets: array) -> dict:
    require(len(actual) == len(offsets), "Preview/grid size mismatch")
    total = changed = maximum = signed = 0
    for value, offset in zip(actual, offsets):
        delta = value - source[offset]
        signed += delta
        difference = abs(delta)
        total += difference
        changed += difference != 0
        maximum = max(maximum, difference)
    return {"pixelCount": len(actual), "differentPixels": changed,
            "meanAbsoluteLumaDifference": total / len(actual),
            "meanSignedPreviewMinusSourceLuma": signed / len(actual),
            "maximumAbsoluteLumaDifference": maximum}


def compare_frame(snapshot: Path, directory: Path, identity: dict, grid: PreviewRaster,
                  offsets: array, reference: dict, index: TimingIndex) -> dict:
    rgba = read_rgba(directory, identity, grid.upright)
    pts = native_time(identity)
    position = index.positions.get(pts)
    row = {"timestampUs": identity["timestampUs"], "decodedIndex": position}
    if position is None or index.rounded_counts.get(identity["timestampUs"]) != 1:
        return {**row, "status": "missingOrAmbiguousPts"}
    if raster_size(reference["frames"][position]) != grid.decoded_size:
        return {**row, "status": "decodedRasterDisagreement"}
    color = renderer_color(identity["geometry"]) if has_geometry_fields(identity) else None
    return {**row, **decoded_metrics(snapshot, position, pts, grid, offsets, rgba, color)}



def decoded_metrics(snapshot: Path, position: int, pts: Fraction, grid: PreviewRaster,
                    offsets: array, rgba: bytes, color: dict | None) -> dict:
    actual = grayscale_raster(rgba, grid.upright).pixels
    if color is None:
        source = decode_luma(snapshot, position, pts, grid.decoded_size)
        return source_metrics(actual, source, offsets)
    yuv = decode_yuv(snapshot, position, pts, grid.decoded_size)
    luma = DecodedLuma(yuv.y, yuv.pixel_format, yuv.color_range)
    return {**source_metrics(actual, luma, offsets),
            "sourceChromaPlaneChecksumsVerified": True,
            "rendererRgbComparison": rgb_metrics(rgba, yuv, grid.decoded_size[0], offsets, color)}


def source_metrics(actual: bytes, source: DecodedLuma, offsets: array) -> dict:
    metrics = luma_metrics(actual, source.pixels, offsets)
    return {**metrics, "status": "exactLumaAgreement" if not metrics["differentPixels"] else "lumaDisagreement",
            "sourcePixelFormat": source.pixel_format, "sourceColorRange": source.color_range,
            "sourcePlaneChecksumVerified": True}

def unique_frames(report: dict) -> list[dict]:
    calibration = report["calibration"]
    require(has_geometry_fields(calibration), "Missing calibration geometry evidence")
    frames = {calibration["timestampUs"]: calibration}
    for point in report["acceptedPoints"]:
        key = point["timestampUs"]
        if key not in frames:
            frames[key] = point
        elif has_geometry_fields(point):
            require(all(point[field] == frames[key].get(field) for field in ("geometry", "previewSize")),
                    "Conflicting geometry for one preview identity")
    return list(frames.values())


class GridCache:
    """Retain only one bounded offset array, even with varying reported grids."""

    def __init__(self):
        self.key = None
        self.offsets = array("I")

    def get(self, grid: PreviewRaster) -> array:
        key = (grid.decoded_size, grid.crop, grid.sample, grid.rotation)
        if self.key != key:
            self.offsets = grid_offsets(grid)
            self.key = key
        return self.offsets


def range_evidence(geometry: dict, source_range: str | None, reported: bool = True) -> dict:
    value = decoder_color_range(geometry)
    decoder = value if reported else None
    renderer = renderer_color(geometry)
    comparable = decoder in ("full", "limited") and source_range in ("pc", "tv")
    return {"previewLumaDomain": "rgbDerivedLuma" if geometry["kind"] == "androidDecodedLumaV1"
            else "grayscalePngLuma",
            "reportedDecoderColorRange": decoder,
            "reportedRendererColor": renderer if reported else None,
            "decoderSourceRangeReportsAgree": (decoder == {"pc": "full", "tv": "limited"}[source_range])
            if comparable else None}


def compare_identity(snapshot: Path, directory: Path, identity: dict, calibration: dict,
                     reference: dict, index: TimingIndex, cache: GridCache) -> dict:
    reported = has_geometry_fields(identity)
    evidence = identity if reported else calibration
    provenance = "reported" if reported else "calibrationHypothesis"
    if evidence["geometry"] is None:
        size = dimensions(evidence["previewSize"], 2, 1, 640)
        read_raster(directory, identity, size)
        return {"timestampUs": identity["timestampUs"], "geometryEvidence": provenance,
                "status": "geometryUnavailable"}
    grid = PreviewRaster(evidence)
    row = compare_frame(snapshot, directory, identity, grid, cache.get(grid), reference, index)
    return {**row, "geometryEvidence": provenance,
            **range_evidence(evidence["geometry"], row.get("sourceColorRange"), reported)}


def compare_snapshot(snapshot: Path, directory: Path, report: dict, reference: dict,
                     include_appearance: bool = False) -> tuple[list[dict], list[dict] | None]:
    index = timing_index(decoded_times(reference))
    cache = GridCache()

    def compare(identities: list[dict]) -> list[dict]:
        return [compare_identity(snapshot, directory, p, report["calibration"], reference, index, cache)
                for p in identities]

    measurement = compare(unique_frames(report))
    appearance = compare(report.get(APPEARANCE_FIELD, [])) if include_appearance else None
    return measurement, appearance


def renderer_summary(rows: list[dict]) -> dict:
    reported = sum(row.get("reportedRendererColor") is not None for row in rows)
    compared = [row["rendererRgbComparison"] for row in rows if "rendererRgbComparison" in row]
    exact = sum(result["status"] == "exactRgbAgreement" for result in compared)
    status = "notReported" if not reported else "partialOrDisagreement"
    if rows and exact == len(rows) == reported:
        status = "exactRgbAgreement"
    return {"status": status, "totalFrames": len(rows), "reportedFrames": reported,
            "comparedFrames": len(compared), "exactFrames": exact,
            "disagreementFrames": len(compared) - exact,
            "uncomparedFrames": len(rows) - len(compared)}


def comparison_exit_code(result: dict, comparison: str) -> int:
    scopes = [result]
    if "appearanceComparison" in result:
        scopes.append(result["appearanceComparison"])
    if comparison == "rgb":
        agrees = all(scope["rendererRgbSummary"]["status"] == "exactRgbAgreement" for scope in scopes)
    else:
        agrees = all(scope["status"] == "exactLumaAgreement" for scope in scopes)
    return 0 if agrees else 2


def scope_result(rows: list[dict]) -> dict:
    status = "notPresent" if not rows else (
        "exactLumaAgreement" if all(row["status"] == "exactLumaAgreement" for row in rows)
        else "partialOrDisagreement")
    return {"status": status, "frames": rows, "rendererRgbSummary": renderer_summary(rows)}


def verify_source(archive: Path, clip: Path, *, include_appearance: bool = False) -> dict:
    with tempfile.TemporaryDirectory(prefix="pacelens-archive-source-") as tmp:
        directory = Path(tmp)
        report = archive_report(archive, directory)
        snapshot = directory / "source.mp4"
        identity = snapshot_clip(clip, snapshot)
        rows, appearance = compare_snapshot(snapshot, directory, report,
                                            run_probe(probe_command(snapshot)), include_appearance)
    result = {"schemaVersion": 1, "reportType": "previewArchiveSourceLumaComparison",
              **scope_result(rows), "localClip": local_identity(identity),
              "calibrationGridAppliedToAll": all(row["geometryEvidence"] == "calibrationHypothesis"
                                                 for row in rows[1:]) and report["calibration"]["geometry"] is not None,
              "sourceVideoAuthenticated": False, "physicalValidation": False}
    if appearance is not None:
        result["appearanceComparison"] = scope_result(appearance)
    return result


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("clip", type=Path)
    parser.add_argument("--comparison", choices=("luma", "rgb"), default="luma",
                        help="Exit status criterion; RGB requires exact comparison for every frame")
    parser.add_argument("--include-appearance", action="store_true",
                        help="Also compare archived extra review PNGs; require a nonempty matching extra scope")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        result = verify_source(args.archive, args.clip, include_appearance=args.include_appearance)
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError, tarfile.TarError) as error:
        print(f"Cannot compare preview archive source: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result, allow_nan=False))
    return comparison_exit_code(result, args.comparison)


if __name__ == "__main__":
    raise SystemExit(main())
