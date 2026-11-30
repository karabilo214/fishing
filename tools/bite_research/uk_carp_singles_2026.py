"""Typed individual-event scores from an immutable eight-HTML singles collection."""

from __future__ import annotations

import hashlib
import hmac
import json
import math
import re
import unicodedata
from collections import Counter
from pathlib import Path

from .japan_reports import plain
from .uk_carp_event_pilot import OUNCE_KG, POUND_KG

HERE = Path(__file__).parent
PLAN = HERE / "uk_carp_singles_2026_plan.json"
LEDGER = HERE / "uk_carp_singles_2026_ledger.json"
REVIEW = HERE / "uk_carp_singles_2026_review.json"


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def reported_actor_hash(label, salt):
    if len(salt) != 32 or not label.strip():
        raise ValueError("Source actor label or private salt missing")
    value = " ".join(unicodedata.normalize("NFKC", label).casefold().split())
    return hmac.new(
        salt, ("ukcp-single-reported-label:" + value).encode(), hashlib.sha256
    ).hexdigest()


def verify_replay(plan_bytes, ledger, raw_root, project_root=None):
    plan, raw_root = json.loads(plan_bytes), Path(raw_root)
    if (
        plan["maximum_html"] != 8
        or plan["maximum_actual_body_bytes"] != 320000
        or plan["maximum_per_body_bytes"] != 40000
        or plan["minimum_post_response_pause_seconds"] != 1
    ):
        raise ValueError("Approved singles limits changed")
    if (
        ledger["plan_sha256"] != sha(plan_bytes)
        or ledger["terminal_status"] != "approved_eight_url_queue_exhausted"
    ):
        raise ValueError("Singles job is not a completed frozen replay")
    requests = ledger["requests"]
    if (
        len(plan["urls"]) != 8
        or len(set(plan["urls"])) != 8
        or [r["url"] for r in requests] != plan["urls"]
    ):
        raise ValueError("Singles request queue changed")
    assets, previous_end, total = {}, None, 0
    for response in requests:
        if (
            response.get("status") != 200
            or response.get("error")
            or response["response_url"] != response["url"]
            or "text/html" not in response["content_type"]
        ):
            raise ValueError("Unexpected singles HTTP response")
        start, end = response["request_started_monotonic"], response["request_finished_monotonic"]
        if (
            not math.isfinite(start)
            or not math.isfinite(end)
            or end < start
            or previous_end is not None
            and start - previous_end < 1
        ):
            raise ValueError("Singles request pause or clock changed")
        previous_end = end
        path = Path(response["path"])
        if path.is_absolute() or ".." in path.parts or response["path"] in assets:
            raise ValueError("Unsafe or repeated singles source path")
        raw = (raw_root / path).read_bytes()
        if sha(raw) != response["sha256"] or len(raw) != response["bytes"] or len(raw) > 40000:
            raise ValueError("Singles source SHA/bytes changed or cap exceeded")
        total += len(raw)
        assets[response["path"]] = raw
    if total > 320000 or total != ledger["actual_body_bytes"]:
        raise ValueError("Singles actual byte ledger changed")
    if project_root is not None:
        for pin in plan["ancestor_pins"]:
            path = Path(pin["path"])
            if (
                path.is_absolute()
                or ".." in path.parts
                or sha((Path(project_root) / path).read_bytes()) != pin["sha256"]
            ):
                raise ValueError("Immutable source ancestor changed")
    elif plan["ancestor_pins"]:
        raise ValueError("Project root required for source ancestor verification")
    return assets


def parse_event(document, event, salt):
    text = plain(document)
    title = re.search(r"<title>(.*?)</title>", document, re.S | re.I)
    if not title or "singles" not in plain(title[1]).lower():
        raise ValueError("Event is not source-declared singles")
    matches = list(re.finditer(r"(?<!\d)(\d{1,2})\.\s+([^\d]+?)\s*[–—-]\s*(\d+)lb\s*(\d+)oz", text))
    if [int(m[1]) for m in matches] != list(range(1, event["reviewed_published_rank_count"] + 1)):
        raise ValueError("Singles published rank list changed")
    if not re.search(r"\b48\s+hours\b", text, re.I):
        raise ValueError("Event-specific source-declared48h format absent")
    for locator in event["locators"]:
        if not locator or len(locator) > 90 or locator not in text:
            raise ValueError("Singles review source locator absent")
    seen, output = set(), []
    for match in matches:
        rank, pounds, ounces = int(match[1]), int(match[3]), int(match[4])
        label = match[2].strip()
        if ounces >= 16:
            raise ValueError("Invalid ounces must not be interpreted as decimal pounds")
        actor = reported_actor_hash(label, salt)
        if actor in seen:
            raise ValueError("Repeated source actor label within event")
        seen.add(actor)
        ambiguous = bool(re.search(r"&|\band\b", label, re.I))
        kg = pounds * POUND_KG + ounces * OUNCE_KG
        full = event["published_roster_scope"] == "published_rank_sequence_including_zero_scores"
        conflicts = list(event["source_conflicts"])
        if ambiguous:
            conflicts.append(
                "pair_like_source_label_inside_singles_event; actor_scope_unknown_not_two_sessions"
            )
        if 0 < kg <= 5 * POUND_KG:
            conflicts.append(
                "positive_weight_at_or_below_current_minimum_single_fish_threshold; retain_not_correct"
            )
        output.append(
            {
                "source_id": "uk_carp_promotions_pilot",
                "collection_job": "ukcp_eight_singles_20261130",
                "source_outcome_sha256": sha((event["event_id"] + ":" + actor).encode()),
                "source_event_id": event["event_id"],
                "event_cluster_id": "ukcp:" + event["event_id"],
                "reported_actor_cluster_id": actor,
                "actor_identity_scope": "reported_label_equality_not_verified_real_person_identity",
                "actor_scope": "ambiguous_pair_like_label_in_singles_event"
                if ambiguous
                else "source_declared_single_angler",
                "grain": "one_source_actor_one_event_not_days_weighings_or_fish",
                "source_rank": rank,
                "outcome": {
                    "kind": "published_eligible_competition_weight_score",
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
                    "basis": "completed_source_event_with_declared48h_format_not_measured_actual_effort",
                    "actual_start": None,
                    "actual_end": None,
                    "actual_elapsed_seconds": None,
                    "net_active_rod_seconds": None,
                    "denominator": "one_source_angler_event_of_declared_format_not_actual_hours",
                    "source_calendar_dates": event["source_calendar_dates"],
                },
                "closure_evidence": {
                    "dated_completed_history_card": True,
                    "published_rank_count": event["reviewed_published_rank_count"],
                    "source_jsonld_status": "EventScheduled",
                    "stale_structured_status_conflict": True,
                },
                "published_roster_scope": event["published_roster_scope"],
                "source_capacity_claim": event["source_capacity_claim"],
                "source_capacity_unit": event["source_capacity_unit"],
                "capacity_is_not_observed_entrant_roster": True,
                "initial_entry_list_independently_crosschecked": False,
                "usable_source_conditional_single_event_of_declared48h_weight": not ambiguous,
                "usable_in_complete_published_single_roster_view": full and not ambiguous,
                "outcome_selection": "published_rank_sequence_including_zero_scores"
                if full
                else "positive_only_leading_score_subset_roster_unresolved",
                "source_conflicts": conflicts,
                "protocol": {
                    "current_rule_allowed_labels": ["Leather", "Common", "Mirror", "Ghost Carp"],
                    "koi_excluded_current_rule": True,
                    "minimum_source_weight_lb": 5,
                    "minimum_weight_operator": "strictly_greater_than",
                    "minimum_length_cm": None,
                    "historical_rule_applicability": "not_independently_version_bound_to2025_or2026_event",
                    "individual_caught_taxon": None,
                    "feeding_group": None,
                    "pair_rod_limit_not_silently_applied_to_singles": True,
                },
                "unknown_covariates": {"oxygen": None, "point_depth": None, "vegetation": None},
                "source_binding": {
                    "source_url": event["source_url"],
                    "source_asset_sha256": event["source_asset_sha256"],
                    "locator": "published_results_rank=" + str(rank),
                },
                "same_event_grouped_validation_required": True,
                "rights": "private_factual_research_no_product_export_permission_established",
                "quota_added": 0,
            }
        )
    return output


def load(project_root, raw_root, salt, *, review=None, plan_bytes=None, ledger=None):
    review = review or json.loads(REVIEW.read_text())
    plan_bytes = plan_bytes if plan_bytes is not None else PLAN.read_bytes()
    ledger = ledger or json.loads(LEDGER.read_text())
    if sha((json.dumps(ledger, indent=2) + "\n").encode()) != review["ledger_sha256"]:
        raise ValueError("Immutable singles source ledger changed")
    assets = verify_replay(plan_bytes, ledger, raw_root, project_root)
    if sha(salt) != review["participant_salt_sha256"] or review["plan_sha256"] != sha(plan_bytes):
        raise ValueError("Singles salt or review/source plan binding changed")
    rows = []
    for event in review["events"]:
        raw = assets[event["source_asset_path"]]
        if sha(raw) != event["source_asset_sha256"]:
            raise ValueError("Singles event source binding changed")
        rows.extend(parse_event(raw.decode(), event, salt))
    audit = {
        "format": "fishtactix.ukcp-eight-singles-audit/v1",
        "requests": len(ledger["requests"]),
        "actual_body_bytes": ledger["actual_body_bytes"],
        "terminal_status": ledger["terminal_status"],
        "minimum_post_response_pause_seconds": min(
            b["request_started_monotonic"] - a["request_finished_monotonic"]
            for a, b in zip(ledger["requests"][:-1], ledger["requests"][1:], strict=True)
        ),
        "published_actor_event_weight_rows": len(rows),
        "source_conditional_single_event_of_declared48h_rows": sum(
            r["usable_source_conditional_single_event_of_declared48h_weight"] for r in rows
        ),
        "complete_published_single_roster_view_rows": sum(
            r["usable_in_complete_published_single_roster_view"] for r in rows
        ),
        "actor_ambiguous_rows_preserved": sum(
            r["actor_scope"] != "source_declared_single_angler" for r in rows
        ),
        "positive_weight_rows": sum(r["outcome"]["mass_kg"] > 0 for r in rows),
        "explicit_zero_eligible_scores_not_zero_bites": sum(
            r["outcome"]["explicit_zero_eligible_weight"] for r in rows
        ),
        "below_current_minimum_source_conflicts": sum(
            any(c.startswith("positive_weight_at_or_below") for c in r["source_conflicts"])
            for r in rows
        ),
        "event_clusters": len(review["events"]),
        "reported_actor_hashes_not_verified_people": len(
            {r["reported_actor_cluster_id"] for r in rows}
        ),
        "actual_clock_inferred": False,
        "quota_added": 0,
        "feeding_groups_assigned": 0,
        "by_event": {
            e["event_id"]: {
                "rows": e["reviewed_published_rank_count"],
                "source_capacity_claim": e["source_capacity_claim"],
                "source_capacity_unit": e["source_capacity_unit"],
                "published_roster_scope": e["published_roster_scope"],
            }
            for e in review["events"]
        },
    }
    audit["outcome_kinds"] = dict(Counter(r["outcome"]["kind"] for r in rows))
    return rows, audit
