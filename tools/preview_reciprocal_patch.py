"""Independent bounded replay of the draft preview tracker pixel arithmetic.

Callers must verify frame identity, geometry and native time separately.
A reproduced match is appearance evidence, not object identity or accuracy.
"""
from __future__ import annotations

import math
from typing import NamedTuple

from verify_preview_scene_pixels import Raster

RADIUS = 4
SEARCH = 24
COUNT = 81
MIN_VARIANCE = 16 * COUNT**2


class Peak(NamedTuple):
    x: int
    y: int
    score: float


class Match(NamedTuple):
    peak: Peak
    margin: float


class Reciprocal(NamedTuple):
    forward: Match
    reverse: Match
    residual: float


def fits(frame: Raster, x: int, y: int) -> bool:
    return RADIUS <= x < frame.width - RADIUS and RADIUS <= y < frame.height - RADIUS


def patch(frame: Raster, x: int, y: int) -> tuple[int, ...]:
    return tuple(frame.pixels[row * frame.width + col]
                 for row in range(y - RADIUS, y + RADIUS + 1)
                 for col in range(x - RADIUS, x + RADIUS + 1))


def variance(values: tuple[int, ...]) -> int:
    return COUNT * sum(v*v for v in values) - sum(values)**2


def correlation(seed: tuple[int, ...], candidate: tuple[int, ...]) -> float | None:
    a, b = variance(seed), variance(candidate)
    if min(a, b) < MIN_VARIANCE:
        return None
    dot = sum(x*y for x, y in zip(seed, candidate))
    score = (COUNT * dot - sum(seed)*sum(candidate)) / math.sqrt(a*b)
    return max(-1.0, min(1.0, score))


def peaks(seed: tuple[int, ...], frame: Raster, x: int, y: int) -> list[Peak]:
    result = []
    for row in range(y - SEARCH, y + SEARCH + 1):
        for col in range(x - SEARCH, x + SEARCH + 1):
            if not fits(frame, col, row):
                continue
            score = correlation(seed, patch(frame, col, row))
            if score is not None:
                result.append(Peak(col, row, score))
    return result


def boundary(peak: Peak, frame: Raster, x: int, y: int) -> bool:
    return (max(abs(peak.x-x), abs(peak.y-y)) == SEARCH or
            peak.x in (RADIUS, frame.width-RADIUS-1) or
            peak.y in (RADIUS, frame.height-RADIUS-1))


def decide(best: Peak, candidates: list[Peak]) -> Match | None:
    alternatives = [p.score for p in candidates
                    if max(abs(p.x-best.x), abs(p.y-best.y)) > 2]
    if not alternatives:
        return None
    margin = best.score - max(alternatives)
    return Match(best, margin) if margin >= 0.08 else None


def match(seed: tuple[int, ...], frame: Raster, x: int, y: int) -> Match | None:
    if variance(seed) < MIN_VARIANCE:
        return None
    candidates = peaks(seed, frame, x, y)
    if not candidates:
        return None
    best = max(candidates, key=lambda p: p.score)
    if best.score < 0.85 or boundary(best, frame, x, y):
        return None
    return decide(best, candidates)


def replay(previous: Raster, target: Raster, x: int, y: int) -> Reciprocal | None:
    if previous[:2] != target[:2] or not fits(previous, x, y):
        return None
    forward = match(patch(previous, x, y), target, x, y)
    if forward is None:
        return None
    tx, ty = forward.peak.x, forward.peak.y
    reverse = match(patch(target, tx, ty), previous, tx, ty)
    if reverse is None:
        return None
    residual = math.hypot(reverse.peak.x-x, reverse.peak.y-y)
    return Reciprocal(forward, reverse, residual) if residual <= 2 else None
