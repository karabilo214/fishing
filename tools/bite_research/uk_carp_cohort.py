"""Canonical read-only UKCP eligible-weight observations; no core merge or quotas."""

from __future__ import annotations

import copy
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from . import uk_carp_event_pilot, uk_carp_qualifiers_2026, uk_carp_singles_2026
from .japan_reports import plain
from .uk_carp_event_pilot import OUNCE_KG, POUND_KG

REVIEW = Path(__file__).with_name("uk_carp_cohort_review.json")


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def profile_sha(profile):
    return sha(json.dumps(profile, sort_keys=True, separators=(",", ":")).encode())


def rule_scope(document):
    """Interpret the actual UKCP rule29, never the broader BCAC rule."""
    text = plain(document)
    rule = re.search(r"\b29\.\s*(.*?)\s*30\.", text, re.S)
    if not rule:
        raise ValueError("UKCP eligible-fish rule29 not found")
    body = rule[1]
    required = "Only Leather, Common, Mirror and Ghost Carp over 5 lbs"
    if required not in body or "No Koi" not in body:
        raise ValueError("UKCP closed eligibility scope changed")
    if re.search(r"Grass|F1|Crucian", body, re.I):
        raise ValueError("Broader eligible fish require a separate taxonomy review")
    return {
        "source_rule": "UK Carp Promotions rule29",
        "allowed_source_labels": ["Leather", "Common", "Mirror", "Ghost Carp"],
        "explicit_source_exclusions": ["Koi"],
        "outside_closed_allowed_list_not_explicit_negative_phrases": [
            "Grass carp",
            "F1 carp",
            "Crucian carp",
        ],
        "minimum_weight_lb": 5,
        "minimum_weight_operator": "strictly_greater_than",
        "minimum_length_cm": None,
        "historical_event_version_binding": "uncertain",
    }


def canonicalize(source_rows, scope, profile, *, evidence_binding=None):
    """One source outcome stays one row; preserve incompatible actor/exposure grains."""
    if (
        profile["scientific_name"] != "Cyprinus carpio"
        or profile["status"] != "reviewed_typical_profile"
    ):
        raise ValueError("Reviewed common-carp typical profile required")
    output, seen, event_actor = [], set(), set()
    for original in source_rows:
        key = original["source_outcome_sha256"]
        if not re.fullmatch(r"[0-9a-f]{64}", key):
            raise ValueError("Canonical source outcome requires its original SHA256 identifier")
        if key in seen:
            raise ValueError("Duplicate source outcome across collection jobs")
        seen.add(key)
        outcome = original["outcome"]
        pounds, ounces = outcome["source_pounds"], outcome["source_ounces"]
        if type(pounds) is not int or type(ounces) is not int or pounds < 0 or not 0 <= ounces < 16:
            raise ValueError("Invalid original lb/oz units")
        mass = pounds * POUND_KG + ounces * OUNCE_KG
        if original["source_id"] != "uk_carp_promotions_pilot":
            raise ValueError("Unexpected provider; do not pool BCAC results")
        binding = original["source_binding"]
        url, event = binding["source_url"], original["source_event_id"]
        if "reported_pair_cluster_id" in original:
            grain, actor = "pair_event", original["reported_pair_cluster_id"]
            direct = original["exposure_protocol"]["event_specific_format_declaration"]
            full = original.get("usable_in_complete_published_roster_event_model", True)
            actor_known = True
        else:
            actor = original["reported_actor_cluster_id"]
            actor_known = original["actor_scope"] == "source_declared_single_angler"
            grain = "single_angler_event" if actor_known else "ambiguous_source_actor_event"
            direct = True
            full = (
                original["published_roster_scope"]
                == "published_rank_sequence_including_zero_scores"
            )
        if not re.fullmatch(r"[0-9a-f]{64}", actor) or not re.fullmatch(
            r"[0-9a-f]{64}", binding["source_asset_sha256"]
        ):
            raise ValueError("Source actor and raw provenance SHA256 required")
        canonical_event = sha(
            json.dumps(
                {
                    "url": url,
                    "dates": original["exposure_protocol"]["source_calendar_dates"],
                    "event_type": "pairs" if "reported_pair_cluster_id" in original else "singles",
                },
                sort_keys=True,
                separators=(",", ":"),
            ).encode()
        )
        typed_actor = grain + ":" + actor
        if (canonical_event, typed_actor) in event_actor:
            raise ValueError("The same source event/typed actor was imported twice")
        event_actor.add((canonical_event, typed_actor))
        if (
            original["exposure_protocol"]["actual_elapsed_seconds"] is not None
            or original["exposure_protocol"]["net_active_rod_seconds"] is not None
        ):
            raise ValueError("This reviewed cohort has no measured actual elapsed or rod-time")
        conflicts = original["source_conflicts"]
        below = 0 < mass <= 5 * POUND_KG
        output.append(
            {
                "source_id": "uk_carp_promotions_pilot",
                "source_outcome_sha256": key,
                "source_outcome_aliases": [key],
                "canonical_event_sha256": canonical_event,
                "source_event_id": event,
                "reported_actor_cluster_id": actor,
                "actor_grain": grain,
                "actor_identity_basis": "same_reported_source_label_not_verified_real_person",
                "response": {
                    "kind": "eligible_competition_weight_score",
                    "source_kind": outcome["kind"],
                    "source_pounds": pounds,
                    "source_ounces": ounces,
                    "mass_kg_exact_decimal": format(mass, "f"),
                    "source_unit_resolution": "integer_ounce_as_printed_not_measurement_accuracy_claim",
                    "fish_count": None,
                    "explicit_zero_eligible_score": mass == 0,
                    "zero_semantics": "no_eligible_scored_weight_not_no_bites_or_all_catches",
                    "retained_count": None,
                    "released_count": None,
                },
                "exposure": {
                    "E": 1,
                    "unit": grain,
                    "interpretation": "one_source_reported_actor_event_of_declared_format_not_actual_hours",
                    "reported_format_hours": 48,
                    "format_evidence": "event_body_declared48h"
                    if direct
                    else "current_general_nominal48h_qualifier_rule_host_timing_exception_unknown",
                    "actual_start": None,
                    "actual_end": None,
                    "actual_elapsed_seconds": None,
                    "net_active_rod_seconds": None,
                    "calendar_dates": original["exposure_protocol"]["source_calendar_dates"],
                },
                "closure": {
                    "source_completed_event_supported": True,
                    "basis": "dated_completed_history_and_published_ranked_results",
                    "stale_EventScheduled_warning_preserved": True,
                },
                "publication_selection": {
                    "complete_published_rank_sequence": full,
                    "initial_entrant_census_independently_verified": False,
                    "selected_leading_scores_only": not full,
                    "advertised_capacity_not_entrant_count": True,
                },
                "target_scope": {
                    "taxon_candidate": "Cyprinus carpio",
                    "basis": "current_UKCP_closed_allowed_varieties_and_primary_common_carp_variety_references",
                    "individual_genetic_or_stomach_measurement_required": False,
                    "individual_caught_taxon_observed": False,
                    "typical_feeding_group_candidate": profile["group"],
                    "profile_status": profile["status"],
                    "profile_scope": profile["scope"],
                    "profile_source": profile["source"],
                    "rule_version_binding_uncertain": True,
                    "competition_eligibility": copy.deepcopy(scope),
                    "minimum_weight_consistency": "source_score_below_current_minimum_one_fish_threshold"
                    if below
                    else "no_detected_total_score_threshold_conflict",
                    "observed_diet": None,
                },
                "research_masks": {
                    "published_numeric_weight": True,
                    "unambiguous_actor_event": actor_known,
                    "completed_reported_event_format_weight": actor_known,
                    "complete_published_unambiguous_roster_view": full and actor_known,
                    "direct_event_declared48h_unambiguous": direct and actor_known,
                    "nominal_general48h_unambiguous": not direct and actor_known,
                    "actual_hour_rate_supported": False,
                    "unconditional_trip_or_bite_probability_supported": False,
                },
                "unknown_covariates": {
                    "oxygen": None,
                    "point_depth": None,
                    "vegetation": None,
                    "food_base": None,
                },
                "source_conflicts": list(conflicts),
                "source_binding": dict(binding),
                "review_evidence_binding": evidence_binding,
                "split_constraints": {
                    "event_cluster": canonical_event,
                    "typed_reported_actor_cluster": typed_actor,
                    "pair_member_to_single_actor_links": "unknown_not_inferred",
                    "independent_environmental_replicate": False,
                },
                "rights": "private_factual_research_product_export_permission_unresolved",
                "quota_added": 0,
            }
        )
    audit = {
        "format": "fishtactix.ukcp-canonical-cohort-audit/v1",
        "source_records": len(output),
        "provider_count": 1 if output else 0,
        "event_clusters": len({r["canonical_event_sha256"] for r in output}),
        "actor_grains": dict(Counter(r["actor_grain"] for r in output)),
        "positive_weight_scores": sum(
            not r["response"]["explicit_zero_eligible_score"] for r in output
        ),
        "explicit_zero_eligible_scores": sum(
            r["response"]["explicit_zero_eligible_score"] for r in output
        ),
        "complete_published_unambiguous_roster_rows": sum(
            r["research_masks"]["complete_published_unambiguous_roster_view"] for r in output
        ),
        "partial_leading_score_rows": sum(
            r["publication_selection"]["selected_leading_scores_only"] for r in output
        ),
        "direct_declared48h_unambiguous_rows": sum(
            r["research_masks"]["direct_event_declared48h_unambiguous"] for r in output
        ),
        "general_nominal48h_unambiguous_rows": sum(
            r["research_masks"]["nominal_general48h_unambiguous"] for r in output
        ),
        "current_threshold_conflict_rows": sum(
            r["target_scope"]["minimum_weight_consistency"]
            != "no_detected_total_score_threshold_conflict"
            for r in output
        ),
        "typical_group_candidates": dict(
            Counter(r["target_scope"]["typical_feeding_group_candidate"] for r in output)
        ),
        "actual_hour_rates_created": 0,
        "new_sessions_from_members_days_fish_or_weighings": 0,
        "source_outcome_duplicates": 0,
        "quota_added": 0,
        "main_merge_modified": False,
    }
    return output, audit


def load_ukcp_cohort(project_root, data_root, salt=None, *, review=None):
    """Pure source replay and canonical export preparation; never mutate the corpus."""
    project_root, data_root = Path(project_root), Path(data_root)
    review = review or json.loads(REVIEW.read_text())
    for pin in review["producer_and_review_pins"]:
        if sha((project_root / pin["path"]).read_bytes()) != pin["sha256"]:
            raise ValueError("Canonical source producer/review pin changed")
    salt = (
        salt
        if salt is not None
        else (data_root / "bcac-screen-20261130/participant-salt.bin").read_bytes()
    )
    if sha(salt) != review["participant_salt_sha256"]:
        raise ValueError("Canonical actor pseudonymisation salt changed")
    profiles = json.loads((project_root / "tools/bite_research/feeding_profiles.json").read_text())
    profile = next(p for p in profiles["profiles"] if p["scientific_name"] == "Cyprinus carpio")
    if profile_sha(profile) != review["feeding_profile_record_sha256"]:
        raise ValueError("Reviewed common-carp profile changed")
    old_review = json.loads(
        (project_root / "tools/bite_research/uk_carp_event_pilot_review.json").read_text()
    )
    rule_asset = next(a for a in old_review["assets"] if a["path"] == "ukcp-rules.html")
    rules = (data_root / "bcac-screen-20261130/ukcp-rules.html").read_bytes()
    if sha(rules) != rule_asset["sha256"]:
        raise ValueError("UKCP rule source SHA changed")
    scope = rule_scope(rules.decode())
    pair_rows, pair_audit = uk_carp_event_pilot.load(
        project_root, data_root / "bcac-screen-20261130", salt, review=old_review
    )
    complete, partial, qualifiers_audit = uk_carp_qualifiers_2026.load(
        project_root, data_root / "uk-carp-qualifiers-20261130", salt
    )
    singles, singles_audit = uk_carp_singles_2026.load(
        project_root, data_root / "uk-carp-singles-20261130", salt
    )
    rows, audit = canonicalize(
        pair_rows + complete + partial + singles,
        scope,
        profile,
        evidence_binding={
            "cohort_review_sha256": sha(json.dumps(review, sort_keys=True).encode()),
            "UKCP_rule_sha256": sha(rules),
            "profile_record_sha256": profile_sha(profile),
        },
    )
    if (
        len(rows) != review["expected_source_records"]
        or audit["event_clusters"] != review["expected_events"]
    ):
        raise ValueError("Canonical source cohort cardinality changed")
    inventory = []
    for asset in old_review["assets"]:
        inventory.append(asset | {"path": "bcac-screen-20261130/" + asset["path"]})
    for ledger_path, root in (
        (uk_carp_qualifiers_2026.LEDGER, "uk-carp-qualifiers-20261130"),
        (uk_carp_singles_2026.LEDGER, "uk-carp-singles-20261130"),
    ):
        for asset in json.loads(ledger_path.read_text())["requests"]:
            inventory.append(
                {
                    "path": root + "/" + asset["path"],
                    "url": asset["url"],
                    "bytes": asset["bytes"],
                    "sha256": asset["sha256"],
                }
            )
    if len({a["path"] for a in inventory}) != len(inventory):
        raise ValueError("Duplicate canonical raw asset inventory entry")
    audit.update(
        raw_assets_verified=len(inventory),
        raw_asset_bytes=sum(a["bytes"] for a in inventory),
        producer_audits={
            "pair_pilot": pair_audit,
            "pair_qualifiers": qualifiers_audit,
            "singles": singles_audit,
        },
        source_scope_current_rule_only=True,
        historical_rule_version_binding="uncertain_not_a_blanket_outcome_rejection",
        genetic_individual_diet_measurements_required=False,
    )
    return rows, audit, inventory
