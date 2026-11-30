"""Aggregate reviewed evidence units without qualifying sessions or changing quota rules.

Inputs are existing manual reviews and their separately validated derived masks. This
module checks source identity and reports masks, not a new narrative/actor parser.
"""

from __future__ import annotations

import argparse
import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path

from . import japan_reports
from .japan_scope import normalized
from .session_corpus import write_json

FILES = ["japan_scope_review.json"] + [f"japan_scope_batch{i}.json" for i in range(2, 7)]


def fingerprint(value):
    return hashlib.sha256(normalized(value or "").encode()).hexdigest()


def evidence_masks(row):
    """Describe reviewed evidence, never infer a catch from missing data or a table."""
    count = row.get("individual_reported_count")
    natural = row.get("reported_natural_capture_count")
    kind = row.get("outcome_measurement_kind") or "reported_count_basis_not_further_typed"
    window = row.get("reviewed_elapsed_window_seconds") or row.get("reported_window_seconds")
    blocked = (
        bool(row.get("individual_clock_scope_blocked"))
        or row.get("window_alignment")
        in {"participant_start_mismatch", "multiple_sites_unsplit", "multiple_current_outings"}
        or bool(row.get("additional_window_blocker"))
    )
    supported = bool(row.get("personal_quantity_with_any_reviewed_window_supported")) or bool(
        row.get("individual_quantity_window_review_supported")
    )
    closed = bool(row.get("closed_any_reviewed_window_supported")) or bool(
        row.get("individual_closed_reported_interval_review_supported")
    )
    bounded = bool(row.get("individual_bounded_interval_result_review_supported"))
    incompatible = kind in {
        "ending_livewell_inventory_excluding_decoys",
        "accepted_weighing_tally",
        "narrative_capture_events_conflict_with_table",
        "personal_reported_weight_only",
    } or (row.get("decoy_inclusive_personal_score") is not None and natural is None)
    return {
        "source_table_count_present_owner_not_assumed": row.get("table_target_count") is not None,
        "source_table_range_present_owner_not_assumed": bool(row.get("table_target_ranges")),
        "reviewed_personal_quantity_present_including_conflicts": count is not None,
        "reviewed_personal_conflicting_quantity": row.get("catch_scope") == "individual_conflict",
        "reviewed_party_exact_quantity": row.get("party_reported_count") is not None,
        "reviewed_party_approximate_point": row.get("approximate_party_total") is not None,
        "reviewed_personal_approximate_point": row.get("approximate_personal_count") is not None,
        "reviewed_personal_weight_kg": row.get("personal_reported_weight_kg") is not None,
        "reviewed_decoy_inclusive_personal_score": row.get("decoy_inclusive_personal_score")
        is not None,
        "reviewed_explicit_natural_capture_count": natural is not None,
        "reviewed_stage_or_partial_outcome": any(
            row.get(k) is not None
            for k in (
                "partial_zero_count",
                "reported_stage_counts",
                "current_day_natural_capture_stages",
                "zero_stage_evidence",
                "source_no_response_subinterval_hours",
                "first_day_personal_count",
                "decoy_inclusive_stage_score",
            )
        )
        or row.get("catch_scope") == "individual_mid_session",
        "reported_clock_present_not_net_active": bool(window),
        "participant_clock_alignment_blocked": blocked,
        "existing_personal_quantity_clock_mask": supported and not blocked,
        "existing_closed_personal_quantity_clock_mask": closed and not blocked,
        "existing_bounded_personal_quantity_clock_mask": bounded and not blocked,
        "reported_count_rate_research_mask_endpoint_review_required": supported
        and (closed or bounded)
        and not blocked
        and not incompatible
        and count is not None,
        "inventory_endpoint_separate_unit": kind == "ending_livewell_inventory_excluding_decoys",
        "accepted_tally_endpoint_separate_unit": kind == "accepted_weighing_tally",
        "explicit_personal_zero": count == 0 and row.get("catch_scope") == "individual",
        "feeding_group_explicitly_reviewed": row.get("group_candidate") is not None,
    }


def aggregate(rows, metadata, corpus):
    """Metadata must be SHA-checked source facts; cohort links are candidates only."""
    seen, results = set(), []
    by_day = defaultdict(list)
    for item in corpus:
        by_day[item["local_date"]].append(item)
    for row in rows:
        key = (row["source_id"], row["report_id"])
        if key in seen:
            raise ValueError("Duplicate canonical source report")
        seen.add(key)
        source = metadata[row["report_id"]]
        if row.get("local_date") not in {None, source["local_date"]}:
            raise ValueError("Reviewed date differs from pinned report")
        if source["source_asset_sha256"] != row["source_asset_sha256"]:
            raise ValueError("Source instance differs")
        place = normalized(source["source_location_label"])
        clock = normalized(source.get("source_time_label") or "")
        exact, duplicate, broad = [], [], []
        fragment = normalized(row.get("source_public_waterbody_fragment") or "")
        for other in by_day[source["local_date"]]:
            if other["report_id"] == row["report_id"]:
                continue
            same_place = normalized(other["source_location_label"]) == place and bool(place)
            if same_place:
                exact.append(other["report_id"])
                if (
                    source.get("author_hash")
                    and source["author_hash"] == other.get("author_hash")
                    and clock
                    and clock == normalized(other.get("source_time_label") or "")
                ):
                    duplicate.append(other["report_id"])
            if fragment and fragment in normalized(other["source_location_label"]):
                broad.append(other["report_id"])
        results.append(
            {
                "source_key": ":".join(key),
                "report_id": row["report_id"],
                "source_asset_sha256": source["source_asset_sha256"],
                "local_date": source["local_date"],
                "group_candidate": row.get("group_candidate"),
                "author_pseudonym_hash": source.get("author_hash"),
                "source_location_fingerprint": fingerprint(place),
                "reported_clock_fingerprint": fingerprint(clock),
                "measurement_kind": row.get("outcome_measurement_kind") or "not_further_typed",
                "catch_scope": row.get("catch_scope", "not_recorded"),
                "masks": evidence_masks(row),
                "same_author_location_day_clock_duplicate_candidates": sorted(set(duplicate)),
                "same_source_location_day_context_candidates": sorted(set(exact)),
                "same_public_fragment_day_unresolved_candidates": sorted(set(broad)),
                "previously_reviewed_probable_shared_outing_links": row.get(
                    "probable_shared_outing_with_prior_report_ids", []
                ),
                "feature_masks": row.get("feature_masks", {}),
                "unknown_covariate_masks_not_normalized_in_older_reviews": "feature_masks"
                not in row,
                "quota_added": 0,
            }
        )

    def mask_counts(selected):
        return dict(
            Counter(key for row in selected for key, value in row["masks"].items() if value)
        )

    groups = {
        group: mask_counts([r for r in results if r["group_candidate"] == group])
        for group in (
            "piscivores",
            "benthic_invertebrate_feeders",
            "planktivores",
            "herbivores",
            "mixed_feeders",
            "unmapped",
        )
    }
    if "unmapped" in groups:
        groups["unmapped"] = mask_counts([r for r in results if r["group_candidate"] is None])
    audit = {
        "format": "fishtactix.japan-session-readiness-evidence/v1",
        "reviewed_reports": len(results),
        "reviewed_scope_statuses": dict(Counter(r["catch_scope"] for r in results)),
        "groups_are_candidates_not_final_taxon_or_life_stage_approval": True,
        "peer_search_scope": "All 8922 cached source metadata rows; selected 192 independently SHA-checked against pinned HTML. External peer matches require their own source review before collapsing observations.",
        "mask_counts": mask_counts(results),
        "groups": groups,
        "distinct_source_location_day_contexts": len(
            {(r["source_location_fingerprint"], r["local_date"]) for r in results}
        ),
        "distinct_anonymous_authors": len(
            {r["author_pseudonym_hash"] for r in results if r["author_pseudonym_hash"]}
        ),
        "reports_with_duplicate_candidates": sum(
            bool(r["same_author_location_day_clock_duplicate_candidates"]) for r in results
        ),
        "reports_with_same_location_day_candidates": sum(
            bool(r["same_source_location_day_context_candidates"]) for r in results
        ),
        "reports_with_fragment_day_candidates": sum(
            bool(r["same_public_fragment_day_unresolved_candidates"]) for r in results
        ),
        "independence": "Source keys deduplicated; context links are not proven independent outings. "
        "Retain participant outcomes, cluster probable shared parties and unresolved venue/day peers "
        "before quota or validation splits; repeated authors remain dependent across dates.",
        "unit": "Reported elapsed clock is valid only for the bound endpoint/actor; not net rod time. "
        "Inventory, accepted tally, weight, approximate point, score and stage are distinct units.",
        "qualification": "Masks describe reviewed evidence, not automatic qualification. Unknown "
        "depth/oxygen/vegetation do not erase an outcome. Older covariate masks are unknown, not false.",
        "probability_limit": "Published staff reports omit an unknown number of trips. Their "
        "conditional counts/rates do not identify unconditional trip success or bite probability. "
        "Zero landed fish is not zero bites. No representative trip denominator is established.",
        "next_validation": "Freeze endpoint/actor/clock/dependency policy, select unread source-hashed "
        "reports before reading outcomes, blind dual-review and adjudicate; report tuple precision "
        "and coverage separately. Split by party, waterbody/day and author; use another source "
        "family for transfer. These 192 are development evidence, not a held-out test.",
        "automatic_quota_increase": 0,
        "verified_sessions_created": 0,
        "network_calls": 0,
        "model_calls": 0,
    }
    return results, audit


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data/japan-reports-20261130"))
    parser.add_argument("--derived-root", type=Path, default=Path("research-data"))
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/japan-session-readiness-20261130")
    )
    args = parser.parse_args(argv)
    rows, manifests, cache = [], [], {}
    for index, name in enumerate(FILES):
        path = Path(__file__).with_name(name)
        raw = path.read_bytes()
        review = json.loads(raw)
        folder = "japan-scope-20261130" if index == 0 else f"japan-scope-batch{index + 1}-20261130"
        derived_path = args.derived_root / folder / "reviewed-records.json"
        derived = {r["report_id"]: r for r in json.loads(derived_path.read_bytes())}
        manifests.append(
            {
                "review": name,
                "review_sha256": hashlib.sha256(raw).hexdigest(),
                "derived_sha256": hashlib.sha256(derived_path.read_bytes()).hexdigest(),
            }
        )
        for row in review["reports"] + review.get("supplemental_unmapped_target_reports", []):
            item = derived.get(row["report_id"], row)
            for field in (
                "source_asset_sha256",
                "source_asset_path",
                "catch_scope",
                "group_candidate",
            ):
                if item.get(field) != row.get(field):
                    raise ValueError("Derived review identity changed")
            rows.append({"source_id": "casting_staff_reports", **item})
    for row in rows:
        path = row["source_asset_path"]
        if path not in cache:
            raw = (args.data / path).read_bytes()
            if hashlib.sha256(raw).hexdigest() != row["source_asset_sha256"]:
                raise ValueError("Pinned source SHA changed")
            cache[path] = {r["report_id"]: r for r in japan_reports.reports(raw.decode())}
        source = cache[path][row["report_id"]]
        if (
            "source_time_label" in row
            and source["source_fields"].get("時間") != row["source_time_label"]
        ):
            raise ValueError("Source clock differs from review")
    corpus_path = args.derived_root / "japan-preparation-20261130/source-rows.json"
    corpus = [
        {
            "report_id": r["unit_key"],
            "local_date": r["local_date"],
            "author_hash": r["context"]["author_hash"],
            "source_location_label": r["context"]["source_location_label"],
            "source_time_label": r["context"]["source_fields"].get("時間"),
        }
        for r in json.loads(corpus_path.read_bytes())
    ]
    by_id = {r["report_id"]: r for r in corpus}
    metadata = {}
    for row in rows:
        source = cache[row["source_asset_path"]][row["report_id"]]
        item = {
            "report_id": row["report_id"],
            "local_date": source["local_date"],
            "author_hash": source["author_hash"],
            "source_location_label": source["source_fields"].get("釣り場など"),
            "source_time_label": source["source_fields"].get("時間"),
        }
        if item != by_id[row["report_id"]]:
            raise ValueError("Corpus metadata does not equal pinned source")
        metadata[row["report_id"]] = {**item, "source_asset_sha256": row["source_asset_sha256"]}
    records, audit = aggregate(rows, metadata, corpus)
    audit["input_manifests"] = manifests
    audit["metadata_cache_sha256"] = hashlib.sha256(corpus_path.read_bytes()).hexdigest()
    write_json(args.out / "records.json", records)
    write_json(args.out / "audit.json", audit)
    print(json.dumps(audit, ensure_ascii=False))


if __name__ == "__main__":
    main()
