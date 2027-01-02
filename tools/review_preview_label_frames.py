"""Local visual point authoring for independent preview target labels (requires Tk)."""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from compare_preview_labels import PROFILES
from preview_label_bundles import bundle_reference, collect_bundle_sources
from preview_label_review import ReviewSession
from probe_native_capture import probe_local_clip

ERRORS = (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError)


def prepare(args: argparse.Namespace) -> ReviewSession:
    decoded, identity = probe_local_clip(args.clip)
    reference = bundle_reference(decoded, identity)
    sources = collect_bundle_sources(args.bundle, reference)
    return ReviewSession(reference, sources, args.profile, args.target_id)


def run_review(session: ReviewSession, output: Path) -> bool:
    import tkinter as tk
    from preview_label_review_window import ReviewWindow
    try:
        root = tk.Tk()
        window = ReviewWindow(root, session, output)
        root.mainloop()
        return window.saved
    except tk.TclError as error:
        raise ValueError("A working graphical desktop with Tk is required") from error


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("clip", type=Path)
    parser.add_argument("output", type=Path, help="New annotation JSON path")
    parser.add_argument("--bundle", type=Path, action="append", required=True)
    parser.add_argument("--profile", choices=sorted(PROFILES), required=True)
    parser.add_argument("--target-id", required=True)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        if args.output.exists():
            raise FileExistsError("Annotation output already exists")
        return 0 if run_review(prepare(args), args.output) else 2
    except ERRORS + (ImportError,) as error:
        print(f"Cannot review independent frames: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
