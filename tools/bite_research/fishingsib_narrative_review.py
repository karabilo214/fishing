"""Pinned manual FishingSib facts; reports remain quarantined, not independent sessions."""

from __future__ import annotations

import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from .expansion_batch import CATALOGUE as SOURCE_CATALOGUE
from .expansion_batch import parse_reports
from .fishingsib_narrative_candidates import narratives
from .session_corpus import verify

CATALOGUE = Path(__file__).with_suffix(".json")


def digest_fields(fields):
    return hashlib.sha256(
        json.dumps(fields, sort_keys=True, ensure_ascii=False).encode()
    ).hexdigest()


def validate(document, review):
    identifier = review["report_id"]
    body = narratives(document).get(identifier)
    source = next((r for r in parse_reports(document) if r["report_id"] == identifier), None)
    if body is None or source is None or body["text_sha256"] != review["text_sha256"]:
        raise ValueError("Reviewed narrative changed")
    if digest_fields(source["fields"]) != review["structured_fields_sha256"]:
        raise ValueError("Reviewed structured fields changed")
    facts = review["facts"]
    if facts["scope"] not in {"author", "party", "unknown"}:
        raise ValueError("Invalid catch actor scope")
    if facts.get("total_count") == 0 and any(c.get("count", 0) for c in facts.get("catches", [])):
        raise ValueError("Positive catch cannot be whole zero")
    return facts


def load_batch(root, factory, *, catalogue=None, source_catalogue=None):
    catalogue = catalogue or json.loads(CATALOGUE.read_text())
    source_catalogue = source_catalogue or json.loads(SOURCE_CATALOGUE.read_text())
    sources = {a["path"]: a for a in source_catalogue["assets"] if a["source"] == "fishingsib2026"}
    selected = {r["report_id"]: r for r in catalogue["selection"]}
    reviews = catalogue["reviewed_reports"]
    if len(selected) != len(reviews) or len({r["report_id"] for r in reviews}) != len(reviews):
        raise ValueError("Review does not match frozen selection")
    cache, rows = {}, []
    for r in reviews:
        selection = selected.get(r["report_id"])
        if selection is None or any(
            selection[k] != r[k]
            for k in ("source_asset_path", "source_asset_sha256", "text_sha256")
        ):
            raise ValueError("Unselected or changed reviewed source")
        asset = sources[r["source_asset_path"]]
        if asset["sha256"] != r["source_asset_sha256"]:
            raise ValueError("Reviewed archive differs from source inventory")
        if asset["path"] not in cache:
            data = (Path(root) / asset["path"]).read_bytes()
            verify(data, asset)
            cache[asset["path"]] = data.decode("utf8")
        facts = validate(cache[asset["path"]], r)
        source = next(
            x for x in parse_reports(cache[asset["path"]]) if x["report_id"] == r["report_id"]
        )
        source_date = source["fields"].get("date")
        if source_date and not re.fullmatch(r"[0-9. \-]+", source_date):
            source_date = None
        country = facts.get("country")
        rows.append(
            factory(
                "fishingsib2026",
                r["report_id"] + ":manual_narrative_v1",
                "angling_report",
                "Eurasia" if country == "RU" else "Unresolved",
                "unresolved:fishingsib:" + r["report_id"],
                country=country,
                outcomes={"reviewed_report_facts": facts},
                context={
                    "source_report_id": r["report_id"],
                    "source_reported_date_label": source_date,
                    "date_meaning": "source_fishing_date_field_not_publication_or_exact_start",
                    "source_asset_sha256": asset["sha256"],
                    "source_text_sha256": r["text_sha256"],
                    "source_scope": "report_not_independent_session",
                    "source_primary_target_labels": facts.get("targets", []),
                    "scientific_target_taxa": [],
                    "source_host_country_not_fishing_country": True,
                },
                flags=[
                    "partial_review_not_quota_qualified",
                    "source_licence_unresolved_product_export_quarantined",
                ],
            )
        )
    audit = {
        "reviewed_reports": len(rows),
        "by_actor_scope": dict(Counter(r["facts"]["scope"] for r in reviews)),
        "with_reported_window": sum("window_seconds" in r["facts"] for r in reviews),
        "with_explicit_targets": sum(bool(r["facts"].get("targets")) for r in reviews),
        "with_exact_whole_count": sum("total_count" in r["facts"] for r in reviews),
        "multi_stage_reports": sum(bool(r["facts"].get("stages")) for r in reviews),
        "quota_added": 0,
        "model_calls": 0,
        "new_download_bytes": 0,
        "reused_assets": len(cache),
    }
    return rows, audit, []
