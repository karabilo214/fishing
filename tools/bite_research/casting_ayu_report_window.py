"""Read-only reported-quantity/window overlays; never personal natural-catch CPUE."""

from __future__ import annotations

import copy
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from . import japan_reports
from .japan_scope import blocks, normalized

PROTOCOL = "casting_ayu_source_reported_outing_quantity_per_declared_window_v1"
LABELS = {"アユ", "鮎", "鮎友釣り", "アユ友釣り"}
MIE_SHA = "8ce0fe85256022b7c71acac385b7fa5f68afdd3cdb3d4f3190cc537605110c6c"
ROOT = Path(__file__).resolve().parents[2]
PINS = {
    "catalogue": "d36eb1e6317cabe3e66106711a1aaf8bdd28a6f25d5299107ec233c79c11ff39",
    "index": "63c52311bb98b953af3a7620045b8e344d807e1a06f67352c65eaeaf2f16d121",
    "peer_review": "f4d486b78acb729bed07430ef1e53935658c888a2ef888f842f4fbd2c2b34fe6",
}


def pinned_json(path, name):
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != PINS[name]:
        raise ValueError("Frozen " + name + " changed")
    return json.loads(raw)


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def entries(source):
    return [q for q in source["catches"] if normalized(q["source_taxon"]) in {"アユ", "鮎"}]


def frame(source):
    fields = source["source_fields"]
    qs = entries(source)
    return (
        fields.get("釣種") in LABELS
        and "川" in fields.get("釣り場など", "")
        and bool(source["reported_window_seconds"] and source["reported_window_seconds"] > 0)
        and len(qs) == 1
        and qs[0]["reported_total"] is not None
        and qs[0]["reported_range"] is None
    )


def qualify(source, narrative):
    """Lexical guards mark uncertainty; absence is not physical-trip verification."""
    text = normalized(narrative)
    fields = source["source_fields"]
    flags = []
    # Current pooled duration differs from merely recalling yesterday or saying day two.
    guards = {
        "pooled_multiple_outings": r"(?:[2-9二三四五]日間|両日|二日分|2日分|連日釣行|二日連続|2日連続|二日間|2日間|泊[2-9二三四五]日)",
        "multiple_current_calendar_dates": r"\d{1,2}月\d{1,2}日?[と・、/〜~～-]\s*\d{1,2}(?:月\d{1,2})?日",
        "explicit_no_fishing_or_cancelled": r"(?:釣りは中止|釣行中止|釣りをせず|釣りはせず)",
        "explicit_source_quantity_conflict": r"(?:釣果表|表の釣果).{0,12}(?:誤|間違|訂正)",
    }
    for name, pattern in guards.items():
        if re.search(pattern, text):
            flags.append(name)
    qs = entries(source)
    if len(qs) != 1:
        flags.append("multiple_target_entries")
    if not source["local_date"]:
        flags.append("invalid_source_calendar_date")
    if source["source_field_conflicts"]:
        flags.append("source_field_conflicts")
    if not frame(source):
        flags.append("outside_single_point_window_frame")
    if re.search(r"チアユ|稚鮎|稚アユ|小鮎|小アユ", fields.get("釣種", "")):
        flags.append("explicit_juvenile_target")
    strata = {
        "party_inclusive_tally_context": bool(
            re.search(r"(?:[2-9二三四五]人で|全員で).{0,20}(?:合計|計|込み)", text)
        ),
        "decoy_context": bool(re.search(r"オトリ|おとり|囮", text + fields.get("エサ", ""))),
        "competition_context": bool(re.search(r"大会|競技|予選|決勝|検量", text)),
        "inventory_context": bool(
            re.search(r"生け簀|生簀|引き舟.{0,12}(?:中|匹)|オトリ込|込み[0-9]+匹", text)
        ),
        "possible_foul_context": bool(re.search(r"スレ掛|スレがか|引っ掛|ひっかけ|引っかけ", text)),
        "confirmed_foul_only": bool(
            re.search(r"(?:全て|すべて|全部).{0,8}(?:スレ掛|スレがか|引っ掛|ひっかけ)", text)
        ),
        "break_or_move_context": bool(re.search(r"休憩|中断|移動|場所替", text)),
        "multi_day_mentions_not_automatically_pooled": bool(
            re.search(r"昨日|前日|[2二]日目", text)
        ),
    }
    # Explicit river target/location and ordinary river-angling season, independently
    # constrained by the pinned Mie ecology; not inferred from caught species or size.
    day = source["local_date"]
    profile = bool(
        fields.get("釣種") in LABELS
        and re.search(r"[^\s川]{1,20}川", fields.get("釣り場など", ""))
        and day
        and 5 <= int(day[5:7]) <= 10
        and "explicit_juvenile_target" not in flags
    )
    ready = not flags
    return {
        "protocol": PROTOCOL,
        "protocol_ready": ready,
        "response_kind": "source_reported_target_quantity",
        "count_basis": "source_table_total_natural_personal_and_decoy_basis_unknown",
        "source_quantity": qs[0]["reported_total"] if len(qs) == 1 else None,
        "source_components": copy.deepcopy(qs),
        "exposure_unit": "source_reported_outing_window_seconds",
        "reported_elapsed_seconds": source["reported_window_seconds"],
        "guard_flags": flags,
        "strata": strata,
        "actor_scope": "source_report_outing_actor_or_party_unknown",
        "companions_status": source["companions_status"],
        "natural_capture_count_verified": False,
        "measured_active_effort": False,
        "physical_single_trip_verified": False,
        "alignment_basis": "source_current_report_table_and_declared_time_fields_with_lexical_conflict_screen",
        "unreviewed_semantic_conflicts_possible": True,
        "typical_river_growth_stage_herbivore_profile_applicable": profile,
        "profile_constraints": [
            "Mie river growth-stage ecology",
            "May–October river-angling context",
            "not individual diet observation",
            "generic Ayu method unknown unless explicit",
        ],
        "method": "tomozuri"
        if "友釣" in fields.get("釣種", "") or re.search(r"友釣り", text)
        else "unknown",
        "feeding_response_subset_ready": ready and profile and not strata["confirmed_foul_only"],
        "feeding_response_is_not_ingestion_probability": True,
        "unknown_features": [
            "oxygen",
            "depth",
            "vegetation",
            "active_rod_seconds",
            "individual_actor",
            "natural_capture_basis",
        ],
    }


def conservative_clusters(records, reciprocal_links=()):
    """Union potential dependencies, never sum outcomes or assert party identity."""
    parent = {r["unit_key"]: r["unit_key"] for r in records}

    def find(k):
        while parent[k] != k:
            parent[k] = parent[parent[k]]
            k = parent[k]
        return k

    def union(a, b):
        a, b = find(a), find(b)
        parent[max(a, b)] = min(a, b)

    seen = {}
    for r in records:
        c, day = r["context"], r["local_date"]
        if not day:
            continue
        for kind, value in (
            ("author", c.get("author_hash")),
            ("place", c.get("source_location_label")),
        ):
            if not value:
                continue
            key = (kind, value, day)
            if key in seen:
                union(r["unit_key"], seen[key])
            seen[key] = r["unit_key"]
    for a, b in reciprocal_links:
        if a in parent and b in parent:
            union(a, b)
    components = {}
    for key in parent:
        components.setdefault(find(key), []).append(key)
    return {
        k: digest("casting-conservative-dependency:" + ":".join(sorted(group)))
        for group in components.values()
        for k in group
    }


def checked_source(existing, raw, asset):
    if hashlib.sha256(raw).hexdigest() != asset["sha256"] or len(raw) != asset["bytes"]:
        raise ValueError("Raw source SHA/size changed")
    found = blocks(raw.decode("utf-8"), existing["unit_key"])
    if len(found) != 1:
        raise ValueError("Source report ID missing or ambiguous")
    source = list(japan_reports.reports('<div class="result_detail">' + found[0]))[0]
    context = existing["context"]
    fields = source["source_fields"]
    if (
        source["local_date"] != existing["local_date"]
        or source["author_hash"] != context["author_hash"]
        or fields.get("釣種") != context["source_target_label"]
        or fields.get("釣り場など") != context["source_location_label"]
        or source["reported_window_seconds"] != context["reported_window_seconds"]
        or source["catches"] != existing["outcomes"]["reported_catches"]["entries"]
        or source["companions_status"]
        != context.get("companions_status", source["companions_status"])
        or source["source_field_conflicts"]
        != context.get("source_field_conflicts", source["source_field_conflicts"])
    ):
        raise ValueError("Existing source quantity/calendar/author/place/window changed")
    narrative = " ".join(
        japan_reports.plain(p)
        for p in re.findall(r'<p\b[^>]*class="[^\"]*\btext\b[^\"]*"[^>]*>(.*?)</p>', found[0], re.S)
    )
    return source, narrative


def load_extension(factory, existing_records, root=ROOT, data_root=None):
    """Return copies of existing Casting IDs only, aggregate audit, reused inventory."""
    root = Path(root)
    data_root = Path(data_root) if data_root is not None else root / "research-data"
    catalogue = pinned_json(root / "tools/bite_research/japan_report_sources.json", "catalogue")
    idx = pinned_json(
        data_root / "japan-scope-candidates-v2-20261130/candidate-flags.json", "index"
    )
    source_index = {r["report_id"]: r for r in idx}
    assets = {a["path"]: a for a in catalogue["assets"]}
    mie = data_root / "japan-target-applicability-20261130/mie-ayu.html"
    if hashlib.sha256(mie.read_bytes()).hexdigest() != MIE_SHA:
        raise ValueError("Primary Mie profile source changed")
    candidates = []
    for row in existing_records:
        if row["source_id"] != "casting_staff_reports":
            continue
        c = row["context"]
        s = {
            "source_fields": {
                "釣種": c.get("source_target_label"),
                "釣り場など": c.get("source_location_label") or "",
            },
            "reported_window_seconds": c.get("reported_window_seconds"),
            "catches": row["outcomes"]["reported_catches"]["entries"],
        }
        if frame(s):
            candidates.append(row)
    # Only previously checked reciprocal links, not arbitrary narrative hyperlinks.
    peer_review = pinned_json(root / "tools/bite_research/japan_scope_batch7.json", "peer_review")
    peers = {r["report_id"]: r for r in peer_review["reports"]}
    links = []
    for key, r in peers.items():
        for link in r.get("checked_peer_links", []):
            other = peers.get(link["report_id"], {})
            if link.get("kind") == "mutual_companions_same_public_venue_day" and any(
                p["report_id"] == key and p.get("kind") == link["kind"]
                for p in other.get("checked_peer_links", [])
            ):
                links.append((key, link["report_id"]))
    cluster = conservative_clusters(candidates, links)
    output, used = [], {}
    for row in candidates:
        pin = source_index[row["unit_key"]]
        asset = assets[pin["source_asset_path"]]
        if pin["source_asset_sha256"] != asset["sha256"]:
            raise ValueError("Index/catalogue SHA conflict")
        path = data_root / "japan-reports-20261130" / asset["path"]
        source, narrative = checked_source(row, path.read_bytes(), asset)
        q = qualify(source, narrative)
        q.update(
            {
                "source_asset_sha256": asset["sha256"],
                "source_report_id": row["unit_key"],
                "evidence_field_locators": {
                    "report": "result_detail > choka_detail.php no=" + row["unit_key"],
                    "calendar": "p.day",
                    "target": "location_table 釣種",
                    "location": "location_table 釣り場など",
                    "window": "location_table 時間",
                    "quantity": "result_table Ayu single row 合計 point",
                },
                "conservative_source_cluster_id": cluster[row["unit_key"]],
                "cluster_is_proven_party_identity": False,
                "ecological_independence_proven": False,
            }
        )
        overlay = copy.deepcopy(row)
        overlay["context"]["casting_ayu_report_window"] = q
        # Do not overwrite existing reviewed personal/natural endpoints or rate_ready.
        output.append(overlay)
        used[asset["path"]] = {**asset, "path": str(path.relative_to(data_root)), "reused": True}
    audit = {
        "candidate_reports": len(output),
        "protocol": PROTOCOL,
        "protocol_ready": sum(
            r["context"]["casting_ayu_report_window"]["protocol_ready"] for r in output
        ),
        "guard_counts": dict(
            Counter(
                g for r in output for g in r["context"]["casting_ayu_report_window"]["guard_flags"]
            )
        ),
        "conservative_clusters": len(set(cluster.values())),
        "ready_conservative_clusters": len(
            {
                r["context"]["casting_ayu_report_window"]["conservative_source_cluster_id"]
                for r in output
                if r["context"]["casting_ayu_report_window"]["protocol_ready"]
            }
        ),
        "profile_applicable_ready_reports": sum(
            r["context"]["casting_ayu_report_window"]["protocol_ready"]
            and r["context"]["casting_ayu_report_window"][
                "typical_river_growth_stage_herbivore_profile_applicable"
            ]
            for r in output
        ),
        "source_report_contract_not_personal_CPUE": True,
        "guard_absence_is_not_independent_trip_verification": True,
        "missing_author": sum(not r["context"].get("author_hash") for r in output),
        "all_records_preserved": True,
        "checked_reciprocal_links_with_both_endpoints_in_frame": len(
            {tuple(sorted((a, b))) for a, b in links if a in cluster and b in cluster}
        ),
        "cluster_is_not_proven_party_identity": True,
        "no_quantities_summed_or_divided": True,
        "conditional_positive_publication_frame": True,
        "new_source_units": 0,
        "quota_added": 0,
        "model_calls": 0,
        "http_calls": 0,
        "factory_unused_existing_overlays_only": True,
    }
    inventory = list(used.values())
    inventory.append(
        {
            "path": str(mie.relative_to(data_root)),
            "sha256": MIE_SHA,
            "bytes": mie.stat().st_size,
            "url": "https://www.pref.mie.lg.jp/suigi/hp/16181017494.htm",
            "reused": True,
            "auxiliary_primary_profile_evidence": True,
            "new_source_unit": False,
        }
    )
    return output, audit, inventory
