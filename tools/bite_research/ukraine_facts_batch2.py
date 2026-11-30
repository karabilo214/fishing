"""Additional reviewed facts reuse the pinned Ukrainian archive without counting assets twice."""

from __future__ import annotations

import json
import math
from collections import Counter
from datetime import date, timedelta
from pathlib import Path

from .eurasia_new_sessions import normalize, posts
from .session_corpus import verify

CATALOGUE = Path(__file__).with_name("ukraine_facts_batch2.json")
BASE_CATALOGUE = Path(__file__).with_name("eurasia_discovery_20261130.json")
COUNT_FIELDS = {
    "reported_count",
    "retained_count",
    "released_count",
    "count_lower_bound",
    "count_lower_bound_exclusive",
    "count_approximate",
    "released_count_lower_bound_exclusive",
    "retained_count_lower_bound",
}
COUNT_SCALARS = {"retained_total_count", "released_total_count", "lost_total_count"}
LABEL_FIELDS = {"source_method_labels", "source_bait_labels", "stomach_content_taxa"}
POINT_FIELDS = {
    "reported_rod_count",
    "reported_party_size",
    "reported_fishing_depth_m",
    "additional_single_fish_mass_kg",
    "reported_partial_window_seconds",
}
RANGE_FIELDS = {
    "mass_range_kg",
    "reported_fishing_depth_range_m",
    "reported_water_temperature_range_c",
    "reported_catch_length_range_cm",
}
VECTOR_FIELDS = {"reported_depth_values_m", "reported_lengths_cm", "reported_mass_components_kg"}
SCOPE_FIELDS = {"mass_scope", "partial_window_scope", "partial_stage_scope", "outcome_scope"}


def nonnegative(value, *, integer=False):
    if (
        isinstance(value, bool)
        or not isinstance(value, (int, float))
        or not math.isfinite(value)
        or value < 0
        or (integer and not isinstance(value, int))
    ):
        raise ValueError("Invalid reviewed numeric fact")
    return value


def label(value):
    if not isinstance(value, str) or not value or len(value) > 100 or "\n" in value:
        raise ValueError("Expected a short source label")
    return value


def catch_facts(items):
    result = []
    allowed = COUNT_FIELDS | {
        "source_taxon",
        "source_scientific_taxon",
        "count_range",
        "count_precision",
    }
    for item in items:
        if set(item) - allowed:
            raise ValueError("Unexpected reviewed catch field")
        kept = {}
        for key, value in item.items():
            if key in COUNT_FIELDS:
                kept[key] = nonnegative(value, integer=True) if value is not None else None
            elif key == "count_range":
                if len(value) != 2:
                    raise ValueError("Invalid reviewed count range")
                kept[key] = [nonnegative(v, integer=True) for v in value]
                if value[0] > value[1]:
                    raise ValueError("Reversed reviewed count range")
            elif value is not None:
                kept[key] = label(value)
            else:
                kept[key] = None
        count = kept.get("reported_count")
        if count is not None:
            if sum(kept.get(k) or 0 for k in ("retained_count", "released_count")) > count:
                raise ValueError("Reported fates exceed total catch")
        result.append(kept)
    return result


def supplements(annotation):
    context, outcomes = {}, {}
    for key in COUNT_SCALARS:
        if key in annotation:
            outcomes[key] = nonnegative(annotation[key], integer=True)
    if "lost_fish" in annotation:
        outcomes["reported_lost_fish"] = catch_facts(annotation["lost_fish"])
    if "partial_stage_count" in annotation:
        outcomes["reported_partial_stage_count"] = nonnegative(
            annotation["partial_stage_count"], integer=True
        )
        if not annotation.get("partial_stage_scope"):
            raise ValueError("A partial result requires its explicit scope")
    if "all_catch_released" in annotation:
        if not isinstance(annotation["all_catch_released"], bool):
            raise ValueError("Invalid release indicator")
        outcomes["all_catch_released"] = annotation["all_catch_released"]
    for key in LABEL_FIELDS:
        if key in annotation:
            context[key] = [label(v) for v in annotation[key]]
    for key in POINT_FIELDS:
        if key in annotation:
            context[key] = nonnegative(annotation[key])
    for key in RANGE_FIELDS:
        if key in annotation:
            values = annotation[key]
            if len(values) != 2:
                raise ValueError("Invalid reported range")
            context[key] = [nonnegative(v) for v in values]
            if values[0] > values[1]:
                raise ValueError("Reversed reported range")
    for key in VECTOR_FIELDS:
        if key in annotation:
            context[key] = [nonnegative(v) for v in annotation[key]]
    for key in SCOPE_FIELDS | {"depth_precision"}:
        if key in annotation:
            context[key] = label(annotation[key])
    if "reported_release_fraction_approximate" in annotation:
        fraction = nonnegative(annotation["reported_release_fraction_approximate"])
        if fraction > 1:
            raise ValueError("Invalid reported release fraction")
        context["reported_release_fraction_approximate"] = fraction
    if "reported_date_range" in annotation:
        values = annotation["reported_date_range"]
        if len(values) != 2 or date.fromisoformat(values[0]) > date.fromisoformat(values[1]):
            raise ValueError("Invalid reported date range")
        context["reported_date_range"] = values
    if "reported_count_claims" in annotation:
        outcomes["unresolved_reported_count_claims"] = [
            {"value": nonnegative(v["value"], integer=True), "scope": label(v["scope"])}
            for v in annotation["reported_count_claims"]
        ]
    if "single_fish_masses" in annotation:
        context["single_fish_masses"] = []
        for item in annotation["single_fish_masses"]:
            if item["precision"] not in {"exact_reported", "approximate"}:
                raise ValueError("Individual fish mass requires source precision")
            context["single_fish_masses"].append(
                {
                    "source_taxon": label(item["source_taxon"]),
                    "value_kg": nonnegative(item["value_kg"]),
                    "precision": item["precision"],
                }
            )
    if "reported_session_segments" in annotation:
        context["reported_session_segments"] = []
        allowed = {
            "fishing_local_date",
            "source_daypart",
            "reported_window_seconds",
            "reported_stage_bite_count",
            "reported_stage_scope",
            "catches",
        }
        for segment in annotation["reported_session_segments"]:
            if set(segment) - allowed:
                raise ValueError("Unexpected segment field")
            kept = {"catches": catch_facts(segment.get("catches", []))}
            if segment.get("fishing_local_date") is not None:
                date.fromisoformat(segment["fishing_local_date"])
                kept["fishing_local_date"] = segment["fishing_local_date"]
            for key in ("source_daypart", "reported_stage_scope"):
                if key in segment:
                    kept[key] = label(segment[key])
            for key in ("reported_window_seconds", "reported_stage_bite_count"):
                if segment.get(key) is not None:
                    kept[key] = nonnegative(segment[key], integer=True)
            context["reported_session_segments"].append(kept)
    return context, outcomes


def load_batch(root, factory):
    catalogue = json.loads(CATALOGUE.read_text())
    base = json.loads(BASE_CATALOGUE.read_text())
    known_assets = {a["path"]: a for a in base["assets"]}
    old_posts = {(r["asset_path"], r["post_ordinal"]) for r in base["reviewed_reports"]}
    annotations = catalogue["reviewed_reports"]
    if any((r["asset_path"], r["post_ordinal"]) in old_posts for r in annotations):
        raise ValueError("Batch repeats an already reviewed source post")
    assets = catalogue["assets"]
    if any(a != known_assets.get(a["path"]) for a in assets):
        raise ValueError("Batch asset does not match the pinned original source")
    available = {a["path"] for a in assets}
    if any(r["asset_path"] not in available for r in annotations):
        raise ValueError("Reviewed observation has no pinned source asset")
    rows, identities, seen_posts = [], set(), set()
    for asset in assets:
        data = (root / asset["path"]).read_bytes()
        verify(data, asset)
        source_posts = list(posts(data.decode("cp1251")))
        for annotation in annotations:
            if annotation["asset_path"] != asset["path"]:
                continue
            if annotation["review_id"] in identities:
                raise ValueError("Duplicate additional review identity")
            identities.add(annotation["review_id"])
            source_identity = (annotation["asset_path"], annotation["post_ordinal"])
            if source_identity in seen_posts:
                raise ValueError("Additional batch repeats the same source post")
            seen_posts.add(source_identity)
            extra_context, extra_outcomes = supplements(annotation)
            row = normalize(asset, source_posts, [annotation], factory)[0]
            published = date.fromisoformat(row["context"]["published_local_datetime"][:10])
            day = row["local_date"]
            basis = annotation["date_basis"]
            if day is not None:
                if date.fromisoformat(day) > published:
                    raise ValueError("Fishing date is after source publication")
                if basis == "explicit_today" and day != published.isoformat():
                    raise ValueError("Today relation does not match the source calendar")
                if (
                    basis == "explicit_yesterday"
                    and day != (published - timedelta(days=1)).isoformat()
                ):
                    raise ValueError("Yesterday relation does not match the source calendar")
            row["outcomes"]["reported_catches"]["entries"] = catch_facts(
                annotation.get("catches", [])
            )
            row["outcomes"].update(extra_outcomes)
            row["context"].update(extra_context)
            row["context"]["review_batch"] = "ukraine_facts_batch2"
            row["context"]["source_asset_path"] = asset["path"]
            row["context"]["source_report_cluster"] = row["context"]["source_post_key"]
            rows.append(row)
    if len(rows) != len(annotations):
        raise ValueError("Additional reviewed reports were not all recovered")
    audit = {
        "additional_reviewed_report_units": len(rows),
        "distinct_source_posts": len({r["context"]["source_post_key"] for r in rows}),
        "reviewed_by_month": dict(
            Counter(r["context"]["published_local_datetime"][:7] for r in rows)
        ),
        "reviewed_with_fishing_date": sum(r["local_date"] is not None for r in rows),
        "reviewed_with_clock_window": sum(
            r["context"]["reported_window_seconds"] is not None for r in rows
        ),
        "reviewed_with_explicit_target_labels": sum(
            bool(r["context"]["source_primary_target_labels"]) for r in rows
        ),
        "reviewed_with_exact_total_count": sum(
            r["outcomes"]["reported_catches"]["reported_total_count"] is not None for r in rows
        ),
        "explicit_whole_report_zero": sum(
            r["outcomes"]["reported_catches"]["reported_total_count"] == 0 for r in rows
        ),
        "partial_stage_zero_separate": sum(
            r["outcomes"].get("reported_partial_stage_count") == 0 for r in rows
        ),
        "reviewed_by_catch_scope": dict(Counter(r["context"]["catch_scope"] for r in rows)),
        "reused_source_assets": len(assets),
        "new_source_download_bytes": 0,
        "quota_added": 0,
        "meaning": "Reports retain partial, party and multi-outing scopes; source assets are already inventoried by the original pilot.",
    }
    return rows, audit, []
