"""Read-only replay of exactly three approved published2026 pairs qualifiers."""

from __future__ import annotations

import hashlib
import json
import math
from collections import Counter
from pathlib import Path

from .uk_carp_event_pilot import parse_event

HERE = Path(__file__).parent
PLAN = HERE / "uk_carp_qualifiers_2026_plan.json"
LEDGER = HERE / "uk_carp_qualifiers_2026_ledger.json"
REVIEW = HERE / "uk_carp_qualifiers_2026_review.json"


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def verify_replay(plan_bytes, ledger, raw_root, project_root=None):
    """Reject changed URLs, source bytes, pauses, redirects, caps or old ancestors."""
    plan, raw_root = json.loads(plan_bytes), Path(raw_root)
    if (
        plan["maximum_html"] != 3
        or plan["maximum_actual_body_bytes"] != 300000
        or plan["maximum_per_body_bytes"] != 100000
        or plan["minimum_pause_seconds"] != 1
    ):
        raise ValueError("Approved job limits changed")
    if len(plan["urls"]) != 3 or len(set(plan["urls"])) != 3:
        raise ValueError("Expected exactly three distinct approved URLs")
    if (
        ledger["plan_sha256"] != sha(plan_bytes)
        or ledger["terminal_status"] != "approved_three_url_queue_exhausted"
    ):
        raise ValueError("Source job is not a completed replay of frozen plan")
    requests = ledger["requests"]
    if [r["url"] for r in requests] != plan["urls"]:
        raise ValueError("Source request order differs from approved URL queue")
    assets, previous_end, total = {}, None, 0
    for response in requests:
        if (
            response.get("status") != 200
            or response.get("error")
            or response["response_url"] != response["url"]
            or "text/html" not in response["content_type"]
        ):
            raise ValueError("Source HTTP error, redirect or unexpected response")
        start, end = response["request_started_monotonic"], response["request_finished_monotonic"]
        if (
            not math.isfinite(start)
            or not math.isfinite(end)
            or end < start
            or (previous_end is not None and start - previous_end < 1)
        ):
            raise ValueError("Source pacing or request clock changed")
        previous_end = end
        path = Path(response["path"])
        if path.is_absolute() or ".." in path.parts or response["path"] in assets:
            raise ValueError("Unsafe or repeated source path")
        raw = (raw_root / path).read_bytes()
        if sha(raw) != response["sha256"] or len(raw) != response["bytes"] or len(raw) > 100000:
            raise ValueError("Pinned HTML changed or body cap exceeded")
        total += len(raw)
        assets[response["path"]] = raw
    if total != ledger["actual_body_bytes"] or total > 300000:
        raise ValueError("Actual byte ledger does not match verified HTML")
    if project_root is not None:
        for pin in plan["ancestor_pins"]:
            path = Path(pin["path"])
            if path.is_absolute() or ".." in path.parts:
                raise ValueError("Unsafe source ancestor path")
            if sha((Path(project_root) / path).read_bytes()) != pin["sha256"]:
                raise ValueError("Immutable parent source/catalogue changed")
    elif plan["ancestor_pins"]:
        raise ValueError("Project root required to check immutable source ancestors")
    return assets


def load(project_root, raw_root, salt, *, review=None, plan_bytes=None, ledger=None):
    """Return complete-published-list rows and selected-leading-list rows separately."""
    review = review or json.loads(REVIEW.read_text())
    plan_bytes = plan_bytes if plan_bytes is not None else PLAN.read_bytes()
    ledger = ledger or json.loads(LEDGER.read_text())
    assets = verify_replay(plan_bytes, ledger, raw_root, project_root)
    if sha((json.dumps(ledger, indent=2) + "\n").encode()) != review["ledger_sha256"]:
        raise ValueError("Immutable source ledger changed")
    for pin in review.get("producer_module_pins", []):
        if sha((Path(project_root) / pin["path"]).read_bytes()) != pin["sha256"]:
            raise ValueError("Parent source parser changed")
    if sha(salt) != review["participant_salt_sha256"]:
        raise ValueError("Parent pseudonymisation salt changed")
    if review["plan_sha256"] != sha(plan_bytes):
        raise ValueError("Review is not bound to approved source plan")
    complete, partial = [], []
    for event in review["events"]:
        raw = assets[event["source_asset_path"]]
        if sha(raw) != event["source_asset_sha256"]:
            raise ValueError("Reviewed event does not match source HTML")
        rows = parse_event(raw.decode(), event, salt)
        for row in rows:
            full = (
                event["published_roster_scope"]
                == "complete_published_rank_sequence_including_zeros"
            )
            row.update(
                collection_job="ukcp_three_published_qualifiers_20261130",
                published_roster_scope=event["published_roster_scope"],
                source_declared_capacity=event["source_declared_capacity"],
                omitted_capacity_entries_not_zero=(
                    event["source_declared_capacity"] - event["reviewed_published_rank_count"]
                )
                if event["source_declared_capacity"] is not None
                else None,
                initial_entry_list_independently_crosschecked=False,
                usable_source_conditional_team_event_weight_without_hour_inference=full,
                usable_in_complete_published_roster_event_model=full,
                outcome_selection="full_published_rank_sequence_with_zero_scores"
                if full
                else "published_leading_scores_only_outcome_selected_subset",
                reported_protocol_format_hours=48,
                reported_protocol_format_basis="current_general_qualifier_rules_nominal48h_host_timing_exceptions_allowed_event_specific_declaration_unknown",
                protocol_version_applicability="Currentrules not independently versionbound toMay/June2026; earlierBerners1lbscore conflicts withcurrent>5lbminimum. No sourcecorrection.",
            )
            (complete if full else partial).append(row)
    rows = complete + partial
    audit = {
        "format": "fishtactix.ukcp-three-qualifiers-audit/v1",
        "requests": len(ledger["requests"]),
        "actual_body_bytes": ledger["actual_body_bytes"],
        "terminal_status": ledger["terminal_status"],
        "minimum_post_response_pause_seconds": min(
            b["request_started_monotonic"] - a["request_finished_monotonic"]
            for a, b in zip(ledger["requests"][:-1], ledger["requests"][1:], strict=True)
        ),
        "published_pair_event_outcomes": len(rows),
        "complete_published_rank_sequence_outcomes": len(complete),
        "partial_leading_score_outcomes_not_full_cohorts": len(partial),
        "event_clusters": len(review["events"]),
        "explicit_zero_eligible_scores_not_zero_bites": sum(
            r["outcome"]["explicit_zero_eligible_weight"] for r in rows
        ),
        "omitted_capacity_entries_not_assigned_zero": sum(
            e["source_declared_capacity"] - e["reviewed_published_rank_count"]
            for e in review["events"]
            if e["source_declared_capacity"] is not None
        ),
        "actual_clock_or_rodtime_inferred": False,
        "quota_added": 0,
        "groups_assigned": 0,
        "source_published_pair_hashes": len({r["reported_pair_cluster_id"] for r in rows}),
        "by_event": {
            e["event_id"]: {
                "published_rows": e["reviewed_published_rank_count"],
                "source_declared_capacity": e["source_declared_capacity"],
                "published_roster_scope": e["published_roster_scope"],
            }
            for e in review["events"]
        },
    }
    audit["response_statuses"] = dict(Counter(r["outcome"]["kind"] for r in rows))
    return complete, partial, audit
