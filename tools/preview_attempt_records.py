"""Parse the bounded debug seeded-attempt schema, without authenticating it."""
from __future__ import annotations

from fractions import Fraction
from typing import NamedTuple

from compare_preview_timestamps import MAX_INT64, rounded_us
from preview_appearance_records import FrameKey, frame_key, parse_scores
from verify_preview_validation import (PreviewRaster, decoder_color_range, dimensions, integer,
                                       native_time, renderer_color)
from verify_preview_validation import preview_bin, rational, require

CAPACITY = 256
PROFILES = ("automatic", "cricket", "football", "tennis", "running", "cycling", "vehicle")
OUTCOMES = ("proposed", "interrupted", "unavailable", "cancelled", "abandoned", "sourceInvalidated")
REASONS = ("priorGap", "priorUnverified", "incompatible", "ambiguous", "reverseUnverified",
           "searchBoundary", "appearanceUnverified", "movementConflict", "movementUnverified",
           "pixelsUnavailable")


class AttemptFrame(NamedTuple):
    key: FrameKey
    size: tuple[int, ...]
    raster: PreviewRaster | None


class VetoedMatch(NamedTuple):
    point: list
    scores: dict[str, float]


REVIEW_KINDS = ("proposalPoint", "manualPoint", "motionPoint", "unresolved")
REVIEW_STATUSES = ("accepted", "uncertain", "rejected")


class Disposition(NamedTuple):
    kind: str
    status: str | None
    point: list | None


class Attempt(NamedTuple):
    seed: AttemptFrame
    requested: Fraction
    target: AttemptFrame | None
    outcome: str
    seed_point: list
    proposed: list | None
    scores: dict[str, float] | None
    reason: str | None
    vetoed: VetoedMatch | None
    disposition: Disposition | None


def flag(record: dict, key: str) -> bool:
    value = record[key]
    require(type(value) is bool, f"Invalid {key} flag")
    return value


def report_header(report: dict) -> int:
    require(type(report["schemaVersion"]) is int and report["schemaVersion"] in (1, 2, 3)
            and report["reportType"] == "debugPreviewSuggestionAttempts", "Unsupported attempt report")
    require(report["experimental"] is True and report["physicalValidation"] is False,
            "Not an experimental report")
    require(report["profile"] in PROFILES, "Unsupported seeded profile")
    flag(report, "sourceInvalidatedAtSnapshot")
    return metadata_duration(report["videoMetadata"], report["profile"])


def metadata_duration(metadata: dict, profile: str) -> int:
    for field in ("width", "height"):
        integer(metadata[field], 1, 2**31 - 1)
    if metadata["nominalFps"] is not None:
        rational(metadata["nominalFps"])
    flag(metadata, "stableTimestampMetadata")
    flag(metadata, "likelyReencoded")
    stamped = flag(metadata, "localSourceStampPresent")
    require(profile == "automatic" or stamped, "Specialized seed requires local source stamp")
    return integer(metadata["durationUs"], 1, MAX_INT64)


def ledger_rows(report: dict) -> list[dict]:
    ledger, rows = report["ledger"], report["attempts"]
    integer(ledger["capacity"], CAPACITY, CAPACITY)
    require(isinstance(rows, list) and 1 <= len(rows) <= CAPACITY, "Invalid retained attempts")
    require(integer(ledger["retainedCount"], 1, CAPACITY) == len(rows), "Retained count disagrees")
    omitted = integer(ledger["omittedCount"], 0, MAX_INT64)
    require(omitted == 0 or len(rows) == CAPACITY, "Omissions before ledger capacity")
    require(flag(ledger, "allCompletedStartedAttemptsRetained") == (omitted == 0),
            "Contradictory retention flag")
    require(flag(ledger, "humanDispositionsIncluded") == (report["schemaVersion"] == 3)
            and flag(ledger, "continuityVetoedMatchesIncluded") == (report["schemaVersion"] >= 2),
            "Unsupported attempt scope")
    return rows


def parse_frame(raw: dict) -> AttemptFrame:
    key = frame_key(raw)
    size = dimensions(raw["previewSize"], 2, 1, 640)
    geom = raw["geometry"]
    if geom is None:
        return AttemptFrame(key, size, None)
    for field in ("trackPixelAspect", "decoderPixelAspect"):
        if geom[field] is not None:
            dimensions(geom[field], 2, 1, 2**31 - 1)
    decoder_color_range(geom)
    renderer_color(geom)
    return AttemptFrame(key, size, PreviewRaster(raw))


def requested_time(row: dict, seed: AttemptFrame, duration: int) -> Fraction:
    requested = native_time({"timestampUs": row["requestedTimestampUs"],
                             "nativePts": row["requestedNativePts"]})
    require(0 < requested - seed.key.time <= Fraction(1, 10)
            and rounded_us(seed.key.time) < rounded_us(requested) < duration,
            "Invalid attempt seed/request gap or duration")
    return requested


def parse_target(row: dict, requested: Fraction) -> AttemptFrame | None:
    raw = row["target"]
    if raw is None:
        return None
    target = parse_frame(raw)
    require(target.key.time == requested, "Actual target differs from indexed request")
    return target


def check_outcome(row: dict, target: AttemptFrame | None) -> str:
    outcome = row["outcome"]
    require(outcome in OUTCOMES, "Invalid attempt outcome")
    proposed = outcome == "proposed"
    interrupted = outcome == "interrupted"
    require((row["proposedPreviewPoint"] is not None) == proposed
            and (row["reciprocal"] is not None) == proposed, "Contradictory proposal fields")
    require((row["interruptionReason"] in REASONS) if interrupted else row["interruptionReason"] is None,
            "Contradictory interruption reason")
    require(not (proposed or interrupted) or target is not None, "Missing actual target")
    require(outcome != "sourceInvalidated" or target is None, "Invalidated source retained target")
    return outcome


def match_scores(row: dict, seed: AttemptFrame, target: AttemptFrame | None,
                 point: list, scores: dict) -> dict[str, float]:
    if target is None:
        raise ValueError("Missing matched target")
    require(seed.size == target.size and row["seed"]["geometry"] == row["target"]["geometry"],
            "Matched raster differs from seed")
    preview_bin(point, target.size)
    return parse_scores(scores)


def parse_vetoed(row: dict, seed: AttemptFrame, target: AttemptFrame | None,
                 version: int) -> VetoedMatch | None:
    if version == 1:
        require(row.get("continuityVetoedMatch") is None, "Unexpected version 1 vetoed match")
        return None
    raw = row["continuityVetoedMatch"]
    expected = row["interruptionReason"] in ("movementConflict", "movementUnverified")
    require((raw is not None) == expected, "Contradictory continuity-vetoed match")
    if raw is None:
        return None
    point = raw["previewPoint"]
    return VetoedMatch(point, match_scores(row, seed, target, point, raw["reciprocal"]))


def disposition_fields(raw: dict, target: AttemptFrame) -> Disposition:
    kind, status, point = raw["kind"], raw["status"], raw["previewPoint"]
    require(kind in REVIEW_KINDS, "Invalid human disposition kind")
    if kind == "unresolved":
        require(status is None and point is None, "Unresolved disposition has point or status")
    else:
        require(status in REVIEW_STATUSES, "Invalid human review status")
        preview_bin(point, target.size)
    return Disposition(kind, status, point)


def parse_disposition(row: dict, target: AttemptFrame | None, version: int) -> Disposition | None:
    if version < 3:
        require(row.get("humanDisposition") is None, "Unexpected legacy disposition")
        return None
    raw = row["humanDisposition"]
    if raw is None:
        return None
    require(target is not None and row["outcome"] in ("proposed", "interrupted"),
            "Disposition without reviewable execution")
    require(row["seed"]["geometry"] == row["target"]["geometry"] and
            row["seed"]["previewSize"] == row["target"]["previewSize"], "Review raster differs from seed")
    saved = disposition_fields(raw, target)
    require(saved.kind != "proposalPoint" or row["outcome"] == "proposed", "No offered proposal")
    return saved


def parse_attempt(row: dict, duration: int, version: int) -> Attempt:
    require(row["kind"] == "reciprocalPatchV1", "Unsupported attempt kind")
    seed = parse_frame(row["seed"])
    preview_bin(row["seedPreviewPoint"], seed.size)
    requested = requested_time(row, seed, duration)
    target = parse_target(row, requested)
    outcome = check_outcome(row, target)
    scores = (match_scores(row, seed, target, row["proposedPreviewPoint"], row["reciprocal"])
              if outcome == "proposed" else None)
    vetoed = parse_vetoed(row, seed, target, version)
    return Attempt(seed, requested, target, outcome, row["seedPreviewPoint"],
                   row["proposedPreviewPoint"], scores, row["interruptionReason"], vetoed,
                   parse_disposition(row, target, version))


def parse_attempts(report: dict) -> list[Attempt]:
    duration = report_header(report)
    attempts = [parse_attempt(row, duration, report["schemaVersion"]) for row in ledger_rows(report)]
    invalidated = [i for i, row in enumerate(attempts) if row.outcome == "sourceInvalidated"]
    if invalidated:
        require(report["sourceInvalidatedAtSnapshot"] and report["ledger"]["omittedCount"] == 0
                and invalidated == [len(attempts) - 1], "Contradictory source invalidation sequence")
    return attempts
