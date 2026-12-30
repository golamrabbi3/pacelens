"""Export bounded unrotated decoded PNGs for independent local target labelling."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import struct
import sys
import subprocess
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor, TimeoutError as FutureTimeout
from fractions import Fraction
from pathlib import Path

from compare_preview_timestamps import decoded_times, rounded_us, time_base, timing_index
from probe_native_capture import MAX_PIXELS, PROBE_SECONDS, probe_command, run_probe, snapshot_clip
from probe_preview_validation import raster_size
from verify_preview_validation import integer, native_time, require

MAX_EXPORT_FRAMES = 4
MAX_EXPORT_PIXELS = 4096 * 1024
MAX_PNG_BYTES = 16 * 1024 * 1024
MAX_LOG_BYTES = 256 * 1024
SHOWINFO = r"^\[Parsed_showinfo_\d+ @ [^\]\n]+\] "


def decode_command(path: Path, index: int) -> list[str]:
    return selected_decode_command(path, index, "format=rgb24,showinfo",
                                   ["-c:v", "png", "-threads", "1", "-f", "image2pipe", "pipe:1"])


def selected_decode_command(path: Path, index: int, filters: str, output: list[str]) -> list[str]:
    return ["ffmpeg", "-hide_banner", "-nostdin", "-nostats", "-v", "info", "-xerror",
            "-max_alloc", str(64 * 1024 * 1024), "-protocol_whitelist", "file",
            "-f", "mov", "-enable_drefs", "0", "-use_absolute_path", "0",
            "-threads", "1", "-max_pixels", str(MAX_PIXELS), "-err_detect", "explode",
            "-noautorotate", "-copyts", "-i", str(path), "-map", "0:v:0", "-an", "-sn", "-dn",
            "-filter_threads", "1", "-vf", f"select=eq(n\\,{index}),{filters}",
            "-frames:v", "1", "-fps_mode", "passthrough", *output]


def bounded_output(process: subprocess.Popen, worker: ThreadPoolExecutor,
                   deadline: float, max_output_bytes: int = MAX_PNG_BYTES) -> tuple[bytes, bytes]:
    png = worker.submit(process.stdout.read, max_output_bytes + 1)
    log = worker.submit(process.stderr.read, MAX_LOG_BYTES + 1)
    try:
        data = png.result(timeout=max(0, deadline - time.monotonic()))
        info = log.result(timeout=max(0, deadline - time.monotonic()))
        require(len(data) <= max_output_bytes and len(info) <= MAX_LOG_BYTES, "Decode output exceeds budget")
        require(process.wait(timeout=max(0, deadline - time.monotonic())) == 0, "FFmpeg decode failed")
        return data, info
    except (FutureTimeout, subprocess.TimeoutExpired) as error:
        raise ValueError("FFmpeg decode timed out") from error
    finally:
        if process.poll() is None:
            process.kill()


def run_decode(command: list[str], timeout: float = PROBE_SECONDS,
               max_output_bytes: int = MAX_PNG_BYTES) -> tuple[bytes, bytes]:
    with subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as process:
        with ThreadPoolExecutor(max_workers=2) as worker:
            return bounded_output(process, worker, time.monotonic() + timeout, max_output_bytes)


def verified_decode(log: bytes, expected: Fraction, size: tuple[int, int]) -> None:
    info = log.decode("utf-8", errors="replace")
    bases = re.findall(SHOWINFO + r"config in time_base: (\d+/\d+),", info, re.MULTILINE)
    frames = re.findall(SHOWINFO + r"n:\s*(\d+)\s+pts:\s*(\d+)\s+[^\n]*?\bs:(\d+)x(\d+)\s",
                        info, re.MULTILINE)
    rows = re.findall(SHOWINFO + r"n:\s*", info, re.MULTILINE)
    require(len(bases) == len(frames) == len(rows) == 1, "Missing or ambiguous decoded frame evidence")
    index, pts, width, height = map(int, frames[0])
    require(index == 0, "Unexpected selected frame sequence")
    require(pts * time_base(bases[0]) == expected, "Decoded frame PTS disagrees with FFprobe")
    require((width, height) == size, "Decoded frame raster disagrees with FFprobe")


def verify_png(data: bytes, size: tuple[int, int]) -> None:
    require(len(data) >= 45 and data[:16] == b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR",
            "Missing decoded PNG header")
    require(struct.unpack(">II", data[16:24]) == size, "PNG dimensions disagree")
    require(data[-12:] == b"\x00\x00\x00\x00IEND\xaeB\x60\x82", "Incomplete decoded PNG")


def frame_metadata(index: int, pts: Fraction, data: bytes) -> dict:
    entry = {"decodedIndex": index, "timestampUs": rounded_us(pts),
             "nativePts": [str(pts.numerator), pts.denominator],
             "file": f"frame-{index:05d}.png", "sha256": hashlib.sha256(data).hexdigest()}
    native_time(entry)
    return entry


def decode_verified_png(snapshot: Path, index: int, pts: Fraction, size: tuple[int, int]) -> bytes:
    data, log = run_decode(decode_command(snapshot, index))
    verified_decode(log, pts, size)
    verify_png(data, size)
    return data


def export_frame(snapshot: Path, output: Path, index: int, pts: Fraction,
                 size: tuple[int, int]) -> dict:
    data = decode_verified_png(snapshot, index, pts, size)
    entry = frame_metadata(index, pts, data)
    (output / entry["file"]).write_bytes(data)
    return entry


def selection_size(reference: dict, indices: list[int]) -> tuple[int, int]:
    size = raster_size(reference["streams"][0])
    require(size[0] * size[1] <= MAX_EXPORT_PIXELS, "Raster exceeds export pixel budget")
    require(all(raster_size(reference["frames"][i]) == size for i in indices),
            "Selected frame raster changes")
    return size


def selected_frames(reference: dict, offset: int, count: int) -> tuple[list[Fraction], tuple[int, int]]:
    times = decoded_times(reference)
    integer(offset, 0, len(times) - 1)
    integer(count, 1, MAX_EXPORT_FRAMES)
    require(offset + count <= len(times), "Requested frames exceed decoded clip")
    return times[offset:offset + count], selection_size(reference, list(range(offset, offset + count)))


def parse_native_pts(value: str) -> Fraction:
    require(re.fullmatch(r"[0-9]{1,19}/[0-9]{1,10}", value) is not None,
            "Expected exact native PTS numerator/denominator")
    numerator, denominator = map(int, value.split("/"))
    return Fraction(integer(numerator, 0, 2**63 - 1), integer(denominator, 1, 2**31 - 1))


def selected_native_frames(reference: dict, requested: list[Fraction]) -> tuple[list[int], tuple[int, int]]:
    integer(len(requested), 1, MAX_EXPORT_FRAMES)
    require(all(isinstance(t, Fraction) for t in requested), "Expected rational native PTS")
    require(len(set(requested)) == len(requested), "Duplicate requested native PTS")
    index = timing_index(decoded_times(reference))
    require(all(t in index.positions for t in requested), "Requested native PTS absent from clip")
    require(all(index.rounded_counts[rounded_us(t)] == 1 for t in requested),
            "Ambiguous rounded timestamp key")
    indices = sorted(index.positions[t] for t in requested)
    return indices, selection_size(reference, indices)


def selected_entries(reference: dict, offset: int | None, count: int | None,
                     native_pts: list[Fraction] | None) -> tuple[list[tuple[int, Fraction]], tuple[int, int]]:
    if native_pts is None:
        if offset is None:
            raise ValueError("Offset required for consecutive selection")
        times, size = selected_frames(reference, offset, 1 if count is None else count)
        return list(enumerate(times, offset)), size
    indices, size = selected_native_frames(reference, native_pts)
    return list(zip(indices, sorted(native_pts))), size


def export_snapshot(snapshot: Path, output: Path, offset: int | None, count: int | None,
                    native_pts: list[Fraction] | None = None) -> dict:
    reference = run_probe(probe_command(snapshot))
    entries, size = selected_entries(reference, offset, count, native_pts)
    frames = [export_frame(snapshot, output, index, pts, size) for index, pts in entries]
    return {"schemaVersion": 1 if native_pts is None else 2, "reportType": "previewLabelFrameBundle",
            "coordinateSpace": "unrotatedDecodedPixelIndices", "decodedSize": list(size),
            "decodedFrameCount": len(reference["frames"]), "frames": frames}


def validate_selection(offset: int | None, count: int | None, native_pts: list[Fraction] | None) -> None:
    if native_pts is not None:
        require(offset is None and count is None, "Native PTS selection cannot include offset/count")
        integer(len(native_pts), 1, MAX_EXPORT_FRAMES)
        return
    require(offset is not None, "Offset or native PTS selection required")
    integer(1 if count is None else count, 1, MAX_EXPORT_FRAMES)


def export_bundle(clip: Path, output: Path, offset: int | None = None, count: int | None = None,
                  *, native_pts: list[Fraction] | None = None) -> None:
    validate_selection(offset, count, native_pts)
    output.mkdir(mode=0o700)
    try:
        with tempfile.TemporaryDirectory(prefix="pacelens-label-") as directory:
            snapshot = Path(directory) / "clip.mp4"
            identity = snapshot_clip(clip, snapshot)
            manifest = export_snapshot(snapshot, output, offset, count, native_pts)
        manifest["localClip"] = {"byteCount": str(identity.byte_count), "sha256": identity.sha256}
        (output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    except BaseException:
        shutil.rmtree(output)
        raise


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("clip", type=Path)
    parser.add_argument("output", type=Path, help="New directory (must not exist)")
    selection = parser.add_mutually_exclusive_group(required=True)
    selection.add_argument("--offset", type=int, help="Zero-based decoded frame index")
    selection.add_argument("--native-pts", action="append", help="Exact PTS in seconds as numerator/denominator (1–4)")
    parser.add_argument("--count", type=int, help="Consecutive frames (1–4, default 1 with offset)")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        native_pts = None if args.native_pts is None else list(map(parse_native_pts, args.native_pts))
        export_bundle(args.clip, args.output, args.offset, args.count, native_pts=native_pts)
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        print(f"Cannot export independent frames: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
