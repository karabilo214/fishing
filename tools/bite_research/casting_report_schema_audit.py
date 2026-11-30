"""Read-only source-report quantity/window audit, separate from personal natural-catch gold."""

from __future__ import annotations

import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from . import japan_reports
from .japan_scope import blocks, field_values, normalized

ADULT_TYPE_LABELS = {"アユ", "鮎", "鮎友釣り", "アユ友釣り"}
AYU_CATCH_LABELS = {"アユ", "鮎"}


def point(entry):
    return entry["reported_total"] is not None and entry["reported_range"] is None


def in_frame(row):
    return (
        row["target"] in ADULT_TYPE_LABELS
        and "川" in (row["location"] or "")
        and bool(row["window"] and row["window"] > 0)
        and any(point(q) for q in row["ayu_entries"])
    )


def coverage(metadata):
    """Metadata coverage is not an automatic habitat/life-stage/admissibility verdict."""
    labelled = [r for r in metadata if any(v in (r["target"] or "") for v in ("アユ", "鮎"))]
    frame = [r for r in metadata if in_frame(r)]
    multi = [r for r in frame if len(r["ayu_entries"]) != 1]
    return {
        "casting_source_reports": len(metadata),
        "ayu_labelled_reports": len(labelled),
        "ayu_labelled_with_positive_declared_window": sum(
            bool(r["window"] and r["window"] > 0) for r in labelled
        ),
        "ayu_exact_point_entries": sum(point(q) for r in labelled for q in r["ayu_entries"]),
        "ayu_range_entries_kept_separate": sum(
            q["reported_range"] is not None for r in labelled for q in r["ayu_entries"]
        ),
        "ayu_exact_point_reports": sum(any(point(q) for q in r["ayu_entries"]) for r in labelled),
        "ayu_range_reports": sum(
            any(q["reported_range"] is not None for q in r["ayu_entries"]) for r in labelled
        ),
        "explicit_juvenile_or_small_ayu_target_reports_not_forced_herbivore": sum(
            bool(re.search(r"チアユ|稚(?:アユ|鮎)|小鮎|小アユ", r["target"] or ""))
            for r in labelled
        ),
        "exact_adult_type_label_reports": sum(r["target"] in ADULT_TYPE_LABELS for r in metadata),
        "river_word_exact_point_window_frame": len(frame),
        "single_ayu_table_entry_in_frame": len(frame) - len(multi),
        "multiple_ayu_table_entries_in_frame": len(multi),
        "multiple_entry_diagnostics": [
            {
                "report_id": r["report_id"],
                "components": r["ayu_entries"],
                "quantity_summed_or_deduplicated": False,
            }
            for r in multi
        ],
        "habitat_and_biological_adult_not_inferred_from_metadata_word_alone": True,
        "source_report_contract_not_personal_CPUE": True,
        "quota_added": 0,
    }


def verify_selection(metadata, source_index, selection, previous_ids):
    if (
        len(previous_ids) != selection["excluded_previous_review_count"]
        or hashlib.sha256(
            json.dumps(sorted(previous_ids), separators=(",", ":")).encode()
        ).hexdigest()
        != selection["excluded_id_set_sha256"]
    ):
        raise ValueError("Previous reviewed source exclusion set changed")
    if (
        "sqlite_source_metadata_view_sha256" in selection
        and hashlib.sha256(
            json.dumps(metadata, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()
        ).hexdigest()
        != selection["sqlite_source_metadata_view_sha256"]
    ):
        raise ValueError("Frozen source metadata view changed")
    frame = [r for r in metadata if in_frame(r)]
    eligible = [r for r in frame if r["report_id"] not in previous_ids]
    if (
        len(frame) != selection["frame_count"]
        or len(eligible) != selection["frame_unreviewed_count"]
    ):
        raise ValueError("Pre-review metadata availability changed")

    def rank(r):
        a = source_index[r["report_id"]]
        return hashlib.sha256(
            (selection["seed"] + ":" + a["source_asset_sha256"] + ":" + r["report_id"]).encode()
        ).hexdigest()

    chosen = [
        {
            "report_id": r["report_id"],
            "source_target_label": r["target"],
            "source_asset_path": source_index[r["report_id"]]["source_asset_path"],
            "source_asset_sha256": source_index[r["report_id"]]["source_asset_sha256"],
        }
        for r in sorted(eligible, key=rank)[:12]
    ]
    if chosen != selection["selected_sources"]:
        raise ValueError("Frozen source-SHA sample changed")
    return chosen


def review_sample(raw_root, selection, review, catalogue):
    """Verify all selected source fields/locators without assuming natural or own catch."""
    if [r["report_id"] for r in review["reports"]] != [
        r["report_id"] for r in selection["selected_sources"]
    ]:
        raise ValueError("Review does not match the frozen sample order")
    assets = {a["path"]: a for a in catalogue["assets"]}
    records = []
    for chosen, human in zip(selection["selected_sources"], review["reports"], strict=True):
        path = chosen["source_asset_path"]
        raw = (Path(raw_root) / path).read_bytes()
        if (
            hashlib.sha256(raw).hexdigest() != chosen["source_asset_sha256"]
            or assets[path]["sha256"] != chosen["source_asset_sha256"]
        ):
            raise ValueError("Pinned source changed")
        found = blocks(raw.decode(), human["report_id"])
        if len(found) != 1:
            raise ValueError("Missing or ambiguous source report block")
        block = found[0]
        source = list(japan_reports.reports('<div class="result_detail">' + block))[0]
        fields = source["source_fields"]
        if (
            fields.get("釣種") != chosen["source_target_label"]
            or fields.get("釣種") != human["explicit_source_target_label"]
        ):
            raise ValueError("Explicit source target changed")
        components = [
            q for q in source["catches"] if normalized(q["source_taxon"]) in AYU_CATCH_LABELS
        ]
        if (
            components != human["source_quantity_components"]
            or source["reported_window_seconds"] != human["reported_window_seconds"]
            or fields.get("時間") != human["source_time_label"]
            or source["local_date"] != human["local_date"]
        ):
            raise ValueError("Source quantity/date/declared-window fields changed")
        if not field_values(block, "釣行者"):
            raise ValueError("Source outing reporter field absent")
        if not any(
            human["source_waterbody_fragment"] in value
            for value in field_values(block, "釣り場など")
        ):
            raise ValueError("Reviewed public waterbody fragment absent")
        narrative = normalized(
            " ".join(
                japan_reports.plain(p)
                for p in re.findall(
                    r'<p\b[^>]*class="[^"]*\btext\b[^"]*"[^>]*>(.*?)</p>', block, re.S
                )
            )
        )
        if any(not s or len(s) > 45 or normalized(s) not in narrative for s in human["locators"]):
            raise ValueError("Reviewed factual locator absent")
        if human["companions_status"] != source["companions_status"]:
            raise ValueError("Companion declaration changed")
        supported = human["report_quantity_declared_window_supported"]
        if supported and (
            len(components) != 1
            or not point(components[0])
            or not source["reported_window_seconds"]
        ):
            raise ValueError(
                "A single reported point/window cannot be made from multiple components"
            )
        records.append(
            {
                **human,
                "source_asset_path": path,
                "source_asset_sha256": chosen["source_asset_sha256"],
                "source_url": source["source_url"],
                "source_author_hash": source["author_hash"],
                "source_reported_quantity": components[0]["reported_total"] if supported else None,
                "reported_quantity_kind": human["response_kind"],
                "declared_window_is_not_net_active_rod_time": True,
                "companions_not_reported_is_not_solo": True,
                "count_inferred_by_subtracting_decoys_or_summing_days": False,
                "per_angler_or_natural_capture_CPUE_supported": False,
                "quota_added": 0,
            }
        )
    return records, {
        "format": "fishtactix.casting-source-report-schema-sample-audit/v1",
        "sample_reports": len(records),
        "single_source_quantity_declared_window_supported": sum(
            r["report_quantity_declared_window_supported"] for r in records
        ),
        "response_kinds": dict(Counter(r["response_kind"] for r in records)),
        "companion_statuses": dict(Counter(r["companions_status"] for r in records)),
        "source_assets_verified": len({r["source_asset_sha256"] for r in records}),
        "previous_gold_or_heldout_relabeled": False,
        "accuracy_claim": False,
        "quota_added": 0,
    }
