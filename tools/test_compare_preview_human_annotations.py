"""Compare independently supplied annotation documents; fixtures are synthetic, not real reviews."""
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from compare_preview_human_annotations import compare_local, compare_reviews
from export_preview_label_frames import export_bundle
from generate_frame_preview_fixtures import generate_clip
from test_author_preview_labels import annotation, document, synthetic_bundle


class HumanReviewAgreementTests(unittest.TestCase):
    def test_visibility_cross_tab_and_explicit_missing_observations(self):
        reference, frames = synthetic_bundle()
        first = document([annotation(frames[0], "visible", [1, 2]),
                          annotation(frames[1], "ambiguous", None)])
        second = document([annotation(frames[0], "notVisible", None),
                           annotation(frames[2], "visible", [5, 6])])
        output = compare_reviews(first, second, frames, reference)
        self.assertEqual(output["coverage"], {"exportedFrameCount": 4, "bothReviewedCount": 1,
                         "firstOnlyCount": 1, "secondOnlyCount": 1, "neitherReviewedCount": 1,
                         "visibilityAgreementCount": 0, "visibilityDisagreementCount": 1})
        matrix = output["visibilityMatrixFirstBySecond"]
        self.assertEqual(matrix["visible"]["notVisible"], 1)
        self.assertEqual(matrix["ambiguous"]["unlabelled"], 1)
        self.assertEqual(matrix["unlabelled"]["visible"], 1)
        self.assertEqual(matrix["unlabelled"]["unlabelled"], 1)
        self.assertEqual(sum(sum(row.values()) for row in matrix.values()), 4)
        self.assertIsNone(output["samples"][3]["visibilityAgrees"])
        self.assertIsNone(output["secondMinusFirstPoint"]["difference"])
        self.assertFalse(output["independentReviewersVerified"])
        self.assertFalse(output["groundTruthEstablished"])

    def test_paired_point_delta_and_adjacent_displacement(self):
        reference, frames = synthetic_bundle()
        first = document([annotation(frames[0], "visible", [10, 20]),
                          annotation(frames[1], "visible", [15, 25]),
                          annotation(frames[2], "notVisible", None)])
        second = document([annotation(frames[0], "visible", [13, 24]),
                           annotation(frames[1], "visible", [15, 25]),
                           annotation(frames[2], "notVisible", None)])
        output = compare_reviews(first, second, frames, reference)
        points, adjacent = output["secondMinusFirstPoint"], output["secondMinusFirstAdjacentDisplacement"]
        self.assertEqual(points["comparedCount"], 2)
        self.assertEqual(points["exactAgreementCount"], 1)
        self.assertEqual(points["difference"]["meanErrorCodedPixels"], 2.5)
        self.assertAlmostEqual(points["difference"]["rmseCodedPixels"], (25 / 2) ** 0.5)
        self.assertEqual(output["coverage"]["visibilityAgreementCount"], 3)
        self.assertEqual(adjacent["adjacentExportedPairCount"], 3)
        self.assertEqual(adjacent["comparedCount"], 1)
        self.assertEqual(adjacent["samples"], [{"startDecodedIndex": 0, "endDecodedIndex": 1,
                         "intervalSeconds": ["1", 125], "dxCodedPixels": -3, "dyCodedPixels": -4,
                         "squaredErrorCodedPixels": 25}])

    def test_adjacent_displacement_never_bridges_unexported_or_unreviewed_frames(self):
        reference, all_frames = synthetic_bundle()
        frames = {index: all_frames[index] for index in (0, 2, 3)}
        first = document([annotation(frames[0], "visible", [0, 0]),
                          annotation(frames[2], "visible", [3, 4])])
        second = document([annotation(frames[0], "visible", [0, 0]),
                           annotation(frames[2], "visible", [6, 8]),
                           annotation(frames[3], "visible", [7, 8])])
        output = compare_reviews(first, second, frames, reference)
        result = output["secondMinusFirstAdjacentDisplacement"]
        self.assertEqual(result["adjacentExportedPairCount"], 1)
        self.assertEqual(result["comparedCount"], 0)
        self.assertIsNone(result["difference"])
        self.assertEqual(result["samples"], [])

    def test_requires_same_profile_and_target_and_valid_individual_documents(self):
        reference, frames = synthetic_bundle()
        first = document([annotation(frames[0], "visible", [0, 0])])
        for second in ({**first, "profile": "tennis"}, {**first, "targetId": "other"},
                       {**first, "clipSha256": "b" * 64},
                       document([annotation(frames[0], "visible", [320, 0])]),
                       document([{**first["frames"][0], "frameSha256": "b" * 64}])):
            with self.subTest(second=second), self.assertRaises(ValueError):
                compare_reviews(first, second, frames, reference)

    def test_identical_observations_do_not_establish_independence_or_ground_truth(self):
        reference, frames = synthetic_bundle()
        first = document([annotation(frame, "visible", [0, 0]) for frame in frames.values()])
        output = compare_reviews(first, first, frames, reference)
        self.assertEqual(output["secondMinusFirstPoint"]["exactAgreementCount"], 4)
        self.assertEqual(output["secondMinusFirstAdjacentDisplacement"]["exactAgreementCount"], 3)
        self.assertEqual([row["intervalSeconds"] for row in
                          output["secondMinusFirstAdjacentDisplacement"]["samples"]],
                         [["1", 125], ["2", 125], ["1", 125]])
        self.assertFalse(output["independentReviewersVerified"])
        self.assertFalse(output["groundTruthEstablished"])
        self.assertFalse(output["physicalValidation"])
        self.assertFalse(output["automatedTrackerValidated"])

    def test_same_annotation_file_rejected_before_probe(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "notes.json"
            path.write_text("{}")
            with self.assertRaisesRegex(ValueError, "distinct annotation files"):
                compare_local(Path(directory) / "missing.mp4", path, path, [Path(directory)])

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires FFmpeg/FFprobe")
    def test_actual_vfr_clip_cli_agreement_and_digest_veto(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            clip, bundle = root / "clip.mp4", root / "bundle"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            export_bundle(clip, bundle, 1, 4)
            manifest = json.loads((bundle / "manifest.json").read_text())
            frames = manifest["frames"]
            digest = manifest["localClip"]["sha256"]
            a = document([annotation(frames[0], "visible", [3, 4]),
                          annotation(frames[1], "visible", [7, 8])], digest)
            b = document([annotation(frames[0], "visible", [4, 4]),
                          annotation(frames[1], "visible", [7, 9])], digest)
            first, second = root / "a.json", root / "b.json"
            first.write_text(json.dumps(a))
            second.write_text(json.dumps(b))
            command = [sys.executable, str(Path(__file__).with_name("compare_preview_human_annotations.py")),
                       str(clip), str(first), str(second), "--bundle", str(bundle)]
            output = json.loads(subprocess.check_output(command, text=True))
            self.assertEqual(output["samples"][0]["nativePts"], frames[0]["nativePts"])
            self.assertEqual(output["secondMinusFirstPoint"]["comparedCount"], 2)
            self.assertEqual(output["secondMinusFirstAdjacentDisplacement"]["comparedCount"], 1)
            image = bundle / frames[0]["file"]
            image.write_bytes(b"changed")
            result = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stdout, "")


if __name__ == "__main__":
    unittest.main()
