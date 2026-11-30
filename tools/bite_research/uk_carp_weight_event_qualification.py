"""Root-approved positive weight/E1 event protocol overlay; frozen producers stay unchanged."""

from __future__ import annotations

import copy
import hashlib
import json
from collections import Counter
from decimal import Decimal
from enum import StrEnum
from pathlib import Path

from .uk_carp_bridge import load_batch as load_frozen_bridge
from .uk_carp_bridge import reviewed_common_scope
from .uk_carp_event_pilot import OUNCE_KG, POUND_KG

REVIEW = Path(__file__).with_name("uk_carp_weight_event_qualification_review.json")


class QualificationProtocol(StrEnum):
    ELIGIBLE_WEIGHT_COMPLETED_REPORTED_EVENT = (
        "ukcp_positive_eligible_weight_per_source_reported_completed_event_v1"
    )


PROTOCOL = QualificationProtocol.ELIGIBLE_WEIGHT_COMPLETED_REPORTED_EVENT.value


def _digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def apply(rows, *, history_sha256, completed_event_bindings):
    """Copy all rows and qualify only source-bound positive unambiguous E1 events."""
    output = copy.deepcopy(rows)
    parents = {}

    def find(value):
        parents.setdefault(value, value)
        if parents[value] != value:
            parents[value] = find(parents[value])
        return parents[value]

    def union(a, b):
        parents[find(a)] = find(b)

    seen = set()
    seen_event_actor = set()
    for row in output:
        identity = (row["source_id"], row["unit_key"])
        if identity in seen:
            raise ValueError("Source outcome duplicated in qualification overlay")
        seen.add(identity)
        context = row["context"]
        event_actor = (
            context["validation_group_event_hash"],
            context["validation_group_typed_reported_actor"],
        )
        if event_actor in seen_event_actor:
            raise ValueError("Source event/typed actor duplicated through an alias")
        seen_event_actor.add(event_actor)
        union(
            "event:" + context["validation_group_event_hash"],
            "actor:" + context["validation_group_typed_reported_actor"],
        )
    component_events = {}
    for row in output:
        event = row["context"]["validation_group_event_hash"]
        component_events.setdefault(find("event:" + event), set()).add(event)
    component_hashes = {
        key: _digest("ukcp-event-actor-component:" + ":".join(sorted(events)))
        for key, events in component_events.items()
    }
    for row in output:
        context, score = row["context"], row["outcomes"]["eligible_competition_weight"]
        mass = Decimal(score["mass_kg_exact_decimal"])
        pounds, ounces = score["source_pounds"], score["source_ounces"]
        if (
            not mass.is_finite()
            or mass < 0
            or type(pounds) is not int
            or type(ounces) is not int
            or pounds < 0
            or not 0 <= ounces < 16
            or mass != pounds * POUND_KG + ounces * OUNCE_KG
        ):
            raise ValueError("Original score units and exact converted mass disagree")
        if score["count"] is not None or score["explicit_zero_eligible_score"] != (mass == 0):
            raise ValueError("Weight protocol cannot create fish counts or natural zeros")
        grain = context["actor_grain"]
        pair = grain == "pair_event"
        single = grain == "single_angler_event"
        expected_kind, expected_effort = (
            ("competition_team", "source_reported_pair_event")
            if pair
            else ("angling_session", "source_reported_individual_event")
            if single
            else (None, None)
        )
        unambiguous = pair or single
        aligned = (
            unambiguous
            and row["kind"] == expected_kind
            and row["effort"] == 1
            and row["effort_unit"] == expected_effort
        )
        completion = completed_event_bindings.get(context["validation_group_event_hash"])
        closed = bool(
            completion
            and completion["source_url"] == context["source_url"]
            and completion["source_asset_sha256"] == context["source_asset_sha256"]
            and completion["source_calendar_dates"] == context["source_calendar_dates"]
        )
        bound = (
            row["source_id"] == "uk_carp_promotions_pilot"
            and all(
                context.get(k)
                for k in (
                    "source_url",
                    "source_asset_sha256",
                    "source_locator",
                    "source_event_cluster_hash",
                    "source_actor_cluster_hash",
                )
            )
            and context["outcome_format"]
            == "eligible_weight_score_per_one_completed_source_reported_event_format"
        )
        target = reviewed_common_scope({"target_scope": context["target_scope"]})
        positive = mass > 0
        ready = positive and aligned and closed and bound and target
        threshold_conflict = (
            context["target_scope"]["minimum_weight_consistency"]
            != "no_detected_total_score_threshold_conflict"
        )
        cluster = _digest(
            "ukcp-source-event-actor:"
            + context["validation_group_event_hash"]
            + ":"
            + context["validation_group_typed_reported_actor"]
        )
        partial = context["publication_selection"]["selected_leading_scores_only"]
        context["qualification_protocol"] = PROTOCOL if ready else None
        context["verified_party_event_session"] = bool(ready and pair)
        context["verified_individual_event_session"] = bool(ready and single)
        context["party_session_cluster_hash"] = cluster if ready and pair else None
        context["individual_event_session_cluster_hash"] = cluster if ready and single else None
        context["verified_event_session_cluster_hash"] = cluster if ready else None
        context["event_actor_observation_cluster_hash"] = cluster
        context["validation_event_actor_component_hash"] = component_hashes[
            find("event:" + context["validation_group_event_hash"])
        ]
        context["cross_grain_actor_membership_links"] = "unknown_not_inferred"
        context["ecological_independence_established"] = False
        context["quota_activation"] = (
            "root_approved_weight_event_protocol_pending_core_integration"
            if ready
            else "not_qualified_for_positive_fished_event_protocol"
        )
        context["weight_event_qualification"] = {
            "protocol": PROTOCOL,
            "root_decision": "positive_unambiguous_source_bound_completed_individual_or_pair_event",
            "rate_ready_semantics": "eligible_weight_per_E1_reported_event_not_fish_or_actual_hours",
            "broad_sourceconditional_weight_event_mask": ready,
            "current_threshold_unconflicted_mask": ready and not threshold_conflict,
            "positive_only_publication_selection_mask": ready and partial,
            "complete_published_roster_positive_mask": ready and not partial,
            "source_positive_weight": positive,
            "source_completed_event_supported": closed,
            "numerator_denominator_aligned_E1": bool(aligned and bound),
            "reviewed_common_carp_scope_bound": target,
            "source_score_html_sha256": context["source_asset_sha256"],
            "completed_history_html_sha256": history_sha256,
            "source_rank_locator": context["source_locator"],
            "source_calendar_dates": context["source_calendar_dates"],
            "actual_elapsed_seconds": None,
            "net_active_rod_seconds": None,
            "natural_zero_or_bite_probability_supported": False,
            "zero_score_attendance": "unknown_not_a_verified_fished_session" if mass == 0 else None,
            "source_threshold_conflict_preserved": threshold_conflict,
            "root_reviewed_threshold_unconflicted_mask_is_separate": True,
        }
        flags = set(row["flags"])
        flags.discard("source_conditional_quota_pending_root_review")
        flags.add("root_weight_event_qualification_overlay_applied")
        if ready:
            flags.add("root_approved_sourceconditional_weight_E1_completed_event_protocol")
        elif mass == 0:
            flags.add("zero_eligible_score_attendance_unknown_not_verified_fished_session")
        if not unambiguous:
            flags.add("ambiguous_actor_not_qualified_individual_or_pair_session")
        row["flags"] = sorted(flags)
        row["rate_ready"] = bool(ready)
    qualified = [r for r in output if r["rate_ready"]]
    audit = {
        "format": "fishtactix.ukcp-weight-event-qualification-audit/v1",
        "protocol": PROTOCOL,
        "source_records_preserved": len(output),
        "kinds_preserved": dict(Counter(r["kind"] for r in output)),
        "sourceconditional_weight_event_ready_rows": len(qualified),
        "ready_single_events": sum(
            r["context"]["verified_individual_event_session"] for r in output
        ),
        "ready_pair_events": sum(r["context"]["verified_party_event_session"] for r in output),
        "not_ready_rows_retained": len(output) - len(qualified),
        "zero_score_entries_attendance_unknown": sum(
            r["outcomes"]["eligible_competition_weight"]["explicit_zero_eligible_score"]
            for r in output
        ),
        "ambiguous_actor_records_not_ready": sum(
            r["context"]["actor_grain"] == "ambiguous_source_actor_event" and not r["rate_ready"]
            for r in output
        ),
        "positive_only_publication_ready_rows_retained": sum(
            r["context"]["weight_event_qualification"]["positive_only_publication_selection_mask"]
            for r in output
        ),
        "complete_published_roster_positive_ready_rows": sum(
            r["context"]["weight_event_qualification"]["complete_published_roster_positive_mask"]
            for r in output
        ),
        "ready_current_threshold_unconflicted_mask": sum(
            r["context"]["weight_event_qualification"]["current_threshold_unconflicted_mask"]
            for r in output
        ),
        "ready_threshold_conflicts_preserved": sum(
            r["rate_ready"]
            and r["context"]["weight_event_qualification"]["source_threshold_conflict_preserved"]
            for r in output
        ),
        "verified_event_actor_session_clusters": len(
            {r["context"]["verified_event_session_cluster_hash"] for r in qualified}
        ),
        "event_clusters": len({r["context"]["validation_group_event_hash"] for r in output}),
        "event_actor_graph_components": len(component_events),
        "cross_grain_actor_independence_claimed": False,
        "fish_or_actual_hour_rates_created": 0,
        "natural_zero_sessions_created": 0,
        "factory_source_records_mutated": False,
        "main_merge_modified": False,
        "quota_added_by_this_sidecar": 0,
    }
    return output, audit


def load_batch(data_root, root, factory, *, review=None):
    """Root-approved wrapper; mainmerge/counting helper integration remains with root."""
    root, data_root = Path(root), Path(data_root)
    review = review or json.loads(REVIEW.read_text())
    for pin in review["frozen_source_pins"]:
        if hashlib.sha256((root / pin["path"]).read_bytes()).hexdigest() != pin["sha256"]:
            raise ValueError("Frozen bridge/admissibility input changed")
    original, source_audit, inventory = load_frozen_bridge(data_root, root, factory)
    source_history = next(
        a for a in inventory if a["path"] == "bcac-screen-20261130/ukcp-history.html"
    )
    qualified, audit = apply(
        original,
        history_sha256=source_history["sha256"],
        completed_event_bindings={
            e["event_cluster_hash"]: e for e in review["approved_completed_event_bindings"]
        },
    )
    if (
        len(qualified) != review["expected_records"]
        or audit["sourceconditional_weight_event_ready_rows"]
        != review["expected_weight_event_ready_rows"]
    ):
        raise ValueError("Root-reviewed qualification slice changed")
    audit.update(
        source_audit=source_audit,
        raw_assets_verified=len(inventory),
        raw_asset_bytes=sum(a["bytes"] for a in inventory),
    )
    return qualified, audit, inventory
