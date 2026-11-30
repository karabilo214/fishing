"""Observed catch responses are distinct from directed-target fishing sessions."""

import copy
import hashlib
from collections import defaultdict

from tools.bite_research.everglades import SENTINELS, count, source_key


def response(group, normalized_record, reviewed_profiles):
    """Create a source-conditional lower-bound response; absent taxa never become zero."""
    if not group or len({source_key(r) for r in group}) != 1:
        raise ValueError("Expected one documented source interview key")
    expected = hashlib.sha256("|".join(source_key(group[0])).encode()).hexdigest()
    if (
        normalized_record.get("source_id") != "everglades2026"
        or normalized_record.get("unit_key") != expected
    ):
        raise ValueError("Normalized source interview identity mismatch")
    counts_valid = all(count(r["individualCount"]) is not None for r in group)
    labels = {r["scientificName_catch"] for r in group}
    explicit_no_fish = (
        labels == {"No fish caught"}
        and counts_valid
        and all(count(r["individualCount"]) == 0 for r in group)
    )
    non_fishing = "Did not fish" in labels
    guilds = defaultdict(lambda: {"harvested": 0, "released": 0, "unknown_disposition": 0})
    unmapped = set()
    for r in group:
        name = r["scientificName_catch"]
        n = count(r["individualCount"])
        if name in SENTINELS or n is None or n <= 0:
            continue
        profile = reviewed_profiles.get(name)
        if profile is None:
            unmapped.add(name)
            continue
        fate = (
            r["disposition"]
            if r["disposition"] in ("harvested", "released")
            else "unknown_disposition"
        )
        guilds[profile][fate] += n
    for item in guilds.values():
        item["reported_count_lower_bound"] = sum(item.values())
    prefs = sorted({r["scientificName_pref"] for r in group})
    return {
        "view": "observed_guild_response_not_directed_target",
        "source_id": "everglades2026",
        "source_unit_hash": expected,
        "source_preferences": prefs,
        "source_preference_unresolved": any(x in ("", "NA", "Unidentified species") for x in prefs),
        "directed_target_taxa": [],
        "directed_target_group": None,
        "positive_observed_guild_lower_bounds": dict(guilds),
        "unmapped_positive_taxa": sorted(unmapped),
        "source_all_fish_no_catch": explicit_no_fish,
        "non_fishing": non_fishing,
        "absent_guild_zero_imputation": False,
        "catch_frame_complete": False,
        "zero_frame": "Explicit all-fish-no-catch sentinel only; no inferred guild negatives from unreported taxa.",
        "reported_effort": normalized_record.get("effort"),
        "effort_unit": normalized_record.get("effort_unit"),
        "source_response_effort_usable": bool(
            normalized_record.get("rate_ready") and not non_fishing
        ),
        "source_taxon_identification_flagged": "Species distribution outside Florida or likelihood of catch is rare"
        in normalized_record.get("context", {}).get("source_quality_flags", []),
        "gear": None,
        "gear_status": "Unreported by source; no method inferred from caught taxa.",
        "local_date": normalized_record.get("local_date"),
        "source_context": copy.deepcopy(normalized_record.get("context", {})),
        "quota_eligible": False,
        "limitations": [
            "Boat/party survey key not verified individual angler history.",
            "Reported count and rounded boat-fishing hours; not person-hours.",
            "Partial taxon reporting means positive mapped counts are lower bounds, not complete guild totals.",
        ],
    }
