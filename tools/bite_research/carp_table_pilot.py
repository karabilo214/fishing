"""Extract only explicit outing-header facts from source-pinned carp diaries."""

import hashlib
import json
import re
from datetime import date
from pathlib import Path

from tools.bite_research.gunma_ayu_diary import document, normalized


def parse_header(data, year, report_id):
    head = data[:1200].lower()
    encoding = "utf-8" if b"charset=utf-8" in head else "cp932"
    parser = document(data, encoding)
    fields = {}
    for cells in parser.rows:
        if cells and cells[0].strip() in ("釣行日", "釣行日時", "時間") and len(cells) > 1:
            value = normalized(cells[1]).strip()
            if len(value) > 160 or value in {"天気", "場所", "時間"}:
                continue
            fields[cells[0].strip()] = value
    raw = fields.get("釣行日時", fields.get("釣行日", ""))
    days = []
    for m in re.finditer(r"(\d{1,2})月(\d{1,2})日", raw):
        try:
            days.append(date(year, int(m[1]), int(m[2])).isoformat())
        except ValueError:
            pass
    return {
        "source_id": "carpfishingroad_personal_diary",
        "report_id": report_id,
        "source_sha256": hashlib.sha256(data).hexdigest(),
        "reported_year": year,
        "year_basis": "Published parent annual section; not inferred from publication timestamp.",
        "source_header_fields": fields,
        "explicit_calendar_dates": days,
        "one_article_not_daily_sessions": True,
        "source_target_label": "鯉",
        "target_taxa": [],
        "reported_catch_count": None,
        "explicit_landed_zero": None,
        "reported_duration_seconds": None,
        "country": None,
        "quota_eligible": False,
        "actor_scope": "Personal source narrator; per-article party scope pending review.",
        "outcome_review": "Header-only; catch, bycatch, annual counters, prior outings and captions not converted to whole total.",
        "clock_review": "Original header preserved; no AM/PM correction, inferred overnight, active-rod duration or day splitting.",
        "use_masks": {
            "source_dated_header": bool(days),
            "source_time_header": bool(re.search(r"時|\d{1,2}:\d{2}", " ".join(fields.values()))),
            "exact_catch_total": False,
            "rate_calibration": False,
        },
    }


def load_batch(data_root, registry_path=None):
    registry = json.loads(
        Path(
            registry_path or Path(__file__).with_name("carp_table_pilot_20261130.json")
        ).read_text()
    )
    root = Path(data_root)
    rows = []
    for asset in registry["assets"]:
        if asset.get("status") != 200:
            continue
        data = (root / asset["path"]).read_bytes()
        if len(data) != asset["bytes"] or hashlib.sha256(data).hexdigest() != asset["sha256"]:
            raise ValueError("Source asset pin mismatch")
        selection = next(x for x in registry["selection"]["selected"] if x["url"] == asset["url"])
        rows.append(parse_header(data, selection["year"], selection["href"]))
    return rows
