"""Read bounded regular-file USTAR preview evidence, then reproduce its pixels locally."""
from __future__ import annotations

import argparse
import json
import os
import re
import stat
import sys
import tarfile
import tempfile
from pathlib import Path
from typing import BinaryIO

from preview_label_bundles import bounded_json
from preview_archive_members import archive_records
from verify_preview_scene_pixels import MAX_SCENE_FRAMES, reproduce
from verify_preview_validation import check_recheck_gate, recorded_rate, require

BLOCK = 512
MAX_REPORT_BYTES = 256 * 1024
MAX_FRAME_BYTES = 2 * 1024 * 1024
MAX_ARCHIVE_BYTES = MAX_REPORT_BYTES + MAX_SCENE_FRAMES * MAX_FRAME_BYTES + (MAX_SCENE_FRAMES + 3) * BLOCK
ZERO = bytes(BLOCK)


def read_exact(source: BinaryIO, size: int) -> bytes:
    data = source.read(size)
    require(len(data) == size, "Truncated preview archive")
    return data


def member(source: BinaryIO, header: bytes, seen: set[str]) -> tuple[str, bytes]:
    info = tarfile.TarInfo.frombuf(header, encoding="ascii", errors="strict")
    require(header[257:265] == b"ustar\00000" and info.type == tarfile.REGTYPE,
            "Require regular USTAR files")
    name = info.name
    require(name not in seen and (name == "report.json" or re.fullmatch(r"[0-9]{1,19}\.png", name)),
            "Unexpected or duplicate archive member")
    limit = MAX_REPORT_BYTES if name == "report.json" else MAX_FRAME_BYTES
    require(0 < info.size <= limit, "Archive member exceeds budget")
    data = read_exact(source, info.size)
    padding = (-info.size) % BLOCK
    require(read_exact(source, padding) == bytes(padding), "Invalid archive padding")
    return name, data


def extract_members(source: BinaryIO, directory: Path) -> set[str]:
    seen: set[str] = set()
    while True:
        header = read_exact(source, BLOCK)
        if header == ZERO:
            require(read_exact(source, BLOCK) == ZERO and not source.read(1), "Invalid archive terminator")
            return seen
        require(len(seen) < MAX_SCENE_FRAMES + 1, "Too many archive members")
        name, data = member(source, header, seen)
        require(seen or name == "report.json", "Report must be first archive member")
        (directory / name).write_bytes(data)
        seen.add(name)


def extract_archive(path: Path, directory: Path) -> set[str]:
    flags = os.O_RDONLY | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_NOFOLLOW", 0)
    with os.fdopen(os.open(path, flags), "rb") as source:
        metadata = os.fstat(source.fileno())
        require(stat.S_ISREG(metadata.st_mode) and 0 < metadata.st_size <= MAX_ARCHIVE_BYTES,
                "Invalid archive file or size")
        return extract_members(source, directory)


def archive_report(path: Path, directory: Path) -> dict:
    seen = extract_archive(path, directory)
    report = bounded_json(directory / "report.json", MAX_REPORT_BYTES)
    recorded_rate(report)
    points = report["acceptedPoints"]
    require(isinstance(points, list) and len(points) <= MAX_SCENE_FRAMES,
            "Archive report point budget exceeded")
    require(check_recheck_gate(report), "Require complete rechecked identities")
    records = archive_records(report)
    expected = {"report.json", *(f'{p["timestampUs"]}.png' for p in records.values())}
    require(seen == expected, "Archive members disagree with report identities")
    return report


def verify_archive(path: Path) -> dict:
    with tempfile.TemporaryDirectory(prefix="pacelens-scene-archive-") as tmp:
        directory = Path(tmp)
        return reproduce(archive_report(path, directory), directory)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    args = parser.parse_args()
    try:
        result = verify_archive(args.archive)
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError, tarfile.TarError) as error:
        print(f"Cannot reproduce preview archive: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result, allow_nan=False))
    return 0 if result["status"] == "sceneMathReproduced" else 2


if __name__ == "__main__":
    raise SystemExit(main())
