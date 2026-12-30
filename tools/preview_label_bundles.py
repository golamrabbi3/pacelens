"""Validate local independent frame bundles against a decoded clip reference."""
from __future__ import annotations

import hashlib
import json
import os
import stat
from collections import Counter
from fractions import Fraction
from pathlib import Path
from typing import NamedTuple

from compare_preview_timestamps import decoded_times, rounded_us
from export_preview_label_frames import MAX_EXPORT_FRAMES, MAX_EXPORT_PIXELS, MAX_PNG_BYTES, verify_png
from probe_native_capture import ClipIdentity
from probe_preview_validation import raster_size
from verify_preview_validation import dimensions, integer, native_time, require

MAX_BUNDLES = 16
MAX_MANIFEST_BYTES = 16 * 1024
MAX_ANNOTATIONS = MAX_BUNDLES * MAX_EXPORT_FRAMES
MAX_ANNOTATION_BYTES = 64 * 1024
COORDINATE_SPACE = "unrotatedDecodedPixelIndices"


class BundleReference(NamedTuple):
    identity: ClipIdentity
    times: list[Fraction]
    size: tuple[int, int]
    frame_sizes: list[tuple[int, int]]
    rounded_counts: Counter[int]


def bounded_bytes(path: Path, limit: int) -> bytes:
    flags = os.O_RDONLY | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_BINARY", 0)
    flags |= getattr(os, "O_NOFOLLOW", 0)
    with os.fdopen(os.open(path, flags), "rb") as source:
        metadata = os.fstat(source.fileno())
        require(stat.S_ISREG(metadata.st_mode), "Expected regular local evidence file")
        require(0 < metadata.st_size <= limit, "Evidence file size outside budget")
        data = source.read(limit + 1)
        require(len(data) == metadata.st_size, "Evidence file size changed")
    return data


def unique_object(pairs: list[tuple[str, object]]) -> dict:
    result: dict[str, object] = {}
    for key, value in pairs:
        require(key not in result, "Duplicate JSON object key")
        result[key] = value
    return result


def bounded_json(path: Path, limit: int) -> dict:
    data = json.loads(bounded_bytes(path, limit), object_pairs_hook=unique_object)
    require(isinstance(data, dict), "Expected JSON object")
    return data


def bundle_reference(reference: dict, identity: ClipIdentity) -> BundleReference:
    times = decoded_times(reference)
    size = raster_size(reference["streams"][0])
    require(size[0] * size[1] <= MAX_EXPORT_PIXELS, "Raster exceeds export pixel budget")
    sizes = [raster_size(frame) for frame in reference["frames"]]
    return BundleReference(identity, times, size, sizes, Counter(map(rounded_us, times)))


def manifest_frames(manifest: dict, reference: BundleReference) -> list[dict]:
    require(type(manifest["schemaVersion"]) is int and manifest["schemaVersion"] in (1, 2)
            and manifest["reportType"] == "previewLabelFrameBundle", "Unsupported bundle schema")
    require(manifest["coordinateSpace"] == COORDINATE_SPACE, "Bundle coordinate space mismatch")
    identity = reference.identity
    require(manifest["localClip"] == {"byteCount": str(identity.byte_count), "sha256": identity.sha256},
            "Bundle clip identity mismatch")
    require(dimensions(manifest["decodedSize"], 2, 1, 4096) == reference.size,
            "Bundle raster mismatch")
    require(integer(manifest["decodedFrameCount"], 1, len(reference.times)) == len(reference.times),
            "Bundle decoded count mismatch")
    frames = manifest["frames"]
    require(isinstance(frames, list) and 1 <= len(frames) <= MAX_EXPORT_FRAMES, "Bundle count out of bounds")
    return frames


class BundleFrame(NamedTuple):
    metadata: dict
    path: Path


def verified_png_bytes(source: BundleFrame, size: tuple[int, int]) -> bytes:
    data = bounded_bytes(source.path, MAX_PNG_BYTES)
    verify_png(data, size)
    require(hashlib.sha256(data).hexdigest() == source.metadata["sha256"], "Frame PNG digest mismatch")
    return data


def validate_frame(frame: dict, directory: Path, reference: BundleReference) -> int:
    index = integer(frame["decodedIndex"], 0, len(reference.times) - 1)
    require(native_time(frame) == reference.times[index], "Bundle PTS disagrees with decoded ordinal")
    require(reference.frame_sizes[index] == reference.size, "Selected frame raster disagrees")
    expected_file = f"frame-{index:05d}.png"
    require(frame["file"] == expected_file, "Unexpected frame filename")
    verified_png_bytes(BundleFrame(frame, directory / expected_file), reference.size)
    return index


def validate_bundle_selection(version: int, indices: list[int], reference: BundleReference) -> None:
    if version == 1:
        require(indices == list(range(indices[0], indices[0] + len(indices))),
                "Bundle ordinals are not consecutive")
        return
    require(all(a < b for a, b in zip(indices, indices[1:])), "Bundle ordinals are not strictly increasing")
    require(all(reference.rounded_counts[rounded_us(reference.times[i])] == 1 for i in indices),
            "Ambiguous rounded timestamp key")


def read_bundle(directory: Path, reference: BundleReference) -> dict[int, dict]:
    manifest = bounded_json(directory / "manifest.json", MAX_MANIFEST_BYTES)
    frames = manifest_frames(manifest, reference)
    indices = [validate_frame(frame, directory, reference) for frame in frames]
    validate_bundle_selection(manifest["schemaVersion"], indices, reference)
    return dict(zip(indices, frames))


def collect_bundle_sources(directories: list[Path], reference: BundleReference) -> dict[int, BundleFrame]:
    integer(len(directories), 1, MAX_BUNDLES)
    collected: dict[int, BundleFrame] = {}
    for directory in directories:
        page = read_bundle(directory, reference)
        require(not collected.keys() & page.keys(), "Overlapping bundle ordinals")
        collected.update({index: BundleFrame(frame, directory / frame["file"])
                          for index, frame in page.items()})
    return collected


def collect_bundles(directories: list[Path], reference: BundleReference) -> dict[int, dict]:
    return {index: source.metadata
            for index, source in collect_bundle_sources(directories, reference).items()}
