"""Verify a bounded Ukrainian forum pilot and preserve reviewed facts without prose or names."""

from __future__ import annotations

import hashlib
import html
import json
import math
import re
from collections import Counter
from datetime import date, datetime
from pathlib import Path

from .session_corpus import fetch_asset, verify

CATALOGUE = Path(__file__).with_name("eurasia_discovery_20261130.json")
SOURCE = "fishing_kyiv_archive_pilot"


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def plain(value):
    return " ".join(html.unescape(re.sub(r"<[^>]*>", " ", value)).split())


def posts(document):
    blocks = document.split('<div class="post">')[1:]
    for ordinal, block in enumerate(blocks):
        author = re.search(r'<div class="username">(.*?)</div>', block, re.S)
        stamp = re.search(r'<div class="date">(.*?)</div>', block, re.S)
        body = re.search(r'<div class="posttext">(.*?)</div></div><hr\s*/>', block, re.S)
        if author is None or stamp is None or body is None:
            raise ValueError("Unexpected Ukrainian archive post schema")
        published = datetime.strptime(plain(stamp[1]), "%d.%m.%Y, %H:%M")
        body_hash = digest(body[1])
        author_hash = digest(SOURCE + ":author:" + plain(author[1]))
        yield {
            "ordinal": ordinal,
            "author_hash": author_hash,
            "source_post_key": digest(author_hash + published.isoformat() + body_hash),
            "source_body_sha256": body_hash,
            "published_local_datetime": published.isoformat(),
        }


def normalize(asset, source_posts, annotations, factory):
    indexed = {p["ordinal"]: p for p in source_posts}
    rows = []
    reviewed = set()
    for annotation in annotations:
        if annotation["asset_path"] != asset["path"]:
            continue
        post = indexed.get(annotation["post_ordinal"])
        if post is None or post["source_body_sha256"] != annotation["source_body_sha256"]:
            raise ValueError("Reviewed forum source post changed")
        if annotation["review_id"] in reviewed:
            raise ValueError("Duplicate reviewed forum observation")
        reviewed.add(annotation["review_id"])
        local_date = annotation.get("fishing_local_date")
        if local_date is not None:
            date.fromisoformat(local_date)
            if annotation["date_basis"] not in {
                "explicit_calendar",
                "explicit_today",
                "explicit_yesterday",
            }:
                raise ValueError("Fishing date requires an explicit source basis")
        effort = annotation.get("reported_window_seconds")
        if effort is not None and (
            isinstance(effort, bool) or not isinstance(effort, int) or effort <= 0
        ):
            raise ValueError("Invalid reported fishing window")
        entries = []
        for item in annotation.get("catches", []):
            count = item.get("reported_count")
            if count is not None and (
                isinstance(count, bool) or not isinstance(count, int) or count < 0
            ):
                raise ValueError("Invalid reviewed catch count")
            entries.append({"source_taxon": item["source_taxon"], "reported_count": count})
        total = annotation.get("reported_total_count")
        if total is not None and (
            isinstance(total, bool) or not isinstance(total, int) or total < 0
        ):
            raise ValueError("Invalid reviewed catch total")
        if total is not None and sum(c["reported_count"] or 0 for c in entries) > total:
            raise ValueError("Reviewed taxon counts exceed reported total")
        bites = annotation.get("reported_bite_count")
        if bites is not None and (
            isinstance(bites, bool) or not isinstance(bites, int) or bites < 0
        ):
            raise ValueError("Invalid reviewed bite count")
        mass = annotation.get("reported_mass_kg")
        if mass is not None and (
            isinstance(mass, bool)
            or not isinstance(mass, (int, float))
            or not math.isfinite(mass)
            or mass < 0
            or annotation.get("mass_precision") not in {"exact_reported", "approximate"}
        ):
            raise ValueError("Invalid reviewed catch mass or precision")
        rows.append(
            factory(
                SOURCE,
                post["source_post_key"] + ":" + annotation["review_id"],
                "angling_report",
                "Eurasia",
                annotation.get("waterbody_key") or "UA:unresolved:" + post["source_post_key"],
                country=annotation.get("country"),
                local_date=local_date,
                outcomes={
                    "reported_catches": {"entries": entries, "reported_total_count": total},
                    "reported_bite_count": bites,
                },
                flags=[
                    "self_selected_forum_report",
                    "partial_review_not_quota_qualified",
                    "source_licence_unresolved_product_export_quarantined",
                    "source_moderation_may_remove_reports",
                    *annotation.get("flags", []),
                ],
                context={
                    **post,
                    "source_url": asset["url"],
                    "date_basis": annotation["date_basis"],
                    "source_primary_target_labels": annotation.get(
                        "source_primary_target_labels", []
                    ),
                    "reported_window_seconds": effort,
                    "reported_mass_kg": annotation.get("reported_mass_kg"),
                    "mass_precision": annotation.get("mass_precision"),
                    "catch_scope": annotation["catch_scope"],
                    "review_id": annotation["review_id"],
                    "review_method": "manual_source_fact_review_bound_to_pinned_post_body",
                },
            )
        )
    return rows


def load_batch(root, factory, *, fetch=False):
    catalogue = json.loads(CATALOGUE.read_text())
    assets = catalogue["assets"]
    if sum(a["bytes"] for a in assets) > catalogue["download_budget_bytes"]:
        raise ValueError("Eurasian pilot download budget exceeded")
    archive_paths = {a["path"] for a in assets if a.get("role") == "forum_archive"}
    annotations = catalogue["reviewed_reports"]
    if any(r["asset_path"] not in archive_paths for r in annotations):
        raise ValueError("Reviewed observation has no pinned forum archive")
    output = []
    source_post_keys = set()
    post_count = 0
    for asset in assets:
        if fetch:
            fetch_asset(root, asset)
        data = (root / asset["path"]).read_bytes()
        verify(data, asset)
        if asset.get("role") != "forum_archive":
            continue
        source_posts = list(posts(data.decode("cp1251")))
        post_count += len(source_posts)
        source_post_keys.update(p["source_post_key"] for p in source_posts)
        output += normalize(asset, source_posts, annotations, factory)
    keys = [(r["source_id"], r["unit_key"]) for r in output]
    if len(keys) != len(set(keys)):
        raise ValueError("Duplicate reviewed forum source identity")
    if len(output) != len(annotations):
        raise ValueError("Reviewed forum observations were not all recovered")
    audit = {
        "archived_posts": post_count,
        "unique_source_posts": len(source_post_keys),
        "manually_reviewed_report_units": len(output),
        "reviewed_with_fishing_date": sum(r["local_date"] is not None for r in output),
        "reviewed_with_reported_clock_window": sum(
            r["context"]["reported_window_seconds"] is not None for r in output
        ),
        "reviewed_explicit_total_zero": sum(
            r["outcomes"]["reported_catches"]["reported_total_count"] == 0 for r in output
        ),
        "reviewed_by_catch_scope": dict(Counter(r["context"]["catch_scope"] for r in output)),
        "quota_added": 0,
        "meaning": "Forum posts, reports and individual independent trips remain distinct; "
        "publication timestamps are never automatically fishing dates.",
    }
    return (
        output,
        audit,
        [{**a, "license": None, "attribution": catalogue["attribution"]} for a in assets],
    )
