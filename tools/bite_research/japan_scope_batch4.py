"""Verify another disjoint pinned scope review and preserve measurement/window differences."""

from __future__ import annotations

import argparse
import copy
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from . import japan_reports
from .japan_preparation import GROUPS
from .japan_scope import TARGETS, normalized
from .japan_scope_batch2 import review_batch as verify_batch
from .session_corpus import write_json

REVIEW = Path(__file__).with_name("japan_scope_batch4.json")
PREVIOUS = [
    Path(__file__).with_name(name)
    for name in ("japan_scope_review.json", "japan_scope_batch2.json", "japan_scope_batch3.json")
]


def review_batch(root, review, previous, catalogue, target_review):
    rows, audit = verify_batch(root, review, previous, catalogue, target_review)
    for row in rows:
        source = next(
            r
            for r in japan_reports.reports((root / row["source_asset_path"]).read_text())
            if r["report_id"] == row["report_id"]
        )
        if row["method_label"] != source["source_fields"].get("釣種"):
            raise ValueError("Declared method label does not match source")
        row["method_context"] = (
            "tomozuri_explicit_target_method_label"
            if row["profile_id"] == "ayu" and "友" in row["method_label"]
            else "generic_ayu_label_method_not_resolved"
            if row["profile_id"] == "ayu"
            else "smelt_target_method_not_inferred_from_diet"
        )
        recovery = row.get("explicit_natural_recovery_locator")
        if recovery:
            if recovery not in row["narrative_locators"]:
                raise ValueError("Natural capture recovery lacks a verified source locator")
            match = re.search(r"で(\d+)匹\(込み(\d+)匹\)", normalized(recovery))
            if (
                not match
                or int(match[1]) != row["individual_reported_count"]
                or int(match[2]) != row["table_target_count"]
                or int(match[2]) != row.get("decoy_inclusive_personal_score")
                or row.get("reported_natural_capture_count") != int(match[1])
                or row["catch_scope"] != "individual"
            ):
                raise ValueError("Natural capture and inclusive score not explicitly reconciled")
            aligned = (
                bool(row["reported_window_seconds"]) and not row["individual_clock_scope_blocked"]
            )
            row["individual_quantity_window_review_supported"] = aligned
            row["individual_closed_reported_interval_review_supported"] = (
                aligned and row["temporal_scope"] == "explicit_ending"
            )
            row["reported_elapsed_individual_catch_per_hour"] = (
                int(match[1]) * 3600 / row["reported_window_seconds"]
                if row["individual_closed_reported_interval_review_supported"]
                else None
            )
        blocker = row.get("additional_window_blocker")
        if blocker and blocker != "narrative_end_mismatch":
            raise ValueError("Unknown additional window blocker")
        if blocker:
            row["individual_clock_scope_blocked"] = True
            for field in (
                "individual_quantity_window_review_supported",
                "individual_closed_reported_interval_review_supported",
                "individual_bounded_interval_result_review_supported",
            ):
                row[field] = False
            row["reported_elapsed_individual_catch_per_hour"] = None
        for zero in row.get("zero_stage_evidence", []):
            if (
                zero["locator"] not in row["narrative_locators"]
                or zero["count"] != 0
                or zero["scope"] != "initial_stage_only_not_whole_trip"
            ):
                raise ValueError("Partial zero evidence is not tied to reviewed source stage")
    audit["format"] = "fishtactix.japan-scope-batch4-audit/v1"
    audit["groups"] = {
        group: {
            "reviewed_reports": len(selected := [r for r in rows if r["group_candidate"] == group]),
            "individual_quantity_window_supported": sum(
                r["individual_quantity_window_review_supported"] for r in selected
            ),
            "individual_closed_reported_intervals_supported": sum(
                r["individual_closed_reported_interval_review_supported"] for r in selected
            ),
            "individual_clock_scope_blocked": sum(
                r["individual_clock_scope_blocked"] for r in selected
            ),
            "personal_quantities_recovered_from_ranges": sum(
                r["personal_quantity_recovered_from_range"] for r in selected
            ),
            "quota_added": 0,
        }
        for group in GROUPS
    }
    audit["additional_window_blockers"] = dict(
        Counter(r["additional_window_blocker"] for r in rows if r.get("additional_window_blocker"))
    )
    audit["explicit_natural_capture_vs_decoy_score_recoveries"] = sum(
        bool(r.get("explicit_natural_recovery_locator")) for r in rows
    )
    audit["partial_zero_reports"] = sum(bool(r.get("zero_stage_evidence")) for r in rows)
    audit["whole_trip_zero_reports"] = sum(
        r["individual_reported_count"] == 0
        and r["catch_scope"] == "individual"
        and r["temporal_scope"] == "explicit_ending"
        for r in rows
    )
    audit["closed_interval_actor_resolution_masks"] = dict(
        Counter(
            r["actor_resolution_basis"]
            for r in rows
            if r["individual_closed_reported_interval_review_supported"]
        )
    )
    audit["method_contexts"] = dict(Counter(r["method_context"] for r in rows))
    return rows, audit


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data/japan-reports-20261130"))
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/japan-scope-batch4-20261130")
    )
    args = parser.parse_args(argv)
    previous = {"reports": []}
    for path in PREVIOUS:
        data = json.loads(path.read_text())
        previous["reports"].extend(copy.deepcopy(data["reports"]))
        previous["reports"].extend(
            copy.deepcopy(data.get("supplemental_unmapped_target_reports", []))
        )
    payload = REVIEW.read_bytes()
    rows, audit = review_batch(
        args.data,
        json.loads(payload),
        previous,
        json.loads(japan_reports.CATALOGUE.read_text()),
        json.loads(TARGETS.read_text()),
    )
    audit["review_sha256"] = hashlib.sha256(payload).hexdigest()
    write_json(args.out / "reviewed-records.json", rows)
    write_json(args.out / "audit.json", audit)
    print(json.dumps(audit, ensure_ascii=False))


if __name__ == "__main__":
    main()
