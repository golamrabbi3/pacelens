"""State and coordinate mapping for independent human review of verified PNGs."""
from __future__ import annotations

import math
from pathlib import Path

from author_preview_labels import compile_labels, write_labels
from compare_preview_labels import PROFILES, parse_label
from preview_label_bundles import BundleFrame, BundleReference, verified_png_bytes
from verify_preview_validation import require


def pixel_at(x: float, y: float, size: tuple[int, int]) -> tuple[int, int] | None:
    if not (math.isfinite(x) and math.isfinite(y) and 0 <= x < size[0] and 0 <= y < size[1]):
        return None
    return math.floor(x), math.floor(y)


class ReviewSession:
    def __init__(self, reference: BundleReference, sources: dict[int, BundleFrame],
                 profile: str, target_id: str):
        require(profile in PROFILES, "Unsupported profile")
        require(0 < len(target_id.strip()) and len(target_id) <= 80, "Invalid target identity")
        require(bool(sources), "No exported frames")
        self.reference = reference
        self.sources = sources
        self.indices = sorted(sources)
        self.profile = profile
        self.target_id = target_id
        self.position = 0
        self.labels: dict[int, dict] = {}

    @property
    def index(self) -> int:
        return self.indices[self.position]

    @property
    def current(self) -> BundleFrame:
        return self.sources[self.index]

    def move(self, delta: int) -> bool:
        position = self.position + delta
        if not 0 <= position < len(self.indices):
            return False
        self.position = position
        return True

    def image(self) -> bytes:
        return verified_png_bytes(self.current, self.reference.size)

    def mark(self, visibility: str, point: tuple[int, int] | None) -> None:
        metadata = self.current.metadata
        require(self.reference.rounded_counts[metadata["timestampUs"]] == 1, "Ambiguous rounded timestamp key")
        record = {"decodedIndex": self.index, "frameSha256": metadata["sha256"],
                  "visibility": visibility, "codedPoint": list(point) if point is not None else None}
        parse_label(record, self.reference.size)
        self.labels[self.index] = record

    def clear(self) -> None:
        self.labels.pop(self.index, None)

    def document(self) -> dict:
        return {"schemaVersion": 1, "reportType": "previewHumanAnnotations",
                "profile": self.profile, "targetId": self.target_id,
                "clipSha256": self.reference.identity.sha256,
                "frames": [self.labels[index] for index in sorted(self.labels)]}

    def save(self, output: Path) -> None:
        document = self.document()
        metadata = {index: source.metadata for index, source in self.sources.items()}
        compile_labels(document, metadata, self.reference)
        for index in self.labels:
            verified_png_bytes(self.sources[index], self.reference.size)
        write_labels(output, document)
