"""Audit source-supported IFCA masks without inventing party denominators or zeros."""

from __future__ import annotations

import json
from collections import Counter, defaultdict
from pathlib import Path

from .cefas_creel import identity, number, text


def prepare(interviews, catches):
    """Return privacy-safe interview masks, not independent or quota-ready sessions."""
    linked = defaultdict(list)
    keys = Counter()
    ids = [text(row["fldInterviewID"]) for row in interviews]
    if None in ids or len(ids) != len(set(ids)):
        raise ValueError("Missing or duplicate IFCA interview key")
    id_set = set(ids)
    for row in catches:
        key = text(row["fldInterviewID"])
        if key not in id_set:
            raise ValueError("Orphan IFCA catch")
        linked[key].append(row)
        keys[(key, text(row["fldOriginalCatchID"]))] += 1
    result = []
    for row, key in zip(interviews, ids, strict=True):
        entries = linked[key]
        counts = [number(c["fldNumberOfFish"]) for c in entries]
        valid_counts = bool(entries) and all(
            n is not None and n > 0 and n.is_integer() for n in counts
        )
        conflict = any(keys[(key, text(c["fldOriginalCatchID"]))] > 1 for c in entries)
        completed = row["fldInterviewStatus"] == "Completed"
        rod = text(row["fldFishingMethod"]) in {"1", "2", "3"}
        hours = number(row["fldHoursFished"])
        remaining = number(row["fldHoursStillToFish"])
        positive_elapsed = hours is not None and hours > 0
        flags = (text(row["fldObservedCatch"]), text(row["fldUnObservedCatch"]))
        claims_catch = "1" in flags
        flags_false = flags == ("0", "0")
        masks = {
            "completed_interview": completed,
            "rod_angling": rod,
            "positive_elapsed_hours_recorded": positive_elapsed,
            "source_number_of_anglers_equals_one": number(row["fldNumberOfAnglers"]) == 1,
            "remaining_hours_zero_recorded": remaining == 0,
            "remaining_hours_positive_recorded": remaining is not None and remaining > 0,
            "positive_catch_recorded": valid_counts,
            "repeated_catch_key": conflict,
            "catch_flag_without_rows": completed and claims_catch and not entries,
            "positive_rows_both_flags_false": completed and valid_counts and flags_false,
            "zero_candidate_unverified": completed and flags_false and not entries,
            "positive_elapsed_catch_candidate": (
                completed and rod and positive_elapsed and valid_counts and not conflict
            ),
            "explicit_singleton_positive_elapsed_catch_candidate": (
                completed
                and rod
                and positive_elapsed
                and valid_counts
                and not conflict
                and number(row["fldNumberOfAnglers"]) == 1
            ),
            "explicit_singleton_zero_candidate_unverified": (
                completed
                and rod
                and positive_elapsed
                and flags_false
                and not entries
                and number(row["fldNumberOfAnglers"]) == 1
            ),
        }
        result.append({"unit_key": identity(key), "masks": masks})
    audit = {
        "interviews": len(result),
        "masks": dict(Counter(k for row in result for k, active in row["masks"].items() if active)),
        "verified_zero_sessions": 0,
        "verified_individual_rate_sessions": 0,
        "quota_added": 0,
        "meaning": "Candidate masks retain observations; unresolved source units prohibit CPUE qualification.",
    }
    return result, audit


def audit_local(root: Path):
    """Verify pinned existing assets before analysis; do not fetch new cohorts."""
    import csv
    import io

    from .cefas_creel import CATALOGUE
    from .session_corpus import verify

    catalogue = json.loads(CATALOGUE.read_text())
    tables = {}
    for asset in catalogue["assets"]:
        data = (root / asset["path"]).read_bytes()
        verify(data, asset)
        if asset["path"] in {"interviews.csv", "catch.csv"}:
            tables[asset["path"]] = list(csv.DictReader(io.StringIO(data.decode("cp1252"))))
    return prepare(tables["interviews.csv"], tables["catch.csv"])
