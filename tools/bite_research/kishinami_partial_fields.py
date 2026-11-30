"""Retain independently unambiguous fields when another source label is repeated."""

from __future__ import annotations

import hashlib
import re

from .kishinami_targets import FieldParser, fishing_day, window


def recover(document):
    """Return source field evidence only; never infer a whole catch or personal scope."""
    parser = FieldParser()
    parser.feed(document.decode("utf8"))
    labels = {}
    for block in parser.blocks:
        match = re.match(r"^(釣行日|場所|釣り人|釣種|釣果|タックル)\s*(.*)$", block)
        if match:
            labels.setdefault(match[1], []).append(match[2])
    unique = {key: values[0] for key, values in labels.items() if len(values) == 1}
    date_value = unique.get("釣行日", "")
    try:
        day = fishing_day(date_value)
    except ValueError:
        day = None
    try:
        clock = window(date_value)
    except ValueError:
        clock = None
    return {
        "source_sha256": hashlib.sha256(document).hexdigest(),
        "label_occurrences": {key: len(values) for key, values in labels.items()},
        "unique_source_fields": unique,
        "repeated_labels": sorted(key for key, values in labels.items() if len(values) > 1),
        "unreviewed_fishing_date": day,
        "unreviewed_reported_clock": clock,
        "personal_scope_verified": False,
        "independent_session_quota": False,
        "product_export": False,
    }


def recover_jobs(roots):
    """Read verified continuation caches without changing their pinned exports."""
    from .retailer_continuation import load_job_cache

    output = []
    for root in roots:
        cards, _, assets = load_job_cache(root)
        by_url = {asset["url"]: asset for asset in assets}
        for card in cards:
            if card.get("parse_status") != "ambiguous_structured_fields_manual_review_required":
                continue
            asset = by_url[card["url"]]
            recovered = recover((root / asset["path"]).read_bytes())
            if recovered["source_sha256"] != card["source_sha256"]:
                raise ValueError("Partial field evidence differs from pinned source")
            recovered["report_id"] = card["url"].rstrip("/").rsplit("-", 1)[-1]
            output.append(recovered)
    if len({row["report_id"] for row in output}) != len(output):
        raise ValueError("Repeated partial report identity")
    return output
