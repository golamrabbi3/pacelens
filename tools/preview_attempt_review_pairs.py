"""Compare raw and first accepted human positions on the same labelled execution."""
from __future__ import annotations

import math
from collections import Counter
from typing import NamedTuple

from compare_preview_labels import summarize_squared
from preview_attempt_records import Attempt

GROUP_FIELDS = {
    "offeredProposalReview": "proposedError",
    "offeredAlternativeReview": "proposedError",
    "continuityVetoedRecovery": "vetoedMatchError",
}
CHANGES = ("improved", "unchanged", "worsened")


class ReviewPair(NamedTuple):
    group: str
    raw_squared: int | None
    review_squared: int | None


def pair_group(attempt: Attempt) -> str | None:
    saved = attempt.disposition
    if saved is None or saved.status != "accepted":
        return None
    if attempt.proposed is not None:
        return ("offeredProposalReview" if saved.kind == "proposalPoint"
                else "offeredAlternativeReview")
    if attempt.vetoed is not None:
        return "continuityVetoedRecovery"
    return None


def squared_error(sample: dict, field: str) -> int | None:
    error = sample[field]
    return None if error is None else error["squaredErrorCodedPixels"]


def review_pair(attempt: Attempt, sample: dict) -> ReviewPair | None:
    group = pair_group(attempt)
    if group is None:
        return None
    return ReviewPair(group, squared_error(sample, GROUP_FIELDS[group]),
                      squared_error(sample, "acceptedReviewError"))


def change(pair: ReviewPair) -> str:
    raw, saved = pair.raw_squared, pair.review_squared
    if raw is None or saved is None:
        return "notComparable"
    return "improved" if saved < raw else "worsened" if saved > raw else "unchanged"


def radial_change(pair: ReviewPair) -> float | None:
    if pair.raw_squared is None or pair.review_squared is None:
        return None
    return math.sqrt(pair.review_squared) - math.sqrt(pair.raw_squared)


def pair_payload(pair: ReviewPair | None) -> dict | None:
    if pair is None:
        return None
    return {"group": pair.group, "rawErrorField": GROUP_FIELDS[pair.group],
            "comparison": change(pair), "signedRadialErrorChangeCodedPixels": radial_change(pair)}


def paired_group_summary(pairs: list[ReviewPair]) -> dict:
    counts = Counter(map(change, pairs))
    compared = [(p.raw_squared, p.review_squared) for p in pairs
                if p.raw_squared is not None and p.review_squared is not None]
    raw = [raw for raw, _ in compared]
    reviewed = [saved for _, saved in compared]
    changes = [math.sqrt(saved) - math.sqrt(raw) for raw, saved in compared]
    return {"candidateCount": len(pairs), "comparedCount": len(compared),
            "notComparableCount": counts["notComparable"],
            "comparisonCounts": {key: counts[key] for key in CHANGES},
            "rawLocalization": summarize_squared(raw), "acceptedReviewLocalization": summarize_squared(reviewed),
            "meanSignedRadialErrorChangeCodedPixels": math.fsum(changes) / len(changes) if changes else None}


def paired_review_diagnostics(attempts: list[Attempt], samples: list[dict]) -> dict:
    pairs = [review_pair(attempt, sample) for attempt, sample in zip(attempts, samples)]
    for pair, sample in zip(pairs, samples):
        sample["pairedReview"] = pair_payload(pair)
    retained = [pair for pair in pairs if pair is not None]
    accepted = sum(a.disposition is not None and a.disposition.status == "accepted" for a in attempts)
    return {"acceptedReviewCount": accepted, "acceptedReviewWithRawMatchCount": len(retained),
            "acceptedReviewWithoutRawMatchCount": accepted - len(retained),
            "groups": {group: paired_group_summary([p for p in retained if p.group == group])
                       for group in GROUP_FIELDS}}
