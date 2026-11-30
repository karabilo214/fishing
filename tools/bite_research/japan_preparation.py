"""Review Japanese report targets and per-check readiness without inventing full sessions."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import unicodedata
from collections import Counter
from pathlib import Path

from . import japan_reports
from .session_corpus import write_json

REVIEW = Path(__file__).with_name("japan_target_review.json")
GROUPS = (
    "piscivores",
    "benthic_invertebrate_feeders",
    "planktivores",
    "herbivores",
    "mixed_feeders",
)
MASKS = (
    "source_target_profile_description",
    "reported_target_point_quantity",
    "conditional_report_quantity_window_association",
    "reported_target_size_description",
    "binary_full_trip_success_calibration",
    "normalized_person_hour_cpue",
    "independent_session_quota",
)


def normalized(value):
    return " ".join(unicodedata.normalize("NFKC", value or "").split())


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def size_bounds_cm(value):
    """Keep source size intervals; never turn a range into a typical individual size."""
    match = re.fullmatch(r"(\d+(?:\.\d+)?)(?:\s*-\s*(\d+(?:\.\d+)?))?\s*cm", normalized(value))
    if not match:
        return None
    low, high = float(match[1]), float(match[2] or match[1])
    return [low, high] if 0 < low <= high else None


def point_count(value):
    return (
        isinstance(value, (int, float))
        and not isinstance(value, bool)
        and math.isfinite(value)
        and value >= 0
        and value == int(value)
    )


def review_index(review):
    aliases = {}
    for profile in review["profiles"]:
        if profile["group_candidate"] not in GROUPS or not profile["evidence_urls"]:
            raise ValueError("Unreviewed Japanese group profile")
        for label in profile["target_aliases"]:
            key = normalized(label)
            if not key or key in aliases:
                raise ValueError("Empty or conflicting Japanese target alias")
            aliases[key] = profile
    return aliases


def mechanism(profile, label, context):
    fields = context.get("source_fields", {})
    apparatus = " ".join(str(fields.get(k, "")) for k in ("釣種", "エサ", "ルアー/仕掛け"))
    combined = normalized(label + " " + apparatus)
    if profile and profile["id"] == "ayu":
        if any(k in combined for k in ("コロガシ", "ころがし", "ガリ釣")):
            return "snagging_not_bait_ingestion"
        if any(k in combined for k in ("友", "オトリ", "おとり")):
            return "territorial_decoy_not_bait_ingestion"
        if any(k in combined for k in ("ルアー", "イング")):
            return "ayu_lure_response_mechanism_requires_review"
        return "ayu_capture_mechanism_unverified"
    return "capture_mechanism_unverified"


def prepare(rows, review):
    aliases = review_index(review)
    unique = {}
    for row in rows:
        if row["source_id"] != "casting_staff_reports" or row["kind"] != "angling_report":
            raise ValueError("Unexpected Japanese report source or grain")
        key = row["unit_key"]
        if key in unique and unique[key] != row:
            raise ValueError("Conflicting Japanese report identity")
        unique[key] = row
    output = []
    for key, row in unique.items():
        context = row["context"]
        target = normalized(context.get("source_target_label"))
        profile = aliases.get(target)
        matching = []
        if profile:
            catch_aliases = {normalized(v) for v in profile["catch_aliases"]}
            for entry in row["outcomes"]["reported_catches"]["entries"]:
                if normalized(entry["source_taxon"]) in catch_aliases:
                    matching.append(
                        {
                            "reported_total": entry["reported_total"],
                            "reported_range": entry["reported_range"],
                            "size_bounds_cm": size_bounds_cm(entry["source_size"]),
                        }
                    )
        count = (
            matching[0]["reported_total"]
            if len(matching) == 1 and point_count(matching[0]["reported_total"])
            else None
        )
        window = context.get("reported_window_seconds")
        clock = isinstance(window, (int, float)) and not isinstance(window, bool)
        clock = clock and math.isfinite(window) and window > 0
        overlap = "possible_same_author_site_day_report_overlap" in row["flags"]
        cluster_known = bool(
            context.get("author_hash")
            and row["local_date"]
            and context.get("source_location_label")
        )
        cluster = context.get("possible_author_site_day_cluster") if cluster_known else None
        source_context = target + " " + str(context.get("source_location_label") or "")
        controlled = any(k in source_context for k in ("管理", "釣り堀", "つりぼり", "釣堀"))
        selected_event = any(
            k in source_context for k in ("大会", "カップ", "トーナメント", "予選", "CUP")
        )
        flags = [
            "source_declared_target_not_fish_identification",
            "positive_publication_frame_unknown",
        ]
        if not profile:
            flags.append("source_target_missing_or_not_reviewed")
        if not matching:
            flags.append("matched_target_quantity_unavailable")
        if len(matching) > 1:
            flags.append("multiple_matching_catch_entries_not_summed")
        if any(c["reported_range"] is not None for c in matching):
            flags.append("target_count_range_not_converted_to_point")
        if overlap:
            flags.append("possible_same_author_site_day_overlap")
        if not cluster_known:
            flags.append("author_day_location_cluster_unavailable")
        if context.get("companions_reported"):
            flags.append("companions_reported_not_a_party_size_or_catch_allocation")
        if controlled:
            flags.append("managed_setting_label_present")
        if selected_event:
            flags.append("competition_or_training_label_present")
        capture_mechanism = mechanism(profile, target, context)
        if capture_mechanism == "territorial_decoy_not_bait_ingestion":
            flags.append("ayu_live_decoy_exclusion_from_source_total_unverified")
        output.append(
            {
                "source_id": row["source_id"],
                "report_id": key,
                "source_url": context.get("source_url"),
                "region": row["region"],
                "country": row["country"],
                "local_date": row["local_date"],
                "source_target_label_hash": digest(target) if target else None,
                "reviewed_target_label": target if profile else None,
                "profile_id": profile["id"] if profile else None,
                "scientific_name_candidate": profile["scientific_name_candidate"]
                if profile
                else None,
                "group_candidate": profile["group_candidate"] if profile else None,
                "diet_status": profile["diet_status"] if profile else None,
                "evidence_urls": profile["evidence_urls"] if profile else [],
                "matching_catches": matching,
                "reported_target_count": count,
                "reported_clock_window_seconds": window if clock else None,
                "author_day_location_cluster_hash": digest(cluster) if cluster else None,
                "capture_mechanism": capture_mechanism,
                "research_masks": {
                    "source_target_profile_description": profile is not None,
                    "reported_target_point_quantity": count is not None,
                    "conditional_report_quantity_window_association": count is not None and clock,
                    "reported_target_size_description": any(c["size_bounds_cm"] for c in matching),
                    "binary_full_trip_success_calibration": False,
                    "normalized_person_hour_cpue": False,
                    "independent_session_quota": False,
                },
                "quota_blockers": [
                    "complete_trip_reporting_not_established",
                    "individual_or_party_catch_scope_not_established",
                ],
                "flags": flags,
            }
        )
    groups = {}
    for group in GROUPS:
        selected = [r for r in output if r["group_candidate"] == group]
        partial = [
            r
            for r in selected
            if r["research_masks"]["conditional_report_quantity_window_association"]
        ]
        groups[group] = {
            "explicit_target_candidate_reports": len(selected),
            "reported_target_point_quantity": sum(
                r["research_masks"]["reported_target_point_quantity"] for r in selected
            ),
            "conditional_report_quantity_window_candidates": len(partial),
            "known_author_day_location_clusters_in_partial_candidates": len(
                {r["author_day_location_cluster_hash"] for r in partial} - {None}
            ),
            "capture_mechanisms": dict(Counter(r["capture_mechanism"] for r in selected)),
            "research_mask_counts": {
                mask: sum(r["research_masks"][mask] for r in selected) for mask in MASKS
            },
            "quota_added": 0,
        }
    audit = {
        "format": "fishtactix.japan-preparation-audit/v1",
        "reports": len(output),
        "duplicate_source_views_removed": len(rows) - len(output),
        "unresolved_target_reports": sum(r["profile_id"] is None for r in output),
        "groups": groups,
        "target_profiles": {
            profile["id"]: {
                "scientific_name_candidate": profile["scientific_name_candidate"],
                "group_candidate": profile["group_candidate"],
                "diet_status": profile["diet_status"],
                "candidate_reports": sum(r["profile_id"] == profile["id"] for r in output),
                "conditional_report_quantity_window_candidates": sum(
                    r["profile_id"] == profile["id"]
                    and r["research_masks"]["conditional_report_quantity_window_association"]
                    for r in output
                ),
            }
            for profile in review["profiles"]
        },
        "flags": dict(Counter(f for r in output for f in r["flags"])),
        "quota_added": 0,
        "meaning": "Masks describe separate uses of report observations, not independent trip counts. "
        "No inferred zero trips, missing factors do not discard whole reports.",
        "product_export": "Blocked while source rights remain unresolved; no model activation.",
    }
    return output, audit


def main(argv=None):
    from .corpus_merge import unit

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data/japan-reports-20261130"))
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/japan-preparation-20261130")
    )
    args = parser.parse_args(argv)
    review_bytes = REVIEW.read_bytes()
    source_bytes = japan_reports.CATALOGUE.read_bytes()
    review = json.loads(review_bytes)
    rows, _, _ = japan_reports.load_batch(args.data, unit, catalogue=json.loads(source_bytes))
    annotations, audit = prepare(rows, review)
    audit["input_catalogue_sha256"] = hashlib.sha256(source_bytes).hexdigest()
    audit["target_review_sha256"] = hashlib.sha256(review_bytes).hexdigest()
    write_json(args.out / "annotations.json", annotations)
    write_json(args.out / "audit.json", audit)
    print(json.dumps(audit, ensure_ascii=False))


if __name__ == "__main__":
    main()
