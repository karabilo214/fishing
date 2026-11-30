"""Evidence verdict on reviewed partial research units; no core qualification changes.

Reported elapsed is an explicit protocol. Neither measured net rod time nor an
individual diet assay is required. Missing covariates limit their own analyses.
"""

from __future__ import annotations

from collections import Counter
from math import isfinite

CAPTURE_KINDS = {"source_reported_count", "natural_capture"}


def verdict(rows):
    keys = [row["source_key"] for row in rows]
    if len(keys) != len(set(keys)):
        raise ValueError("One source report must remain one observation")
    output = []
    for row in rows:
        exposure = row["exposure"]
        elapsed = exposure.get("reported_elapsed_seconds")
        aligned = (
            type(elapsed) in {int, float}
            and elapsed > 0
            and isfinite(elapsed)
            and exposure.get("protocol") == "reported_elapsed_not_net_active_rod_time"
            and not exposure.get("actor_alignment_blocked")
        )
        selected = [
            row["responses"][index]
            for index in row["view_response_indices"]["personal_count_clock"]
        ]
        captures = [
            r
            for r in selected
            if r["response_kind"] in CAPTURE_KINDS
            and r["actor_scope"] == "individual"
            and r["unit"] == "fish"
            and r["precision"] == "exact_reported_point"
            and r["count_basis"] != "conflicting_personal_claim"
            and type(r.get("value")) is int
            and r["value"] >= 0
            and r.get("phase")
            in {
                "explicit_ending",
                "bounded_interval_result",
                "reported_window_only",
                "multi_phase_window",
            }
        ]
        closure = bool(row["view_masks"]["personal_closed_count_clock"])
        bounded = bool(row["view_masks"]["personal_bounded_count_clock"])
        personal_clock = aligned and bool(row["view_masks"]["personal_count_clock"])
        capture_clock = personal_clock and len(captures) == 1
        capture_closed = closure and capture_clock and captures[0].get("phase") == "explicit_ending"
        capture_bounded = (
            bounded and capture_clock and captures[0].get("phase") == "bounded_interval_result"
        )
        strong = capture_clock and (capture_closed or capture_bounded)
        outcome_kind = captures[0]["response_kind"] if capture_clock else None
        specials = {r["response_kind"] for r in selected if r["actor_scope"] == "individual"}
        output.append(
            {
                "source_key": row["source_key"],
                "report_id": row["report_id"],
                "source_asset_sha256": row["source_asset_sha256"],
                "local_date": row["local_date"],
                "group_candidate": row["group_candidate"],
                "response_kind": outcome_kind,
                "research_masks": {
                    "personal_ended_capture_count_reported_elapsed": bool(capture_closed),
                    "personal_bounded_capture_count_reported_elapsed": bool(capture_bounded),
                    "personal_ended_or_bounded_capture_count_reported_elapsed": bool(strong),
                    "personal_quantity_reported_window_without_explicit_closure": bool(
                        capture_clock and not (capture_closed or capture_bounded)
                    ),
                    "closed_inventory_reported_elapsed_separate_endpoint": bool(
                        personal_clock and closure and "inventory" in specials
                    ),
                    "closed_tally_reported_elapsed_separate_endpoint": bool(
                        personal_clock and closure and "tally" in specials
                    ),
                    "weight_endpoint_available_without_count_conversion": bool(
                        row["view_masks"]["personal_weight"]
                    ),
                    "multiple_capture_numerators_not_pooled": len(captures) > 1,
                },
                "primary_profile_sidecar_applies": row.get("primary_profile_applicability")
                is not None,
                "nullable_feature_presence": row["nullable_feature_presence"],
                "split_cluster_id": row["split_cluster_key"],
                "checked_peer_links": row["checked_peer_links"],
                "quantity_unit": "reported_fish_count_not_unique_population_individuals",
                "exposure_unit": "reported_elapsed_seconds_not_net_active_rod_seconds",
                "approved_for_core_quota": False,
            }
        )
    strong = [
        r
        for r in output
        if r["research_masks"]["personal_ended_or_bounded_capture_count_reported_elapsed"]
    ]
    window = [
        r
        for r in output
        if r["research_masks"]["personal_quantity_reported_window_without_explicit_closure"]
    ]
    counts = Counter(key for row in output for key, value in row["research_masks"].items() if value)
    audit = {
        "format": "fishtactix.japan-partial-session-qualification-evidence/v1",
        "source_reports_reviewed": len(rows),
        "research_masks": dict(counts),
        "ended_or_bounded_capture_units_by_group": dict(
            Counter(r["group_candidate"] for r in strong)
        ),
        "reported_window_only_capture_units_by_group": dict(
            Counter(r["group_candidate"] for r in window)
        ),
        "ended_or_bounded_response_kinds_not_automatically_pooled": dict(
            Counter(r["response_kind"] for r in strong)
        ),
        "distinct_checked_link_clusters_inside_strong_view": len(
            {r["split_cluster_id"] for r in strong}
        ),
        "strong_view_has_external_or_internal_checked_peer_links": sum(
            bool(r["checked_peer_links"]) for r in strong
        ),
        "decision": "Ended or explicitly bounded personal capture-count records with actor-aligned reported elapsed are usable source-conditional research units now. Do not require net rod time, per-fish diet or complete environmental covariates.",
        "window_only": "A declared personal quantity/clock pair remains useful in a reported-window stratum. Explicit trip closure is less certain; do not silently promote it into a complete-trip probability denominator.",
        "measurement_limits": "Natural capture, source-reported catch count, inventory, accepted tally, weight, decoy-inclusive score and stage outcomes retain their own basis. A stage never becomes a second session.",
        "independence_limits": "Unique IDs or distinct checked clusters are not proof of statistical independence. Shared parties, unresolved waterbody/day peers and repeated authors require grouped validation and/or random effects.",
        "probability_limits": "Publication selection leaves the unreported-trip denominator unknown. Landed-catch zero is not zero bites. These observations do not alone identify unconditional trip success, absolute bite probability or an independently validated index.",
        "action": "Use versioned typed research views; retain unknown-feature masks, endpoint/method/target strata and source lineage. Freeze any automated qualification rules before a new blinded held-out sample. Do not call this development review held-out accuracy.",
        "core_quota_changed": False,
        "model_calls": 0,
        "weights_changed": False,
    }
    return output, audit
