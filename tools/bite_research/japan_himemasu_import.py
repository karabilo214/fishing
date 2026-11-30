"""Read-only adapter for the pinned Himemasu monthly extension.

Returns additions only. Existing source records, including manual scope reviews,
are never mutated or replaced. No downloader or write-producing verifier is used.
"""

from __future__ import annotations

import copy
import json
from pathlib import Path

from . import japan_reports
from .japan_himemasu_collection import consume, sha, validate_plan

CONTRACT = Path(__file__).with_name("japan_himemasu_import.json")
POLICY_URL = "https://castingnet.jp/robots.txt"


def resolve(root, recorded, data_root=None):
    path = Path(recorded)
    if path.is_absolute() or ".." in path.parts:
        raise ValueError("Unsafe recorded source path")
    if path.parts and path.parts[0] == "research-data":
        return Path(data_root or Path(root) / "research-data").joinpath(*path.parts[1:])
    return Path(root) / path


def checked_bytes(root, pin, data_root=None):
    raw = resolve(root, pin["path"], data_root).read_bytes()
    if sha(raw) != pin["sha256"] or ("bytes" in pin and len(raw) != pin["bytes"]):
        raise ValueError("Pinned input SHA/length changed")
    return raw


def checked_policy(root, plan, erratum, data_root=None):
    if (
        plan["policy_pin"]["url"] != POLICY_URL
        or erratum["correct_casting_prior_evidence"]["url"] != POLICY_URL
    ):
        raise ValueError("Casting policy origin mismatch")
    fresh = erratum["fresh_check"]
    if (
        fresh.get("status") != "completed"
        or fresh.get("http_status") != 404
        or fresh.get("url") != POLICY_URL
        or fresh.get("final_url") != POLICY_URL
    ):
        raise ValueError("Correct-origin completed Casting404 check required")
    if fresh.get("actual_response_bytes_read") != 0 or fresh.get(
        "response_bytes_read_sha256"
    ) != sha(b""):
        raise ValueError("Fresh policy byte provenance differs")
    ancestor = erratum["correct_casting_prior_evidence"]["ancestor"]
    if ancestor != plan["policy_pin"].get("ancestor_evidence"):
        raise ValueError("Policy ancestor is not the planned source")
    prior = json.loads(checked_bytes(root, ancestor, data_root))
    if prior.get("robots_http_status") != 404:
        raise ValueError("Casting ancestor did not establish absent robots")
    if (
        erratum["incorrect_reference"].get("actual_origin_url")
        != "https://saigai.gsi.go.jp/robots.txt"
    ):
        raise ValueError("GSI provenance correction missing")


def replay_verified(root, contract, *, data_root=None):
    """Pure consume replay: no verify_offline(), temporary files, or network."""
    objects = {
        role: json.loads(checked_bytes(root, pin, data_root))
        for role, pin in contract["inputs"].items()
    }
    plan, snapshot, audit = objects["plan"], objects["snapshot"], objects["audit"]
    validate_plan(plan)
    for pin in plan["ancestors"]:
        checked_bytes(root, pin, data_root)
    checked_policy(root, plan, objects["erratum"], data_root)
    if (
        snapshot["plan_sha256"] != contract["inputs"]["plan"]["sha256"]
        or snapshot["status"] != "queue_exhausted"
        or audit["status"] != "queue_exhausted"
        or snapshot["quota_added"] != 0
    ):
        raise ValueError("Snapshot plan/completion provenance differs")
    if (
        len(snapshot["pages"]) > plan["max_html"]
        or sum(a["bytes"] for a in snapshot["pages"] if not a["reused"]) > plan["max_new_bytes"]
    ):
        raise ValueError("Snapshot exceeds frozen source bounds")
    replay = {
        "month_index": 0,
        "page": 1,
        "next_url": None,
        "pages": [],
        "reports": {},
        "completed_months": [],
    }
    for asset in snapshot["pages"]:
        raw = checked_bytes(root, asset, data_root)
        consume(replay, plan, asset, raw)
    if (
        replay["month_index"] != len(plan["queue"])
        or replay["next_url"] is not None
        or sorted(replay["reports"]) != snapshot["report_ids"]
        or replay["pages"] != snapshot["pages"]
        or len(replay["reports"]) != audit["unique_source_report_ids"]
        or len(replay["completed_months"]) != audit["completed_months"]
    ):
        raise ValueError("Pure replay differs from source snapshot/audit")
    derived = {
        "assets": [
            {
                "path": str(resolve(root, a["path"], data_root)),
                "url": a["url"],
                "bytes": a["bytes"],
                "sha256": a["sha256"],
                "source": "casting_staff_reports",
            }
            for a in snapshot["pages"]
        ],
        "download_budget_bytes": sum(a["bytes"] for a in snapshot["pages"]),
        "rights_status": "public_factual_research_only_licence_unresolved",
        "attribution": "Casting published staff reports; pinned paired-month Himemasu source extension.",
    }
    return objects, replay, derived


def identity_factory(source, key, kind, region, waterbody, **values):
    return {
        "source_id": source,
        "unit_key": str(key),
        "kind": kind,
        "region": region,
        "waterbody_key": waterbody,
        **values,
    }


def source_facts(row):
    context = row["context"]
    return {
        "local_date": row["local_date"],
        "catches": row["outcomes"]["reported_catches"],
        **{
            field: context.get(field)
            for field in (
                "author_hash",
                "source_fields",
                "reported_window_seconds",
                "companions_status",
                "source_field_conflicts",
            )
        },
    }


def additions_only(baseline, extension, factory, *, existing_records=None):
    base = {r["unit_key"]: r for r in baseline}
    extra = {r["unit_key"]: r for r in extension}
    if len(base) != len(baseline) or len(extra) != len(extension):
        raise ValueError("Duplicate canonical Casting report identity")
    overlap = set(base) & set(extra)
    for key in overlap:
        if source_facts(base[key]) != source_facts(extra[key]):
            raise ValueError("Existing report source facts conflict; do not overwrite its review")
    existing = (
        set(base)
        if existing_records is None
        else {
            str(r["unit_key"])
            for r in existing_records
            if r["source_id"] == "casting_staff_reports"
        }
    )
    if not set(base) <= existing:
        raise ValueError("Integrate the complete baseline before its extension")
    output = []
    for key in sorted(set(extra) - existing):
        row = copy.deepcopy(extra[key])
        row.update(
            country=None,
            region="Unresolved",
            effort=None,
            effort_unit=None,
            rate_ready=False,
            target_taxa=[],
            target_group_override=None,
        )
        row["flags"] += [
            "partial_himemasu_extension_unreviewed_scope",
            "reported_clock_not_individual_effort",
            "fishing_country_unverified",
        ]
        row["context"]["himemasu_monthly_import"] = {
            "scope_review_status": "unreviewed_personal_party_and_endpoint",
            "feeding_group_assigned": False,
            "quota_added": 0,
            "archive_origin": {"country_code": "JP", "role": "archive_origin_not_fishing_country"},
        }
        args = [
            row.pop(field) for field in ("source_id", "unit_key", "kind", "region", "waterbody_key")
        ]
        output.append(factory(*args, **row))
    return output, {
        "baseline_reports": len(base),
        "extension_reports": len(extra),
        "existing_source_overlap_preserved": len(overlap),
        "new_source_identities_relative_to_baseline": len(set(extra) - set(base)),
        "source_union_reports": len(set(base) | set(extra)),
        "already_integrated_additions_skipped": len((set(extra) - set(base)) & existing),
        "returned_additions": len(output),
        "existing_records_mutated": False,
        "quota_added": 0,
        "effort_inferred": False,
        "verified_sessions_created": 0,
    }


def load_batch(root, factory, *, existing_records=None, data_root=None, contract=None):
    """root is the project root; data_root may be a differently named corpus directory."""
    contract = json.loads(CONTRACT.read_text()) if contract is None else contract
    objects, replay, derived = replay_verified(root, contract, data_root=data_root)
    baseline_catalogue = objects["baseline_catalogue"]
    baseline, _, _ = japan_reports.load_batch(
        resolve(root, "research-data/japan-reports-20261130", data_root),
        identity_factory,
        catalogue=baseline_catalogue,
    )
    extension, _, _ = japan_reports.load_batch(Path(root), identity_factory, catalogue=derived)
    if {r["unit_key"] for r in extension} != set(replay["reports"]):
        raise ValueError("Derived loader does not match pure source replay")
    rows, audit = additions_only(baseline, extension, factory, existing_records=existing_records)
    for key, expected in contract["expected_source_counts"].items():
        if audit[key] != expected:
            raise ValueError("Frozen source-union counts differ")
    audit.update(
        format="fishtactix.himemasu-readonly-import-audit/v1",
        pure_replay_equal=True,
        writes=0,
        network_calls=0,
        source_pages=len(objects["snapshot"]["pages"]),
        rights_status="public_factual_research_only_licence_unresolved",
    )
    inventory = [
        {
            "source": "casting_staff_reports",
            "path": str(Path(a["path"]).relative_to("research-data")),
            "url": a["url"],
            "bytes": a["bytes"],
            "sha256": a["sha256"],
            "license": None,
            "attribution": derived["attribution"],
            "collection_snapshot_sha256": contract["inputs"]["snapshot"]["sha256"],
            "reused_in_collection": a["reused"],
            "native_report_rows_not_new_sessions": a["inspection"]["source_report_count"],
        }
        for a in objects["snapshot"]["pages"]
    ]
    return rows, audit, inventory
