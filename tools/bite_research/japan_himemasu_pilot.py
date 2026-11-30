"""Describe bounded Himemasu discovery without treating catch filters as intent."""

from __future__ import annotations

import hashlib
from collections import Counter
from urllib.parse import parse_qs, urlsplit

ALIASES = frozenset({"ヒメマス", "チップ"})
REVIEWED_COMPOUND_TARGETS = {
    "ヒメマスからのワカサギ": "sequential_target_unsplit",
    "ヒメマス～ワカサギ": "sequential_target_unsplit",
    "ヒメマス、ホンマス": "mixed_target_not_separated",
}
LAKES = ("支笏湖", "西湖", "屈斜路湖", "十和田湖", "芦ノ湖", "湯ノ湖", "岩洞湖", "洞爺湖")


def target_kind(label):
    if label in ALIASES:
        return "single_explicit_target"
    return REVIEWED_COMPOUND_TARGETS.get(label, "not_explicitly_reviewed_himemasu_target")


def query_period_check(url, rows):
    """The requested URL is not proof that the provider applied its date filter."""
    query = parse_qs(urlsplit(url).query)
    expected = query.get("choko_ys", [None])[0]
    years = sorted({r["local_date"][:4] for r in rows if r.get("local_date")})
    return {
        "requested_year": expected,
        "returned_source_years": years,
        "requested_year_conflicts_with_returned_dates": bool(
            expected and any(y != expected for y in years)
        ),
        "historical_filter_success_not_assumed": True,
    }


def check_discovery_assets(assets):
    if len(assets) > 6 or sum(a["bytes"] for a in assets) > 1_000_000:
        raise ValueError("Discovery exceeds six HTML/one-MB cap")
    for asset in assets:
        url = urlsplit(asset["url"])
        if (
            url.scheme != "https"
            or url.netloc != "castingnet.jp"
            or url.path != "/choka/search.php"
        ):
            raise ValueError("Unexpected discovery host/path")


def prepare_pilot(records, existing_ids, *, max_reports=20):
    """Records include separately checked source metadata and source-instance SHAs."""
    if not 0 < max_reports <= 20:
        raise ValueError("Pilot cap must not exceed20 reports")
    unique = {}
    for row in records:
        identifier = row["report_id"]
        comparable = {
            key: row.get(key)
            for key in (
                "local_date",
                "source_target_label",
                "source_time_label",
                "reported_window_seconds",
                "catches",
                "author_hash",
            )
        }
        if identifier in unique:
            other = unique[identifier]
            if comparable != other["comparison"]:
                raise ValueError("Conflicting source instance for same report")
            other["instances"].extend(row["source_instances"])
        else:
            unique[identifier] = {
                "comparison": comparable,
                "row": row,
                "instances": list(row["source_instances"]),
            }
    # Current metadata, never the requested query year, orders this bounded pilot.
    selected = sorted(
        unique, key=lambda key: (unique[key]["row"].get("local_date") or "", key), reverse=True
    )[:max_reports]
    output = []
    for key in selected:
        item = unique[key]
        row = item["row"]
        label = row.get("source_target_label")
        kind = target_kind(label)
        catches = [c for c in row["catches"] if c["source_taxon"] in ALIASES]
        instances = {tuple(sorted(a.items())) for a in item["instances"]}
        output.append(
            {
                "source_id": "casting_staff_reports",
                "report_id": key,
                "source_instances": [dict(a) for a in sorted(instances)],
                "already_in_existing8922": key in existing_ids,
                "local_date": row["local_date"],
                "source_target_label": label,
                "target_kind": kind,
                "himemasu_catches": catches,
                "source_time_label": row.get("source_time_label"),
                "reported_window_seconds": row.get("reported_window_seconds"),
                "author_pseudonym_hash": row.get("author_hash"),
                "companions_status": row.get("companions_status", "not_reported"),
                "public_waterbody_name_candidates": [
                    lake for lake in LAKES if lake in (row.get("source_place") or "")
                ],
                "source_place_fingerprint": hashlib.sha256(
                    (row.get("source_place") or "").encode()
                ).hexdigest(),
                "masks": {
                    "explicit_himemasu_target": kind != "not_explicitly_reviewed_himemasu_target",
                    "single_target_with_reported_clock": kind == "single_explicit_target"
                    and bool(row.get("reported_window_seconds")),
                    "compound_target_with_reported_clock_unsplit": kind
                    in REVIEWED_COMPOUND_TARGETS.values()
                    and bool(row.get("reported_window_seconds")),
                    "reported_himemasu_count_or_range": any(
                        c.get("reported_total") is not None or c.get("reported_range") is not None
                        for c in catches
                    ),
                },
                "quantity_owner": "unreviewed_not_inferred_from_table_or_companions",
                "clock_scope": "whole_source_report_window_not_assigned_to_each_target",
                "individual_diet_observed": False,
                "spawning_state": None,
                "method": None,
                "oxygen": None,
                "fishing_depth": None,
                "verified_fishing_coordinates": None,
                "licence_status": "existing_provider_review_no_new_reuse_right_inferred",
                "quota_added": 0,
            }
        )
    audit = {
        "format": "fishtactix.japan-himemasu-bounded-pilot-audit/v1",
        "unique_source_reports_seen": len(unique),
        "pilot_reports": len(output),
        "previously_cached_reports": sum(r["already_in_existing8922"] for r in output),
        "new_report_identities_in_pilot": sum(not r["already_in_existing8922"] for r in output),
        "target_kinds": dict(Counter(r["target_kind"] for r in output)),
        "masks": dict(Counter(k for r in output for k, v in r["masks"].items() if v)),
        "quantity_scope": "All source quantities preserved; table or search presence does not establish individual ownership or intent.",
        "cross_region_validation_performed": False,
        "verified_sessions_created": 0,
        "quota_added": 0,
        "model_calls": 0,
    }
    return output, audit
