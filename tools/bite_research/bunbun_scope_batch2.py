"""Offline facts-only scope review overlay for a precommitted Bunbun sample."""

from __future__ import annotations

import argparse
import copy
import json
import re
import unicodedata
from collections import Counter
from datetime import date
from pathlib import Path

from .bunbun_targets import fields, plain
from .kishinami_collector import sha
from .retailer_continuation import verified_asset, write_json

REVIEW = Path(__file__).with_suffix(".json")
SELECTION = Path(__file__).with_name("bunbun_scope_batch2_selection.json")
PILOT = Path(__file__).with_name("retailer_target_pilot_20261130.json")
SOURCE_ID = "bunbun_target_reports"
CATEGORIES = ("herabuna", "wakasagi", "ayu", "common_carp")
GROUPS = (
    "piscivores",
    "benthic_invertebrate_feeders",
    "planktivores",
    "herbivores",
    "mixed_feeders",
)


def normalized(value):
    return re.sub(r"\s+", " ", unicodedata.normalize("NFKC", value)).strip()


def narrative(raw):
    match = re.search(
        r'<div[^>]*class="[^"\n]*p-post_fishing__comment__body[^"\n]*"[^>]*>(.*?)</div>',
        raw.decode("utf8"),
        re.S,
    )
    return plain(match[1]) if match else ""


def locators(value):
    if isinstance(value, dict):
        for key, item in value.items():
            if key == "locator":
                yield item
            elif key in ("locators", "additional_locators"):
                yield from item
            else:
                yield from locators(item)
    elif isinstance(value, list):
        for item in value:
            yield from locators(item)


def integer(value):
    if type(value) is not int or value < 0:
        raise ValueError("Invalid count: nonnegative integer required")


def validate_count(fact, *, stage_zero=False):
    integer(fact["count"])
    text = normalized(fact["locator"])
    numeric = re.search(r"(?<!\d)" + str(fact["count"]) + r"\s*[匹枚尾本個]", text)
    if not numeric and not (stage_zero and fact["count"] == 0 and "釣れない" in text):
        raise ValueError("Count is not grounded in its short source locator")


def validate_duration(value):
    integer(value["seconds"])
    if value["seconds"] == 0:
        raise ValueError("Duration must be positive")
    text = normalized(value["locator"])
    match = re.search(r"(\d+(?:\.\d+)?)時間(半)?", text)
    if match is None or (float(match[1]) + (0.5 if match[2] else 0)) * 3600 != value["seconds"]:
        raise ValueError("Duration differs from its source expression")
    if ("弱" in text or "未満" in text) and value["precision"] != "less_than":
        raise ValueError("Bounded source duration cannot become exact")
    if (
        re.search(r"時間(?:半)?(?:ほど|くらい|ぐらい|程)", text)
        and value["precision"] != "approximate"
    ):
        raise ValueError("Approximate source duration cannot become exact")
    if value["precision"] not in {"unqualified_reported", "approximate", "less_than"}:
        raise ValueError("Unknown reported-duration precision")


def verify_selection(review, selection, candidates, gold):
    if selection.get("selected_before_source_reading") is not True or len(gold) != 5:
        raise ValueError("Selection must predate reading and exclude five pilot gold reports")
    if len(candidates) != len({c["report_id"] for c in candidates}):
        raise ValueError("Duplicate candidate metadata identity")
    selected = selection["selected_source_assets"]
    ids = [r["report_id"] for r in selected]
    rows = review["reports"]
    if (
        len(ids) != 24
        or len(set(ids)) != 24
        or set(ids) & gold
        or set(ids) != {r["report_id"] for r in rows}
        or len(rows) != 24
    ):
        raise ValueError("Review must match24preselected non-gold reports exactly")
    if sorted(gold) != selection["excluded_pilot_gold_report_ids"]:
        raise ValueError("Pilot gold exclusion changed")
    seed = selection["seed"]
    eligible = [
        c
        for c in candidates
        if c["report_id"] not in gold and c["masks"]["quantity_and_time_expressions_cooccur"]
    ]
    if (
        dict(Counter(c["discovered_category"] for c in eligible))
        != selection["eligible_pool_by_category"]
    ):
        raise ValueError("Eligible candidate pool changed")
    expected = []
    for category in CATEGORIES:
        pool = sorted(
            (c for c in eligible if c["discovered_category"] == category),
            key=lambda c: sha(f"{seed}:{category}:{c['report_id']}".encode()),
        )
        if len(pool) < 6:
            raise ValueError("Fewer than six eligible records in category")
        expected.extend(c["report_id"] for c in pool[:6])
    if ids != expected:
        raise ValueError("Selection no longer follows seeded category ranking")
    by_id = {r["report_id"]: r for r in selected}
    by_candidate = {r["report_id"]: r for r in candidates}
    for row in rows:
        pinned = by_id[row["report_id"]]
        candidate = by_candidate[row["report_id"]]
        if row["source_id"] != SOURCE_ID or row["source_record_id"] != row["report_id"]:
            raise ValueError("Review source identity changed")
        for key in (
            "source_asset_path",
            "source_asset_sha256",
            "source_asset_bytes",
            "candidate_fields_sha256",
            "category",
            "selection_hash",
            "source_url",
        ):
            if row[key] != pinned[key]:
                raise ValueError("Reviewed source instance differs from fixed selection")
        if (
            candidate["source_sha256"] != row["source_asset_sha256"]
            or candidate["structured_fields_sha256"] != row["candidate_fields_sha256"]
        ):
            raise ValueError("Candidate/source hash changed")


def validate_review(raw, row):
    if len(raw) != row["source_asset_bytes"] or sha(raw) != row["source_asset_sha256"]:
        raise ValueError("Reviewed raw source SHA mismatch")
    source = fields(raw)
    field_sha = sha(json.dumps(source, sort_keys=True, ensure_ascii=False).encode())
    if field_sha != row["source_fields_sha256"] or field_sha != row["candidate_fields_sha256"]:
        raise ValueError("Reviewed structured fields changed")
    staff = source.get("スタッフ", "")
    staff_sha = sha(("bunbun-staff:" + staff).encode()) if staff else None
    if row.get("reported_staff_cluster") != staff_sha:
        raise ValueError("Reported actor-field hash differs from raw source")
    body = narrative(raw)
    if sha(body.encode()) != row["narrative_sha256"]:
        raise ValueError("Reviewed narrative changed")
    if source["釣行日"].replace(".", "-") != row["date"]:
        raise ValueError("Fishing date differs from declared field")
    haystack = normalized(" ".join(source.values()) + " " + body)
    for locator in locators(row):
        if not locator or normalized(locator) not in haystack:
            raise ValueError("Reviewed locator absent from source")
    personal = row["personal_count"]
    if personal:
        if row["actor_scope"] != "individual_narrator" or personal["scope"] != "individual":
            raise ValueError("Party/contextual result cannot become personal quantity")
        validate_count(personal)
    for fact in (
        [row["table_contextual_personal_count"]] if row["table_contextual_personal_count"] else []
    ) + row["party_components"]:
        validate_count(fact)
    for stage in row["stages"]:
        for key in ("bite_count", "lost_before_landing_count"):
            if stage.get(key) is not None:
                integer(stage[key])
        count = stage.get("landed_count")
        if count is not None:
            validate_count(
                {"count": count, "locator": stage["locator"]},
                stage_zero=(stage.get("zero_basis") == "explicit_no_fish_stage"),
            )
        for key in ("duration", "duration_bound"):
            if stage.get(key):
                validate_duration(stage[key])
                if stage[key]["scope"] != "stage":
                    raise ValueError("Stage duration must remain stage-scoped")
    clock = row.get("reported_clock")
    if clock:

        def clock_minute(value):
            hour, minute = map(int, value.split(":"))
            if not 0 <= hour < 24 or not 0 <= minute < 60:
                raise ValueError("Invalid reviewed local clock")
            return hour * 60 + minute

        elapsed = (clock_minute(clock["end"]) - clock_minute(clock["start"])) * 60
        if elapsed <= 0 or (
            clock["elapsed_seconds"] is not None and clock["elapsed_seconds"] != elapsed
        ):
            raise ValueError("Reviewed clock arithmetic mismatch")
        if clock.get("reported_elapsed_lower_bound_seconds") is not None and (
            clock["reported_elapsed_lower_bound_seconds"] != elapsed
            or clock["start_relation"] != "before"
            or clock["end_relation"] != "after"
        ):
            raise ValueError("Reported clock bound is unsupported")
    whole = row["whole_reported_duration"]
    if whole:
        validate_duration(whole)
        if whole["scope"] not in {
            "whole_outing",
            "whole_boat_outing_proxy",
            "whole_boat_outing_mixed_targets_proxy",
            "reported_concentrated_fishing_duration_unverified_net_effort",
        }:
            raise ValueError("Non-current/stage duration cannot become whole exposure")
        blocked = [x["locator"] for x in row["other_time_evidence"]]
        blocked += [x["locator"] for x in row["historical_references"]]
        blocked += [
            s[k]["locator"]
            for s in row["stages"]
            for k in ("duration", "duration_bound")
            if s.get(k)
        ]
        if any(normalized(whole["locator"]) in normalized(value) for value in blocked):
            raise ValueError("Historical/planned/partial exposure cannot become whole exposure")
    for fate in row["fate_components"]:
        count = fate.get("count")
        if count is None:
            continue
        integer(count)
        if fate.get("precision") == "all_personal_catch_explicitly_kept":
            if not personal or count != personal["count"] or "全てキープ" not in fate["locator"]:
                raise ValueError("All-kept quantity lacks explicit whole personal count")
        elif fate.get("precision") == "minimum_first_catch_event":
            if count != 1 or "リリース" not in fate["locator"]:
                raise ValueError("First release event unsupported")
        else:
            validate_count(fate)
        if personal and count > personal["count"]:
            raise ValueError("Fate subset exceeds landed total")
    if row.get("reported_rod_count"):
        validate_count(row["reported_rod_count"])
    for ref in row["historical_references"]:
        integer(ref["count"])
        if not (ref["count"] == 0 and "ボーズ" in ref["locator"]):
            validate_count(ref)
    status = row["target_intention"]["status"]
    if status == "declared" and not row["target_intention"]["locators"]:
        raise ValueError("Declared target lacks narrative evidence")
    return row


def prepare_row(row):
    out = copy.deepcopy(row)
    personal = out["personal_count"]
    whole = out["whole_reported_duration"]
    complete = out["whole_outing_completion"] == "explicit_ending"
    boat = bool(whole and whole["scope"].startswith("whole_boat_outing"))
    supported = bool(personal and whole and complete and not boat)
    clock = out["reported_clock"]
    out["use_masks"] = {
        "personal_quantity_explicit": personal is not None,
        "contextual_table_quantity_preserved": out["table_contextual_personal_count"] is not None,
        "party_species_quantities_preserved": bool(out["party_components"]),
        "target_declared": out["target_intention"]["status"] == "declared",
        "target_contextual_only": out["target_intention"]["status"].startswith("contextual_"),
        "target_unknown_despite_caught_species": out["target_intention"]["label"] is None,
        "whole_personal_quantity_reported_duration": supported,
        "whole_unqualified_reported_duration": bool(
            supported and whole["precision"] == "unqualified_reported"
        ),
        "whole_approximate_reported_duration": bool(
            supported and whole["precision"] == "approximate"
        ),
        "whole_bounded_reported_duration": bool(supported and whole["precision"] == "less_than"),
        "whole_personal_quantity_boat_clock_proxy": bool(personal and boat and complete),
        "bounded_clock_quantity_relation": bool(
            personal and clock and clock["elapsed_seconds"] is None
        ),
        "party_quantity_whole_clock_proxy": bool(
            out["party_components"] and clock and clock["elapsed_seconds"]
        ),
        "stage_quantity_duration_relation": any(
            s.get("landed_count") is not None and bool(s.get("duration") or s.get("duration_bound"))
            for s in out["stages"]
        ),
        "personal_stage_quantity_duration_supported": any(
            s.get("landed_count") is not None
            and s.get("actor_scope") in {"individual_narrator", "narrator_context"}
            and bool(s.get("duration") or s.get("duration_bound"))
            for s in out["stages"]
        ),
        "personal_capture_event_without_resolved_total": bool(
            not personal
            and any(
                s.get("landed_capture_event") and s.get("actor_scope") == "individual_narrator"
                for s in out["stages"]
            )
        ),
        "mixed_target_boat_proxy": bool(
            boat and whole["scope"] == "whole_boat_outing_mixed_targets_proxy"
        ),
        "whole_personal_landed_zero": bool(personal and personal["count"] == 0 and complete),
        "partial_landed_zero_stage": any(s.get("landed_count") == 0 for s in out["stages"]),
        "partial_zero_bites_not_catch": any(s.get("bite_count") == 0 for s in out["stages"]),
        "retained_count_explicit": any(
            f["fate"] == "retained" and f.get("count") is not None for f in out["fate_components"]
        ),
        "released_count_or_minimum_event": any(
            f["fate"] == "released" and f.get("count") is not None for f in out["fate_components"]
        ),
        "historical_reference_separated": bool(out["historical_references"]),
        "independent_session_quota": False,
        "individual_active_person_hour_cpue": False,
        "product_export": False,
    }
    out["join_key"] = {
        "source_id": SOURCE_ID,
        "unit_key": out["report_id"],
        "source_asset_sha256": out["source_asset_sha256"],
    }
    return out


def load_overlay(
    workspace=Path("."), *, review_path=REVIEW, selection_path=SELECTION, pilot_path=PILOT
):
    raw_review, raw_selection = review_path.read_bytes(), selection_path.read_bytes()
    review, selection = json.loads(raw_review), json.loads(raw_selection)
    if review["selection_sha256"] != sha(raw_selection):
        raise ValueError("Precommitted selection SHA changed")
    if sha(pilot_path.read_bytes()) != selection["pilot_catalogue_sha256"]:
        raise ValueError("Pilot gold catalogue changed")
    pilot = json.loads(pilot_path.read_bytes())["bunbun_pilot"]
    gold = {
        a["url"].rstrip("/").split("/")[-1]
        for a in pilot["assets"]
        if a["role"] == "primary_report"
    }
    candidates = []
    for pin in selection["candidate_input_pins"]:
        path = Path(pin["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe candidate metadata path")
        data = (workspace / path).read_bytes()
        if sha(data) != pin["sha256"]:
            raise ValueError("Candidate input SHA changed")
        candidates += json.loads(data)
    verify_selection(review, selection, candidates, gold)
    output, assets = [], []
    for row in review["reports"]:
        asset = {
            "path": row["source_asset_path"],
            "sha256": row["source_asset_sha256"],
            "bytes": row["source_asset_bytes"],
            "url": row["source_url"],
        }
        raw = verified_asset(workspace, asset).read_bytes()
        output.append(prepare_row(validate_review(raw, row)))
        assets.append(asset)
    by_id = {r["report_id"]: r for r in output}
    for row in output:
        for ref in row["historical_references"]:
            other_id = ref.get("related_report_id")
            if other_id:
                other = by_id.get(other_id)
                if (
                    not other
                    or not other["personal_count"]
                    or ref["count"] != other["personal_count"]["count"]
                    or date.fromisoformat(other["date"]) >= date.fromisoformat(row["date"])
                    or other["reported_staff_cluster"] != row["reported_staff_cluster"]
                ):
                    raise ValueError("Cross-report historical link unsupported")
    masks = sorted({key for row in output for key in row["use_masks"]})
    audit = {
        "reviewed_reports": len(output),
        "by_category": dict(Counter(r["category"] for r in output)),
        "by_actor_scope": dict(Counter(r["actor_scope"] for r in output)),
        "mask_counts": {key: sum(r["use_masks"][key] for r in output) for key in masks},
        "groups": {
            group: {
                "reviewed_reports": len(
                    selected := [r for r in output if r["group_candidate"] == group]
                ),
                "mask_counts": {key: sum(r["use_masks"][key] for r in selected) for key in masks},
            }
            for group in GROUPS
        },
        "historical_selected_report_edges": sum(
            bool(ref.get("related_report_id")) for r in output for ref in r["historical_references"]
        ),
        "same_date_area_candidate_reports": sum(
            bool(r["same_date_area_candidates"]) for r in output
        ),
        "identical_narrative_candidate_reports": len(output)
        - len({r["narrative_sha256"] for r in output}),
        "confirmed_duplicate_source_reports": 0,
        "confirmed_independent_sessions": 0,
        "selection_sha256": sha(raw_selection),
        "review_sha256": sha(raw_review),
        "new_download_bytes": 0,
        "model_calls": 0,
        "quota_added": 0,
        "product_export": False,
    }
    return output, audit, assets


def apply_overlay(records, reviews):
    """Attach to the original source record only; do not create or qualify sessions."""
    index = {}
    for row in records:
        if row["source_id"] != SOURCE_ID:
            continue
        key = (row["source_id"], row["unit_key"])
        if key in index:
            raise ValueError("Duplicate corpus identity")
        index[key] = row
    pending, seen = [], set()
    for review in reviews:
        if review["source_id"] != SOURCE_ID:
            raise ValueError("Bunbun scope overlay cannot attach to another source")
        key = (review["source_id"], review["report_id"])
        row = index.get(key)
        if row is None or key in seen:
            raise ValueError("Scope overlay source identity missing or repeated")
        seen.add(key)
        context = row.get("context", {})
        if not isinstance(context, dict) or "scope_review_batch2" in context:
            raise ValueError("Bunbun scope review cannot overwrite existing context")
        source_sha = context.get("candidate_preparation", {}).get("source_sha256") or context.get(
            "source_asset_sha256"
        )
        if source_sha != review["source_asset_sha256"]:
            raise ValueError("Scope overlay raw SHA does not match corpus record")
        pending.append((row, review))
    for row, review in pending:
        row.setdefault("context", {})["scope_review_batch2"] = copy.deepcopy(review)
        row["flags"] = sorted(
            set(row.get("flags", [])) | {"scope_review_not_session_qualification"}
        )
    return len(pending)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workspace", type=Path, default=Path("."))
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/bunbun-scope-batch2-20261130")
    )
    args = parser.parse_args()
    rows, audit, assets = load_overlay(args.workspace)
    args.out.mkdir(parents=True, exist_ok=True)
    write_json(args.out / "prepared.json", rows)
    write_json(args.out / "audit.json", audit)
    write_json(args.out / "source-assets.json", assets)
    print(json.dumps(audit, indent=2))


if __name__ == "__main__":
    main()
