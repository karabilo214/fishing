"""Verify a frozen source-hash sample and preserve typed partial report evidence."""

from __future__ import annotations

import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from . import japan_reports
from .japan_preparation import review_index
from .japan_scope import SCOPES, TEMPORAL_SCOPES, blocks, field_values, normalized
from .japan_scope_batch2 import WINDOW_SCOPES, id_set_sha256, verify_author_prefix
from .japan_scope_batch6 import FEATURE_MASKS

REVIEW = Path(__file__).with_name("japan_scope_batch7.json")
SELECTION = Path(__file__).with_name("japan_scope_batch7_selection.json")

QUOTAS = (("ayu", 24), ("wakasagi", 12), ("herabuna", 12))


def tier(row):
    if row["reported_window_seconds"] and (
        "explicit_none_companion_field_not_whole_trip_proof" in row["candidate_flags"]
    ):
        return 0
    return 1 if row["reported_window_seconds"] else 2


def verify_queue_selection(queue_bytes, selection, previous_ids):
    """Reproduce selection without inspecting quantities, success or narrative."""
    if hashlib.sha256(queue_bytes).hexdigest() != selection["queue_sha256"]:
        raise ValueError("Frozen queue changed")
    if id_set_sha256(previous_ids) != selection["previous_review_id_set_sha256"]:
        raise ValueError("Previous reviewed source IDs changed")
    if len(set(previous_ids)) != selection["excluded_gold_count"]:
        raise ValueError("Previous review cardinality changed")
    queue = json.loads(queue_bytes)
    chosen = []
    for profile, count in QUOTAS:
        eligible = [
            r for r in queue if r["profile_id"] == profile and r["report_id"] not in previous_ids
        ]
        ordered = sorted(
            eligible,
            key=lambda r: (
                tier(r),
                hashlib.sha256(
                    (
                        selection["seed"] + ":" + r["source_asset_sha256"] + ":" + r["report_id"]
                    ).encode()
                ).hexdigest(),
            ),
        )
        if len(ordered) < count:
            raise ValueError("Selected source availability is insufficient")
        chosen.extend(
            {
                k: r[k]
                for k in (
                    "report_id",
                    "profile_id",
                    "group_candidate",
                    "source_asset_path",
                    "source_asset_sha256",
                )
            }
            | {"selection_tier": tier(r)}
            for r in ordered[:count]
        )
    if chosen != selection["selected_source_assets"]:
        raise ValueError("Source-hash selection order or source changed")
    return chosen


def verify_previous_pins(project_root, selection):
    """Check old review files without modifying them."""
    previous = []
    for pin in selection["previous_review_pins"]:
        raw = (project_root / pin["path"]).read_bytes()
        if hashlib.sha256(raw).hexdigest() != pin["sha256"]:
            raise ValueError("Previous review bytes changed")
        payload = json.loads(raw)
        previous += payload["reports"] + payload.get("supplemental_unmapped_target_reports", [])
    return previous


def review_batch(root, review, previous, catalogue, target_review, selection):
    """Pure source replay; repeated identical catch rows remain one source outcome."""
    old_ids = {r["report_id"] for r in previous["reports"]}
    if id_set_sha256(old_ids) != review["previous_review_id_set_sha256"]:
        raise ValueError("Previous reviewed source IDs changed")
    chosen = selection["selected_source_assets"]
    expected_ids = [r["report_id"] for r in chosen]
    if [r["report_id"] for r in review["reports"]] != expected_ids or len(
        set(expected_ids)
    ) != review["expected_report_count"]:
        raise ValueError("Review differs from frozen source order")
    if old_ids.intersection(expected_ids):
        raise ValueError("Review overlaps previous sources")
    assets = {r["path"]: r for r in catalogue["assets"]}
    profiles = review_index(target_review)
    output = []
    for item, selected in zip(review["reports"], chosen, strict=True):
        for key in ("source_asset_path", "source_asset_sha256", "profile_id", "group_candidate"):
            if item[key] != selected[key]:
                raise ValueError("Frozen source changed")
        if item["catch_scope"] not in SCOPES or item["temporal_scope"] not in TEMPORAL_SCOPES:
            raise ValueError("Unknown scope")
        for key in ("individual_reported_count", "party_reported_count", "explicit_party_size"):
            if item[key] is not None and (type(item[key]) is not int or item[key] < 0):
                raise ValueError("Invalid reviewed quantity")
        asset = assets[item["source_asset_path"]]
        raw = (root / item["source_asset_path"]).read_bytes()
        if (
            hashlib.sha256(raw).hexdigest() != item["source_asset_sha256"]
            or asset["sha256"] != item["source_asset_sha256"]
        ):
            raise ValueError("Pinned source hash changed")
        found = blocks(raw.decode(), item["report_id"])
        if len(found) != 1:
            raise ValueError("Ambiguous source report")
        source = list(japan_reports.reports('<div class="result_detail">' + found[0]))
        if len(source) != 1:
            raise ValueError("Source identity ambiguous")
        source = source[0]
        for key in (
            "source_id",
            "report_id",
            "source_url",
            "local_date",
            "reported_window_seconds",
        ):
            if source[key] != item[key]:
                raise ValueError("Source identity, date or elapsed window changed")
        fields = source["source_fields"]
        if fields.get("時間") != item["source_time_label"]:
            raise ValueError("Source clock changed")
        profile = profiles.get(normalized(fields.get("釣種")))
        if (
            not profile
            or profile["id"] != item["profile_id"]
            or profile["group_candidate"] != item["group_candidate"]
        ):
            raise ValueError("Target is not explicit")
        catches = [
            c
            for c in source["catches"]
            if normalized(c["source_taxon"]) in {normalized(v) for v in profile["catch_aliases"]}
        ]
        if not catches or any(c != catches[0] for c in catches):
            raise ValueError("Distinct ambiguous target rows cannot be pooled")
        catch = catches[0]
        if len(catches) != item["source_table_identical_row_occurrences"]:
            raise ValueError("Repeated table row provenance changed")
        if (
            catch["reported_total"] != item["table_target_count"]
            or ([catch["reported_range"]] if catch["reported_range"] else [])
            != item["table_target_ranges"]
        ):
            raise ValueError("Source table quantity changed")
        narrative = normalized(
            " ".join(
                japan_reports.plain(p)
                for p in re.findall(
                    r'<p\b[^>]*class="[^"]*\btext\b[^"]*"[^>]*>(.*?)</p>', found[0], re.S
                )
            )
        )
        for locator in item["narrative_locators"]:
            if not locator or len(locator) > 45 or normalized(locator) not in narrative:
                raise ValueError("Reviewed locator absent")
        for fact in item["reported_phase_facts"]:
            if fact["locator"] not in item["narrative_locators"]:
                raise ValueError("Phase fact lacks verified locator")
        if item.get("author_prefix_verification_locator"):
            verify_author_prefix(root, item)
        if item["source_public_waterbody_fragment"] not in fields.get("釣り場など", ""):
            raise ValueError("Venue fragment changed")
        if (
            item["bait_context"]["source_label"] != fields.get("エサ")
            or item["bait_context"]["initial_live_decoy_count"] is not None
        ):
            raise ValueError("Unverified bait inventory")
        masks = item["feature_masks"]
        if set(masks) != FEATURE_MASKS or any(type(v) is not bool for v in masks.values()):
            raise ValueError("Explicit unknown feature masks required")
        present = {
            "target_taxon_declared": bool(fields.get("釣種")),
            "local_date_reported": bool(source["local_date"]),
            "reported_elapsed_window_present": bool(source["reported_window_seconds"]),
            "weather_text_reported": bool(fields.get("天気")),
        }
        if any(masks[k] != present.get(k, False) for k in masks):
            raise ValueError("Unverified structured feature")
        if item["window_alignment"] not in WINDOW_SCOPES:
            raise ValueError("Unknown clock alignment")
        if item["venue_context"]["source_label"] != fields.get("釣り場など"):
            raise ValueError("Source venue label changed")
        disposition = item["capture_disposition"]
        if disposition["status"] not in {"not_reported", "gifted_catch_reported"}:
            raise ValueError("Unverified capture disposition")
        if any(
            disposition[k] is not None for k in ("retained_count", "released_count", "held_count")
        ):
            raise ValueError("No exact disposition inventory was established")
        if any(loc not in item["narrative_locators"] for loc in disposition["locators"]):
            raise ValueError("Disposition lacks verified locator")
        if disposition["status"] == "not_reported" and disposition["locators"]:
            raise ValueError("Unknown disposition cannot carry an assertion")
        method = item.get("source_method_claim")
        if method:
            container = (
                fields.get("釣種", "") if method["basis"] == "source_target_field" else narrative
            )
            if (
                method["basis"] not in {"source_target_field", "narrative_locator"}
                or method["label"] not in container
            ):
                raise ValueError("Source method claim absent")
        if (
            "source_companions_status" in item
            and item["source_companions_status"] != source["companions_status"]
        ):
            raise ValueError("Companion declaration status changed")
        n = item["individual_reported_count"]
        aligned = n is not None and (
            n == catch["reported_total"]
            or any(lo <= n <= hi for lo, hi in item["table_target_ranges"])
        )
        usable = (
            item["catch_scope"] == "individual"
            and aligned
            and bool(item["reported_window_seconds"])
            and item["window_alignment"] == "declared_window_no_specific_conflict"
        )
        closed = usable and item["temporal_scope"] == "explicit_ending"
        bounded = usable and item["temporal_scope"] == "bounded_interval_result"
        output.append(
            item
            | {
                "individual_quantity_window_review_supported": usable,
                "individual_closed_reported_interval_review_supported": closed,
                "individual_bounded_interval_result_review_supported": bounded,
                "reported_elapsed_individual_catch_per_hour": n
                * 3600
                / item["reported_window_seconds"]
                if closed or bounded
                else None,
                "effort_basis": "reported_elapsed_clock_window_not_net_active_rod_time",
                "binary_trip_success_calibration": False,
                "quota_added": 0,
            }
        )
    by_id = {r["report_id"]: r for r in output}
    for row in output:
        for link in row["checked_peer_links"]:
            other = by_id.get(link["report_id"])
            if not other or link["kind"] != "mutual_companions_same_public_venue_day":
                raise ValueError("Unverified peer relationship")
            if {"report_id": row["report_id"], "kind": link["kind"]} not in other[
                "checked_peer_links"
            ]:
                raise ValueError("Peer relationship is not reciprocal")
            pair = []
            for current in (row, other):
                doc = (root / current["source_asset_path"]).read_text()
                pair.append(blocks(doc, current["report_id"])[0])
            if row["local_date"] != other["local_date"] or field_values(
                pair[0], "釣り場など"
            ) != field_values(pair[1], "釣り場など"):
                raise ValueError("Peer date or venue mismatch")
            for a, b in (pair, pair[::-1]):
                authors, companions = field_values(a, "釣行者"), field_values(b, "同行者")
                if not authors or not any(
                    name in entry for name in authors for entry in companions
                ):
                    raise ValueError("Peer source authors are not mutually declared companions")
    audit = {
        "format": "fishtactix.japan-scope-batch7-audit/v1",
        "reviewed_reports": len(output),
        "previous_review_reports": len(old_ids),
        "overlap_with_previous_review": 0,
        "groups": {},
        "quota_added": 0,
        "verified_sessions_added": 0,
        "unknown_covariates_do_not_reject_whole_row": True,
        "environmental_independence_established": False,
    }
    for group in sorted({r["group_candidate"] for r in output}):
        rows = [r for r in output if r["group_candidate"] == group]
        audit["groups"][group] = {
            "reviewed": len(rows),
            "personal_quantity_clock": sum(
                r["individual_quantity_window_review_supported"] for r in rows
            ),
            "closed": sum(r["individual_closed_reported_interval_review_supported"] for r in rows),
            "bounded": sum(r["individual_bounded_interval_result_review_supported"] for r in rows),
            "scopes": dict(Counter(r["catch_scope"] for r in rows)),
        }
    audit.update(
        source_assets_verified=len({r["source_asset_sha256"] for r in output}),
        checked_shared_outing_pairs=sum(len(r["checked_peer_links"]) for r in output) // 2,
        whole_trip_zero_outcomes=sum(
            r["catch_scope"] == "individual"
            and r["individual_reported_count"] == 0
            and r["temporal_scope"] in {"explicit_ending", "bounded_interval_result"}
            for r in output
        ),
        phase_facts_preserved=sum(len(r["reported_phase_facts"]) for r in output),
        identical_repeated_target_table_reports=sum(
            r["source_table_identical_row_occurrences"] > 1 for r in output
        ),
        elapsed_only_closed_or_bounded=sum(
            r["individual_closed_reported_interval_review_supported"]
            or r["individual_bounded_interval_result_review_supported"]
            for r in output
        ),
        net_active_rod_time_required=False,
        whole_bite_probability_supported=False,
    )
    return output, audit
