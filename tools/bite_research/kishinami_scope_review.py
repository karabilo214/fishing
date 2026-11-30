"""Manual source-scope overlay for pinned Kishinami cards; no quota promotion."""

from __future__ import annotations

import hashlib
import json
import re
import unicodedata
from collections import Counter
from pathlib import Path

from .expansion_batch import ListingParser, clean_text
from .kishinami_collector import describe_card
from .kishinami_targets import fields
from .session_corpus import verify

CATALOGUE = Path(__file__).with_suffix(".json")


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def staff_count_matches_angler(source):
    """Only an explicit count-field staff label links count to an angler field."""
    labels = re.findall(r"【スタッフ([^】]+)】", source.get("釣果", ""))
    return len(labels) == 1 and labels[0] in source.get("釣り人", "")


def validate(raw, review):
    verify(raw, review["source_asset"])
    source = fields(raw)
    field_sha = digest(json.dumps(source, sort_keys=True, ensure_ascii=False))
    if field_sha != review["source_fields_sha256"]:
        raise ValueError("Reviewed source fields changed")
    card = describe_card(raw, review["source_asset"].get("url", ""))
    components = card["quantity_components"]
    if (
        type(review["source_quantity"]) is not int
        or len(components) != 1
        or components[0]["kind"] != "point"
        or components[0]["min"] != review["source_quantity"]
        or review["date"] != card["fishing_date"]
        or review["reported_clock"] != card["reported_clock"]
    ):
        raise ValueError("Reviewed count, date or clock differs from structured source")
    parser = ListingParser()
    parser.feed(raw.decode("utf8"))
    narrative = "\n".join(
        t for n in parser.root.nodes() if n.tag == "p" and len(t := clean_text(n.text())) > 15
    )
    if digest(narrative) != review["narrative_sha256"]:
        raise ValueError("Reviewed source narrative changed")
    if review[
        "count_scope"
    ] == "individual_named_count_matches_angler" and not staff_count_matches_angler(source):
        raise ValueError("Explicit personal count label no longer matches angler")
    if review["count_scope"] == "individual_narrative_ending_and_top_rod" and (
        "竿頭" not in narrative
        or not re.search(
            re.escape(str(review["source_quantity"])) + r"[匹尾枚]\s*で\s*終了",
            unicodedata.normalize("NFKC", narrative),
        )
    ):
        raise ValueError("Individual ending/top-rod evidence changed")
    return review


def load_review(root, *, catalogue=None):
    catalogue = catalogue or json.loads(CATALOGUE.read_text())
    selection = {r["report_id"]: r for r in catalogue["selection"]}
    reviews = catalogue["reviews"]
    if len(selection) != len(reviews) or len({r["report_id"] for r in reviews}) != len(reviews):
        raise ValueError("Review selection has duplicate or missing IDs")
    output = []
    for review in reviews:
        pinned = selection.get(review["report_id"])
        if (
            pinned is None
            or pinned["source_sha256"] != review["source_asset"]["sha256"]
            or pinned["structured_fields_sha256"] != review["source_fields_sha256"]
        ):
            raise ValueError("Review differs from frozen selection")
        path = Path(review["source_asset"]["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe cached path")
        output.append(validate((Path(root) / path).read_bytes(), review))
    audit = dict(
        reviewed_cards=len(output),
        by_scope=dict(Counter(r["count_scope"] for r in output)),
        with_explicit_ending=sum(r["trip_completion"] == "explicit_ending" for r in output),
        with_approx_active_effort=sum("reported_active_seconds_approximate" in r for r in output),
        ayu_live_decoy_accounting_unresolved=sum(
            r["decoy_inclusion"] == "live_decoy_accounting_not_explicit_no_subtraction"
            for r in output
        ),
        quota_added=0,
        model_calls=0,
        new_download_bytes=0,
    )
    return output, audit
