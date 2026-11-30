"""Audit explicit Kokanee targets without relabelling generic trout or caught fish."""

from __future__ import annotations

from collections import Counter

TARGET_ALIASES = frozenset({"Kokanee"})


def audit_cached(rows):
    """Describe already prepared WDFW party interviews; no group activation occurs."""
    source_keys = [(r["source_id"], r["unit_key"]) for r in rows]
    if len(source_keys) != len(set(source_keys)):
        raise ValueError("Repeated canonical source interview")
    selected = [r for r in rows if r["context"].get("source_target_species") in TARGET_ALIASES]
    usable = [r for r in selected if r["rate_ready"]]
    method_counts = Counter()
    gear_counts = Counter()
    for row in selected:
        for gear in row["context"].get("gear_records", []):
            method_counts[gear.get("angling_method") or "not_reported"] += 1
            gear_counts[gear.get("angling_gear") or "not_reported"] += 1
    return {
        "format": "fishtactix.kokanee-cached-target-audit/v1",
        "cached_party_interviews": len(rows),
        "cached_existing_count_exposure_party_interviews": sum(r["rate_ready"] for r in rows),
        "explicit_kokanee_target_interviews": len(selected),
        "explicit_kokanee_existing_count_exposure_interviews": len(usable),
        "unique_explicit_kokanee_party_interview_keys": len({r["unit_key"] for r in selected}),
        "targeted_complete_view_whole_party_zero_interviews": sum(
            r["outcomes"].get("source-assemblage:all_reported_fish", {}).get("count") == 0
            for r in usable
        ),
        "kokanee_catch_detail_interviews_without_explicit_target": sum(
            "source-label:Kokanee" in r["outcomes"]
            and r["context"].get("source_target_species") not in TARGET_ALIASES
            for r in rows
        ),
        "selected_method_detail_rows": dict(method_counts),
        "selected_gear_detail_rows": dict(gear_counts),
        "selected_local_date_range": (
            [
                min(r["local_date"] for r in selected if r["local_date"]),
                max(r["local_date"] for r in selected if r["local_date"]),
            ]
            if any(r["local_date"] for r in selected)
            else None
        ),
        "units": "One source interview is a party record, not one fish or one angler. "
        "Interview identity is not proof of independent waterbody/day exposure.",
        "target_rule": "Only the exact reviewed Kokanee declaration; Trout, Salmon, "
        "Oncorhynchus nerka alone, lake presence and caught-species rows are insufficient.",
        "profile_scope": "Landlocked lake feeding-phase typical zooplanktivory; "
        "spawning and anadromous sockeye require separate life-form/response context.",
        "quota_added": 0,
    }
