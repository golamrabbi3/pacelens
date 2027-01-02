"""Synthetic local archive integration tests; no native or physical evidence."""
import copy
import json
import shutil
import tempfile
import unittest
from pathlib import Path

from preview_reciprocal_patch import replay
from test_verify_preview_scene_archive import archive, entry
from test_verify_preview_scene_pixels import shifted, textured, write_fixture
from test_verify_preview_validation import report_point_geometry
from verify_preview_archive_appearance import score_values, verify_appearance


def key(point):
    return {field: point[field] for field in ("timestampUs", "nativePts", "previewPngSha256")}


def fixture(directory):
    seed = textured()
    target = shifted(seed, 2, -1)
    report = report_point_geometry(write_fixture(directory, [seed, target, seed, seed]))
    first, second = report["acceptedPoints"][:2]
    match = replay(seed, target, 40, 40)
    report["profile"] = "automatic"
    report["appearanceReviews"] = [{
        "kind": "reciprocalPatchV1", "seed": key(first), "target": key(second),
        "seedPreviewPoint": [40.1, 40.9], "proposedPreviewPoint": [42.5, 39.5],
        "reviewedPreviewPoint": second["previewPoint"], "reviewStatus": "accepted",
        "seedIncludedInRecheck": True, "targetIncludedInRecheck": True,
        "reciprocal": score_values(match)}]
    return report


def write_archive(directory, report):
    path = directory / "bundle.tar"
    frames = [entry(p.name, p.read_bytes()) for p in sorted(directory.glob("*.png"))]
    path.write_bytes(archive([entry("report.json", json.dumps(report).encode()), *frames]))
    return path


@unittest.skipUnless(shutil.which("ffmpeg"), "FFmpeg required")
class ArchiveAppearanceTests(unittest.TestCase):
    def test_exact_match_from_digest_verified_pngs(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            result = verify_appearance(write_archive(directory, fixture(directory)))
            self.assertEqual(result["status"], "allReproduced")
            self.assertEqual(result["reviews"][0]["reproducedProposal"], (42.5, 39.5))
            self.assertEqual(result["statusCounts"], {"reproduced": 1})
            self.assertFalse(result["identityValidated"])
            self.assertFalse(result["decodedAdjacencyVerified"])
            self.assertFalse(result["physicalValidation"])

    def test_proposal_and_score_disagreement(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            for field in ("proposal", "score"):
                modified = copy.deepcopy(report)
                row = modified["appearanceReviews"][0]
                if field == "proposal":
                    row["proposedPreviewPoint"][0] += 1
                else:
                    row["reciprocal"]["forwardCorrelation"] = 0.95
                result = verify_appearance(write_archive(directory, modified))
                self.assertEqual(result["statusCounts"], {"disagreement": 1})

    def test_missing_geometry_not_inferred_from_calibration(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            for field in ("geometry", "previewSize"):
                del report["acceptedPoints"][0][field]
            result = verify_appearance(write_archive(directory, report))
            self.assertEqual(result["statusCounts"], {"geometryNotReported": 1})

    def test_historical_seed_unavailable(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            row = report["appearanceReviews"][0]
            row["seed"].update(timestampUs=50000, nativePts=["1", 20])
            row["seedIncludedInRecheck"] = False
            result = verify_appearance(write_archive(directory, report))
            self.assertEqual(result["statusCounts"], {"pairNotArchived": 1})
            self.assertFalse(result["reviews"][0]["seedArchived"])

    def test_conflicting_seed_digest_withheld(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            row = report["appearanceReviews"][0]
            row["seed"]["previewPngSha256"] = "a" * 64
            row["seedIncludedInRecheck"] = False
            result = verify_appearance(write_archive(directory, report))
            self.assertEqual(result["statusCounts"], {"conflictingPreviewDigests": 1})

    def test_corrupted_archive_and_invalid_flags_fail(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            row = report["appearanceReviews"][0]
            row["seedIncludedInRecheck"] = False
            with self.assertRaisesRegex(ValueError, "Contradictory recheck flag"):
                verify_appearance(write_archive(directory, report))
            row["seedIncludedInRecheck"] = True
            (directory / "100000.png").write_bytes(b"corrupt")
            with self.assertRaisesRegex(ValueError, "digest mismatch"):
                verify_appearance(write_archive(directory, report))

    def test_no_match_and_incompatible_geometry(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            report["appearanceReviews"][0]["seedPreviewPoint"] = [1, 1]
            result = verify_appearance(write_archive(directory, report))
            self.assertEqual(result["statusCounts"], {"noReproducedMatch": 1})
            report["acceptedPoints"][1]["geometry"]["rotationDegrees"] = 180
            result = verify_appearance(write_archive(directory, report))
            self.assertEqual(result["statusCounts"], {"geometryDisagreement": 1})

    def test_exact_native_gap_not_rounded_key_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            row = report["appearanceReviews"][0]
            target = report["acceptedPoints"][1]
            target["nativePts"] = ["1000004", 10000000]
            row["target"] = key(target)
            with self.assertRaisesRegex(ValueError, "Invalid appearance seed gap"):
                verify_appearance(write_archive(directory, report))

    def test_explicit_review_geometry_rejects_incompatible_pair(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            row = report["appearanceReviews"][0]
            from test_compare_preview_appearance import explicit_review_geometry
            explicit_review_geometry(report, row)
            self.assertEqual(verify_appearance(write_archive(directory, report))["status"], "allReproduced")
            row["target"]["geometry"]["rotationDegrees"] = 180
            with self.assertRaisesRegex(ValueError, "Incompatible review rasters"):
                verify_appearance(write_archive(directory, report))

    def test_explicit_review_geometry_cannot_false_claim_recheck(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            row = report["appearanceReviews"][0]
            from test_compare_preview_appearance import explicit_review_geometry
            explicit_review_geometry(report, row, rotation=180)
            with self.assertRaisesRegex(ValueError, "Contradictory recheck flag"):
                verify_appearance(write_archive(directory, report))

    def test_extra_historical_seed_replays_without_measurement_recheck(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            row = report["appearanceReviews"][0]
            from test_compare_preview_appearance import explicit_review_geometry
            explicit_review_geometry(report, row)
            row["seed"].update(timestampUs=50000, nativePts=["1", 20])
            row["seedIncludedInRecheck"] = False
            report["archiveAppearanceFrames"] = [copy.deepcopy(row["seed"])]
            (directory / "50000.png").write_bytes((directory / "0.png").read_bytes())
            result = verify_appearance(write_archive(directory, report))
            self.assertEqual(result["statusCounts"], {"reproduced": 1})
            self.assertEqual(report["recheckedUniquePreviews"], 4)
            self.assertFalse(row["seedIncludedInRecheck"])

    def test_extra_orphan_and_missing_member_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            row = report["appearanceReviews"][0]
            from test_compare_preview_appearance import explicit_review_geometry
            explicit_review_geometry(report, row)
            extra = copy.deepcopy(row["seed"])
            extra.update(timestampUs=50000, nativePts=["1", 20])
            report["archiveAppearanceFrames"] = [extra]
            with self.assertRaisesRegex(ValueError, "incomplete or unreported pair"):
                verify_appearance(write_archive(directory, report))
            row["seed"] = extra
            row["seedIncludedInRecheck"] = False
            with self.assertRaisesRegex(ValueError, "members disagree"):
                verify_appearance(write_archive(directory, report))

    def test_extra_cannot_replace_measurement_member_or_exceed_budget(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            extra = copy.deepcopy(report["calibration"])
            report["archiveAppearanceFrames"] = [extra]
            with self.assertRaisesRegex(ValueError, "Duplicate or out-of-source"):
                verify_appearance(write_archive(directory, report))
            report["archiveAppearanceFrames"] = [extra] * 64
            with self.assertRaisesRegex(ValueError, "frame budget"):
                verify_appearance(write_archive(directory, report))

    def test_legacy_and_empty_reviews_have_distinct_statuses(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = fixture(directory)
            del report["appearanceReviews"]
            result = verify_appearance(write_archive(directory, report))
            self.assertEqual(result["status"], "notReported")
            report["appearanceReviews"] = []
            result = verify_appearance(write_archive(directory, report))
            self.assertEqual(result["status"], "noReviews")


if __name__ == "__main__":
    unittest.main()
