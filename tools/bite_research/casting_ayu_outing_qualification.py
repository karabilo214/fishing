"""Approved source-reported outing protocol; no personal/natural-catch inference."""

from __future__ import annotations

import copy
import hashlib
import re
from pathlib import Path

from . import casting_ayu_report_window as frozen

PROTOCOL = "casting_ayu_source_reported_outing_quantity_per_declared_window_v1"
FROZEN_SHA = "0548042548c97bf245b51d8d351ecaa86a588144eeef99ce308dcdb9ec0ca3e7"


def apply(rows):
    """Retain all inputs, qualifying only the explicit source-bound reported protocol."""
    result = copy.deepcopy(rows)
    seen = set()
    for row in result:
        identity = (row["source_id"], row["unit_key"])
        if identity in seen:
            raise ValueError("Duplicated source report in qualification input")
        seen.add(identity)
        q = row["context"].get("casting_ayu_report_window")
        if not q or row["source_id"] != "casting_staff_reports":
            continue
        ready = (
            q["protocol"] == PROTOCOL
            and q["protocol_ready"]
            and q["typical_river_growth_stage_herbivore_profile_applicable"]
            and not q["guard_flags"]
            and not q["strata"]["confirmed_foul_only"]
        )
        if not ready:
            continue
        context = row["context"]
        source = [
            v
            for v in row["outcomes"]["reported_catches"]["entries"]
            if frozen.normalized(v["source_taxon"]) in {"アユ", "鮎"}
        ]
        if (
            len(source) != 1
            or source != q["source_components"]
            or source[0]["reported_total"] != q["source_quantity"]
            or type(q["source_quantity"]) is not int
            or q["source_quantity"] <= 0
            or source[0]["reported_range"] is not None
            or type(q["reported_elapsed_seconds"]) is not int
            or q["reported_elapsed_seconds"] <= 0
            or q["reported_elapsed_seconds"] != context["reported_window_seconds"]
            or q["source_report_id"] != row["unit_key"]
            or not re.fullmatch(r"[0-9a-f]{64}", q["source_asset_sha256"])
            or not re.fullmatch(r"[0-9a-f]{64}", q["conservative_source_cluster_id"])
            or not row["local_date"]
            or context.get("source_field_conflicts")
            or context["source_target_label"] not in frozen.LABELS
        ):
            raise ValueError("Reported quantity/window/source binding changed")
        context.setdefault(
            "casting_ayu_prior_qualification_state",
            {
                key: {"present": key in row, "value": copy.deepcopy(row.get(key))}
                for key in ("kind", "rate_ready", "effort", "effort_unit", "flags")
            },
        )
        if "flags" in row:
            row["flags"] = [flag for flag in row["flags"] if flag != "not_quota_qualified"]
        context.update(
            {
                "qualification_protocol": PROTOCOL,
                "probable_shared_outing_cluster_hash": q["conservative_source_cluster_id"],
                "probable_shared_outing_cluster_basis": "conservative_union_same_reported_author_day_OR_exact_reported_place_day_plus_checked_reciprocal_links",
                "probable_shared_outing_cluster_is_proven_party_identity": False,
                "reported_fishing_outing_session": True,
                "physical_single_outing_independently_verified": False,
                "ecological_independence_proven": False,
                "rate_ready_semantics": "source_reported_outing_quantity_per_declared_window_seconds_only",
                "positive_publication_partial_use": True,
                "unconditional_binary_success_probability_supported": False,
                "personal_natural_capture_CPUE_supported": False,
            }
        )
        row["outcomes"]["reported_outing_quantity"] = {
            "count": q["source_quantity"],
            "response_kind": "source_reported_outing_quantity",
            "precision": "exact_source_reported_point",
            "count_basis": q["count_basis"],
            "actor_scope": q["actor_scope"],
            "source_report_id": q["source_report_id"],
            "source_asset_sha256": q["source_asset_sha256"],
            "source_components": copy.deepcopy(q["source_components"]),
            "evidence_field_locators": copy.deepcopy(q["evidence_field_locators"]),
            "strata": copy.deepcopy(q["strata"]),
            "natural_capture_count_verified": False,
            "companions_status": q["companions_status"],
            "declared_window_seconds": q["reported_elapsed_seconds"],
            "declared_window_is_not_person_or_rod_seconds": True,
        }
        row.update(
            kind="angling_session",
            rate_ready=True,
            effort=q["reported_elapsed_seconds"],
            effort_unit="source_reported_outing_window_seconds",
        )
    qualified = [
        r
        for r in result
        if r["context"].get("reported_fishing_outing_session")
        and r["context"].get("qualification_protocol") == PROTOCOL
    ]
    return result, {
        "input_records": len(rows),
        "retained_records": len(result),
        "qualified_reported_outings": len(qualified),
        "conservative_qualified_clusters": len(
            {r["context"]["probable_shared_outing_cluster_hash"] for r in qualified}
        ),
        "qualified_missing_author": sum(not r["context"].get("author_hash") for r in qualified),
        "nonready_records_unchanged": sum(a == b for a, b in zip(rows, result, strict=True)),
        "protocol": PROTOCOL,
        "source_quantity_not_personal_natural_capture_count": True,
        "quota_automatically_added": 0,
        "new_source_units": 0,
        "http_calls": 0,
    }


def load_extension(factory, existing_records, root=frozen.ROOT, data_root=None):
    """Pure replay existing-only overlays, then apply the approved qualification."""
    if hashlib.sha256(Path(frozen.__file__).read_bytes()).hexdigest() != FROZEN_SHA:
        raise ValueError("Frozen reported-window adapter changed")
    rows, source_audit, inventory = frozen.load_extension(
        factory, existing_records, root, data_root
    )
    qualified, audit = apply(rows)
    audit["frozen_source_replay"] = source_audit
    return qualified, audit, inventory
