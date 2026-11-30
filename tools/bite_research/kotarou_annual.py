"""Pinned tabular personal diary pilot; no network or automatic bulk collection."""

from __future__ import annotations

import hashlib
import json
import re
import unicodedata
from datetime import date
from decimal import Decimal, InvalidOperation
from html.parser import HTMLParser
from pathlib import Path

SOURCE = "jpn_kotarou_personal_annual"
OWNER = hashlib.sha256(b"kotarouayu.blog.jp:personal_annual_diary").hexdigest()
PROTOCOL = "source_reported_personal_quantity_per_reported_elapsed"
REVIEW = Path(__file__).with_suffix(".json")


def normal(text):
    return re.sub(r"\s+", " ", unicodedata.normalize("NFKC", text)).strip()


class Tables(HTMLParser):
    def __init__(self):
        super().__init__()
        self.tables, self.links = [], []
        self.table = self.row = self.cell = self.link = None

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "table":
            self.table = []
        if tag == "tr" and self.table is not None:
            self.row = []
        if tag in ("td", "th") and self.row is not None:
            self.cell = ""
        if tag == "a":
            self.link = [attrs.get("href", ""), ""]

    def handle_data(self, value):
        if self.cell is not None:
            self.cell += value
        if self.link is not None:
            self.link[1] += value

    def handle_endtag(self, tag):
        if tag in ("td", "th") and self.cell is not None:
            self.row.append(normal(self.cell))
            self.cell = None
        if tag == "tr" and self.row is not None:
            self.table.append(self.row)
            self.row = None
        if tag == "table" and self.table is not None:
            self.tables.append(self.table)
            self.table = None
        if tag == "a" and self.link is not None:
            self.links.append((self.link[0], normal(self.link[1])))
            self.link = None


def numeric(value, integer=False):
    try:
        parsed = Decimal(value)
    except InvalidOperation:
        return None
    if not parsed.is_finite() or parsed < 0 or (integer and parsed != int(parsed)):
        return None
    return int(parsed) if integer else float(parsed)


def parse(payload, year=2024):
    text = payload.decode("utf8", errors="strict")
    if not re.search(r'charset\s*=\s*["\']?utf-8', text, re.I):
        raise ValueError("Declared UTF-8 required")
    headings = re.findall(r"<h2[^>]*>(.*?)</h2>", text, re.S | re.I)
    if not any("釣果一覧" + str(year) in normal(re.sub("<[^>]+>", "", h)) for h in headings):
        raise ValueError("Source annual heading does not establish year")
    grid = Tables()
    grid.feed(text)
    headers = ["回数", "日付", "河川", "釣果", "延釣果", "実時間", "延時間", "釣行記", "大会"]
    matching = [t for t in grid.tables if t and t[0][:9] == headers]
    if len(matching) != 1:
        raise ValueError("Missing or ambiguous annual schema")
    source_sha = hashlib.sha256(payload).hexdigest()
    segments, previous = [], None
    for raw in matching[0][1:]:
        if not any(raw):
            continue
        if len(raw) < 9 or any(raw[9:]):
            raise ValueError("Unexpected nonempty annual columns")
        (
            ordinal,
            printed_day,
            river,
            quantity,
            cumulative,
            hours,
            cumulative_hours,
            _,
            competition,
        ) = raw[:9]
        continuation = not ordinal and not printed_day
        if continuation:
            if previous is None or not river:
                raise ValueError("Unbound continuation row")
            day, ordinal = previous
        else:
            if not ordinal.isdigit() or not re.fullmatch(r"\d{1,2}/\d{1,2}", printed_day):
                raise ValueError("Unknown date or outing ordinal")
            month, day_number = map(int, printed_day.split("/"))
            day = date(year, month, day_number).isoformat()
            ordinal = int(ordinal)
            previous = day, ordinal
        segments.append(
            {
                "local_date": day,
                "source_ordinal": ordinal,
                "continuation": continuation,
                "source_river_label": river,
                "source_quantity_text": quantity,
                "source_reported_quantity": numeric(quantity, integer=True),
                "source_declared_elapsed_hours": numeric(hours),
                "source_elapsed_text": hours,
                "source_cumulative_quantity": numeric(cumulative, integer=True),
                "source_cumulative_hours": numeric(cumulative_hours),
                "competition_label": competition or None,
                "source_row_sha256": hashlib.sha256(
                    json.dumps(raw, ensure_ascii=False).encode()
                ).hexdigest(),
            }
        )
    grouped = {}
    for segment in segments:
        grouped.setdefault(segment["local_date"], []).append(segment)
    rows = []
    for day, parts in grouped.items():
        if len({p["source_ordinal"] for p in parts}) != 1:
            raise ValueError("Same-day incompatible outing ordinals require review")
        one = parts[0] if len(parts) == 1 else None
        competition = any(p["competition_label"] for p in parts)
        count = one["source_reported_quantity"] if one else None
        elapsed = one["source_declared_elapsed_hours"] if one else None
        ready = (
            one is not None
            and not competition
            and count is not None
            and elapsed is not None
            and elapsed > 0
        )
        rows.append(
            {
                "unit_key": hashlib.sha256((SOURCE + ":" + day).encode()).hexdigest(),
                "local_date": day,
                "source_ordinal": parts[0]["source_ordinal"],
                "source_reported_quantity": count,
                "source_declared_elapsed_hours": elapsed,
                "source_printed_zero": count == 0,
                "rate_ready": ready,
                "competition_context": competition,
                "segments": parts,
                "source_asset_sha256": source_sha,
            }
        )
    annual_links = [
        {"url": url, "label": label} for url, label in grid.links if "釣果一覧" in label
    ]
    audit = {
        "source_rows": len(segments),
        "author_day_units": len(rows),
        "single_river_days": sum(len(r["segments"]) == 1 for r in rows),
        "multi_river_days": sum(len(r["segments"]) > 1 for r in rows),
        "competition_days": sum(r["competition_context"] for r in rows),
        "ordinary_reported_count_elapsed_days": sum(r["rate_ready"] for r in rows),
        "printed_zero_source_rows": sum(s["source_reported_quantity"] == 0 for s in segments),
        "ordinary_printed_zero_days": sum(
            r["rate_ready"] and r["source_printed_zero"] for r in rows
        ),
        "missing_count_source_rows": sum(s["source_reported_quantity"] is None for s in segments),
        "missing_elapsed_source_rows": sum(
            s["source_declared_elapsed_hours"] is None for s in segments
        ),
        "source_rows_count_sum_audit_only": sum(s["source_reported_quantity"] for s in segments)
        if all(s["source_reported_quantity"] is not None for s in segments)
        else None,
        "source_rows_hours_sum_audit_only": sum(
            s["source_declared_elapsed_hours"] for s in segments
        )
        if all(s["source_declared_elapsed_hours"] is not None for s in segments)
        else None,
        "valid_gregorian_dates": len(rows),
        "weekday_conflict_check": "No weekday printed in annual table; not falsely declared checked",
        "published_annual_links": annual_links,
        "new_quota_claimed": 0,
    }
    return rows, audit


def canonical(row, factory):
    ready = row["rate_ready"]
    one = row["segments"][0] if len(row["segments"]) == 1 else None
    rivers = [p["source_river_label"] for p in row["segments"]]
    context = {
        "source_asset_sha256": row["source_asset_sha256"],
        "source_ordinal": row["source_ordinal"],
        "source_row_sha256": one["source_row_sha256"] if one else None,
        "source_segments": row["segments"],
        "source_primary_target_label": "鮎友釣り",
        "source_target_scientific_candidate": "Plecoglossus altivelis",
        "actor_scope": "personal",
        "actor_basis": "Personal annual retrospective explicitly reports25outings,698fish and145hours, matching table; not a shop daily aggregate.",
        "author_cluster_sha256": OWNER,
        "site_day_cluster_sha256": hashlib.sha256(
            json.dumps([sorted(rivers), row["local_date"]], ensure_ascii=False).encode()
        ).hexdigest(),
        "source_river_labels": rivers,
        "source_unit_grain": "one_owner_day; multiple_river_rows_are_segments_not_new_independent_sessions",
        "rate_ready_protocol": PROTOCOL if ready else None,
        "declared_closure_basis": "source_annual_personal_outing_row_quantity_aligned_with_declared_actual_hours"
        if ready
        else None,
        "source_quantity_basis": "source_reported; competition_scores_separate",
        "decoy_inclusion": "unknown",
        "inventory_adjustments": "unknown",
        "active_rod_seconds": None,
        "landed_natural_count": None,
        "reported_elapsed_seconds": row["source_declared_elapsed_hours"] * 3600 if ready else None,
        "source_date_meaning": "fishing_day_in_annual_ledger; not_article_publication_day",
        "weather_date_eligible": len(rivers) == 1,
        "country": None,
        "timezone": None,
        "coordinates": None,
        "source_archive_country_is_not_fishing_country": True,
        "product_export_enabled": False,
    }
    return factory(
        SOURCE,
        row["unit_key"],
        "angling_session" if ready else "angling_report",
        "Unresolved",
        SOURCE
        + ":source_river_labels_sha256:"
        + hashlib.sha256(json.dumps(sorted(rivers), ensure_ascii=False).encode()).hexdigest(),
        country=None,
        local_date=row["local_date"],
        target_taxa=[],
        target_group_override=None,
        outcomes={
            "reported_catches": {
                "reported_total_count": row["source_reported_quantity"],
                "count_basis": "source_reported_competition_score"
                if row["competition_context"]
                else "source_reported_quantity",
                "landed_natural_count": None,
            }
        },
        effort=row["source_declared_elapsed_hours"] if ready else None,
        effort_unit="source_declared_elapsed_hours" if ready else None,
        rate_ready=ready,
        flags=[
            "copyright_research_quarantine",
            "published_personal_archive_selection_bias",
            "same_owner_repeated_days",
            "decoy_and_inventory_adjustments_unknown",
        ]
        + (["competition_score_not_natural_catch"] if row["competition_context"] else [])
        + (["same_day_multiple_river_segments_not_summed"] if len(rivers) > 1 else []),
        context=context,
    )


def review_pilot(root, *, review_path=None):
    root = Path(root)
    review = json.loads(Path(review_path or REVIEW).read_text())
    verified = []
    for asset in review["assets"]:
        path = Path(asset["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe source path")
        data = (root / path).read_bytes()
        if len(data) != asset["bytes"] or hashlib.sha256(data).hexdigest() != asset["sha256"]:
            raise ValueError("Pinned source changed")
        verified.append((asset, data))
    annual = [(a, data) for a, data in verified if a.get("kind") == "annual"]
    if len(annual) != 1:
        raise ValueError("Pilot exactly one annual asset")
    rows, audit = parse(annual[0][1])
    if any(audit[k] != v for k, v in review["expected_counts"].items()):
        raise ValueError("Pilot schema/counts changed")
    audit["source_access_status"] = "automated_collection_prohibited_without_prior_consent"
    audit["corpus_admitted_units"] = 0
    return rows, audit


def load_batch(root, factory, *, review_path=None):
    """Never admit this quarantined source while explicit access ban applies."""
    review = json.loads(Path(review_path or REVIEW).read_text())
    if review.get("automated_collection_prohibited_without_prior_consent") is not False:
        raise PermissionError(
            "Published platform terms prohibit automated collection without prior consent; pilot audit only"
        )
    raise PermissionError(
        "Source requires a new reviewed admission implementation; no implicit permission flag override"
    )
