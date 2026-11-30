"""Extract bounded facts from a public Ayu diary, without assigning fishing quotas."""

from __future__ import annotations

import hashlib
import re
import unicodedata
from datetime import date
from html.parser import HTMLParser


class FactsHTML(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.rows = []
        self.current_row = None
        self.cell = None
        self.text = []
        self.title = []
        self.in_title = False
        self.skip = 0

    def handle_starttag(self, tag, attrs):
        if tag in {"script", "style"}:
            self.skip += 1
        if tag == "title":
            self.in_title = True
        if tag == "tr":
            self.finish_row()
            self.current_row = []
        if tag in {"td", "th"} and self.current_row is not None:
            self.finish_cell()
            self.cell = []
        if tag in {"br", "p", "div", "li", "tr"}:
            self.text.append("\n")
            if self.cell is not None:
                self.cell.append(" ")

    def handle_endtag(self, tag):
        if tag in {"script", "style"}:
            self.skip = max(0, self.skip - 1)
        if tag == "title":
            self.in_title = False
        if tag in {"td", "th"}:
            self.finish_cell()
        if tag == "tr":
            self.finish_row()
        if tag in {"p", "div", "li"}:
            self.text.append("\n")

    def handle_data(self, data):
        if self.skip:
            return
        self.text.append(data)
        if self.cell is not None:
            self.cell.append(data)
        if self.in_title:
            self.title.append(data)

    def finish_cell(self):
        if self.cell is not None and self.current_row is not None:
            self.current_row.append(" ".join("".join(self.cell).split()))
        self.cell = None

    def finish_row(self):
        self.finish_cell()
        if self.current_row is not None:
            self.rows.append(self.current_row)
        self.current_row = None


def normalized(value):
    return unicodedata.normalize("NFKC", value).replace("〜", "~").replace("～", "~")


def document(data, encoding):
    parser = FactsHTML()
    parser.feed(data.decode(encoding))
    parser.finish_row()
    return parser


def clock_intervals(value, japanese=False):
    value = normalized(value)
    if japanese:
        clocks = []
        for match in re.finditer(r"(\d+(?:\.\d+)?)時(?:(\d+)分)?", value):
            hour = float(match[1])
            minute = int(match[2] or 0)
            if not 0 <= hour < 24 or not 0 <= minute < 60:
                continue
            clocks.append(round(hour * 3600) + minute * 60)
    else:
        clocks = [
            int(h) * 3600 + int(m) * 60
            for h, m in re.findall(r"(\d{1,2}):(\d{2})", value)
            if int(h) < 24 and int(m) < 60
        ]
    if len(clocks) % 2:
        return []
    return [
        {
            "start_seconds_local": start,
            "end_seconds_local": end,
            "elapsed_seconds": end - start if end > start else None,
        }
        for start, end in zip(clocks[::2], clocks[1::2], strict=True)
    ]


def base_fact(source, source_sha, ordinal, day):
    return {
        "source_id": source,
        "source_sha256": source_sha,
        "source_ordinal_zero_based": ordinal,
        "local_date": day,
        "source_target_label": "鮎",
        "target_taxa": [],
        "author_cluster_hash": hashlib.sha256(
            (source + "|principal_diary_narrator_unverified").encode()
        ).hexdigest(),
        "actor_scope": "principal_diary_reporter_or_party_not_fully_reviewed",
        "country": None,
        "region": "Unresolved",
        "rate_ready": False,
        "quota_eligible": False,
        "privacy": "Facts only; no names, contacts, precise fishing positions or narrative exported.",
    }


def parse_gunma_summary(data):
    parser = document(data, "utf-8")
    text = normalized("".join(parser.text))
    if "鮎釣り記録まとめ" not in re.sub(r"\s+", "", text):
        return []
    headers = list(re.finditer(r"(\d+)回目\s*:\s*(\d{4})年(\d{1,2})月(\d{1,2})日\s*:", text))
    result = []
    for ordinal, header in enumerate(headers):
        segment = text[
            header.end() : headers[ordinal + 1].start() if ordinal + 1 < len(headers) else len(text)
        ]
        record_text = next((line.strip() for line in segment.splitlines() if line.strip()), "")
        try:
            day = date(int(header[2]), int(header[3]), int(header[4]))
        except ValueError:
            day = None
        quantity = re.search(r"(?:^|:)\s*(\d+)匹", record_text)
        duration = re.search(r"(?:^|:|匹)\s*(\d+(?:\.\d+)?)(時間|分)(?:\(([^)]*)\))?", record_text)
        level = re.search(r"水位([^:\n]+)", record_text)
        river = re.search(r"([一-龥ぁ-んァ-ン]{1,20}川(?:大会)?)", record_text)
        hours = float(duration[1]) / (60 if duration[2] == "分" else 1) if duration else None
        intervals = clock_intervals(duration[3] or "", japanese=True) if duration else []
        fact = base_fact(
            "gunma_gunmer_annual_summary",
            hashlib.sha256(data).hexdigest(),
            ordinal,
            day.isoformat() if day else None,
        )
        fact.update(
            source_sequence=int(header[1]),
            source_waterbody_label=river[1] if river else None,
            reported_catch_count=int(quantity[1]) if quantity else None,
            quantity_scope="reported_summary_quantity_actor_and_decoy_basis_unresolved",
            reported_fishing_hours=hours,
            reported_duration_seconds=hours * 3600 if hours is not None else None,
            clock_intervals=intervals,
            duration_clock_difference_seconds=intervals[0]["elapsed_seconds"] - hours * 3600
            if len(intervals) == 1
            and intervals[0]["elapsed_seconds"] is not None
            and hours is not None
            else None,
            source_water_level_label=level[1].strip() if level else None,
            water_level_meaning="Reported gauge or river level, reference unknown; not fish depth.",
            method="Ayu diary; separate tomozuri, lure and korogashi/snagging require report review.",
            event_context_requires_review=bool(river and "大会" in river[1]),
            use_masks={
                "dated_report": day is not None,
                "reported_numeric_catch": quantity is not None,
                "explicit_reported_zero": bool(quantity and int(quantity[1]) == 0),
                "reported_clock_intervals": bool(intervals),
                "reported_duration": hours is not None and hours > 0,
                "count_exposure_association_candidate": quantity is not None
                and hours is not None
                and hours > 0,
                "direct_feeding_response_calibration": False,
            },
        )
        result.append(fact)
    return result


def load_pilot(data_root, registry_path=None):
    """Load the verified private source; no network or quota assignment."""
    import json
    from pathlib import Path

    registry_path = registry_path or Path(__file__).with_name(
        "gunma_ayu_diary_discovery_20261130.json"
    )
    registry = json.loads(Path(registry_path).read_text())
    asset = registry["report_asset"]
    data = (Path(data_root) / asset["path"]).read_bytes()
    if len(data) != asset["bytes"] or hashlib.sha256(data).hexdigest() != asset["sha256"]:
        raise ValueError("Source pin mismatch")
    return parse_gunma_summary(data)
