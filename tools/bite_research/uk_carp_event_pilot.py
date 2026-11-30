"""Small public final-score pilot: one pair/event, declared format distinct from actual clocks."""

from __future__ import annotations

import hashlib
import hmac
import json
import re
import unicodedata
from collections import Counter
from decimal import Decimal
from pathlib import Path

from .japan_reports import plain

REVIEW = Path(__file__).with_name("uk_carp_event_pilot_review.json")
POUND_KG = Decimal("0.45359237")
OUNCE_KG = Decimal("0.028349523125")


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def pair_hash(label, salt):
    """Link identical reported pair labels only; never export individual names."""
    members = sorted(
        " ".join(unicodedata.normalize("NFKC", p).casefold().split()) for p in label.split("&")
    )
    if len(members) != 2 or any(not m for m in members) or len(salt) != 32:
        raise ValueError("Expected exactly two source-labelled pair members and private salt")
    return hmac.new(salt, ("ukcp-pair:" + "|".join(members)).encode(), hashlib.sha256).hexdigest()


def parse_event(document, event, salt):
    """Full reviewed rank list remains one team-event record per published pair."""
    text = plain(document)
    matches = list(re.finditer(r"(?<!\d)(\d{1,2})\.\s+([^\d]+?)\s*[–—-]\s*(\d+)lb\s*(\d+)oz", text))
    expected = event["reviewed_published_rank_count"]
    if [int(m[1]) for m in matches] != list(range(1, expected + 1)):
        raise ValueError("Published source rank list changed or is incomplete")
    if event["declared_roster_size"] is not None and event["declared_roster_size"] != expected:
        raise ValueError("Published ranks do not match declared roster")
    if event["event_specific_declared_48h"] and not re.search(r"\b48\s+hours\b", text, re.I):
        raise ValueError("Event-specific format statement changed")
    for locator in event["locators"]:
        if not locator or len(locator) > 90 or locator not in text:
            raise ValueError("Source event locator absent")
    identities, output = set(), []
    for match in matches:
        rank, pounds, ounces = int(match[1]), int(match[3]), int(match[4])
        if ounces >= 16:
            raise ValueError("Invalid pounds/ounces score")
        identity = pair_hash(match[2].strip(), salt)
        if identity in identities:
            raise ValueError("Repeated pair label within one event")
        identities.add(identity)
        kg = Decimal(pounds) * POUND_KG + Decimal(ounces) * OUNCE_KG
        below = 0 < kg <= Decimal(5) * POUND_KG
        output.append(
            {
                "source_id": "uk_carp_promotions_pilot",
                "source_outcome_sha256": sha((event["event_id"] + ":" + identity).encode()),
                "source_event_id": event["event_id"],
                "event_cluster_id": "ukcp:" + event["event_id"],
                "reported_pair_cluster_id": identity,
                "pair_identity_scope": "identical_reported_pair_names_not_verified_person_identity",
                "grain": "one_pair_one_event_not_members_days_or_weighings",
                "source_rank": rank,
                "outcome": {
                    "kind": "published_eligible_weight_score",
                    "source_pounds": pounds,
                    "source_ounces": ounces,
                    "mass_kg": float(kg),
                    "fish_count": None,
                    "explicit_zero_eligible_weight": kg == 0,
                    "zero_meaning": "zero_eligible_scored_weight_not_no_bites_or_no_fish"
                    if kg == 0
                    else None,
                },
                "exposure_protocol": {
                    "reported_format_hours": 48,
                    "event_specific_format_declaration": event["event_specific_declared_48h"],
                    "basis": "completed_event_with_declared_48h_format"
                    if event["event_specific_declared_48h"]
                    else "general_rules_nominal48h_event_exception_or_duration_unknown",
                    "actual_start": None,
                    "actual_end": None,
                    "actual_elapsed_seconds": None,
                    "net_active_rod_seconds": None,
                    "denominator": "one_team_event_format_not_actual_hours",
                    "source_calendar_dates": event["source_calendar_dates"],
                },
                "closure_evidence": {
                    "completed_history_listing": True,
                    "complete_published_rank_list": True,
                    "declared_roster_size": event["declared_roster_size"],
                    "source_structured_event_status": "EventScheduled",
                    "structured_status_stale_or_conflicting": True,
                },
                "usable_source_conditional_team_event_declared48h_weight": event[
                    "event_specific_declared_48h"
                ],
                "eligible_species_protocol": {
                    "current_source_labels": ["Leather", "Common", "Mirror", "Ghost Carp"],
                    "koi_excluded": True,
                    "grass_or_f1_not_in_allowed_current_rule_list": True,
                    "event_historical_rule_applicability": "not_independently_version_bound",
                    "individual_caught_taxon": None,
                    "feeding_group": None,
                },
                "minimum_eligible_mass_protocol": {
                    "source_threshold_lb": 5,
                    "operator": "strictly_greater_than",
                    "threshold_kg": float(5 * POUND_KG),
                    "minimum_length_cm": None,
                    "current_rule_event_applicability_unverified": True,
                },
                "source_conflicts": event["source_conflicts"]
                + (
                    [
                        "positive_score_at_or_below_current_minimum_one_fish_threshold; retain_source_not_correct"
                    ]
                    if below
                    else []
                ),
                "source_binding": {
                    "source_url": event["source_url"],
                    "source_asset_sha256": event["source_asset_sha256"],
                    "locator": "published_results_rank=" + str(rank),
                    "source_rank_list_position": rank,
                },
                "unknown_covariates": {
                    "oxygen": None,
                    "fishing_point_depth": None,
                    "vegetation": None,
                    "measured_fish_count": None,
                },
                "rights": "private_factual_research_no_open_licence_or_product_export_permission_found",
                "shared_event_grouped_validation_required": True,
                "quota_added": 0,
            }
        )
    return output


def load(project_root, data_root, salt, review=None):
    """Pure bounded source replay; no fetching, no output writes and no quota changes."""
    project_root, data_root = Path(project_root), Path(data_root)
    review = review or json.loads(REVIEW.read_text())
    body_bytes = sum(a["bytes"] for a in review["assets"])
    if body_bytes > 500000 or body_bytes != review["metadata_bytes_downloaded"]:
        raise ValueError("Metadata body budget or recorded byte ledger changed")
    by_path = {a["path"]: a for a in review["assets"]}
    event_bytes = sum(by_path[e["source_asset_path"]]["bytes"] for e in review["events"])
    if event_bytes > 100000 or event_bytes != review["ranked_raw_event_html_bytes"]:
        raise ValueError("Final raw-event source budget changed")
    if sha(salt) != review["participant_salt_sha256"]:
        raise ValueError("Private pseudonymisation salt changed")
    assets = {}
    for asset in review["assets"]:
        path = Path(asset["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe pilot source path")
        raw = (data_root / path).read_bytes()
        if sha(raw) != asset["sha256"] or len(raw) != asset["bytes"]:
            raise ValueError("Pinned pilot source asset changed")
        assets[asset["path"]] = raw
    rules = plain(assets["ukcp-rules.html"].decode())
    if (
        "Only Leather, Common, Mirror and Ghost Carp over 5 lbs" not in rules
        or "No Koi" not in rules
    ):
        raise ValueError("Current eligible-fish source rule changed")
    history = assets["ukcp-history.html"].decode()
    output = []
    for event in review["events"]:
        if event["source_asset_sha256"] != sha(assets[event["source_asset_path"]]):
            raise ValueError("Event source is not bound to verified asset")
        if event["history_link_path"] not in history or "Completed Events" not in plain(history):
            raise ValueError("Source completion listing changed")
        output += parse_event(assets[event["source_asset_path"]].decode(), event, salt)
    audit = {
        "format": "fishtactix.uk-carp-event-pilot-audit/v1",
        "source_team_events": len(output),
        "event_clusters": len(review["events"]),
        "positive_weight_scores": sum(r["outcome"]["mass_kg"] > 0 for r in output),
        "explicit_zero_eligible_scores_not_no_bites": sum(
            r["outcome"]["explicit_zero_eligible_weight"] for r in output
        ),
        "source_conditional_team_event_declared48h_units": sum(
            r["usable_source_conditional_team_event_declared48h_weight"] for r in output
        ),
        "independently_verified_actual48h_or_rodtime_units": 0,
        "below_current_minimum_threshold_source_conflicts": sum(
            any(c.startswith("positive_score_at_or_below") for c in r["source_conflicts"])
            for r in output
        ),
        "reported_pair_hashes": len({r["reported_pair_cluster_id"] for r in output}),
        "cross_event_repeated_reported_pair_hashes_not_identity_proof": sum(
            n > 1 for n in Counter(r["reported_pair_cluster_id"] for r in output).values()
        ),
        "raw_assets_verified": len(assets),
        "metadata_body_bytes": review["metadata_bytes_downloaded"],
        "quota_added": 0,
        "feeding_groups_assigned": 0,
        "new_requests_during_replay": 0,
    }
    return output, audit
