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

from compare_native_capture import ANDROID_PACKET_FIELD, compare, decimal, envelope
from compare_preview_timestamps import MAX_REFERENCE_BYTES, time_base
from verify_preview_validation import integer, load_report, require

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


def probe_prefix() -> list[str]:
    return ["ffprobe", "-v", "error", "-max_alloc", str(64 * 1024 * 1024),
            "-protocol_whitelist", "file", "-f", "mov", "-enable_drefs", "0",
            "-use_absolute_path", "0", "-threads", "1", "-max_pixels", str(MAX_PIXELS),
            "-err_detect", "explode", "-select_streams", "v:0"]


def probe_command(path: Path) -> list[str]:
    return [*probe_prefix(), "-show_frames", "-show_streams", "-show_format", "-show_entries",
            "stream=index,time_base,width,height,duration_ts,codec_name:"
            "frame=stream_index,pts,width,height:format=nb_streams:"
            "stream_side_data=side_data_type,displaymatrix:stream_tags=:format_tags=:stream_disposition=",
            "-of", "json", "-i", str(path)]


def packet_probe_command(path: Path) -> list[str]:
    return [*probe_prefix(), "-show_packets", "-show_streams", "-show_entries",
            "stream=index,time_base:packet=stream_index,pts:"
            "stream_tags=:stream_disposition=", "-of", "json", "-i", str(path)]


def with_packet_reference(reference: dict, packets: dict) -> dict:
    streams = packets["streams"]
    require(isinstance(streams, list) and len(streams) == 1,
            "Expected exactly one compressed packet stream")
    decoded, compressed = reference["streams"][0], streams[0]
    require(integer(decoded["index"], 0, 2**31 - 1)
            == integer(compressed["index"], 0, 2**31 - 1)
            and time_base(decoded["time_base"]) == time_base(compressed["time_base"]),
            "Decoded and compressed reference stream metadata disagree")
    return {**reference, "packets": packets["packets"]}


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


def identity_display_matrix(stream: dict) -> bool:
    side_data = stream.get("side_data_list", [])
    require(isinstance(side_data, list), "Invalid stream side data")
    matrices = [item["displaymatrix"] for item in side_data
                if item["side_data_type"] == "Display Matrix"]
    require(len(matrices) <= 1, "Ambiguous display matrices")
    return not matrices or matrix_is_identity(matrices[0])


def matrix_is_identity(matrix: object) -> bool:
    require(isinstance(matrix, str), "Invalid display matrix")
    rows = matrix.strip().splitlines()
    require(len(rows) == 3, "Invalid display matrix rows")
    values = []
    for index, row in enumerate(rows):
        label, separator, entries = row.partition(":")
        require(separator and label == f"{index:08x}", "Invalid display matrix row")
        fields = entries.split()
        require(len(fields) == 3, "Invalid display matrix entries")
        values.extend(integer(int(field), -(2**31), 2**31 - 1) for field in fields)
    return values == [65536, 0, 0, 0, 65536, 0, 0, 0, 1073741824]


def local_capture_format(report: dict, reference: dict) -> dict | None:
    ios = report["platform"] == "ios"
    if ios and report["iosCaptureEvidence"] is None:
        return None
    stream = reference["streams"][0]
    count = integer(reference["format"]["nb_streams"], 1, 2**31 - 1)
    codec = stream["codec_name"]
    require(isinstance(codec, str) and bool(codec), "Invalid local video codec")
    result = {"singleStream": count == 1, "h264Codec": codec == "h264",
              "streamCount": count, "codecName": codec}
    if ios:
        result["identityDisplayMatrix"] = identity_display_matrix(stream)
    return result


def with_local_format(result: dict, report: dict, reference: dict) -> dict:
    capture_format = local_capture_format(report, reference)
    if (report["platform"] == "ios" and result["status"] == "encodedSummaryAgreement"
            and capture_format is not None):
        if not all(capture_format[key] for key in
                   ("singleStream", "h264Codec", "identityDisplayMatrix")):
            result["status"] = "localClipFormatDisagreement"
    return {**result, "localCaptureFormat": capture_format}


def compare_snapshot(report: dict, reference: dict, identity: ClipIdentity) -> dict:
    result = compare(report, reference)
    require(result.get("decodedFrameRaster", {}).get("missingFrameCount", 0) == 0,
            "Missing decoded frame raster in local reference")
    result = with_local_format(result, report, reference)
    matches = file_size_matches(report, identity)
    if matches is False:
        result["summaryStatus"] = result["status"]
        result["status"] = "localClipSizeDisagreement"
    return {**result, "localClip": {"byteCount": str(identity.byte_count),
                                   "sha256": identity.sha256,
                                   "reportedFileBytesMatches": matches,
                                   "authenticatedReportBinding": False}}


def probe_local_clip(path: Path, *, include_packets: bool = False) -> tuple[dict, ClipIdentity]:
    with tempfile.TemporaryDirectory(prefix="pacelens-probe-") as directory:
        snapshot = Path(directory) / "clip.mp4"
        identity = snapshot_clip(path, snapshot)
        reference = run_probe(probe_command(snapshot))
        if include_packets:
            reference = with_packet_reference(reference, run_probe(packet_probe_command(snapshot)))
        return reference, identity


def compare_local_clip(report: dict, path: Path) -> dict:
    envelope(report)
    reference, identity = probe_local_clip(path, include_packets=ANDROID_PACKET_FIELD in report)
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
