"""Verify a preselected scope batch with separate outcome, disposition, bait and feature masks."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from . import japan_reports
from .japan_scope import TARGETS, normalized
from .japan_scope_batch2 import review_batch as verify_batch
from .session_corpus import write_json

REVIEW = Path(__file__).with_name("japan_scope_batch6.json")
SELECTION = Path(__file__).with_name("japan_scope_batch6_selection.json")
PREVIOUS = [
    Path(__file__).with_name(name)
    for name in (
        "japan_scope_review.json",
        "japan_scope_batch2.json",
        "japan_scope_batch3.json",
        "japan_scope_batch4.json",
        "japan_scope_batch5.json",
    )
]
DISPOSITIONS = {
    "not_reported",
    "policy_or_intention_only",
    "live_hold_final_fate_unknown",
    "retained_reported",
    "released_reported",
    "mixed_disposition_reported",
}
OUTCOMES = {
    "reported_target_catch_count",
    "ending_livewell_inventory_excluding_decoys",
    "accepted_weighing_tally",
    "narrative_capture_events_conflict_with_table",
    "personal_reported_weight_only",
}
FEATURE_MASKS = {
    "weather_text_reported",
    "historical_weather_api_joined",
    "net_active_rod_time_measured",
    "angler_coordinates_reported",
    "numeric_bottom_depth_reported",
    "numeric_rig_depth_reported",
    "school_depth_reference_reported",
    "oxygen_quantified",
    "vegetation_quantified",
    "food_base_quantified",
    "transparency_quantified",
    "population_estimate_reported",
    "actual_retained_count_reported",
    "actual_released_count_reported",
    "target_taxon_declared",
    "local_date_reported",
    "reported_elapsed_window_present",
}


def tier(record):
    flags, clock = set(record["candidate_flags"]), bool(record["reported_window_seconds"])
    if (
        clock
        and {
            "current_solo_narrative_candidate",
            "explicit_none_companion_field_not_whole_trip_proof",
        }
        & flags
    ):
        return 0
    if clock and record.get("eligible_actor_unknown_ending_quantity_candidate"):
        return 1
    if clock and "ending_cue_present_not_proof_of_whole_trip" in flags:
        return 2
    if clock and any(e.get("count") is not None for e in record["evidence"]):
        return 3
    return 4 if clock else 5


def verify_queue_selection(queue_bytes, selection):
    """Check the frozen queue bytes and reproduce the predeclared tier/hash order."""
    if hashlib.sha256(queue_bytes).hexdigest() != selection["queue_sha256"]:
        raise ValueError("Frozen queue changed after selection")
    queue = json.loads(queue_bytes)
    chosen = []
    for group in ("herbivores", "planktivores", "mixed_feeders"):
        chosen += [
            r["report_id"]
            for r in sorted(
                (r for r in queue if r["group_candidate"] == group),
                key=lambda r: (
                    tier(r),
                    hashlib.sha256((selection["seed"] + ":" + r["report_id"]).encode()).hexdigest(),
                ),
            )[:8]
        ]
    if chosen != [r["report_id"] for r in selection["selected_source_assets"]]:
        raise ValueError("Seeded selection cannot be reproduced")
    return chosen


def verify_selection(review, selection):
    items = selection["selected_source_assets"]
    chosen = {item["report_id"]: item for item in items}
    ids = [r["report_id"] for r in review["reports"]]
    if len(chosen) != len(items) or set(ids) != set(chosen):
        raise ValueError("Review does not match precommitted source selection")
    for row in review["reports"]:
        if any(
            row[key] != chosen[row["report_id"]][key]
            for key in ("source_asset_path", "source_asset_sha256", "group_candidate")
        ):
            raise ValueError("Precommitted source instance/group changed")


def _verified_locators(row, values):
    if any(not value or value not in row["narrative_locators"] for value in values):
        raise ValueError("Additional fact is not tied to verified narrative locators")


def _number_in_locator(number, locators, unit):
    return any(
        re.search(rf"(?<!\d){number}\s*(?:{unit})", normalized(locator)) for locator in locators
    )


def review_batch(root, review, previous, catalogue, target_review, selection):
    verify_selection(review, selection)
    rows, audit = verify_batch(root, review, previous, catalogue, target_review)
    for row in rows:
        if row["outcome_measurement_kind"] not in OUTCOMES:
            raise ValueError("Unknown outcome measurement kind")
        masks = row["feature_masks"]
        if set(masks) != FEATURE_MASKS or any(type(value) is not bool for value in masks.values()):
            raise ValueError("Explicit complete feature masks required; unknown is not zero")
        if masks["net_active_rod_time_measured"]:
            raise ValueError("This source review does not establish net active rod time")
        disposition = row["capture_disposition"]
        if disposition["status"] not in DISPOSITIONS:
            raise ValueError("Unknown disposition status")
        _verified_locators(row, disposition["locators"])
        for key in ("retained_count", "released_count", "held_count"):
            value = disposition[key]
            if value is not None and (
                type(value) is not int
                or value < 0
                or not _number_in_locator(value, disposition["locators"], "匹|尾|枚")
            ):
                raise ValueError("Disposition count lacks its own explicit source quantity")
        if disposition["status"] in {"not_reported", "policy_or_intention_only"} and any(
            disposition[key] is not None
            for key in ("retained_count", "released_count", "held_count")
        ):
            raise ValueError("Missing or intended disposition cannot create an actual count")
        if disposition["status"] == "policy_or_intention_only" and not any(
            re.search(r"決め|予定|つもり", locator) for locator in disposition["locators"]
        ):
            raise ValueError("Disposition intention lacks a source marker")
        if disposition["status"] == "live_hold_final_fate_unknown" and any(
            disposition[key] is not None for key in ("retained_count", "released_count")
        ):
            raise ValueError("Live holding does not establish harvest or release")
        if masks["actual_retained_count_reported"] != (
            disposition["retained_count"] is not None
        ) or masks["actual_released_count_reported"] != (disposition["released_count"] is not None):
            raise ValueError("Disposition masks must distinguish unknown from explicit zero")
        bait = row["bait_context"]
        _verified_locators(row, bait["locators"])
        source = next(
            r
            for r in japan_reports.reports((root / row["source_asset_path"]).read_text())
            if r["report_id"] == row["report_id"]
        )
        if (
            masks["weather_text_reported"] != bool(source["source_fields"].get("天気"))
            or masks["historical_weather_api_joined"]
            or masks["angler_coordinates_reported"]
        ):
            raise ValueError("Only the actually reviewed source features may be marked present")
        if (
            masks["target_taxon_declared"] != bool(source["source_fields"].get("釣種"))
            or masks["local_date_reported"] != bool(source["local_date"])
            or masks["reported_elapsed_window_present"] != bool(row["reported_window_seconds"])
        ):
            raise ValueError("Identity and elapsed-window masks disagree with source")
        if bait["source_label"] != source["source_fields"].get("エサ"):
            raise ValueError("Bait field differs from source")
        if bait["initial_live_decoy_count"] is not None:
            raise ValueError("No initial decoy quantity was verified in this batch")
        if row.get("explicit_whole_personal_zero"):
            if (
                row["catch_scope"] != "individual"
                or row["individual_reported_count"] != 0
                or row["temporal_scope"] not in {"bounded_interval_result", "explicit_ending"}
            ):
                raise ValueError("Whole zero must be an individual complete reported result")
            _verified_locators(row, [row["whole_zero_locator"]])
            if not re.search(r"私|自分|僕|俺", row["whole_zero_locator"]) or not re.search(
                r"ボウズ|ボーズ|ゼロ|0匹", row["whole_zero_locator"]
            ):
                raise ValueError("Whole zero lacks explicit actor and negative result")
        for field in ("reported_stage_counts", "explicit_narrative_capture_events"):
            stages = row.get(field, [])
            _verified_locators(row, [stage["locator"] for stage in stages])
            if any(
                type(stage["count"]) is not int
                or stage["count"] < 0
                or not _number_in_locator(stage["count"], [stage["locator"]], "匹|尾|枚|ぴき")
                for stage in stages
            ):
                raise ValueError("Stage quantity does not match its source locator")
            if (
                stages
                and sum(stage["count"] for stage in stages) != row["individual_reported_count"]
            ):
                raise ValueError("Disjoint stage counts do not match the reviewed personal total")
        if row.get("personal_reported_weight_kg") is not None:
            _verified_locators(row, [row["personal_weight_locator"]])
            if row["individual_reported_count"] is not None or not _number_in_locator(
                row["personal_reported_weight_kg"], [row["personal_weight_locator"]], "kg"
            ):
                raise ValueError("Personal weight cannot silently become a fish count")
        depth_mask_keys = {
            "point_water_depth": "numeric_bottom_depth_reported",
            "initial_rig_depth": "numeric_rig_depth_reported",
            "school_layer_reference": "school_depth_reference_reported",
        }
        for mask in depth_mask_keys.values():
            if masks[mask] != any(
                depth_mask_keys.get(claim["kind"]) == mask
                for claim in row["reported_environmental_claims"]
            ):
                raise ValueError("Depth availability mask does not match the reviewed claim type")
        for claim in row["reported_environmental_claims"]:
            _verified_locators(row, [claim["locator"]])
            if claim["kind"] not in depth_mask_keys:
                raise ValueError("Unknown source-reported depth kind")
            number = re.search(r"(\d+(?:\.\d+)?)\s*(cm|m)", normalized(claim["locator"]))
            if (
                number is None
                or float(number[1]) / (100 if number[2] == "cm" else 1) != claim["value"]
            ):
                raise ValueError("Depth conversion does not match source units")
            expected_marker = {
                "point_water_depth": "水深",
                "initial_rig_depth": "タナ",
                "school_layer_reference": "群れ",
            }[claim["kind"]]
            if expected_marker not in claim["locator"]:
                raise ValueError("Depth kind lacks its reviewed source marker")
            if (
                claim["unit"] != "m"
                or type(claim["value"]) not in {int, float}
                or claim["value"] < 0
            ):
                raise ValueError("Invalid source-reported depth claim")
        row["reported_elapsed_window_unit"] = (
            "seconds_of_reported_elapsed_clock_not_net_active_rod_time"
        )
    audit.update(
        format="fishtactix.japan-scope-batch6-audit/v1",
        selection_seed=selection["seed"],
        outcome_measurement_kinds=dict(Counter(r["outcome_measurement_kind"] for r in rows)),
        disposition_statuses=dict(Counter(r["capture_disposition"]["status"] for r in rows)),
        explicit_retained_count_records=sum(
            r["capture_disposition"]["retained_count"] is not None for r in rows
        ),
        explicit_released_count_records=sum(
            r["capture_disposition"]["released_count"] is not None for r in rows
        ),
        explicit_whole_personal_zero_records=sum(
            bool(r.get("explicit_whole_personal_zero")) for r in rows
        ),
        personal_weight_only_records=sum(
            r.get("personal_reported_weight_kg") is not None for r in rows
        ),
        partial_feature_masks_preserved=True,
        downloads=0,
        model_calls=0,
        quota_added=0,
    )
    return rows, audit


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data/japan-reports-20261130"))
    parser.add_argument(
        "--queue",
        type=Path,
        default=Path(
            "research-data/japan-scope-candidates-v2-20261130/new-priority-candidates.json"
        ),
    )
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/japan-scope-batch6-20261130")
    )
    args = parser.parse_args(argv)
    selection = json.loads(SELECTION.read_text())
    verify_queue_selection(args.queue.read_bytes(), selection)
    previous = {"reports": []}
    for path in PREVIOUS:
        data = json.loads(path.read_text())
        previous["reports"].extend(
            data["reports"] + data.get("supplemental_unmapped_target_reports", [])
        )
    payload = REVIEW.read_bytes()
    rows, audit = review_batch(
        args.data,
        json.loads(payload),
        previous,
        json.loads(japan_reports.CATALOGUE.read_text()),
        json.loads(TARGETS.read_text()),
        selection,
    )
    audit["review_sha256"] = hashlib.sha256(payload).hexdigest()
    audit["selection_sha256"] = hashlib.sha256(SELECTION.read_bytes()).hexdigest()
    write_json(args.out / "reviewed-records.json", rows)
    write_json(args.out / "audit.json", audit)
    print(json.dumps(audit, ensure_ascii=False))


if __name__ == "__main__":
    main()
