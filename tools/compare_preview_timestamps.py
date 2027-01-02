"""Compare a debug report with supplied local ffprobe decoded-frame PTS.

No media authentication, decoder identity, sensor timing or physical validation.
"""
from __future__ import annotations

import argparse
import json
import math
import re
from bisect import bisect_left, bisect_right
from collections import Counter
from fractions import Fraction
from pathlib import Path
from typing import NamedTuple

from verify_preview_validation import compatible_geometry_evidence, integer, load_report, native_time, require, recorded_rate

MAX_REFERENCE_BYTES = 4 * 1024 * 1024
MAX_FRAMES = 12000
MAX_REVIEWED = 1000
MAX_INT64 = 2**63 - 1


def load_reference(path: Path) -> dict:
    with path.open("rb") as source:
        data = source.read(MAX_REFERENCE_BYTES + 1)
    require(len(data) <= MAX_REFERENCE_BYTES, "Reference exceeds 4 MiB")
    return json.loads(data)


def time_base(value: object) -> Fraction:
    require(isinstance(value, str) and re.fullmatch(r"[0-9]{1,10}/[0-9]{1,10}", value)
            is not None, "Invalid reference time base")
    numerator, denominator = map(int, value.split("/"))
    return Fraction(integer(numerator, 1, 2**31 - 1),
                    integer(denominator, 1, 2**31 - 1))


def rounded_us(pts: Fraction) -> int:
    return math.floor(pts * 1000000 + Fraction(1, 2))


def decoded_times(reference: dict) -> list[Fraction]:
    streams, frames = reference["streams"], reference["frames"]
    require(isinstance(streams, list) and len(streams) == 1, "Select exactly one video stream")
    require(isinstance(frames, list) and 1 <= len(frames) <= MAX_FRAMES,
            "Reference frame count out of bounds")
    stream = streams[0]
    index = integer(stream["index"], 0, 2**31 - 1)
    scale = time_base(stream["time_base"])
    times = [frame_time(frame, index, scale) for frame in frames]
    require(all(a < b for a, b in zip(times, times[1:])),
            "Reference PTS must be strictly increasing in decoded order")
    return times


class TimingIndex(NamedTuple):
    positions: dict[Fraction, int]
    rounded_counts: dict[int, int]


def timing_index(times: list[Fraction]) -> TimingIndex:
    return TimingIndex({time: i for i, time in enumerate(times)}, dict(Counter(map(rounded_us, times))))


def unique_rounded_key(time: Fraction, times: list[Fraction]) -> bool:
    key = rounded_us(time)
    return sum(rounded_us(candidate) == key for candidate in times) == 1


def decoded_neighbor_flags(seed: Fraction, target: Fraction, index: TimingIndex) -> tuple[bool | None, bool]:
    first, second = index.positions.get(seed), index.positions.get(target)
    adjacent = None if first is None or second is None else second == first + 1
    unique = all(index.rounded_counts.get(rounded_us(time), 0) == 1 for time in (seed, target))
    return adjacent, unique


def raster_size(frame: dict) -> tuple[int, int]:
    return integer(frame["width"], 1, 4096), integer(frame["height"], 1, 4096)


def frame_time(frame: dict, index: int, scale: Fraction) -> Fraction:
    require(integer(frame["stream_index"], 0, 2**31 - 1) == index, "Mixed reference streams")
    # Do not substitute best_effort_timestamp, DTS or nominal frame rate.
    pts = integer(frame["pts"], 0, MAX_INT64) * scale
    integer(rounded_us(pts), 0, MAX_INT64)
    return pts


def reviewed_times(report: dict, start: int, end: int) -> list[Fraction]:
    points = report["acceptedPoints"]
    require(isinstance(points, list) and 0 <= len(points) <= MAX_REVIEWED,
            "Reviewed point count out of bounds")
    times = [native_time(point) for point in points]
    keys = [rounded_us(t) for t in times]
    require(all(start <= key <= end for key in keys), "Reviewed PTS outside window")
    require(all(a < b for a, b in zip(keys, keys[1:])), "Unordered/duplicate reviewed keys")
    return times


def window_bounds(report: dict) -> tuple[int, int]:
    window = report["window"]
    start = integer(window["startUs"], 0, MAX_INT64)
    end = integer(window["endUs"], 0, MAX_INT64)
    require(start < end, "Invalid review window")
    return start, end


def phase_interval(observation: Fraction, reference_us: list[Fraction]) -> tuple[Fraction, Fraction] | None:
    # Only a unique possible correspondence may contribute an interval.
    start = bisect_right(reference_us, observation - 1)
    stop = bisect_left(reference_us, observation + 1)
    if stop - start != 1:
        return None
    offset = observation - reference_us[start]
    return max(Fraction(0), offset), min(Fraction(1), offset + 1)


def microsecond_phase_hypothesis(observed: list[Fraction], decoded: list[Fraction]) -> dict:
    observations = sorted({time * 1000000 for time in observed})
    if any(time.denominator != 1 for time in observations):
        return {"status": "notApplicableNonIntegralMicroseconds"}
    reference_us = [time * 1000000 for time in decoded]
    intervals = [phase_interval(time, reference_us) for time in observations]
    resolved = [interval for interval in intervals if interval is not None]
    result = {"uniqueObservationCount": len(observations),
              "uniquelyMatchedCount": len(resolved)}
    if not observations or len(resolved) != len(observations):
        return {**result, "status": "unresolvedCorrespondence"}
    return {**result, **shared_phase_interval(resolved)}


def shared_phase_interval(intervals: list[tuple[Fraction, Fraction]]) -> dict:
    lower = max(interval[0] for interval in intervals)
    upper = min(interval[1] for interval in intervals)
    if lower >= upper:
        return {"status": "incompatibleSharedPhase"}
    return {"status": "compatibleSharedPhase",
            "phaseLowerInclusive": str(lower), "phaseUpperExclusive": str(upper)}


def check_timing(report: dict, reference: dict) -> dict:
    trajectory = recorded_rate(report)
    evidence = compatible_geometry_evidence(report)
    start, end = window_bounds(report)
    decoded = decoded_times(reference)
    reviewed = reviewed_times(report, start, end)
    calibration = native_time(report["calibration"])
    window = [t for t in decoded if start <= rounded_us(t) <= end]
    candidate_count = reported_candidates(trajectory, len(reviewed))
    result = compare_window(calibration, decoded, reviewed, window, candidate_count)
    phase = microsecond_phase_hypothesis([calibration, *reviewed], decoded)
    return {**result, "previewGeometryEvidence": evidence,
            "microsecondPhaseHypothesis": phase}


def compare_window(calibration: Fraction, decoded: list[Fraction], reviewed: list[Fraction],
                   window: list[Fraction], candidate_count: int | None) -> dict:
    unique_keys = len({rounded_us(t) for t in window}) == len(window)
    return summarize(calibration in set(decoded), unique_rounded_key(calibration, decoded),
                     set(reviewed) - set(decoded), set(window) - set(reviewed),
                     unique_keys, len(window), len(reviewed), candidate_count)


def reported_candidates(trajectory: dict, reviewed_count: int) -> int | None:
    quality = trajectory["quality"]
    if quality is None:
        return None
    require(integer(quality["acceptedCount"], 0, MAX_REVIEWED) == reviewed_count,
            "Report accepted count disagrees")
    return integer(quality["candidateCount"], 0, MAX_FRAMES)


def summarize(calibration_found: bool, calibration_key_unique: bool, missing: set[Fraction], unreviewed: set[Fraction],
              unique_keys: bool, decoded_count: int, reviewed_count: int,
              candidate_count: int | None) -> dict:
    candidate_match = None if candidate_count is None else candidate_count == decoded_count
    contradictory = not calibration_found or bool(missing) or candidate_match is False
    status = "disagreement" if contradictory else "partialReferenceAgreement"
    if not contradictory and not unreviewed and unique_keys and calibration_key_unique and decoded_count > 0:
        status = "completeReferenceAgreement"
    return {"status": status, "calibrationPtsInReference": calibration_found,
            "calibrationReferenceKeyUnique": calibration_key_unique,
            "reviewedCount": reviewed_count, "decodedWindowCount": decoded_count,
            "reviewedPtsMissingFromReference": len(missing), "unreviewedReferencePts": len(unreviewed),
            "referenceWindowKeysUnique": unique_keys, "reportedCandidateCount": candidate_count,
            "candidateCountMatchesDecodedWindow": candidate_match, "physicalValidation": False}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("ffprobe_json", type=Path)
    args = parser.parse_args()
    try:
        result = check_timing(load_report(args.report), load_reference(args.ffprobe_json))
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError, RecursionError) as error:
        parser.exit(1, f"Invalid timing evidence: {error}\n")
    print(json.dumps(result, allow_nan=False))
    return 0 if result["status"] == "completeReferenceAgreement" else 2


if __name__ == "__main__":
    raise SystemExit(main())
