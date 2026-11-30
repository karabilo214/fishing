"""Read-only aggregate corpus checks against a stable database and audit snapshot."""

from __future__ import annotations

import hashlib
import json
import math
import sqlite3
from collections import Counter, defaultdict
from pathlib import Path


def sha256(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def inspect_rows(rows, inventory):
    counts = defaultdict(Counter)
    party = defaultdict(set)
    visit = defaultdict(set)
    flags_by_source = defaultdict(Counter)
    kinds = Counter()
    for row in rows:
        source = row["source_id"]
        stat = counts[source]
        stat["units"] += 1
        kinds[row["kind"]] += 1
        flags = set(row.get("flags", []))
        flags_by_source[source].update(flags)
        ready = bool(row.get("rate_ready"))
        context = row.get("context", {})
        stat["rate_ready"] += ready
        if row.get("target_taxa") or row.get("target_group_override"):
            stat["explicit_target_assigned"] += 1
        if ready:
            effort = row.get("effort")
            if not isinstance(effort, (int, float)) or not math.isfinite(effort) or effort <= 0:
                stat["rate_ready_without_positive_finite_effort"] += 1
            if not row.get("local_date"):
                stat["rate_ready_without_local_date"] += 1
            if not context.get("reference_location"):
                stat["rate_ready_without_reference_location"] += 1
            if any(
                "licen" in flag or "quarantin" in flag or "export_requires" in flag
                for flag in flags
            ):
                stat["rate_ready_with_rights_review_flag"] += 1
            if context.get("party_cluster_hash"):
                stat["rate_ready_with_party_cluster"] += 1
                party[source].add(context["party_cluster_hash"])
            if source == "noaa_mrip2024" and not context.get("party_cluster_hash"):
                stat["noaa_rate_ready_missing_party_cluster"] += 1
        if source == "wdfw_inland" and ready:
            for flag in (
                "previously_interviewed_same_day",
                "catch_interview_date_or_waterbody_conflict",
                "repeat_interview_status_unreported",
            ):
                if flag in flags:
                    stat["rate_ready:" + flag] += 1
        if source == "noaa_mrip2024" and row.get("target_taxa"):
            stat["assigned_targets_without_source_target_codes"] += not bool(
                context.get("source_target_codes")
            )
        masks = context.get("research_masks", {})
        if masks.get("zero_candidate_unverified"):
            stat["unverified_zero_candidate"] += 1
            stat["unverified_zero_candidate_rate_ready"] += ready
        outcomes = row.get("outcomes", {})
        count_values = [
            value["count"]
            for value in outcomes.values()
            if isinstance(value, dict) and isinstance(value.get("count"), (int, float))
        ]
        if count_values and all(value == 0 for value in count_values):
            stat["all_present_numeric_count_fields_zero"] += 1
            stat["all_present_numeric_count_fields_zero_rate_ready"] += ready
        if any(key.startswith("source-assemblage:") for key in outcomes) and len(outcomes) > 1:
            stat["assemblage_total_and_component_outcomes_coexist"] += 1
            stat["assemblage_total_and_component_outcomes_coexist_rate_ready"] += ready
        if "local_date_meaning" in context:
            stat["explicit_date_meaning_context"] += 1
        if "source_midnight_timestamp_not_capture_clock" in flags:
            stat["midnight_not_capture_clock"] += 1
        if "catch_table_absent_not_verified_zero" in flags:
            stat["absent_catch_not_zero"] += 1
        if source == "fishing_kyiv_archive_pilot" and context.get("source_post_key"):
            visit[source].add(context["source_post_key"])
    asset_groups = defaultdict(list)
    for asset in inventory:
        asset_groups[asset.get("sha256")].append(asset)
    repeated = []
    for digest, assets in asset_groups.items():
        if digest and len(assets) > 1:
            repeated.append(
                {
                    "sha256": digest,
                    "inventory_entries": len(assets),
                    "sources": sorted({asset.get("source", "unspecified") for asset in assets}),
                    "paths": sorted({asset.get("path", "unspecified") for asset in assets}),
                }
            )
    return {
        "units": sum(kinds.values()),
        "units_by_kind": dict(kinds),
        "sources": {key: dict(value) for key, value in sorted(counts.items())},
        "source_flags": {key: dict(value) for key, value in sorted(flags_by_source.items())},
        "ready_party_clusters": {key: len(value) for key, value in party.items()},
        "reviewed_forum_distinct_post_keys": {key: len(value) for key, value in visit.items()},
        "inventory_entries": len(inventory),
        "unique_inventory_sha256": len(asset_groups),
        "repeated_inventory_sha256": repeated,
        "limitations": [
            "Zero checks inspect present numeric count fields only; they do not prove a complete zero trip.",
            "Repeated content hashes identify duplicate inventory assets, not duplicate trips by themselves.",
            "No equal-value or fuzzy catch deduplication is performed.",
            "Rights flags and rate_ready are separate dimensions; source quota eligibility needs its own policy.",
        ],
    }


def audit_snapshot(root):
    root = Path(root)
    paths = {"database": root / "corpus.sqlite", "audit": root / "audit.json"}
    before = {key: sha256(path) for key, path in paths.items()}
    audit = json.loads(paths["audit"].read_text())
    connection = sqlite3.connect(f"file:{paths['database'].resolve()}?mode=ro", uri=True)
    try:
        connection.execute("BEGIN")
        inventory = json.loads(
            connection.execute("SELECT payload FROM metadata WHERE key='inventory'").fetchone()[0]
        )
        rows = (json.loads(row[0]) for row in connection.execute("SELECT payload FROM units"))
        result = inspect_rows(rows, inventory)
    finally:
        connection.close()
    after = {key: sha256(path) for key, path in paths.items()}
    if before != after:
        raise ValueError("Corpus snapshot changed during audit; rerun against stable inputs")
    result["snapshot_sha256"] = before
    result["existing_audit_agreement"] = {
        "units_by_kind": result["units_by_kind"] == audit["units_by_kind"],
        "source_units": all(
            result["sources"][source]["units"] == values["units"]
            for source, values in audit["sources"].items()
        ),
        "source_assets": result["inventory_entries"] == audit["source_assets"],
    }
    result["existing_groups"] = audit["groups"]
    return result
