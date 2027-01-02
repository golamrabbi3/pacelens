"""Synthetic authoring and real generated-media regression tests, not human observations."""
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from author_preview_labels import author_labels, compile_labels, write_labels
from compare_preview_timestamps import decoded_times
from compare_preview_attempts import compare_local_attempts
from test_compare_preview_attempts import actual_report
from export_preview_label_frames import export_bundle
from generate_frame_preview_fixtures import generate_clip
from preview_label_bundles import (
    MAX_BUNDLES, MAX_MANIFEST_BYTES, bounded_bytes, bounded_json, bundle_reference, collect_bundles,
    manifest_frames, validate_frame,
)
from probe_native_capture import ClipIdentity, probe_local_clip
from probe_preview_validation import compare_local_preview
from test_export_preview_label_frames import reference
from test_probe_preview_validation import synthetic_report_and_labels
from verify_preview_validation import native_time

IDENTITY = ClipIdentity(42, "a" * 64)


def synthetic_bundle():
    ref = bundle_reference(reference(), IDENTITY)
    frames = {i: {"decodedIndex": i, "timestampUs": int(time * 1000000),
                  "nativePts": [str(time.numerator), time.denominator],
                  "file": f"frame-{i:05d}.png", "sha256": str(i) * 64}
              for i, time in enumerate(ref.times[:4])}
    return ref, frames


def annotation(frame, visibility, point):
    return {"decodedIndex": frame["decodedIndex"], "frameSha256": frame["sha256"],
            "visibility": visibility, "codedPoint": point}


def document(frames, clip_sha=IDENTITY.sha256):
    return {"schemaVersion": 1, "reportType": "previewHumanAnnotations", "profile": "cricket",
            "targetId": "fixture-target", "clipSha256": clip_sha, "frames": frames}


class AuthorLabelsTests(unittest.TestCase):
    def test_sort_exact_pts_and_preserve_explicit_visibility(self):
        ref, frames = synthetic_bundle()
        notes = document([annotation(frames[3], "ambiguous", None),
                          annotation(frames[0], "visible", [319, 179]),
                          annotation(frames[2], "notVisible", None)])
        labels = compile_labels(notes, frames, ref)
        self.assertEqual(labels["reportType"], "previewTargetLabels")
        self.assertEqual(labels["decodedSize"], [320, 180])
        self.assertEqual([native_time(f) for f in labels["frames"]], [ref.times[i] for i in (0, 2, 3)])
        self.assertEqual([f["visibility"] for f in labels["frames"]], ["visible", "notVisible", "ambiguous"])
        self.assertEqual([f["codedPoint"] for f in labels["frames"]], [[319, 179], None, None])
        self.assertEqual(labels["clipSha256"], IDENTITY.sha256)
        self.assertEqual(set(labels["frames"][0]), {"visibility", "codedPoint", "nativePts", "timestampUs"})

    def test_reject_duplicate_unexported_and_wrong_digest(self):
        ref, frames = synthetic_bundle()
        valid = annotation(frames[0], "visible", [0, 0])
        for rows in ([valid, valid], [{**valid, "decodedIndex": 4}],
                     [{**valid, "frameSha256": "f" * 64}],
                     [{**valid, "nativePts": ["0", 1]}]):
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                compile_labels(document(rows), frames, ref)
        with self.assertRaisesRegex(ValueError, "clip identity"):
            compile_labels(document([valid], "f" * 64), frames, ref)

    def test_reject_invalid_visibility_coordinates_and_identity(self):
        ref, frames = synthetic_bundle()
        for visibility, point in (("visible", None), ("visible", [320, 0]),
                                  ("visible", [True, 0]), ("visible", [1.5, 0]),
                                  ("notVisible", [0, 0]), ("ambiguous", [1, 2]),
                                  ("unlabelled", None)):
            with self.subTest(visibility=visibility, point=point), self.assertRaises(ValueError):
                compile_labels(document([annotation(frames[0], visibility, point)]), frames, ref)
        valid = document([annotation(frames[0], "visible", [0, 0])])
        for changed in ({**valid, "profile": "unsupported"}, {**valid, "targetId": ""},
                        {**valid, "frames": []}, {**valid, "schemaVersion": True}):
            with self.assertRaises(ValueError):
                compile_labels(changed, frames, ref)

    def test_rounded_collision_with_unlabelled_frame_is_rejected(self):
        ref, frames = synthetic_bundle()
        ref.rounded_counts[frames[0]["timestampUs"]] = 2
        with self.assertRaisesRegex(ValueError, "Ambiguous rounded"):
            compile_labels(document([annotation(frames[0], "visible", [0, 0])]), frames, ref)

    def test_bundle_manifest_and_ordinal_mismatch_rejected(self):
        ref, frames = synthetic_bundle()
        manifest = {"schemaVersion": 1, "reportType": "previewLabelFrameBundle",
                    "coordinateSpace": "unrotatedDecodedPixelIndices", "decodedSize": [320, 180],
                    "decodedFrameCount": len(ref.times), "frames": list(frames.values()),
                    "localClip": {"byteCount": "42", "sha256": IDENTITY.sha256}}
        self.assertEqual(manifest_frames(manifest, ref), list(frames.values()))
        for change in ({"decodedFrameCount": 4}, {"decodedSize": [180, 320]}, {"localClip": {}},
                       {"frames": []}, {"schemaVersion": True}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                manifest_frames({**manifest, **change}, ref)
        with self.assertRaisesRegex(ValueError, "ordinal"):
            validate_frame({**frames[0], "decodedIndex": 1}, Path("."), ref)
        with self.assertRaisesRegex(ValueError, "filename"):
            validate_frame({**frames[0], "file": "../evil.png"}, Path("."), ref)
        with self.assertRaises(ValueError):
            collect_bundles([Path(".")] * (MAX_BUNDLES + 1), ref)

    def test_duplicate_json_fields_fail_closed(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "annotations.json"
            path.write_text('{"frames":[{"visibility":"visible","visibility":"ambiguous"}]}')
            with self.assertRaisesRegex(ValueError, "Duplicate JSON"):
                bounded_json(path, MAX_MANIFEST_BYTES)

    def test_bounded_file_and_no_overwrite(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            huge = root / "huge.json"
            huge.write_bytes(b"x" * (MAX_MANIFEST_BYTES + 1))
            with self.assertRaisesRegex(ValueError, "budget"):
                bounded_bytes(huge, MAX_MANIFEST_BYTES)
            output = root / "labels.json"
            write_labels(output, {"value": 1})
            with self.assertRaises(FileExistsError):
                write_labels(output, {"value": 2})
            self.assertEqual(json.loads(output.read_text()), {"value": 1})
            self.assertEqual(sorted(p.name for p in root.iterdir()), ["huge.json", "labels.json"])

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg/FFprobe")
    def test_real_vfr_pages_author_and_compare_without_rounding_or_invented_labels(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            clip, a, b = root / "clip.mp4", root / "a", root / "b"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            export_bundle(clip, a, 0, 2)
            export_bundle(clip, b, 2, 2)
            ma = json.loads((a / "manifest.json").read_text())
            mb = json.loads((b / "manifest.json").read_text())
            report, _ = synthetic_report_and_labels(probe_local_clip(clip)[0])
            notes = document([annotation(mb["frames"][1], "ambiguous", None),
                              annotation(ma["frames"][0], "visible", [7, 8]),
                              annotation(mb["frames"][0], "notVisible", None)],
                             ma["localClip"]["sha256"])
            notes["profile"] = report["profile"]
            source, output = root / "annotations.json", root / "labels.json"
            source.write_text(json.dumps(notes))
            command = [sys.executable, str(Path(__file__).with_name("author_preview_labels.py")),
                       str(clip), str(source), str(output), "--bundle", str(b), "--bundle", str(a)]
            subprocess.run(command, check=True)
            labels = json.loads(output.read_text())
            times = decoded_times(probe_local_clip(clip)[0])
            self.assertEqual([native_time(f) for f in labels["frames"]], [times[i] for i in (0, 2, 3)])
            self.assertEqual(labels["clipSha256"], ma["localClip"]["sha256"])
            diagnostics = compare_local_preview(report, clip, labels)["labelDiagnostics"]
            self.assertTrue(diagnostics["labelClipSha256Matches"])
            attempt_report = actual_report(probe_local_clip(clip)[0])
            attempt_report["profile"] = labels["profile"]
            self.assertTrue(compare_local_attempts(attempt_report, clip, labels)
                            ["labelDiagnostics"]["labelClipSha256Matches"])
            wrong = root / "wrong.mp4"
            generate_clip(wrong, "select='not(eq(mod(n,3),1))',negate")
            self.assertEqual(decoded_times(probe_local_clip(wrong)[0]), times)
            for compare, app_report in ((compare_local_preview, report),
                                        (compare_local_attempts, attempt_report)):
                with self.assertRaisesRegex(ValueError, "Label clip digest mismatch"):
                    compare(app_report, wrong, labels)
            self.assertEqual(diagnostics["coverage"]["labelledFrameCount"], 3)
            self.assertEqual(diagnostics["coverage"]["unlabelledReferenceFrameCount"], 1)
            with self.assertRaisesRegex(ValueError, "Overlapping"):
                author_labels(clip, [a, a, b], source)
            path = a / ma["frames"][0]["file"]
            data = bytearray(path.read_bytes())
            data[30] ^= 1
            path.write_bytes(data)
            with self.assertRaisesRegex(ValueError, "PNG digest mismatch"):
                author_labels(clip, [a, b], source)


if __name__ == "__main__":
    unittest.main()
