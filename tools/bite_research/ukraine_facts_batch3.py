"""Manually reviewed selected forum facts, with stage/actor/geography and no quota promotion."""

from __future__ import annotations

import hashlib
import json
import re
import unicodedata
from collections import Counter
from datetime import date, timedelta
from pathlib import Path

from .eurasia_new_sessions import normalize, plain, posts
from .session_corpus import verify
from .ukraine_facts_batch2 import catch_facts, nonnegative, supplements

HERE = Path(__file__).resolve().parent
CATALOGUE = HERE / "ukraine_facts_batch3.json"
BASE = HERE / "eurasia_discovery_20261130.json"
PREVIOUS = HERE / "ukraine_facts_batch2.json"
EXTRA_COUNTS = {
    "reported_contact_signal_count",
    "reported_gear_activation_count",
    "reported_rate_count",
    "reported_rate_interval_seconds",
    "reported_party_size_minimum",
}
EXTRA_POINTS = {"reported_leader_length_m", "other_actor_single_fish_mass_kg_approx"}
EXTRA_LABELS = {
    "retention_statement",
    "rate_scope",
    "reported_end_clock",
    "reported_start_clock_approx",
}
EXTRA_LISTS = {
    "planned_target_labels",
    "other_actor_target_labels",
    "uncertain_actor_taxa",
    "source_stage_target_labels",
}
EXTRA_CATCHES = {"received_fish_not_caught_by_party", "other_actor_catches", "non_fish_catches"}


def normalized(value):
    return " ".join(unicodedata.normalize("NFKC", value).split())


def prepare_annotation(asset, document, annotation, factory):
    source_posts = list(posts(document))
    ordinal = annotation["post_ordinal"]
    post = source_posts[ordinal]
    if post["source_body_sha256"] != annotation["source_body_sha256"]:
        raise ValueError("Manual batch3 source body changed")
    block = document.split('<div class="post">')[ordinal + 1]
    body = re.search(r'<div class="posttext">(.*?)</div></div><hr\s*/>', block, re.S)
    if body is None:
        raise ValueError("Manual batch3 body schema changed")
    text = normalized(plain(body[1]))
    if not annotation.get("evidence_locators"):
        raise ValueError("Manual evidence is required")
    for locator in annotation["evidence_locators"]:
        start, end = locator["start"], locator["end"]
        if (
            not isinstance(start, int)
            or not isinstance(end, int)
            or not 0 <= start < end <= len(text)
        ):
            raise ValueError("Invalid manual evidence offsets")
        if hashlib.sha256(text[start:end].encode()).hexdigest() != locator["sha256"]:
            raise ValueError("Manual evidence locator changed")
    context, outcomes = supplements(annotation)
    for key in EXTRA_COUNTS:
        if key in annotation:
            context[key] = nonnegative(annotation[key], integer=True)
    for key in EXTRA_POINTS:
        if key in annotation:
            context[key] = nonnegative(annotation[key])
    for key in EXTRA_LABELS:
        if key in annotation:
            value = annotation[key]
            if not isinstance(value, str) or not value or len(value) > 150:
                raise ValueError("Invalid controlled manual label")
            context[key] = value
    for key in EXTRA_LISTS:
        if key in annotation:
            values = annotation[key]
            if not isinstance(values, list) or any(
                not isinstance(v, str) or not v or len(v) > 100 for v in values
            ):
                raise ValueError("Invalid manual source-label list")
            context[key] = values
    for key in EXTRA_CATCHES:
        if key in annotation:
            context[key] = catch_facts(annotation[key])
    if "unresolved_mass_numbers" in annotation:
        context["unresolved_mass_numbers"] = [
            nonnegative(v) for v in annotation["unresolved_mass_numbers"]
        ]
        context["unresolved_mass_number_unit"] = "not_explicit_do_not_convert"
    if "reported_fish_layer_below_ice_m" in annotation:
        bounds = [nonnegative(v) for v in annotation["reported_fish_layer_below_ice_m"]]
        if len(bounds) != 2 or bounds[0] > bounds[1]:
            raise ValueError("Invalid fish-layer range")
        context["reported_fish_layer_below_ice_m"] = bounds
        context["fish_layer_is_not_bathymetry_or_measured_hook_depth"] = True
    row = normalize(asset, source_posts, [annotation], factory)[0]
    row["outcomes"]["reported_catches"]["entries"] = catch_facts(annotation.get("catches", []))
    row["outcomes"].update(outcomes)
    row["context"].update(context)
    country = annotation.get("country")
    if country not in {None, "UA", "CA"}:
        raise ValueError("Unexpected reviewed batch3 country")
    row["region"] = {"CA": "North America", "UA": "Eurasia"}.get(country, "Unresolved")
    row["context"].update(
        {
            "review_batch": "ukraine_facts_batch3",
            "source_forum_country": "UA",
            "geography_status": "country_reviewed_from_post"
            if country
            else "country_not_confirmed_from_post",
            "source_asset_path": asset["path"],
            "source_report_cluster": post["source_post_key"],
            "manual_evidence_locators": annotation["evidence_locators"],
        }
    )
    published = date.fromisoformat(post["published_local_datetime"][:10])
    day = annotation.get("fishing_local_date")
    if day:
        fishing = date.fromisoformat(day)
        if fishing > published:
            raise ValueError("Manual fishing date is in the future")
        if annotation["date_basis"] == "explicit_today" and fishing != published:
            raise ValueError("Today relation changed")
        if annotation["date_basis"] == "explicit_yesterday" and fishing != published - timedelta(
            days=1
        ):
            raise ValueError("Yesterday relation changed")
    return row


def load_batch(root, factory, *, catalogue=None, base=None, previous=None):
    root = Path(root)
    catalogue = catalogue if catalogue is not None else json.loads(CATALOGUE.read_text())
    base = base if base is not None else json.loads(BASE.read_text())
    previous = previous if previous is not None else json.loads(PREVIOUS.read_text())
    old = {
        (r["asset_path"], r["post_ordinal"])
        for r in base["reviewed_reports"] + previous["reviewed_reports"]
    }
    known = {a["path"]: a for a in base["assets"]}
    selected = {
        (r["source_asset_sha256"], r["post_ordinal"], r["source_body_sha256"])
        for r in catalogue["selection"]["selected"]
    }
    annotations = catalogue["reviewed_reports"]
    if len(annotations) != len(selected):
        raise ValueError("Manual review does not match frozen selection")
    rows, seen, assets = [], set(), []
    for asset in catalogue["assets"]:
        if known.get(asset["path"]) != asset:
            raise ValueError("Batch3 source differs from already inventoried archive")
        data = (root / asset["path"]).read_bytes()
        verify(data, asset)
        assets.append(asset["sha256"])
        document = data.decode("cp1251")
        for annotation in annotations:
            if annotation["asset_path"] != asset["path"]:
                continue
            position = (asset["path"], annotation["post_ordinal"])
            if position in old or position in seen:
                raise ValueError("Batch3 repeats a previous or current reviewed post")
            seen.add(position)
            if (
                asset["sha256"],
                annotation["post_ordinal"],
                annotation["source_body_sha256"],
            ) not in selected:
                raise ValueError("Manual report was not selected before reading")
            rows.append(prepare_annotation(asset, document, annotation, factory))
    if len(rows) != len(annotations):
        raise ValueError("Batch3 source annotations not all recovered")
    audit = {
        "selected_posts": len(selected),
        "manually_reviewed_report_units": len(rows),
        "by_country": dict(Counter(r.get("country") or "unknown" for r in rows)),
        "by_region": dict(Counter(r["region"] for r in rows)),
        "by_catch_scope": dict(Counter(r["context"]["catch_scope"] for r in rows)),
        "with_fishing_date": sum(bool(r["local_date"]) for r in rows),
        "with_reported_whole_window": sum(
            bool(r["context"]["reported_window_seconds"]) for r in rows
        ),
        "with_target_labels": sum(bool(r["context"]["source_primary_target_labels"]) for r in rows),
        "explicit_whole_report_zero": sum(
            r["outcomes"]["reported_catches"]["reported_total_count"] == 0 for r in rows
        ),
        "partial_or_gear_zero_separate": sum(
            r["outcomes"].get("reported_partial_stage_count") == 0 for r in rows
        ),
        "multi_segment_reports": sum(
            len(r["context"].get("reported_session_segments", [])) > 1 for r in rows
        ),
        "gifted_fish_kept_out_of_own_catches": sum(
            bool(r["context"].get("received_fish_not_caught_by_party")) for r in rows
        ),
        "reused_source_assets": len(assets),
        "new_download_bytes": 0,
        "quota_added": 0,
        "meaning": "Reports, stages, parties and days remain separate; no source post is promoted to a verified independent angling session.",
    }
    return rows, audit, []
