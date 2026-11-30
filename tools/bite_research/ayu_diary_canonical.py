"""Typed, source-conditional adapter for pinned personal annual Ayu diaries."""

from __future__ import annotations

import copy
import hashlib
import json
from collections import Counter
from pathlib import Path

from .ayu_diary_admissibility import audit_rows, classify
from .ayu_personal_annual import load_rollout
from .ayu_personal_diary import load_pilot

SOURCE = "ayu_personal_annual_diary"
PROTOCOL = "source_reported_personal_quantity_per_reported_elapsed"
REVIEW = Path(__file__).with_suffix(".json")
TAXON = "Plecoglossus altivelis"


def verify_file(base, asset):
    path = Path(asset["path"])
    if path.is_absolute() or ".." in path.parts:
        raise ValueError("Unsafe pinned asset path")
    payload = (Path(base) / path).read_bytes()
    if hashlib.sha256(payload).hexdigest() != asset["sha256"]:
        raise ValueError("Pinned asset SHA changed")
    if "bytes" in asset and len(payload) != asset["bytes"]:
        raise ValueError("Pinned asset size changed")
    return payload


def river_context(row, fishing=True):
    """Require the river column and a river label, not the host's country."""
    if not fishing:
        return False
    label = row.get("source_waterbody_label")
    if label:
        return "川" in label and not any(x in label for x in ("湖", "海", "池"))
    segments = row.get("segments", [])
    return bool(segments) and all(river_context(r) for r in segments)


def convert(row, factory, *, source_asset_sha256, bio_review_sha256):
    mask = classify(row)
    fishing = mask["fishing_outing"]
    ready = mask["personal_reported_catch_elapsed"]
    kind = (
        "angling_session" if ready else "angling_report" if fishing else "non_fishing_diary_entry"
    )
    windows = row.get("reported_clock_windows", [])
    elapsed = row.get("source_declared_duration_seconds")
    if len(windows) == 1:
        elapsed = windows[0]["reported_window_seconds"]
    elif not ready:
        elapsed = None
    if ready and (type(elapsed) not in (int, float) or elapsed <= 0):
        raise ValueError("Qualified source exposure missing or nonpositive")
    river = river_context(row, fishing)
    flags = [
        "published_personal_archive_selection_bias",
        "repeated_author_cluster",
        "product_reuse_not_authorized",
        "reported_quantity_basis_not_verified_natural_catch",
        "active_rod_time_unknown",
        "decoy_and_inventory_adjustments_unknown",
    ]
    if row.get("competition_context"):
        flags.append("competition_scores_separate_endpoint")
    if row.get("segments"):
        flags.append("multiple_stages_not_independent_sessions")
    if row.get("calendar_conflict"):
        flags.append("source_calendar_conflict_weather_ineligible")
    if not fishing:
        flags.append("explicit_non_fishing_article")
    if fishing and row.get("local_date") and not mask["may_october"]:
        flags.append("outside_main_archive_season_spawning_stage_unknown")
    context = {
        **copy.deepcopy(row["context"]),
        "source_asset_sha256": source_asset_sha256,
        "source_ordinal": row["source_ordinal"],
        "source_common_target_label": row.get("source_common_target_label") if fishing else None,
        "source_waterbody_label": row.get("source_waterbody_label"),
        "source_unit_grain": "one_personal_author_day_not_fish_or_round",
        "source_archive_country_is_not_fishing_country": True,
        "actor_scope": "personal" if fishing else "not_applicable",
        "actor_scope_basis": row.get("actor_scope_basis"),
        "reported_clock_windows": copy.deepcopy(windows),
        "reported_elapsed_seconds": elapsed if ready else None,
        "rate_ready_protocol": PROTOCOL if ready else None,
        "declared_closure_basis": "annual_outing_row_quantity_aligned_with_one_declared_whole_window_or_duration"
        if ready
        else None,
        "closure_is": "source_reported_outing_window_not_verified_complete_natural_trip",
        "active_rod_seconds": None,
        "source_reported_quantity": row.get("source_reported_quantity") if fishing else None,
        "source_quantity_text": row.get("source_quantity_text") if fishing else None,
        "source_printed_zero": bool(fishing and row.get("source_printed_zero")),
        "whole_natural_zero_confirmed": False,
        "quantity_basis": "source_reported",
        "decoy_inclusion": "unknown",
        "inventory_adjustments": "unknown",
        "source_timing_text": row.get("source_timing_text", row.get("source_duration_text")),
        "reported_session_segments": copy.deepcopy(row.get("segments", [])),
        "source_reported_weather": row.get("reported_weather"),
        "source_reported_size_range": row.get("reported_size", row.get("reported_size_range")),
        "source_reported_water_level": row.get("reported_water_level"),
        "calendar_conflict": row.get("calendar_conflict"),
        "weather_date_eligible": fishing
        and bool(row.get("local_date"))
        and not row.get("calendar_conflict", False)
        and not bool(row.get("segments")),
        "river_growth_phase_typical_profile_applicable": river,
        "primary_profile_applicability": {
            "scientific_name": TAXON,
            "group": "herbivores",
            "basis": "source_annual_river_column_and_river_label; angling_sized_Ayu_typical_post_recruitment_attached_algae",
            "evidence_review_sha256": bio_review_sha256,
            "individual_diet_measured": False,
            "exclusive_diet_claim": False,
            "stage": "typical_angling_river_growth_context; individual_age_and_spawning_status_unknown",
            "capture_endpoint": "reported_capture_response; tomozuri_may_be_territorial_not_bait_ingestion",
        }
        if river
        else None,
        "country": None,
        "coordinates": None,
        "timezone": None,
        "water_temperature": None,
        "depth": None,
        "product_export_enabled": False,
        "source_admissibility": copy.deepcopy(mask),
    }
    outcomes = {}
    if fishing:
        outcomes["reported_catches"] = {
            "source_common_label": "アユ",
            "reported_total_count": row.get("source_reported_quantity"),
            "count_basis": "competition_score"
            if row.get("competition_context")
            else "source_reported",
            "landed_natural_count": None,
            "zero_basis": "printed_source_quantity_zero"
            if row.get("source_printed_zero")
            else None,
        }
    return factory(
        SOURCE,
        row["unit_key"],
        kind,
        "Unresolved",
        "source_label_sha256:" + hashlib.sha256(row["source_waterbody_label"].encode()).hexdigest()
        if row.get("source_waterbody_label")
        else None,
        country=None,
        local_date=row.get("local_date"),
        target_taxa=[TAXON] if fishing else [],
        target_group_override="herbivores" if river else None,
        outcomes=outcomes,
        effort=elapsed if ready else None,
        effort_unit="source_reported_elapsed_seconds" if ready else None,
        rate_ready=ready,
        flags=sorted(flags),
        context=context,
    )


def load_batch(root, factory, *, data_root=None, review_path=None):
    """Verify every source/metadata pin before any factory call; no HTTP."""
    root = Path(root)
    data_root = Path(data_root) if data_root is not None else root / "research-data"
    review = json.loads(Path(review_path or REVIEW).read_text())
    for asset in review["metadata_pins"]:
        verify_file(root, asset)
    for asset in review["source_assets"] + review["biology_assets"]:
        verify_file(data_root, asset)
    assets = review["source_assets"]
    if len(assets) != 31 or len({a["sha256"] for a in assets}) != 31:
        raise ValueError("Duplicate or incomplete source inventory")
    rollout, _, _ = load_rollout(
        data_root / "ayu-personal-annual-rollout-20261130",
        root / "tools/bite_research/ayu_personal_annual.json",
    )
    pilot, _ = load_pilot(
        data_root / "ayu-personal-diary-pilot-20261130",
        root / "tools/bite_research/ayu_personal_diary.json",
    )
    originals = rollout + pilot
    audit = audit_rows(originals)
    if audit["counts"] != review["expected_admissibility_counts"]:
        raise ValueError("Admissibility snapshot changed")
    annual2024 = next(a for a in assets if a["path"].endswith("/annual2024.html"))["sha256"]
    bio_sha = next(
        a["sha256"]
        for a in review["metadata_pins"]
        if a["path"].endswith("japan_target_applicability_review.json")
    )
    rows = [
        convert(
            r,
            factory,
            source_asset_sha256=r["context"].get("source_asset_sha256", annual2024),
            bio_review_sha256=bio_sha,
        )
        for r in originals
    ]
    audit.update(
        typed_kinds=dict(Counter(r["kind"] for r in rows)),
        rate_ready_protocol=PROTOCOL,
        rate_ready_units=sum(r["rate_ready"] for r in rows),
        river_typical_herb_context=sum(bool(r["target_group_override"]) for r in rows),
        rate_ready_river_typical_herb_context=sum(
            r["rate_ready"] and r["target_group_override"] == "herbivores" for r in rows
        ),
        used_source_assets=31,
        new_download_bytes=0,
        quota_claimed=0,
    )
    inventory = [
        {
            **a,
            "source": SOURCE,
            "license": "copyright-research-quarantine",
            "attribution": "Ayunodendou personal annual diary,2000–2026; published outing rows, not a probability sample.",
            "product_export_enabled": False,
            "reused_existing_asset": True,
        }
        for a in assets
    ]
    return rows, audit, inventory
