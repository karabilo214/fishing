"""Independent manual review of preselected frozen-rule candidates, retaining partial evidence."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from . import japan_reports
from .japan_preparation import GROUPS
from .japan_scope import TARGETS, normalized
from .japan_scope_batch2 import review_batch as verify_batch
from .japan_scope_candidates import evaluate
from .session_corpus import write_json

REVIEW = Path(__file__).with_name("japan_scope_batch5.json")
SELECTION = Path(__file__).with_name("japan_scope_batch5_selection.json")
PREVIOUS = [
    Path(__file__).with_name(name)
    for name in (
        "japan_scope_review.json",
        "japan_scope_batch2.json",
        "japan_scope_batch3.json",
        "japan_scope_batch4.json",
    )
]
INTERVAL = re.compile(r"(\d{1,2}:\d{2})\s*[~〜～－-]\s*(\d{1,2}:\d{2})")


def minutes(clock):
    hour, minute = map(int, clock.split(":"))
    if not 0 <= hour < 24 or not 0 <= minute < 60:
        raise ValueError("Invalid reviewed local clock")
    return hour * 60 + minute


def verify_selection(review, selection):
    narrow, endings = selection["strong_report_ids"], selection["ending_report_ids"]
    expected = narrow + endings
    ids = [r["report_id"] for r in review["reports"]]
    if len(expected) != len(set(expected)) or set(ids) != set(expected):
        raise ValueError("Review no longer matches precommitted selection")
    assets = {r["report_id"]: r for r in selection["selected_source_assets"]}
    for row in review["reports"]:
        source = assets.get(row["report_id"])
        if source is None or any(
            source[k] != row[k] for k in ("source_asset_path", "source_asset_sha256")
        ):
            raise ValueError("Precommitted source instance changed")
        expected_stratum = (
            "narrow_first_person" if row["report_id"] in narrow else "seeded_ending_count"
        )
        if row["selection_stratum"] != expected_stratum:
            raise ValueError("Precommitted candidate stratum changed")


def review_batch(root, review, previous, catalogue, target_review, selection):
    verify_selection(review, selection)
    rows, audit = verify_batch(root, review, previous, catalogue, target_review)
    assets = {a["path"]: a for a in catalogue["assets"]}
    source_cache = {}

    def record(item):
        path = item["source_asset_path"]
        asset = assets.get(path)
        if asset is None or asset["sha256"] != item["source_asset_sha256"]:
            raise ValueError("Dependency source not pinned")
        if path not in source_cache:
            raw = (root / path).read_bytes()
            if hashlib.sha256(raw).hexdigest() != asset["sha256"]:
                raise ValueError("Dependency source changed")
            source_cache[path] = {r["report_id"]: r for r in japan_reports.reports(raw.decode())}
        if item["report_id"] not in source_cache[path]:
            raise ValueError("Dependency report identity missing")
        return source_cache[path][item["report_id"]]

    dependencies = {
        item["report_id"]: record(item) for item in review.get("dependency_source_evidence", [])
    }
    for row in rows:
        current = record(row)
        for key in row.get("same_declared_day_location_report_candidates", []):
            other = dependencies.get(key)
            if (
                other is None
                or key == row["report_id"]
                or current["local_date"] != other["local_date"]
                or current["source_fields"].get("釣り場など")
                != other["source_fields"].get("釣り場など")
            ):
                raise ValueError("Same-day public-location dependency candidate unsupported")
        window = row["reported_window_seconds"]
        basis = "reported_elapsed_table_window_not_net_active_rod_time" if window else None
        recovery = row.get("narrative_clock_recovery")
        if recovery:
            if window is not None or row.get("split_clock_recovery"):
                raise ValueError(
                    "Narrative recovery cannot silently override an existing or split window"
                )
            for key in ("start_locator", "end_locator"):
                if recovery[key] not in row["narrative_locators"]:
                    raise ValueError("Narrative clock lacks verified source locator")
            clocks = [
                re.findall(r"\d{1,2}:\d{2}", normalized(recovery[key]))
                for key in ("start_locator", "end_locator")
            ]
            if any(len(values) != 1 for values in clocks):
                raise ValueError("Narrative clock ambiguous")
            start, end = [minutes(values[0]) for values in clocks]
            if end <= start or (end - start) * 60 != recovery["elapsed_seconds"]:
                raise ValueError("Narrative elapsed interval cannot be verified")
            window = recovery["elapsed_seconds"]
            basis = "reviewed_narrative_elapsed_clock_window_not_net_active_rod_time"
        split = row.get("split_clock_recovery")
        if split:
            if window is not None:
                raise ValueError("Split recovery cannot silently override a parsed source window")
            label = normalized(row["source_time_label"])
            pairs = INTERVAL.findall(label)
            if len(pairs) < 2 or INTERVAL.sub("", label).strip():
                raise ValueError("Split table clock has unsupported text")
            intervals = [[minutes(start), minutes(end)] for start, end in pairs]
            if any(end <= start for start, end in intervals) or any(
                intervals[i][1] > intervals[i + 1][0] for i in range(len(intervals) - 1)
            ):
                raise ValueError("Split intervals overlap or cross unknown day boundaries")
            elapsed = sum(end - start for start, end in intervals) * 60
            envelope = (intervals[-1][1] - intervals[0][0]) * 60
            if (
                intervals != split["intervals_local_minutes"]
                or elapsed != split["summed_interval_seconds"]
                or envelope != split["envelope_seconds"]
            ):
                raise ValueError("Declared split interval reconstruction changed")
            window = elapsed
            basis = (
                "sum_declared_split_clock_intervals_excludes_explicit_gap_not_net_active_rod_time"
            )
        row["reviewed_elapsed_window_seconds"] = window
        row["reviewed_exposure_basis"] = basis
        supported = (
            bool(window)
            and row["catch_scope"] == "individual"
            and row["individual_reported_count"] is not None
            and not row["individual_clock_scope_blocked"]
        )
        row["personal_quantity_with_any_reviewed_window_supported"] = supported
        row["closed_any_reviewed_window_supported"] = (
            supported and row["temporal_scope"] == "explicit_ending"
        )
        row["reviewed_elapsed_individual_catch_per_hour"] = (
            row["individual_reported_count"] * 3600 / window
            if row["closed_any_reviewed_window_supported"]
            else None
        )
        if (
            row.get("approximate_personal_count") is not None
            and row["individual_reported_count"] is not None
        ):
            raise ValueError("Approximate quantity cannot silently become exact")
        for stage in row.get("zero_stage_evidence", []):
            if stage["locator"] not in row["narrative_locators"] or stage["count"] != 0:
                raise ValueError("Partial zero lacks reviewed source evidence")
        stages = row.get("current_day_natural_capture_stages")
        if stages:
            for stage in stages:
                numbers = re.findall(r"(\d+)(?:匹|尾|枚)", normalized(stage["locator"]))
                inclusive = re.search(r"込み(\d+)(?:匹|尾|枚)", normalized(stage["locator"]))
                if (
                    not numbers
                    or int(numbers[0]) != stage["count"]
                    or stage["count"] < 0
                    or (
                        stage.get("inclusive_score") is not None
                        and (inclusive is None or int(inclusive[1]) != stage["inclusive_score"])
                    )
                ):
                    raise ValueError(
                        "Stage capture and inclusive score numbers are not source grounded"
                    )
            if (
                any(stage["locator"] not in row["narrative_locators"] for stage in stages)
                or sum(stage["count"] for stage in stages) != row["individual_reported_count"]
            ):
                raise ValueError("Current-day stages do not establish personal total")
    audit["format"] = "fishtactix.japan-scope-batch5-audit/v1"
    audit["selection_seed"] = selection["seed"]
    audit["downloads"] = 0
    audit["model_calls"] = 0
    audit["frozen_rules_modified"] = False
    audit["groups_with_recovered_windows"] = {
        group: {
            "reviewed_reports": len(selected := [r for r in rows if r["group_candidate"] == group]),
            "personal_quantity_with_any_reviewed_window_supported": sum(
                r["personal_quantity_with_any_reviewed_window_supported"] for r in selected
            ),
            "closed_any_reviewed_window_supported": sum(
                r["closed_any_reviewed_window_supported"] for r in selected
            ),
        }
        for group in GROUPS
    }
    audit["manual_disagreements_with_narrow_rule"] = dict(
        Counter(
            r["frozen_narrow_disagreement_reason"]
            for r in rows
            if r.get("frozen_narrow_disagreement_reason")
        )
    )
    audit["recovered_narrative_clock_windows"] = sum(
        bool(r.get("narrative_clock_recovery")) for r in rows
    )
    audit["recovered_split_clock_windows"] = sum(bool(r.get("split_clock_recovery")) for r in rows)
    audit["same_day_location_dependency_candidates"] = sum(
        bool(r.get("same_declared_day_location_report_candidates")) for r in rows
    )
    return rows, audit


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data/japan-reports-20261130"))
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/japan-scope-batch5-20261130")
    )
    parser.add_argument(
        "--candidates",
        type=Path,
        default=Path("research-data/japan-scope-candidates-20261130/new-priority-candidates.json"),
    )
    args = parser.parse_args(argv)
    selection = json.loads(SELECTION.read_text())
    candidate_module = Path(__file__).with_name("japan_scope_candidates.py")
    if (
        hashlib.sha256(candidate_module.read_bytes()).hexdigest()
        != selection["candidate_module_sha256"]
        or hashlib.sha256(args.candidates.read_bytes()).hexdigest() != selection["queue_sha256"]
    ):
        raise ValueError("Frozen rules or candidate queue changed after selection")
    previous = {"reports": []}
    for path in PREVIOUS:
        data = json.loads(path.read_text())
        previous["reports"].extend(
            data["reports"] + data.get("supplemental_unmapped_target_reports", [])
        )
    review_bytes = REVIEW.read_bytes()
    review = json.loads(review_bytes)
    rows, audit = review_batch(
        args.data,
        review,
        previous,
        json.loads(japan_reports.CATALOGUE.read_text()),
        json.loads(TARGETS.read_text()),
        selection,
    )
    selected = {r["report_id"]: r for r in json.loads(args.candidates.read_text())}
    audit["frozen_rule_new_review_evaluation"] = evaluate(
        [selected[r["report_id"]] for r in review["reports"]], review["reports"]
    )
    agreement = {}
    for stratum, rule in (
        ("narrow_first_person", "explicit_first_person_quantity"),
        ("seeded_ending_count", "quantity_at_ending"),
    ):
        stratum_rows = [r for r in review["reports"] if r["selection_stratum"] == stratum]
        matched = sum(
            r["catch_scope"] == "individual"
            and r["individual_reported_count"] is not None
            and r["individual_reported_count"]
            in [e.get("count") for e in selected[r["report_id"]]["evidence"] if e["rule"] == rule]
            for r in stratum_rows
        )
        agreement[stratum] = {
            "reviewed": len(stratum_rows),
            "exact_personal_quantity_agreements": matched,
            "quantity_agreement_fraction": matched / len(stratum_rows) if stratum_rows else None,
            "meaning": "Count-only agreement, independently of missing clock; not whole-window or net-active-effort precision.",
        }
    audit["new_stratum_quantity_agreement"] = agreement
    audit["validation_limitation"] = (
        "New manual labels after rules froze; narrow stratum is exhaustive among fourteen selected positives, ending stratum is seeded among positive ending flags. These are not random corpus or sensitivity samples. Missinggoldsupport may mean unknown rather than proven wrong."
    )
    audit["review_sha256"] = hashlib.sha256(review_bytes).hexdigest()
    audit["selection_sha256"] = hashlib.sha256(SELECTION.read_bytes()).hexdigest()
    write_json(args.out / "reviewed-records.json", rows)
    write_json(args.out / "audit.json", audit)
    print(
        json.dumps(
            {k: v for k, v in audit.items() if k != "frozen_rule_new_review_evaluation"},
            ensure_ascii=False,
        )
    )


if __name__ == "__main__":
    main()
