"""Compare a debug capture report against a bounded local MP4 snapshot.

This does not authenticate the report, establish sensor timing or validate speed.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import stat
import subprocess
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor, TimeoutError as FutureTimeout
from pathlib import Path
from typing import BinaryIO, NamedTuple

from compare_native_capture import compare, decimal, envelope
from compare_preview_timestamps import MAX_REFERENCE_BYTES
from verify_preview_validation import load_report, require

MAX_CLIP_BYTES = 128 * 1024 * 1024
BUFFER_BYTES = 64 * 1024
PROBE_SECONDS = 30
MAX_PIXELS = 4096 * 4096


class ClipIdentity(NamedTuple):
    byte_count: int
    sha256: str


def file_stamp(metadata: os.stat_result) -> tuple[int, ...]:
    return (metadata.st_dev, metadata.st_ino, metadata.st_size,
            metadata.st_mtime_ns, metadata.st_ctime_ns)


def regular_clip_size(metadata: os.stat_result) -> int:
    require(stat.S_ISREG(metadata.st_mode), "Expected a regular local MP4 file")
    require(0 < metadata.st_size <= MAX_CLIP_BYTES, "Clip size outside 128 MiB budget")
    return metadata.st_size


def stream_snapshot(source: BinaryIO, destination: BinaryIO, size: int) -> ClipIdentity:
    digest = hashlib.sha256()
    remaining = size
    while remaining:
        chunk = source.read(min(remaining, BUFFER_BYTES))
        require(bool(chunk), "Clip truncated during snapshot")
        require(destination.write(chunk) == len(chunk), "Incomplete snapshot write")
        digest.update(chunk)
        remaining -= len(chunk)
    require(not source.read(1), "Clip grew during snapshot")
    return ClipIdentity(size, digest.hexdigest())


def snapshot_clip(path: Path, destination: Path) -> ClipIdentity:
    expected = path.stat()
    size = regular_clip_size(expected)
    flags = os.O_RDONLY | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_BINARY", 0)
    with os.fdopen(os.open(path, flags), "rb") as source, destination.open("xb") as target:
        before = os.fstat(source.fileno())
        require(regular_clip_size(before) == size and file_stamp(before) == file_stamp(expected),
                "Clip changed before snapshot")
        identity = stream_snapshot(source, target, size)
        require(file_stamp(before) == file_stamp(os.fstat(source.fileno())),
                "Clip changed during snapshot")
    return identity


def probe_command(path: Path) -> list[str]:
    return ["ffprobe", "-v", "error", "-max_alloc", str(64 * 1024 * 1024),
            "-protocol_whitelist", "file", "-f", "mov", "-enable_drefs", "0",
            "-use_absolute_path", "0", "-threads", "1", "-max_pixels", str(MAX_PIXELS),
            "-err_detect", "explode", "-select_streams", "v:0",
            "-show_frames", "-show_streams", "-show_entries",
            "stream=index,time_base,width,height,duration_ts:frame=stream_index,pts,width,height",
            "-of", "json", "-i", str(path)]


def read_probe(process: subprocess.Popen, worker: ThreadPoolExecutor, timeout: float) -> bytes:
    deadline = time.monotonic() + timeout
    try:
        future = worker.submit(process.stdout.read, MAX_REFERENCE_BYTES + 1)
        data = future.result(timeout=timeout)
        require(len(data) <= MAX_REFERENCE_BYTES, "Probe output exceeds 4 MiB")
        require(process.wait(timeout=max(0, deadline - time.monotonic())) == 0,
                "FFprobe failed to decode local MP4")
        return data
    except (FutureTimeout, subprocess.TimeoutExpired) as error:
        raise ValueError("FFprobe timed out") from error
    finally:
        if process.poll() is None:
            process.kill()


def run_probe(command: list[str], timeout: float = PROBE_SECONDS) -> dict:
    # Merge error-level diagnostics into stdout: any decoder log makes JSON invalid.
    with subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT) as process:
        with ThreadPoolExecutor(max_workers=1) as worker:
            data = read_probe(process, worker, timeout)
    reference = json.loads(data)
    require(isinstance(reference, dict), "Invalid FFprobe output")
    return reference


def file_size_matches(report: dict, identity: ClipIdentity) -> bool | None:
    evidence = report["iosCaptureEvidence"]
    if report["platform"] != "ios" or evidence is None:
        return None
    return decimal(evidence["encoded"]["fileBytes"], 1) == identity.byte_count


def compare_snapshot(report: dict, reference: dict, identity: ClipIdentity) -> dict:
    result = compare(report, reference)
    require(result.get("decodedFrameRaster", {}).get("missingFrameCount", 0) == 0,
            "Missing decoded frame raster in local iOS reference")
    matches = file_size_matches(report, identity)
    if matches is False:
        result["summaryStatus"] = result["status"]
        result["status"] = "localClipSizeDisagreement"
    return {**result, "localClip": {"byteCount": str(identity.byte_count),
                                   "sha256": identity.sha256,
                                   "reportedFileBytesMatches": matches,
                                   "authenticatedReportBinding": False}}


def probe_local_clip(path: Path) -> tuple[dict, ClipIdentity]:
    with tempfile.TemporaryDirectory(prefix="pacelens-probe-") as directory:
        snapshot = Path(directory) / "clip.mp4"
        identity = snapshot_clip(path, snapshot)
        return run_probe(probe_command(snapshot)), identity


def compare_local_clip(report: dict, path: Path) -> dict:
    envelope(report)
    reference, identity = probe_local_clip(path)
    return compare_snapshot(report, reference, identity)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("clip", type=Path)
    args = parser.parse_args()
    try:
        result = compare_local_clip(load_report(args.report), args.clip)
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        parser.exit(1, f"Invalid local capture evidence: {error}\n")
    print(json.dumps(result, allow_nan=False))
    return 0 if result["status"] == "encodedSummaryAgreement" else 2


if __name__ == "__main__":
    raise SystemExit(main())
