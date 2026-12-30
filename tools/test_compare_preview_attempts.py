"""Synthetic attempt records and actual local fixture decode; no device evidence."""
import copy
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from fractions import Fraction
from pathlib import Path

from compare_preview_attempts import compare_attempts, compare_local_attempts
from compare_preview_timestamps import decoded_times, rounded_us
from generate_frame_preview_fixtures import generate_clip
from preview_attempt_records import parse_attempts
from probe_native_capture import probe_local_clip
from test_compare_preview_appearance import SCORES


def time_fields(time):
    return {"timestampUs": rounded_us(time), "nativePts": [str(time.numerator), time.denominator]}


def frame(time, geometry):
    return {**time_fields(time), "previewPngSha256": "a" * 64,
            "previewSize": [80, 100], "geometry": copy.deepcopy(geometry)}


def geometry():
    return {"kind": "androidDecodedLumaV1", "decodedSize": [120, 100],
            "cropLTWH": [10, 5, 100, 80], "sampleSize": [100, 80],
            "rotationDegrees": 90, "trackPixelAspect": None, "decoderPixelAspect": None}


def attempt(seed, requested, outcome="proposed", retained=True, geom=None):
    geom = geometry() if geom is None else geom
    time = time_fields(requested)
    return {"kind": "reciprocalPatchV1", "seed": frame(seed, geom), "seedPreviewPoint": [20.5, 30.5],
            "requestedTimestampUs": time["timestampUs"], "requestedNativePts": time["nativePts"],
            "outcome": outcome, "target": frame(requested, geom) if retained else None,
            "proposedPreviewPoint": [21.5, 32.5] if outcome == "proposed" else None,
            "reciprocal": dict(SCORES) if outcome == "proposed" else None,
            "interruptionReason": "priorGap" if outcome == "interrupted" else None}


def report_for(rows, omitted=0, invalidated=False):
    return {"schemaVersion": 1, "reportType": "debugPreviewSuggestionAttempts",
            "experimental": True, "physicalValidation": False, "profile": "cricket",
            "sourceInvalidatedAtSnapshot": invalidated, "attempts": rows,
            "videoMetadata": {"width": 120, "height": 100, "durationUs": 1000000, "nominalFps": 100,
                              "stableTimestampMetadata": True, "likelyReencoded": False,
                              "localSourceStampPresent": True},
            "ledger": {"capacity": 256, "retainedCount": len(rows), "omittedCount": omitted,
                       "allCompletedStartedAttemptsRetained": omitted == 0,
                       "humanDispositionsIncluded": False, "continuityVetoedMatchesIncluded": False}}


def inputs():
    reference = {"streams": [{"index": 0, "time_base": "1/100", "width": 120, "height": 100}],
                 "frames": [{"stream_index": 0, "pts": i, "width": 120, "height": 100} for i in range(3)]}
    return report_for([attempt(Fraction(0), Fraction(1, 100))]), reference


def actual_report(reference):
    times = decoded_times(reference)
    size = [reference["frames"][0][key] for key in ("width", "height")]
    geom = {"kind": "iosDecodedLumaV1", "decodedSize": size, "cropLTWH": [0, 0, *size],
            "sampleSize": size, "rotationDegrees": 0, "trackPixelAspect": None, "decoderPixelAspect": None}
    row = attempt(times[0], times[1], geom=geom)
    row["seed"]["previewSize"] = row["target"]["previewSize"] = size
    report = report_for([row])
    report["videoMetadata"].update(width=size[0], height=size[1], nominalFps=125)
    return report


class PreviewAttemptTests(unittest.TestCase):
    def test_digest_conflict_across_seed_and_target_is_scoped_to_affected_rows(self):
        _, reference = inputs()
        reference["frames"].append(dict(reference["frames"][0], pts=3))
        first = attempt(Fraction(0), Fraction(1, 100))
        second = attempt(Fraction(1, 100), Fraction(2, 100))
        second["seed"]["previewPngSha256"] = "b" * 64
        third = attempt(Fraction(2, 100), Fraction(3, 100))
        result = compare_attempts(report_for([first, second, third]), reference)
        self.assertEqual(result["status"], "partialReferenceAgreement")
        self.assertEqual([row["conflictingPreviewDigestPts"] for row in result["attempts"]],
                         [[["1", 100]], [["1", 100]], []])
        self.assertEqual(result["referenceCounts"], {"agreement": 1, "partial": 2, "disagreement": 0})
        self.assertIsNone(result["attempts"][1]["proposedCodedPoint"])
        self.assertIsNotNone(result["attempts"][2]["proposedCodedPoint"])

    def test_repeated_same_digest_preserves_metadata_agreement(self):
        report, reference = inputs()
        report = report_for(report["attempts"] * 2)
        result = compare_attempts(report, reference)
        self.assertEqual(result["status"], "retainedReferenceAgreement")
        self.assertTrue(all(row["conflictingPreviewDigestPts"] == [] for row in result["attempts"]))

    def test_exact_reference_and_raw_rotated_crop_without_aspect(self):
        result = compare_attempts(*inputs())
        self.assertEqual(result["status"], "retainedReferenceAgreement")
        row = result["attempts"][0]
        self.assertTrue(row["timing"]["requestedIsImmediateDecodedSuccessor"])
        self.assertEqual(row["seedCodedPoint"], (40, 64))
        self.assertEqual(row["proposedCodedPoint"], (42, 63))
        self.assertEqual(row["reciprocal"], SCORES)
        self.assertFalse(result["physicalValidation"])
        self.assertFalse(result["authenticatedReportBinding"])
        self.assertFalse(result["automatedTrackerValidated"])

    def test_conflicting_aspect_is_not_needed_for_raw_pixel_indices(self):
        report, reference = inputs()
        for field in ("seed", "target"):
            report["attempts"][0][field]["geometry"].update(trackPixelAspect=[2, 1], decoderPixelAspect=[1, 1])
        self.assertEqual(compare_attempts(report, reference)["attempts"][0]["proposedCodedPoint"], (42, 63))

    def test_retries_and_backward_navigation_preserve_execution_order(self):
        _, reference = inputs()
        rows = [attempt(Fraction(1, 100), Fraction(2, 100)),
                attempt(Fraction(0), Fraction(1, 100), "unavailable", retained=False),
                attempt(Fraction(0), Fraction(1, 100))]
        result = compare_attempts(report_for(rows), reference)
        self.assertEqual(result["status"], "partialReferenceAgreement")
        self.assertEqual([row["outcome"] for row in result["attempts"]], ["proposed", "unavailable", "proposed"])
        self.assertEqual(result["referenceCounts"], {"agreement": 2, "partial": 1, "disagreement": 0})
        self.assertEqual(result["outcomeCounts"]["proposed"], 2)
        missing = result["attempts"][1]
        self.assertIsNone(missing["timing"]["targetPtsInReference"])
        self.assertTrue(missing["timing"]["requestedPtsInReference"])
        self.assertEqual(missing["targetRasterStatus"], "notRetained")
        self.assertIsNone(missing["proposedCodedPoint"])

    def test_exact_pts_missing_neighbor_and_rounded_collision_are_distinct(self):
        for scenario in ("missing", "skipped", "collision"):
            report, reference = inputs()
            if scenario == "missing":
                reference["frames"].pop(1)
            elif scenario == "skipped":
                report = report_for([attempt(Fraction(0), Fraction(2, 100))])
            else:
                reference["streams"][0]["time_base"] = "1/10000000"
                for row in reference["frames"]:
                    row["pts"] *= 100000
                reference["frames"].insert(1, dict(reference["frames"][0], pts=1))
            with self.subTest(scenario=scenario):
                result = compare_attempts(report, reference)
                self.assertEqual(result["status"], "referenceDisagreement")
                row = result["attempts"][0]
                self.assertIsNone(row["proposedCodedPoint"])
                self.assertEqual(row["timing"]["requestedPtsInReference"], scenario != "missing")
                if scenario == "collision":
                    self.assertFalse(row["timing"]["roundedKeysUnique"])

    def test_nearby_rational_request_is_not_rounded_to_decoded_match(self):
        _, reference = inputs()
        time = Fraction(10000001, 1000000000)
        report = report_for([attempt(Fraction(0), time)])
        result = compare_attempts(report, reference)
        self.assertEqual(result["status"], "referenceDisagreement")
        self.assertFalse(result["attempts"][0]["timing"]["requestedPtsInReference"])
        self.assertTrue(result["attempts"][0]["timing"]["roundedKeysUnique"])
        self.assertIsNone(result["attempts"][0]["proposedCodedPoint"])

    def test_raster_mismatch_and_unknown_geometry_are_not_inferred(self):
        report, reference = inputs()
        reference["frames"][1]["width"] = 119
        row = compare_attempts(report, reference)["attempts"][0]
        self.assertEqual(row["seedRasterStatus"], "agreement")
        self.assertEqual(row["targetRasterStatus"], "disagreement")
        self.assertIsNone(row["proposedCodedPoint"])
        for key in ("seed", "target"):
            report["attempts"][0][key]["geometry"] = None
        result = compare_attempts(report, reference)
        self.assertEqual(result["status"], "partialReferenceAgreement")
        self.assertEqual(result["attempts"][0]["targetRasterStatus"], "unavailable")
        self.assertIsNone(result["attempts"][0]["seedCodedPoint"])

    def test_interruption_can_have_different_rasters_and_cancelled_actual_target(self):
        _, reference = inputs()
        row = attempt(Fraction(0), Fraction(1, 100), "interrupted")
        row["target"]["geometry"]["cropLTWH"][0] -= 1
        cancelled = attempt(Fraction(1, 100), Fraction(2, 100), "cancelled")
        result = compare_attempts(report_for([row, cancelled]), reference)
        self.assertEqual(result["status"], "retainedReferenceAgreement")
        self.assertEqual(result["attempts"][0]["interruptionReason"], "priorGap")
        self.assertIsNone(result["attempts"][0]["proposedCodedPoint"])
        self.assertTrue(result["attempts"][1]["timing"]["targetPtsInReference"])

    def test_ledger_limits_and_source_invalidation(self):
        report, reference = inputs()
        row = report["attempts"][0]
        full = report_for([row] * 256, omitted=4)
        self.assertEqual(compare_attempts(full, reference)["status"], "partialReferenceAgreement")
        self.assertEqual(compare_attempts(full, reference)["omittedCount"], 4)
        invalidated = attempt(Fraction(0), Fraction(1, 100), "sourceInvalidated", retained=False)
        history = report_for([row, invalidated], invalidated=True)
        self.assertEqual(compare_attempts(history, reference)["status"], "partialReferenceAgreement")
        for bad in (report_for([row], omitted=1), report_for([row] * 257),
                    report_for([invalidated]), report_for([invalidated, row], invalidated=True)):
            with self.assertRaises(ValueError):
                parse_attempts(bad)

    def test_malformed_contract_refused(self):
        changes = [("outcome", "unknown"), ("requestedTimestampUs", 10001),
                   ("requestedNativePts", ["10000001", 1000000000]), ("target", None),
                   ("proposedPreviewPoint", [-0.1, 10]), ("reciprocal", None),
                   ("interruptionReason", "priorGap")]
        for field, value in changes:
            report, _ = inputs()
            report["attempts"][0][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                parse_attempts(report)

    def test_actual_target_gap_raster_and_score_validation(self):
        for mutation in ("targetPts", "gap", "digest", "aspect", "geometry", "score", "differentRaster"):
            report, _ = inputs()
            row = report["attempts"][0]
            if mutation == "targetPts":
                row["target"].update(time_fields(Fraction(2, 100)))
            elif mutation == "gap":
                row["requestedTimestampUs"] = 200000
                row["requestedNativePts"] = ["1", 5]
            elif mutation == "digest":
                row["seed"]["previewPngSha256"] = "unknown"
            elif mutation == "aspect":
                row["seed"]["geometry"]["trackPixelAspect"] = [0, 1]
            elif mutation == "geometry":
                row["seed"]["geometry"]["cropLTWH"][2] = 1000
            elif mutation == "score":
                row["reciprocal"]["forwardCorrelation"] = 1.1
            else:
                row["target"]["geometry"]["cropLTWH"][0] -= 1
            with self.subTest(mutation=mutation), self.assertRaises(ValueError):
                parse_attempts(report)

    def test_attempt_rejects_weak_success_and_invalid_renderer_evidence(self):
        report, _ = inputs()
        report["attempts"][0]["reciprocal"]["reverseMargin"] = 0.079
        with self.assertRaisesRegex(ValueError, "patch score"):
            parse_attempts(report)
        report, _ = inputs()
        for frame in ("seed", "target"):
            geometry = report["attempts"][0][frame]["geometry"]
            geometry["decoderColorRange"] = "unknown"
            geometry["rendererColor"] = {"matrix": "bt709", "matrixSource": "fallback", "range": "limited"}
        with self.assertRaisesRegex(ValueError, "renderer"):
            parse_attempts(report)

    def test_attempt_accepts_explicit_consistent_renderer_evidence(self):
        report, _ = inputs()
        for frame in ("seed", "target"):
            geometry = report["attempts"][0][frame]["geometry"]
            geometry["decoderColorRange"] = "unknown"
            geometry["rendererColor"] = {"matrix": "bt601", "matrixSource": "fallback", "range": "limited"}
        self.assertEqual(parse_attempts(report)[0].outcome, "proposed")

    def test_header_and_ledger_flags_refused(self):
        for field, value in (("profile", "manual"), ("schemaVersion", True), ("physicalValidation", True)):
            report, _ = inputs()
            report[field] = value
            with self.assertRaises(ValueError):
                parse_attempts(report)
        for field, value in (("retainedCount", 2), ("allCompletedStartedAttemptsRetained", False),
                             ("humanDispositionsIncluded", True), ("continuityVetoedMatchesIncluded", True)):
            report, _ = inputs()
            report["ledger"][field] = value
            with self.assertRaises(ValueError):
                parse_attempts(report)
        report, _ = inputs()
        report["videoMetadata"]["localSourceStampPresent"] = False
        with self.assertRaises(ValueError):
            parse_attempts(report)

    def test_reference_requires_actual_frame_sizes(self):
        report, reference = inputs()
        reference["frames"][1].pop("width")
        with self.assertRaises(KeyError):
            compare_attempts(report, reference)

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "Requires local FFmpeg/FFprobe")
    def test_actual_vfr_mp4_and_cli_exit_codes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            clip = root / "fixture.mp4"
            generate_clip(clip, "select='not(eq(mod(n,3),1))'")
            reference, _ = probe_local_clip(clip)
            report = actual_report(reference)
            result = compare_local_attempts(report, clip)
            self.assertEqual(result["status"], "retainedReferenceAgreement")
            self.assertEqual(result["localClip"]["sha256"], hashlib.sha256(clip.read_bytes()).hexdigest())
            self.assertFalse(result["localClip"]["authenticatedReportBinding"])
            self.assert_cli(root, report, reference, clip)

    def assert_cli(self, root, report, reference, clip):
        report_path, reference_path = root / "report.json", root / "reference.json"
        report_path.write_text(json.dumps(report))
        reference_path.write_text(json.dumps(reference))
        command = [sys.executable, str(Path(__file__).with_name("compare_preview_attempts.py")), str(report_path)]
        for option, path in (("--clip", clip), ("--reference", reference_path)):
            output = subprocess.run([*command, option, str(path)], capture_output=True, text=True)
            self.assertEqual(output.returncode, 0, output.stderr)
        original = report["attempts"][0]
        retry = copy.deepcopy(original)
        retry["target"]["previewPngSha256"] = "b" * 64
        conflict = copy.deepcopy(report)
        conflict["attempts"].append(retry)
        conflict["ledger"]["retainedCount"] = 2
        report_path.write_text(json.dumps(conflict))
        for option, path in (("--clip", clip), ("--reference", reference_path)):
            output = subprocess.run([*command, option, str(path)], capture_output=True, text=True)
            self.assertEqual(output.returncode, 2, output.stderr)
            result = json.loads(output.stdout)
            self.assertEqual(result["status"], "partialReferenceAgreement")
            self.assertTrue(all(row["conflictingPreviewDigestPts"] for row in result["attempts"]))
        report["sourceInvalidatedAtSnapshot"] = True
        report_path.write_text(json.dumps(report))
        self.assertEqual(subprocess.run([*command, "--reference", str(reference_path)],
                                        capture_output=True).returncode, 2)
        report["ledger"]["retainedCount"] = 2
        report_path.write_text(json.dumps(report))
        self.assertEqual(subprocess.run([*command, "--reference", str(reference_path)],
                                        capture_output=True).returncode, 1)


if __name__ == "__main__":
    unittest.main()
