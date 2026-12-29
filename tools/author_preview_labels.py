"""Compile explicit independent human annotations into exact preview target labels."""
from __future__ import annotations

import argparse
import json
import os
import sys
import tempfile
from pathlib import Path

from compare_preview_labels import label_header, label_points, parse_label
from preview_label_bundles import (
    COORDINATE_SPACE, MAX_ANNOTATIONS, MAX_ANNOTATION_BYTES, MAX_BUNDLES,
    BundleReference, bounded_json, bundle_reference, collect_bundles,
)
from probe_native_capture import probe_local_clip
from verify_preview_validation import integer, require


def annotation_frames(document: dict) -> list[dict]:
    require(type(document["schemaVersion"]) is int and document["schemaVersion"] == 1
            and document["reportType"] == "previewHumanAnnotations", "Unsupported annotation schema")
    require(set(document) == {"schemaVersion", "reportType", "profile", "targetId", "clipSha256", "frames"},
            "Unexpected annotation document fields")
    frames = document["frames"]
    require(isinstance(frames, list) and 1 <= len(frames) <= MAX_ANNOTATIONS,
            "Annotation count out of bounds")
    return frames


def labelled_frame(annotation: dict, frame: dict, reference: BundleReference) -> dict:
    require(set(annotation) == {"decodedIndex", "frameSha256", "visibility", "codedPoint"},
            "Unexpected annotation fields")
    require(annotation["frameSha256"] == frame["sha256"], "Annotation frame digest mismatch")
    label = parse_label(annotation, reference.size)
    require(reference.rounded_counts[frame["timestampUs"]] == 1, "Ambiguous rounded timestamp key")
    return {"timestampUs": frame["timestampUs"], "nativePts": frame["nativePts"],
            "visibility": label.visibility, "codedPoint": list(label.point) if label.point is not None else None}


def compiled_frames(document: dict, collected: dict[int, dict],
                    reference: BundleReference) -> list[dict]:
    labels: dict[int, dict] = {}
    for annotation in annotation_frames(document):
        index = integer(annotation["decodedIndex"], 0, len(reference.times) - 1)
        require(index in collected, "Annotation has no exported frame")
        require(index not in labels, "Duplicate annotation ordinal")
        labels[index] = labelled_frame(annotation, collected[index], reference)
    return [labels[index] for index in sorted(labels)]


def compile_labels(document: dict, collected: dict[int, dict], reference: BundleReference) -> dict:
    require(document["clipSha256"] == reference.identity.sha256, "Annotation clip identity mismatch")
    result = {"schemaVersion": 1, "reportType": "previewTargetLabels",
              "profile": document["profile"], "targetId": document["targetId"],
              "coordinateSpace": COORDINATE_SPACE, "decodedSize": list(reference.size),
              "clipSha256": reference.identity.sha256,
              "frames": compiled_frames(document, collected, reference)}
    label_header(result, {"profile": document["profile"]})
    label_points(result, reference.size, set(reference.times))
    return result


def author_labels(clip: Path, directories: list[Path], annotations: Path) -> dict:
    integer(len(directories), 1, MAX_BUNDLES)
    document = bounded_json(annotations, MAX_ANNOTATION_BYTES)
    annotation_frames(document)
    decoded, identity = probe_local_clip(clip)
    reference = bundle_reference(decoded, identity)
    return compile_labels(document, collect_bundles(directories, reference), reference)


def write_labels(output: Path, labels: dict) -> None:
    # Stage privately and publish with a no-clobber hard link on the same filesystem.
    temporary = tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=output.parent, delete=False)
    path = Path(temporary.name)
    try:
        with temporary:
            json.dump(labels, temporary, indent=2, allow_nan=False)
            temporary.write("\n")
        os.link(path, output)
    finally:
        path.unlink()


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("clip", type=Path)
    parser.add_argument("annotations", type=Path)
    parser.add_argument("output", type=Path, help="New labels JSON file (must not exist)")
    parser.add_argument("--bundle", type=Path, action="append", required=True)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        labels = author_labels(args.clip, args.bundle, args.annotations)
        write_labels(args.output, labels)
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        print(f"Cannot author independent labels: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
