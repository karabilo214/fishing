"""Validate the third disjoint Japanese scope review without changing prior evidence."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from . import japan_reports
from .japan_scope import TARGETS, blocks, normalized
from .japan_scope_batch2 import review_batch as verify_batch
from .session_corpus import write_json

REVIEW = Path(__file__).with_name("japan_scope_batch3.json")
PREVIOUS = [
    Path(__file__).with_name(name)
    for name in ("japan_scope_review.json", "japan_scope_batch2.json")
]


def review_batch(root, review, previous, catalogue, target_review):
    rows, audit = verify_batch(root, review, previous, catalogue, target_review)
    audit["format"] = "fishtactix.japan-scope-batch3-audit/v1"
    audit["ayu_personal_score_with_decoys_not_natural_captures"] = sum(
        row.get("decoy_inclusive_personal_score") is not None for row in rows
    )
    audit["partial_zero_reports"] = sum(bool(row.get("zero_stage_evidence")) for row in rows)
    audit["reports_with_explicit_approximate_active_time"] = sum(
        row.get("approximate_reported_active_seconds") is not None for row in rows
    )
    supplemental = review.get("supplemental_unmapped_target_reports", [])
    prior_ids = {r["report_id"] for r in previous["reports"]}
    selected_ids = {r["report_id"] for r in rows}
    extra_ids = [r["report_id"] for r in supplemental]
    if len(set(extra_ids)) != len(extra_ids) or set(extra_ids) & (prior_ids | selected_ids):
        raise ValueError("Supplemental report overlaps existing review")
    assets = {a["path"]: a for a in catalogue["assets"]}

    def source(item):
        asset = assets.get(item["source_asset_path"])
        raw = (root / item["source_asset_path"]).read_bytes()
        if (
            asset is None
            or asset["sha256"] != item["source_asset_sha256"]
            or hashlib.sha256(raw).hexdigest() != item["source_asset_sha256"]
        ):
            raise ValueError("Unverified supplemental/dependency source")
        matches = [
            r for r in japan_reports.reports(raw.decode()) if r["report_id"] == item["report_id"]
        ]
        if len(matches) != 1:
            raise ValueError("Supplemental/dependency source identity missing")
        return matches[0], raw.decode()

    for item in supplemental:
        record, document = source(item)
        if (
            record["source_fields"].get("釣種") != item["source_target_label"]
            or record["local_date"] != item["local_date"]
        ):
            raise ValueError("Supplemental source target/date changed")
        found = blocks(document, item["report_id"])
        narrative = normalized(
            " ".join(
                japan_reports.plain(p)
                for p in re.findall(
                    r'<p\b[^>]*class="[^"]*\btext\b[^"]*"[^>]*>(.*?)</p>', found[0], re.S
                )
            )
        )
        if any(
            not locator or len(locator) > 45 or normalized(locator) not in narrative
            for locator in item["narrative_locators"]
        ):
            raise ValueError("Supplemental locator missing")
        if item["group_candidate"] is not None or item["quota_added"] != 0:
            raise ValueError("Unmapped target cannot silently become a feeding assignment")
    dependencies = {
        item["report_id"]: source(item)[0] for item in review.get("dependency_source_evidence", [])
    }
    for row in rows:
        current, _ = source(row)
        for key in row.get("same_declared_day_location_window_report_candidates", []):
            other = dependencies.get(key)
            if (
                other is None
                or key == row["report_id"]
                or any(
                    [
                        current["local_date"] != other["local_date"],
                        current["source_fields"].get("釣り場など")
                        != other["source_fields"].get("釣り場など"),
                        current["reported_window_seconds"] != other["reported_window_seconds"],
                    ]
                )
            ):
                raise ValueError("Declared outing-context candidate cannot be verified")
    audit["supplemental_unmapped_target_reports"] = len(supplemental)
    audit["total_unique_manually_reviewed_reports"] = len(rows) + len(supplemental)
    audit["same_declared_context_dependency_candidate_reports"] = sum(
        bool(r.get("same_declared_day_location_window_report_candidates")) for r in rows
    )
    audit["actor_resolution_masks"] = dict(Counter(r["actor_resolution_basis"] for r in rows))
    audit["closed_interval_actor_resolution_masks"] = dict(
        Counter(
            r["actor_resolution_basis"]
            for r in rows
            if r["individual_closed_reported_interval_review_supported"]
        )
    )
    audit["explicit_natural_ayu_quantity_and_clock"] = sum(
        r["profile_id"] == "ayu"
        and r.get("reported_natural_capture_count") is not None
        and r["individual_quantity_window_review_supported"]
        for r in rows
    )
    return rows, audit


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data/japan-reports-20261130"))
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/japan-scope-batch3-20261130")
    )
    args = parser.parse_args(argv)
    review_bytes = REVIEW.read_bytes()
    previous = {
        "reports": [row for path in PREVIOUS for row in json.loads(path.read_text())["reports"]]
    }
    rows, audit = review_batch(
        args.data,
        json.loads(review_bytes),
        previous,
        json.loads(japan_reports.CATALOGUE.read_text()),
        json.loads(TARGETS.read_text()),
    )
    audit["review_sha256"] = hashlib.sha256(review_bytes).hexdigest()
    write_json(args.out / "reviewed-records.json", rows)
    write_json(args.out / "audit.json", audit)
    print(json.dumps(audit, ensure_ascii=False))


if __name__ == "__main__":
    main()
