"""Verify a disjoint second scope batch and keep known exposure/outing dependencies explicit."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from . import japan_reports
from .japan_preparation import GROUPS
from .japan_scope import TARGETS, blocks, field_values, normalized, review_sources
from .session_corpus import write_json

REVIEW = Path(__file__).with_name("japan_scope_batch2.json")
PREVIOUS = Path(__file__).with_name("japan_scope_review.json")
WINDOW_BLOCKERS = {
    "participant_start_mismatch",
    "multiple_current_outings",
    "multiple_sites_unsplit",
}
WINDOW_SCOPES = WINDOW_BLOCKERS | {"declared_window_no_specific_conflict"}


def id_set_sha256(ids):
    return hashlib.sha256(json.dumps(sorted(set(ids)), separators=(",", ":")).encode()).hexdigest()


def verified_block(root, row):
    raw = (root / row["source_asset_path"]).read_bytes()
    if hashlib.sha256(raw).hexdigest() != row["source_asset_sha256"]:
        raise ValueError("Source changed after scope verification")
    document = raw.decode("utf-8")
    found = blocks(document, row["report_id"])
    if len(found) != 1:
        raise ValueError("Ambiguous linked report")
    return found[0]


def verify_author_prefix(root, row):
    """Resolve one reviewed actor link against the source without exporting the name."""
    locator = row.get("author_prefix_verification_locator")
    if not locator:
        return False
    block = verified_block(root, row)
    narrative = normalized(
        " ".join(
            japan_reports.plain(p)
            for p in re.findall(r'<p\b[^>]*class="[^"]*\btext\b[^"]*"[^>]*>(.*?)</p>', block, re.S)
        )
    )
    candidates = re.findall(r"([一-龥]{1,6})" + re.escape(normalized(locator)), narrative)
    author_fields = field_values(block, "釣行者")
    if not any(name in field for name in candidates for field in author_fields):
        raise ValueError("Reviewed count actor does not match the source author field")
    return True


def review_batch(root, review, previous, catalogue, target_review):
    previous_ids = {r["report_id"] for r in previous["reports"]}
    current_ids = [r["report_id"] for r in review["reports"]]
    if len(current_ids) != review["expected_report_count"] or len(set(current_ids)) != len(
        current_ids
    ):
        raise ValueError("Second scope batch is incomplete or contains duplicate source IDs")
    if previous_ids.intersection(current_ids):
        raise ValueError("Second scope batch overlaps the previous review")
    if id_set_sha256(previous_ids) != review["previous_review_id_set_sha256"]:
        raise ValueError("Previous reviewed ID set changed")
    if any(r.get("window_alignment") not in WINDOW_SCOPES for r in review["reports"]):
        raise ValueError("Unknown source window alignment")
    rows, base_audit = review_sources(root, review, catalogue, target_review)
    previous_by_id = {r["report_id"]: r for r in previous["reports"]}
    linked_ids = {
        key for row in rows for key in row.get("probable_shared_outing_with_prior_report_ids", [])
    }
    if not linked_ids.issubset(previous_ids):
        raise ValueError("Related prior outing ID is not in the previous review")
    linked_rows, _ = review_sources(
        root,
        {"reports": [previous_by_id[key] for key in sorted(linked_ids)]},
        catalogue,
        target_review,
    )
    linked_by_id = {r["report_id"]: r for r in linked_rows}
    for row in rows:
        related = row.get("probable_shared_outing_with_prior_report_ids", [])
        for key in related:
            prior = linked_by_id[key]
            if (
                not row["local_date"]
                or row["local_date"] != prior["local_date"]
                or not row["reported_window_seconds"]
                or row["reported_window_seconds"] != prior["reported_window_seconds"]
                or normalized(row["source_time_label"]) != normalized(prior["source_time_label"])
            ):
                raise ValueError("Probable shared outing date or clock does not match")
            current_place = field_values(verified_block(root, row), "釣り場など")
            previous_place = field_values(verified_block(root, prior), "釣り場など")
            if not current_place or current_place != previous_place:
                raise ValueError("Probable shared outing source location does not match")
        if row.get("author_prefix_verification_locator"):
            row["source_author_count_link_verified"] = verify_author_prefix(root, row)
        blocked = row.get("window_alignment") in WINDOW_BLOCKERS
        row["individual_clock_scope_blocked"] = blocked
        if blocked:
            row["individual_quantity_window_review_supported"] = False
            row["individual_closed_reported_interval_review_supported"] = False
            row["individual_bounded_interval_result_review_supported"] = False
            row["reported_elapsed_individual_catch_per_hour"] = None
        row["environmental_outing_independence_status"] = (
            "probable_shared_outing_with_prior_report"
            if related
            else "not_independently_established"
        )
        captures = row.get("reported_natural_capture_count")
        if captures is not None and (
            type(captures) is not int
            or captures < 0
            or captures != row["individual_reported_count"]
        ):
            raise ValueError("Natural captures do not match the reviewed personal count")
    groups = {}
    for group in GROUPS:
        selected = [r for r in rows if r["group_candidate"] == group]
        groups[group] = {
            "reviewed_reports": len(selected),
            "individual_quantity_window_supported": sum(
                r["individual_quantity_window_review_supported"] for r in selected
            ),
            "individual_closed_reported_intervals_supported": sum(
                r["individual_closed_reported_interval_review_supported"] for r in selected
            ),
            "individual_bounded_interval_results_supported": sum(
                r["individual_bounded_interval_result_review_supported"] for r in selected
            ),
            "personal_quantities_recovered_from_ranges": sum(
                r["personal_quantity_recovered_from_range"] for r in selected
            ),
            "individual_clock_scope_blocked": sum(
                r["individual_clock_scope_blocked"] for r in selected
            ),
            "scope_statuses": dict(Counter(r["catch_scope"] for r in selected)),
            "quota_added": 0,
        }
    audit = {
        **base_audit,
        "format": "fishtactix.japan-scope-batch2-audit/v1",
        "groups": groups,
        "previous_review_reports": len(previous_ids),
        "overlap_with_previous_review": 0,
        "previous_review_id_set_sha256": id_set_sha256(previous_ids),
        "known_window_scope_blockers": dict(
            Counter(r["window_alignment"] for r in rows if r["individual_clock_scope_blocked"])
        ),
        "probable_shared_outings_with_previous_review": sum(
            bool(r.get("probable_shared_outing_with_prior_report_ids")) for r in rows
        ),
        "narrative_author_links_verified_without_exporting_names": sum(
            r.get("source_author_count_link_verified", False) for r in rows
        ),
        "ayu_reports_with_explicit_natural_capture_counts": sum(
            r["profile_id"] == "ayu" and r.get("reported_natural_capture_count") is not None
            for r in rows
        ),
        "unrefined_core_scope_group_counts": base_audit["groups"],
    }
    return rows, audit


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data/japan-reports-20261130"))
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/japan-scope-batch2-20261130")
    )
    args = parser.parse_args(argv)
    review_bytes, previous_bytes = REVIEW.read_bytes(), PREVIOUS.read_bytes()
    catalogue_bytes, target_bytes = japan_reports.CATALOGUE.read_bytes(), TARGETS.read_bytes()
    rows, audit = review_batch(
        args.data,
        json.loads(review_bytes),
        json.loads(previous_bytes),
        json.loads(catalogue_bytes),
        json.loads(target_bytes),
    )
    audit["scope_batch2_review_sha256"] = hashlib.sha256(review_bytes).hexdigest()
    audit["previous_scope_review_sha256"] = hashlib.sha256(previous_bytes).hexdigest()
    audit["source_catalogue_sha256"] = hashlib.sha256(catalogue_bytes).hexdigest()
    audit["target_review_sha256"] = hashlib.sha256(target_bytes).hexdigest()
    write_json(args.out / "reviewed-records.json", rows)
    write_json(args.out / "audit.json", audit)
    print(json.dumps(audit, ensure_ascii=False))


if __name__ == "__main__":
    main()
