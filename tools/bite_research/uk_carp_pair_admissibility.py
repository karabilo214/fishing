"""Proposed party-session admissibility masks; no factory, quotas or coefficients change."""

from __future__ import annotations

import hashlib
import re
from decimal import Decimal

from .japan_reports import plain
from .uk_carp_cohort import rule_scope


def verify_primary_protocol(document):
    """Check source clause locators rather than borrowing BCAC/general calendar rules."""
    text = plain(document)
    expected = {
        4: ("48 hours",),
        27: ("total weight", "pair/angler"),
        42: ("horn", "end"),
        43: ("10 minutes", "final horn"),
    }
    for ordinal, fragments in expected.items():
        clause = re.search(rf"\b{ordinal}\.\s*(.*?)\s*{ordinal + 1}\.", text, re.S)
        if not clause or any(fragment.lower() not in clause[1].lower() for fragment in fragments):
            raise ValueError("Published party-event protocol clause/locator changed")
    rule_scope(document)
    return {
        "source": "UK Carp Promotions pinned rules",
        "locators": {
            "nominal_qualifier_format": "rule4",
            "event_weight_numerator": "rule27",
            "species_and_minimum_weight": "rule29",
            "finish_signal": "rule42",
            "already_hooked_landing_grace_not_extra_exposure": "rule43",
        },
    }


def evaluate(rows):
    """Positive scored weight can evidence a fished party event, including selected reports."""
    pairs = [r for r in rows if r["actor_grain"] == "pair_event"]
    decisions, seen = [], set()
    parents = {}

    def find(value):
        parents.setdefault(value, value)
        if parents[value] != value:
            parents[value] = find(parents[value])
        return parents[value]

    def union(a, b):
        parents[find(a)] = find(b)

    for row in pairs:
        key = row["source_outcome_sha256"]
        if key in seen:
            raise ValueError("Repeated source pair-event outcome")
        seen.add(key)
        exposure = row["exposure"]
        if exposure["E"] != 1 or exposure["unit"] != "pair_event":
            raise ValueError("Party-event denominator must be exactly one pair-event")
        mass = Decimal(row["response"]["mass_kg_exact_decimal"])
        if not mass.is_finite() or mass < 0:
            raise ValueError("Invalid source score mass")
        if row["response"]["explicit_zero_eligible_score"] != (mass == 0):
            raise ValueError("Source score zero semantics changed")
        binding = row["source_binding"]
        bound = all(binding.get(k) for k in ("source_url", "source_asset_sha256", "locator"))
        closed = row["closure"]["source_completed_event_supported"]
        positive = mass > 0
        full = row["publication_selection"]["complete_published_rank_sequence"]
        direct = exposure["format_evidence"] == "event_body_declared48h"
        threshold_conflict = (
            row["target_scope"]["minimum_weight_consistency"]
            != "no_detected_total_score_threshold_conflict"
        )
        common_mixed = (
            row["target_scope"]["taxon_candidate"] == "Cyprinus carpio"
            and row["target_scope"]["typical_feeding_group_candidate"] == "mixed_feeders"
            and row["target_scope"]["profile_status"] == "reviewed_typical_profile"
        )
        positive_party = positive and bound and closed
        party_cluster = hashlib.sha256(
            (row["canonical_event_sha256"] + ":pair:" + row["reported_actor_cluster_id"]).encode()
        ).hexdigest()
        union("event:" + row["canonical_event_sha256"], "actor:" + row["reported_actor_cluster_id"])
        decisions.append(
            {
                "source_outcome_sha256": key,
                "source_event_id": row["source_event_id"],
                "source_binding": dict(binding),
                "party_session_cluster_hash": party_cluster,
                "event_cluster_hash": row["canonical_event_sha256"],
                "reported_pair_actor_cluster_hash": row["reported_actor_cluster_id"],
                "source_positive_weight_evidences_fished_party_event": positive_party,
                "numerator_denominator_alignment": "published_pair_final_event_score_per_one_completed_reported_pair_event"
                if bound and closed
                else "not_established",
                "proposed_sourceconditional_mixed_party_session_candidate": positive_party
                and common_mixed,
                "proposed_current_threshold_unconflicted_positive_party_mask": positive_party
                and common_mixed
                and not threshold_conflict,
                "positive_only_publication_selection": positive and not full,
                "complete_published_roster_positive_party": positive_party and full,
                "direct48h_format_positive_party": positive_party and direct,
                "general_nominal48h_positive_party": positive_party and not direct,
                "source_zero_eligible_score_valid": mass == 0,
                "zero_score_fished_attendance_status": "unknown_not_inferred_from_registration_or_score_zero"
                if mass == 0
                else "positive_final_score_evidence",
                "natural_zero_catch_or_bites_supported": False,
                "independently_verified_actual48h_required_for_E1_party_event": False,
                "measured_rodhours_required_for_E1_party_event": False,
                "kind_competition_team_is_barrier": False,
                "threshold_conflict_preserved_not_corrected": threshold_conflict,
                "historical_rule_version_uncertain": row["target_scope"][
                    "rule_version_binding_uncertain"
                ],
                "individual_members_or_days_created": 0,
                "permitted_positive_research_stratum": "sourceconditional_zero_truncated_or_selection_aware_event_weight"
                if positive_party
                else None,
                "unconditional_trip_probability_from_positive_only_frame": False,
                "ecological_independence_established": False,
                "not_applied_to_factory_or_corpus": True,
                "quota_added": 0,
            }
        )
    proposed = [
        r for r in decisions if r["proposed_sourceconditional_mixed_party_session_candidate"]
    ]
    event_nodes = {"event:" + r["canonical_event_sha256"] for r in pairs}
    audit = {
        "format": "fishtactix.ukcp-party-admissibility-audit/v1",
        "reviewed_pair_event_records": len(pairs),
        "source_positive_fished_party_event_candidates": sum(
            r["source_positive_weight_evidences_fished_party_event"] for r in decisions
        ),
        "proposed_sourceconditional_mixed_party_session_candidates": len(proposed),
        "proposed_positive_threshold_unconflicted_mask": sum(
            r["proposed_current_threshold_unconflicted_positive_party_mask"] for r in decisions
        ),
        "positive_complete_published_roster_party_candidates": sum(
            r["complete_published_roster_positive_party"] for r in decisions
        ),
        "positive_only_selected_party_candidates_retained": sum(
            r["positive_only_publication_selection"] for r in proposed
        ),
        "direct_event48h_positive_party_candidates": sum(
            r["direct48h_format_positive_party"] for r in decisions
        ),
        "nominal_general48h_positive_party_candidates": sum(
            r["general_nominal48h_positive_party"] for r in decisions
        ),
        "zero_score_entries_attendance_unknown_not_natural_zeros": sum(
            r["source_zero_eligible_score_valid"] for r in decisions
        ),
        "source_positive_threshold_conflicts_retained": sum(
            r["threshold_conflict_preserved_not_corrected"]
            and r["source_positive_weight_evidences_fished_party_event"]
            for r in decisions
        ),
        "event_clusters_not_independent_sessions": len(event_nodes),
        "reported_pair_actor_hashes_not_person_count": len(
            {r["reported_actor_cluster_id"] for r in pairs}
        ),
        "candidate_party_event_clusters": len({r["party_session_cluster_hash"] for r in proposed}),
        "event_actor_graph_components_for_conservative_splitting": len(
            {find(e) for e in event_nodes}
        ),
        "all_kind_or_rodtime_blanket_rejections": 0,
        "quota_added": 0,
        "factory_rate_ready_or_mainmerge_changed": False,
        "scope": "Admissibility proposal, not quota activation. Positive-only reporting limits probability calibration, not evidence that a published positive party event occurred.",
    }
    return decisions, audit
