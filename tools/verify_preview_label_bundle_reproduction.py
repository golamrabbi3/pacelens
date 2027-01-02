"""Re-decode one local frame bundle and check exact PNG-byte reproduction."""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
import tempfile
from pathlib import Path

from export_preview_label_frames import decode_verified_png
from preview_label_bundles import BundleReference, bundle_reference, read_bundle
from probe_native_capture import probe_command, run_probe, snapshot_clip


def reproduce_frame(snapshot: Path, index: int, frame: dict, reference: BundleReference) -> dict:
    data = decode_verified_png(snapshot, index, reference.times[index], reference.size)
    reproduced = hashlib.sha256(data).hexdigest()
    return {"decodedIndex": index, "nativePts": frame["nativePts"],
            "timestampUs": frame["timestampUs"], "bundlePngSha256": frame["sha256"],
            "reproducedPngSha256": reproduced, "exactPngBytesAgree": reproduced == frame["sha256"]}


def reproduce_bundle(snapshot: Path, bundle: Path, reference: BundleReference) -> dict:
    frames = read_bundle(bundle, reference)
    rows = [reproduce_frame(snapshot, index, frame, reference) for index, frame in frames.items()]
    matches = sum(row["exactPngBytesAgree"] for row in rows)
    return {"schemaVersion": 1, "reportType": "previewLabelBundleReproduction",
            "status": "exactPngReproduction" if matches == len(rows) else "pngReproductionDisagreement",
            "localClip": {"byteCount": str(reference.identity.byte_count), "sha256": reference.identity.sha256},
            "decodedSize": list(reference.size), "decodedFrameCount": len(reference.times),
            "checkedFrameCount": len(rows), "exactPngAgreementCount": matches, "frames": rows,
            "comparesExactPngBytes": True, "pixelEquivalenceOnDisagreementEstablished": False,
            "authenticatedReportBinding": False, "physicalValidation": False}


def verify_local(clip: Path, bundle: Path) -> dict:
    with tempfile.TemporaryDirectory(prefix="pacelens-bundle-reproduction-") as directory:
        snapshot = Path(directory) / "clip.mp4"
        identity = snapshot_clip(clip, snapshot)
        reference = bundle_reference(run_probe(probe_command(snapshot)), identity)
        return reproduce_bundle(snapshot, bundle, reference)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("clip", type=Path)
    parser.add_argument("bundle", type=Path)
    args = parser.parse_args()
    try:
        result = verify_local(args.clip, args.bundle)
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        print(f"Cannot reproduce frame bundle: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result, allow_nan=False))
    return 0 if result["status"] == "exactPngReproduction" else 2


if __name__ == "__main__":
    raise SystemExit(main())
