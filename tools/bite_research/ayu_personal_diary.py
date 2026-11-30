"""Parse a pinned personal annual ayu diary without inferring net catches."""

from __future__ import annotations

import hashlib
import json
import re
import unicodedata
from datetime import date
from html.parser import HTMLParser
from pathlib import Path

SOURCE = "jpn_ayu_dendou2024"
AUTHOR = hashlib.sha256(b"ayunodendou.com:annual-personal-diary").hexdigest()


class Rows(HTMLParser):
    def __init__(self):
        super().__init__()
        self.rows = []
        self.row = None
        self.cell = None

    def handle_starttag(self, tag, attrs):
        if tag == "tr":
            self.row = []
        elif tag in {"td", "th"} and self.row is not None:
            self.cell = []
        elif tag == "br" and self.cell is not None:
            self.cell.append(" | ")

    def handle_data(self, data):
        if self.cell is not None:
            self.cell.append(data)

    def handle_endtag(self, tag):
        if tag in {"td", "th"} and self.cell is not None:
            self.row.append(" ".join("".join(self.cell).split()))
            self.cell = None
        elif tag == "tr" and self.row is not None:
            self.rows.append(self.row)
            self.row = None


def parse(payload, year=2024):
    if year != 2024:
        raise ValueError("Unreviewed year schema")
    if len(payload) > 1_000_000:
        raise ValueError("HTML pilot cap")
    parser = Rows()
    parser.feed(payload.decode("cp932"))
    output = []
    seen = set()
    weekdays = {"月": 0, "火": 1, "水": 2, "木": 3, "金": 4, "土": 5, "日": 6}
    for cells in parser.rows:
        if len(cells) != 9 or not re.fullmatch(r"\d+", cells[0]):
            continue
        ordinal = int(cells[0])
        if ordinal in seen:
            raise ValueError("Duplicate annual ordinal")
        seen.add(ordinal)
        normalized = [unicodedata.normalize("NFKC", value) for value in cells]
        match = re.search(r"(\d+)月(\d+)日\(([月火水木金土日])\)", normalized[1])
        if not match:
            raise ValueError("Unparsed diary date")
        day = date(year, int(match[1]), int(match[2]))
        conflict = day.weekday() != weekdays[match[3]]
        score = normalized[4]
        single = re.fullmatch(r"(\d+)匹", score)
        competition = any(word in normalized[3] for word in ["予選", "大会", "カップ", "G杯"])
        windows = re.findall(r"(\d{1,2}):(\d{2})[~〜～](\d{1,2}):(\d{2})", normalized[5])
        valid_windows = []
        for h1, m1, h2, m2 in windows:
            start, end = int(h1) * 60 + int(m1), int(h2) * 60 + int(m2)
            if int(h1) > 23 or int(h2) > 23 or int(m1) > 59 or int(m2) > 59 or end <= start:
                raise ValueError("Invalid same-day source clock")
            valid_windows.append(
                {
                    "start": f"{int(h1):02}:{m1}",
                    "end": f"{int(h2):02}:{m2}",
                    "reported_window_seconds": (end - start) * 60,
                }
            )
        output.append(
            {
                "source_id": SOURCE,
                "source_ordinal": ordinal,
                "unit_key": hashlib.sha256(f"{SOURCE}:{ordinal}:{day}".encode()).hexdigest(),
                "kind": "personal_diary_day",
                "local_date": day.isoformat(),
                "country": None,
                "source_waterbody_label": cells[2],
                "source_common_target_label": "アユ",
                "actor_scope": "personal",
                "actor_scope_basis": "single-author annual outing ledger; repeated personal narrative spotcheck",
                "target_taxa": [],
                "source_reported_quantity": int(single[1]) if single else None,
                "source_quantity_text": score,
                "quantity_basis": "source_reported",
                "decoy_inclusion": "unknown",
                "inventory_adjustments": "unknown",
                "source_printed_zero": bool(single and int(single[1]) == 0),
                "quantity_scope": "competition_score" if competition else "author_reported_catch",
                "landed_count": None,
                "whole_zero_confirmed": False,
                "reported_clock_windows": valid_windows,
                "reported_window_seconds_sum": sum(
                    w["reported_window_seconds"] for w in valid_windows
                )
                if valid_windows
                else None,
                "source_duration_text": normalized[5] if not valid_windows else None,
                "active_rod_seconds": None,
                "competition_context": competition,
                "calendar_conflict": conflict,
                "reported_weather": cells[6],
                "reported_size_range": cells[7],
                "reported_water_level": cells[8],
                "context": {
                    "author_cluster_sha256": AUTHOR,
                    "site_day_cluster_sha256": hashlib.sha256(
                        f"{cells[2]}:{day}".encode()
                    ).hexdigest(),
                    "calendar_basis": "annual2024_header_and_source_month_day_weekday",
                    "source_row_sha256": hashlib.sha256(
                        json.dumps(cells, ensure_ascii=False).encode()
                    ).hexdigest(),
                },
                "rate_ready": False,
                "product_export_enabled": False,
            }
        )
    return sorted(output, key=lambda row: row["source_ordinal"])


def load_pilot(root, review_path=None):
    root = Path(root)
    review_path = Path(review_path) if review_path else Path(__file__).with_suffix(".json")
    review = json.loads(review_path.read_text())
    for asset in review["assets"]:
        if Path(asset["path"]).name != asset["path"]:
            raise ValueError("Unsafe pilot asset")
        if hashlib.sha256((root / asset["path"]).read_bytes()).hexdigest() != asset["sha256"]:
            raise ValueError("Source asset SHA changed")
    rows = parse((root / "annual2024.html").read_bytes())
    if len(rows) != 35:
        raise ValueError("Annual row count changed")
    return rows, {
        "personal_day_rows": len(rows),
        "single_quantity_rows": sum(r["source_reported_quantity"] is not None for r in rows),
        "reported_clock_rows": sum(bool(r["reported_clock_windows"]) for r in rows),
        "competition_context_rows": sum(r["competition_context"] for r in rows),
        "calendar_conflicts": sum(r["calendar_conflict"] for r in rows),
        "author_clusters": 1,
        "new_quota": 0,
    }
