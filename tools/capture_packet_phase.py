"""Conditional compressed-packet summary comparison, not clock alignment.

For PTS in microseconds, sweep every distinct floor(PTS + phase) result
for 0 <= phase < 1. This assumes one shared phase and unchanged packet
order; neither assumption is established for the native extractor.
"""
from __future__ import annotations

from collections import defaultdict
from fractions import Fraction
from math import floor
from typing import Iterable, Iterator


def phase_events(values: list[Fraction], keys: list[int]) -> dict[Fraction, list[int]]:
    events: dict[Fraction, list[int]] = defaultdict(list)
    for index, (value, key) in enumerate(zip(values, keys)):
        remainder = value - key
        if remainder:
            events[1 - remainder].append(index)
    return events


def edge_count(keys: list[int], edges: Iterable[int]) -> int:
    return sum(keys[index] >= keys[index + 1] for index in edges)


def advance_phase(keys: list[int], changed: list[int], transitions: int) -> int:
    edges = {edge for index in changed for edge in (index - 1, index)
             if 0 <= edge < len(keys) - 1}
    before = edge_count(keys, edges)
    for index in changed:
        keys[index] += 1
    return transitions + edge_count(keys, edges) - before


def phase_summaries(times: list[Fraction]) -> Iterator[tuple[int, int, int]]:
    """Each yield covers one nonempty half-open phase interval, exactly."""
    values = [time * 1000000 for time in times]
    keys = list(map(floor, values))
    low = min(range(len(values)), key=values.__getitem__)
    high = max(range(len(values)), key=values.__getitem__)
    transitions = edge_count(keys, range(len(keys) - 1))
    yield keys[low], keys[high], transitions
    events = phase_events(values, keys)
    for phase in sorted(events):
        transitions = advance_phase(keys, events[phase], transitions)
        yield keys[low], keys[high], transitions


def packet_phase_hypothesis(reported: dict[str, int], times: list[Fraction]) -> dict[str, object] | None:
    if reported["sampleCount"] != len(times):
        return None
    expected = (reported["minimumPtsUs"], reported["maximumPtsUs"],
                reported["nonIncreasingTransitions"])
    tested = matching = 0
    for summary in phase_summaries(times):
        tested += 1
        matching += summary == expected
    return {"status": "compatible" if matching else "incompatible",
            "testedPhaseIntervals": tested, "matchingPhaseIntervals": matching,
            "model": "sharedFloorMicrosecondPhase", "extractorOrderAssumed": True,
            "extractorOrderEstablished": False, "sensorAlignmentEstablished": False}
