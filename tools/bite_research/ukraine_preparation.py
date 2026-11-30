"""Prepare partial Ukrainian report evidence without inventing targets or effort."""

from __future__ import annotations

import argparse
import copy
import json
import unicodedata
from collections import Counter
from pathlib import Path

REVIEW = Path(__file__).with_name("ukraine_target_review.json")
GROUPS = (
    "piscivores",
    "benthic_invertebrate_feeders",
    "planktivores",
    "herbivores",
    "mixed_feeders",
)


def key(label):
    return unicodedata.normalize("NFKC", label).casefold().strip()


def aliases(review):
    result = {}
    for taxon, profile in review["profiles"].items():
        if profile["group"] not in GROUPS or profile["profile_status"] not in {
            "typical",
            "conditional",
        }:
            raise ValueError("Invalid reviewed profile")
        if not profile["diet_sources"] or not profile["taxonomy_sources"]:
            raise ValueError("Missing reviewed scientific evidence")
        for label in profile["labels"]:
            normalized = key(label)
            if normalized in result or label in review["unresolved_targets"]:
                raise ValueError("Ambiguous reviewed alias")
            result[normalized] = {"taxon": taxon, **profile}
    return result


def profile_for(label, lookup):
    profile = lookup.get(key(label)) if isinstance(label, str) else None
    if profile is None:
        return None
    return {
        "taxon": profile["taxon"],
        "group": profile["group"],
        "profile_status": profile["profile_status"],
        "conditions": profile["conditions"],
        "is_measured_diet": False,
    }


def prepare(rows, review=None):
    """Return independent facts and use-specific masks; never mutate source units."""
    review = review or json.loads(REVIEW.read_text())
    lookup = aliases(review)
    prepared = []
    seen = set()
    for row in rows:
        context = row["context"]
        cluster = context["source_post_key"]
        if cluster in seen:
            raise ValueError("Duplicate source report")
        seen.add(cluster)
        targets = []
        unresolved = []
        for label in context.get("source_primary_target_labels", []):
            profile = profile_for(label, lookup)
            if profile:
                if profile["taxon"] not in {v["taxon"] for v in targets}:
                    targets.append({"source_label": label, **profile})
            else:
                unresolved.append(
                    {
                        "source_label": label,
                        **review["unresolved_targets"].get(
                            label, {"candidate_taxa": [], "reason": "Unreviewed explicit label"}
                        ),
                    }
                )
        catches = []
        for entry in row["outcomes"].get("reported_catches", {}).get("entries", []):
            catches.append(
                {
                    "reported_facts": copy.deepcopy(entry),
                    "profile": profile_for(entry.get("source_taxon"), lookup),
                }
            )
        total = row["outcomes"].get("reported_catches", {}).get("reported_total_count")
        target_taxa = {v["taxon"] for v in targets}
        target_points = [
            v
            for v in catches
            if v["profile"]
            and v["profile"]["taxon"] in target_taxa
            and v["reported_facts"].get("reported_count") is not None
        ]
        window = context.get("reported_window_seconds")
        reviewed_window = context["review_id"] in review["conditional_window_review_ids"]
        if reviewed_window and (
            not target_points or not window or context["catch_scope"] != "author"
        ):
            raise ValueError("Reviewed target/window evidence no longer matches source")
        if reviewed_window:
            bound = review["conditional_window_reviews"][context["review_id"]]
            if (
                any(
                    context.get(k) != bound[k]
                    for k in ("source_body_sha256", "reported_window_seconds")
                )
                or context["source_post_key"] != bound["source_post_sha256"]
                or not any(
                    v["profile"]["taxon"] == bound["taxon"]
                    and v["reported_facts"]["reported_count"] == bound["reported_count"]
                    for v in target_points
                )
            ):
                raise ValueError("Pinned window review no longer matches source facts")
        masks = {
            "explicit_target_taxonomy": bool(targets),
            "conditional_target_profile_description": bool(targets),
            "reported_catch_taxonomy": any(v["profile"] for v in catches),
            "reported_taxon_point_count": any(
                v["reported_facts"].get("reported_count") is not None for v in catches
            ),
            "reported_target_point_count": bool(target_points),
            "conditional_target_count_window_association": reviewed_window,
            "whole_report_count_description": total is not None,
            "whole_report_explicit_zero": total == 0,
            "partial_stage_zero_description": row["outcomes"].get("reported_partial_stage_count")
            == 0,
            "reported_bite_zero_description": row["outcomes"].get("reported_bite_count") == 0,
            "reported_clock_window_description": window is not None,
            "dated_fishing_description": row.get("local_date") is not None,
            "reported_mass_description": context.get("reported_mass_kg") is not None
            or bool(context.get("mass_range_kg"))
            or bool(context.get("reported_mass_components_kg"))
            or bool(context.get("reported_single_fish_masses_kg")),
            "reported_fate_description": any(
                k in row["outcomes"]
                for k in ("retained_total_count", "released_total_count", "all_catch_released")
            )
            or any(
                any(
                    k in v["reported_facts"]
                    for k in (
                        "retained_count",
                        "released_count",
                        "retained_count_lower_bound",
                        "released_count_lower_bound_exclusive",
                    )
                )
                for v in catches
            ),
            "binary_full_trip_target_success_calibration": False,
            "normalized_person_hour_cpue": False,
            "independent_session_quota": False,
            "product_export": False,
        }
        blockers = {
            "binary_full_trip_target_success_calibration": [
                "self_selected_and_moderated_reporting_without_sampling_frame",
                "complete_target_response_not_established",
            ],
            "normalized_person_hour_cpue": ["active_person_effort_not_verified"],
            "independent_session_quota": ["individual_trip_scope_and_sampling_not_qualified"],
            "product_export": ["source_licence_unresolved"],
        }
        if not targets:
            blockers["explicit_target_taxonomy"] = [
                "explicit_goal_absent" if not unresolved else "explicit_goal_taxonomy_unresolved"
            ]
        if not reviewed_window:
            blockers["conditional_target_count_window_association"] = [
                "matched_target_count_and_whole_outing_window_not_jointly_reviewed"
            ]
        prepared.append(
            {
                "source_id": row["source_id"],
                "unit_key": row["unit_key"],
                "source_report_cluster": cluster,
                "provenance": {
                    k: context.get(k)
                    for k in (
                        "source_url",
                        "source_asset_path",
                        "source_asset_sha256",
                        "ordinal",
                        "source_body_sha256",
                        "review_id",
                    )
                },
                "explicit_targets": targets,
                "unresolved_explicit_targets": unresolved,
                "classified_catch_observations": catches,
                "source_facts": {
                    "outcomes": copy.deepcopy(row["outcomes"]),
                    "context": copy.deepcopy(context),
                    "local_date": row.get("local_date"),
                    "waterbody_key": row.get("waterbody_key"),
                },
                "target_point_observations": target_points,
                "reported_target_count_per_clock_hour": [
                    {
                        "taxon": v["profile"]["taxon"],
                        "count": v["reported_facts"]["reported_count"],
                        "reported_window_seconds": window,
                        "count_per_reported_clock_hour": v["reported_facts"]["reported_count"]
                        * 3600
                        / window,
                        "is_normalized_cpue": False,
                    }
                    for v in target_points
                ]
                if reviewed_window
                else [],
                "use_masks": masks,
                "blockers": blockers,
            }
        )
    groups = {}
    for group in GROUPS:
        members = [r for r in prepared if any(t["group"] == group for t in r["explicit_targets"])]
        groups[group] = {
            "explicit_target_reports": len(members),
            "typical_target_profile_reports": sum(
                any(
                    t["group"] == group and t["profile_status"] == "typical"
                    for t in r["explicit_targets"]
                )
                for r in members
            ),
            "conditional_target_profile_reports": sum(
                any(
                    t["group"] == group and t["profile_status"] == "conditional"
                    for t in r["explicit_targets"]
                )
                for r in members
            ),
            "target_point_count_reports": sum(
                any(v["profile"]["group"] == group for v in r["target_point_observations"])
                for r in members
            ),
            "target_count_window_reports": sum(
                r["use_masks"]["conditional_target_count_window_association"] for r in members
            ),
            "caught_taxon_profile_reports": sum(
                any(
                    v["profile"] and v["profile"]["group"] == group
                    for v in r["classified_catch_observations"]
                )
                for r in prepared
            ),
            "independent_quota_added": 0,
        }
    audit = {
        "review_version": review["version"],
        "reports": len(prepared),
        "rights_status": review["rights_status"],
        "groups": groups,
        "masks": {
            name: sum(r["use_masks"][name] for r in prepared) for name in prepared[0]["use_masks"]
        }
        if prepared
        else {},
        "unresolved_target_labels": dict(
            Counter(t["source_label"] for r in prepared for t in r["unresolved_explicit_targets"])
        ),
        "counting_note": "Reports can have multiple targets/groups; catches are not independent trips. Conditional profiles require stage/habitat checks. All source facts remain available independently of masks.",
    }
    return prepared, audit


def load_batch(raw_root, factory):
    from .eurasia_new_sessions import load_batch as pilot
    from .ukraine_facts_batch2 import load_batch as batch2

    rows = pilot(raw_root, factory)[0] + batch2(raw_root, factory)[0]
    rows = copy.deepcopy(rows)
    catalogue = json.loads(Path(__file__).with_name("eurasia_discovery_20261130.json").read_text())
    assets = {a["url"]: a for a in catalogue["assets"]}
    for row in rows:
        asset = assets[row["context"]["source_url"]]
        row["context"]["source_asset_path"] = asset["path"]
        row["context"]["source_asset_sha256"] = asset["sha256"]
    prepared, audit = prepare(rows)
    # Source inventories were registered by the original loaders; this is a view.
    return prepared, audit, []


def main():
    from .corpus_merge import unit

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--raw-root", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    records, audit, _ = load_batch(args.raw_root, unit)
    args.output.mkdir(parents=True, exist_ok=True)
    for name, value in (("prepared.json", records), ("audit.json", audit)):
        (args.output / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(audit, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
