"""Factory bridge for reviewed UKCP score observations; no automatic corpus merge."""

from __future__ import annotations

import hashlib
import json
import re
from collections import Counter
from decimal import Decimal
from pathlib import Path

from .uk_carp_cohort import load_ukcp_cohort

REVIEW = Path(__file__).with_name("uk_carp_bridge_review.json")


def venue_country(raw, row):
    """Use the matched event venue country, never company/footer address or domain."""
    if hashlib.sha256(raw).hexdigest() != row["source_binding"]["source_asset_sha256"]:
        raise ValueError("Country proof source SHA changed")
    matches = []
    for text in re.findall(
        r'<script[^>]*type="application/ld\+json"[^>]*>(.*?)</script>', raw.decode(), re.S | re.I
    ):
        try:
            value = json.loads(text)
        except json.JSONDecodeError:
            continue
        if not isinstance(value, dict) or value.get("@type") != "SportsEvent":
            continue
        if (
            value.get("url") != row["source_binding"]["source_url"]
            or [value.get("startDate"), value.get("endDate")] != row["exposure"]["calendar_dates"]
        ):
            continue
        location = value.get("location", {})
        if location.get("name") and location.get("address", {}).get("addressCountry") == "GB":
            matches.append(
                {
                    "country": "GB",
                    "source_url": value["url"],
                    "source_asset_sha256": row["source_binding"]["source_asset_sha256"],
                    "locator": "SportsEvent.location.address.addressCountry",
                    "source_venue_name": location["name"],
                    "spatial_role": "source_event_venue_country_only_not_angler_coordinates",
                }
            )
    return matches[0] if len(matches) == 1 else None


def reviewed_common_scope(row):
    target = row["target_scope"]
    eligibility = target["competition_eligibility"]
    return (
        target["taxon_candidate"] == "Cyprinus carpio"
        and target["typical_feeding_group_candidate"] == "mixed_feeders"
        and target["profile_status"] == "reviewed_typical_profile"
        and eligibility["source_rule"] == "UK Carp Promotions rule29"
        and set(eligibility["allowed_source_labels"])
        == {"Leather", "Common", "Mirror", "Ghost Carp"}
        and eligibility["explicit_source_exclusions"] == ["Koi"]
    )


def bridge_rows(canonical_rows, factory, *, country_proofs=None):
    """Preserve E=1event units and source score semantics in the caller's row factory."""
    country_proofs = country_proofs or {}
    output, seen = [], set()
    for row in canonical_rows:
        key = row["source_outcome_sha256"]
        if key in seen:
            raise ValueError("Repeated canonical source unit in bridge")
        seen.add(key)
        grain = row["actor_grain"]
        kinds = {
            "single_angler_event": ("angling_session", "source_reported_individual_event"),
            "pair_event": ("competition_team", "source_reported_pair_event"),
            "ambiguous_source_actor_event": ("competition_entry", None),
        }
        if grain not in kinds:
            raise ValueError("Unknown source actor grain")
        kind, effort_unit = kinds[grain]
        proof = country_proofs.get(row["canonical_event_sha256"])
        country = (
            "GB"
            if proof
            and proof.get("country") == "GB"
            and proof.get("source_url") == row["source_binding"]["source_url"]
            and proof.get("source_asset_sha256") == row["source_binding"]["source_asset_sha256"]
            and proof.get("spatial_role")
            == "source_event_venue_country_only_not_angler_coordinates"
            else None
        )
        common_scope = reviewed_common_scope(row)
        response = row["response"]
        flags = [
            "source_conditional_eligible_weight_per_completed_reported_event_format",
            "reported_event_exposure_not_actual_hours_or_rodtime",
            "zero_score_not_no_bites_or_all_fish",
            "historical_species_rule_version_uncertain",
            "private_factual_research_product_export_unresolved",
            "source_conditional_quota_pending_root_review",
        ]
        if not common_scope:
            flags.append("common_carp_target_scope_unresolved_no_group_override")
        if row["publication_selection"]["selected_leading_scores_only"]:
            flags.append("positive_only_partial_roster_not_zero_for_omitted_entries")
        if (
            row["target_scope"]["minimum_weight_consistency"]
            != "no_detected_total_score_threshold_conflict"
        ):
            flags.append("published_weight_conflicts_with_current_minimum_eligibility_threshold")
        if effort_unit is None:
            flags.append("ambiguous_actor_no_individual_or_pair_exposure_assigned")
        if country is None:
            flags.append("fishing_country_unresolved_no_venue_proof")
        context = {
            "source_url": row["source_binding"]["source_url"],
            "source_asset_sha256": row["source_binding"]["source_asset_sha256"],
            "source_locator": row["source_binding"]["locator"],
            "source_outcome_sha256": key,
            "outcome_format": "eligible_weight_score_per_one_completed_source_reported_event_format",
            "actor_grain": grain,
            "source_event_cluster_hash": row["canonical_event_sha256"],
            "source_actor_cluster_hash": row["reported_actor_cluster_id"],
            "validation_group_event_hash": row["split_constraints"]["event_cluster"],
            "validation_group_typed_reported_actor": row["split_constraints"][
                "typed_reported_actor_cluster"
            ],
            "pair_member_to_single_links": "unknown_not_inferred",
            "source_calendar_dates": row["exposure"]["calendar_dates"],
            "nominal_time_context": {
                "reported_format_hours": row["exposure"]["reported_format_hours"],
                "format_evidence": row["exposure"]["format_evidence"],
                "actual_start": None,
                "actual_end": None,
                "actual_elapsed_seconds": None,
                "net_active_rod_seconds": None,
            },
            "source_venue_country_proof": proof if country else None,
            "research_masks": dict(row["research_masks"]),
            "publication_selection": dict(row["publication_selection"]),
            "target_scope": row["target_scope"],
            "source_conflicts": list(row["source_conflicts"]),
            "unknown_covariates": dict(row["unknown_covariates"]),
            "source_revision_aliases": row["source_outcome_aliases"],
            "quota_activation": "pending_root_review_not_automatic",
        }
        record = factory(
            row["source_id"],
            key,
            kind,
            "Eurasia" if country else "Unresolved",
            None,
            country=country,
            local_date=None,
            target_taxa=["Cyprinus carpio"] if common_scope else [],
            target_group_override="mixed_feeders" if common_scope else None,
            effort=1 if effort_unit else None,
            effort_unit=effort_unit,
            rate_ready=False,
            outcomes={
                "eligible_competition_weight": {
                    "mass_kg": float(Decimal(response["mass_kg_exact_decimal"])),
                    "mass_kg_exact_decimal": response["mass_kg_exact_decimal"],
                    "source_pounds": response["source_pounds"],
                    "source_ounces": response["source_ounces"],
                    "count": None,
                    "explicit_zero_eligible_score": response["explicit_zero_eligible_score"],
                    "zero_semantics": response["zero_semantics"],
                    "retained_count": None,
                    "released_count": None,
                }
            },
            flags=sorted(flags),
            context=context,
        )
        output.append(record)
    return output, {
        "format": "fishtactix.ukcp-factory-bridge-audit/v1",
        "source_units": len(output),
        "kinds": dict(Counter(r["kind"] for r in output)),
        "effort_units": dict(Counter(r["effort_unit"] or "unknown" for r in output)),
        "country_GB_source_venue_proved": sum(r["country"] == "GB" for r in output),
        "country_unknown": sum(r["country"] is None for r in output),
        "typical_mixed_overrides_from_reviewed_UKCP_common_scope": sum(
            r["target_group_override"] == "mixed_feeders" for r in output
        ),
        "effort_seconds_or_actual_hours_inferred": False,
        "fish_counts_inferred_from_mass": 0,
        "rate_ready_rows": sum(r["rate_ready"] for r in output),
        "quota_added": 0,
        "main_merge_modified": False,
    }


def load_batch(data_root, root, factory, *, review=None):
    """Standalone factory(data_root,root,factory) bridge; never modify corpus/mainmerge."""
    data_root, root = Path(data_root), Path(root)
    review = review or json.loads(REVIEW.read_text())
    for pin in review["canonical_pins"]:
        if hashlib.sha256((root / pin["path"]).read_bytes()).hexdigest() != pin["sha256"]:
            raise ValueError("Canonical cohort producer/review changed before bridge")
    canonical, source_audit, inventory = load_ukcp_cohort(root, data_root)
    by_url = {a["url"]: a for a in inventory}
    proofs = {}
    for row in canonical:
        event = row["canonical_event_sha256"]
        if event not in proofs:
            asset = by_url[row["source_binding"]["source_url"]]
            raw = (data_root / asset["path"]).read_bytes()
            proofs[event] = venue_country(raw, row)
    rows, audit = bridge_rows(canonical, factory, country_proofs=proofs)
    if len(rows) != review["expected_source_units"]:
        raise ValueError("Bridge cohort source unit count changed")
    audit.update(
        source_audit=source_audit,
        source_venue_proof_events=sum(p is not None for p in proofs.values()),
        raw_assets_verified=len(inventory),
        raw_asset_bytes=sum(a["bytes"] for a in inventory),
    )
    return rows, audit, inventory
