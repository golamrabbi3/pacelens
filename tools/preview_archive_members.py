"""Optional bounded appearance-only archive members, separate from measurement."""
from __future__ import annotations

from fractions import Fraction

from compare_preview_timestamps import MAX_REVIEWED, rounded_us, window_bounds
from preview_appearance_records import (FrameKey, check_decision, frame_key, frame_records,
                                        parse_scores, recheck_flag, rechecked_frames, review_geometry)
from verify_preview_validation import has_geometry_fields, integer, raster_signature, require

MAX_ARCHIVE_FRAMES = 64
FIELD = "archiveAppearanceFrames"


def extra_records(report: dict, mandatory: dict[FrameKey, dict]) -> dict[FrameKey, dict]:
    extras = report[FIELD]
    require(isinstance(extras, list) and len(extras) + len(mandatory) <= MAX_ARCHIVE_FRAMES,
            "Appearance archive frame budget exceeded")
    keys = {frame["timestampUs"] for frame in mandatory.values()}
    duration = integer(report["videoMetadata"]["durationUs"], 1, 2**63 - 1)
    calibration = raster_signature(report["calibration"])
    records = {}
    for frame in extras:
        key = frame_key(frame)
        require(frame["timestampUs"] not in keys and frame["timestampUs"] < duration,
                "Duplicate or out-of-source archive timestamp")
        require(has_geometry_fields(frame) and raster_signature(frame) == calibration,
                "Incompatible appearance archive raster")
        keys.add(frame["timestampUs"])
        records[key] = frame
    return records


def matching_record(identity: dict, records: dict[FrameKey, dict]) -> bool:
    record = records.get(frame_key(identity))
    return (record is not None and has_geometry_fields(identity) and has_geometry_fields(record)
            and raster_signature(identity) == raster_signature(record))


def eligible_pair(row: dict, report: dict, accepted: dict, mandatory: dict) -> bool:
    require(row["kind"] == "reciprocalPatchV1", "Unsupported appearance review kind")
    target, seed = frame_key(row["target"]), frame_key(row["seed"])
    start, end = window_bounds(report)
    require(start <= rounded_us(target.time) <= end and rounded_us(seed.time) < rounded_us(target.time)
            and 0 < target.time - seed.time <= Fraction(1, 10), "Invalid archive appearance review time")
    status = check_decision(row, target, accepted)
    signature = review_geometry(row)
    parse_scores(row["reciprocal"])
    target_checked = recheck_flag(row, "target", target, mandatory)
    recheck_flag(row, "seed", seed, mandatory)
    require(status != "accepted" or target_checked, "Accepted review geometry disagrees")
    return signature is not None and signature == raster_signature(report["calibration"])


def complete_pair_members(report: dict, mandatory: dict, combined: dict) -> set[FrameKey]:
    rows = report.get("appearanceReviews")
    require(isinstance(rows, list) and len(rows) <= MAX_REVIEWED and report["profile"] != "manual",
            "Missing or invalid appearance review rows")
    accepted, _ = rechecked_frames(report)
    covered = set()
    for row in rows:
        if eligible_pair(row, report, accepted, mandatory):
            identities = [row["seed"], row["target"]]
            if all(matching_record(frame, combined) for frame in identities):
                covered.update(frame_key(frame) for frame in identities)
    return covered


def archive_records(report: dict) -> dict[FrameKey, dict]:
    mandatory = frame_records(report)
    if FIELD not in report:
        return mandatory
    extras = extra_records(report, mandatory)
    combined = {**mandatory, **extras}
    if extras:
        require(set(extras) <= complete_pair_members(report, mandatory, combined),
                "Appearance archive contains an incomplete or unreported pair")
    return combined
