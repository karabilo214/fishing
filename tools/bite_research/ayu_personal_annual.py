"""Bounded published annual-diary rollout, separate from frozen 2024 pilot."""

from __future__ import annotations

import hashlib
import json
import re
import time
import urllib.error
import urllib.request
from html.parser import HTMLParser
from pathlib import Path

MAX_BYTES = 1_500_000
MAX_PAGE = 100_000
MAX_GETS = 26


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def decode_source(payload, content_type=""):
    meta = re.search(rb'charset\s*=\s*["\']?([a-zA-Z0-9_-]+)', payload[:4000], re.I)
    header = re.search(r"charset\s*=\s*([a-zA-Z0-9_-]+)", content_type, re.I)
    declared = meta[1].decode("ascii") if meta else header[1] if header else None
    aliases = {
        "shift_jis": "cp932",
        "shift-jis": "cp932",
        "sjis": "cp932",
        "windows-31j": "cp932",
        "cp932": "cp932",
        "utf-8": "utf-8",
        "utf8": "utf-8",
        "euc-jp": "euc_jp",
    }
    codec = aliases.get(declared.lower()) if declared else None
    if codec is None:
        raise ValueError("Undocumented or unsupported source charset")
    return payload.decode(codec, errors="strict"), {
        "declared_charset": declared,
        "decoder": codec,
        "basis": "HTMLmeta" if meta else "HTTPheader",
        "http_charset": header[1] if header else None,
    }


def bounded_read(response, spent, on_bytes=None):
    remaining = min(MAX_PAGE, MAX_BYTES - spent)
    if remaining <= 0:
        raise ValueError("Aggregate cap exhausted")
    data = bytearray()
    while len(data) < remaining:
        chunk = response.read(min(16384, remaining - len(data)))
        if not chunk:
            return bytes(data)
        data.extend(chunk)
        if on_bytes is not None:
            on_bytes(len(chunk))
    declared = response.headers.get("Content-Length")
    if declared is not None and int(declared) == len(data):
        return bytes(data)
    raise ValueError("Cap reached before verified EOF")


def collect(job, proposal_path, *, reuse_inventory_paths=()):
    job = Path(job)
    if job.exists() and any(job.iterdir()):
        raise ValueError("Existing job not reset or retried")
    proposal_path = Path(proposal_path)
    proposal_bytes = proposal_path.read_bytes()
    proposal = json.loads(proposal_bytes)
    heads = proposal["heads"]
    if len(heads) != MAX_GETS or len({x["url"] for x in heads}) != MAX_GETS:
        raise ValueError("Published URL selection changed")
    if any(x.get("status") != 200 or int(x["content_length"]) > MAX_PAGE for x in heads):
        raise ValueError("Unreviewed HEAD or page budget")
    if sum(int(x["content_length"]) for x in heads) > MAX_BYTES:
        raise ValueError("HEAD aggregate exceeds cap")
    reusable = {}
    for inventory in reuse_inventory_paths:
        inventory = Path(inventory)
        for item in json.loads(inventory.read_text()):
            if item.get("url") and item.get("sha256"):
                path = inventory.parent / item["path"]
                if (
                    path.exists()
                    and hashlib.sha256(path.read_bytes()).hexdigest() == item["sha256"]
                ):
                    reusable[item["url"]] = (path, item)
    job.mkdir(parents=True)
    ledger = {
        "proposal_sha256": hashlib.sha256(proposal_bytes).hexdigest(),
        "status": "running",
        "new_get_attempts": 0,
        "new_body_bytes": 0,
        "assets": [],
        "requests": [],
    }

    def save():
        (job / "ledger.json").write_text(json.dumps(ledger, indent=2) + "\n")

    save()
    opener = urllib.request.build_opener(NoRedirect)
    try:
        for head in heads:
            url = head["url"]
            if not re.fullmatch(
                r"https://ayunodendou\.com/(?:ayu-\d{2}/)?20\d{2}cyoukouki\.html", url
            ):
                raise ValueError("Nonliteral approved source URL")
            year = int(re.search(r"(20\d{2})cyoukouki", url)[1])
            name = f"annual{year}.html"
            if url in reusable:
                path, pin = reusable[url]
                ledger["assets"].append(
                    {
                        "url": url,
                        "path": str(path.resolve()),
                        "year": year,
                        "sha256": pin["sha256"],
                        "bytes": path.stat().st_size,
                        "reused": True,
                        "content_type": "text/html",
                    }
                )
                save()
                continue
            if ledger["new_get_attempts"] >= MAX_GETS:
                raise ValueError("GET attempt cap")
            time.sleep(1)
            request = {"url": url, "method": "GET", "status": "started"}
            ledger["requests"].append(request)
            ledger["new_get_attempts"] += 1
            save()
            with opener.open(url, timeout=25) as response:

                def consume(size):
                    ledger["new_body_bytes"] += size

                body = bounded_read(response, ledger["new_body_bytes"], consume)
                request.update(status=response.status, bytes=len(body))
                info = {
                    "url": url,
                    "path": name,
                    "year": year,
                    "sha256": hashlib.sha256(body).hexdigest(),
                    "bytes": len(body),
                    "reused": False,
                    "content_type": response.headers.get("Content-Type", ""),
                }
            (job / name).write_bytes(body)
            ledger["assets"].append(info)
            save()
        ledger["status"] = "complete"
    except Exception as error:
        ledger.update(status="halted", error_type=type(error).__name__)
        if isinstance(error, urllib.error.HTTPError):
            ledger["http_status"] = error.code
        raise
    finally:
        save()
    return ledger


# The old ledger places a location column before notes; later years replace it
# with water level. Rowspan carries the printed river to the next outing row.


class AnnualGrid(HTMLParser):
    def __init__(self):
        super().__init__()
        self.rows, self.spans = [], {}
        self.cells, self.text = None, None
        self.attrs = {}

    def handle_starttag(self, tag, attrs):
        if tag == "table":
            self.spans = {}
        elif tag == "tr":
            self.cells = []
        elif tag in {"td", "th"} and self.cells is not None:
            self.text, self.attrs = [], dict(attrs)
        elif tag == "br" and self.text is not None:
            self.text.append(" | ")

    def handle_data(self, data):
        if self.text is not None:
            self.text.append(data)

    def handle_endtag(self, tag):
        if tag in {"td", "th"} and self.text is not None:
            self.cells.append(
                (
                    " ".join("".join(self.text).split()),
                    int(self.attrs.get("rowspan", 1)),
                    int(self.attrs.get("colspan", 1)),
                )
            )
            self.text = None
        elif tag == "tr" and self.cells is not None:
            row, carry, column = [], {}, 0

            def old_cell():
                nonlocal column
                value, remaining = self.spans[column]
                row.append(value)
                if remaining > 1:
                    carry[column] = (value, remaining - 1)
                column += 1

            for value, height, width in self.cells:
                if not 1 <= height <= 100 or not 1 <= width <= 20:
                    raise ValueError("Unsupported table span")
                while column in self.spans:
                    old_cell()
                for _ in range(width):
                    row.append(value)
                    if height > 1:
                        carry[column] = (value, height - 1)
                    column += 1
            while any(k >= column for k in self.spans):
                if column in self.spans:
                    old_cell()
                else:
                    row.append("")
                    column += 1
            self.rows.append(row)
            self.spans, self.cells = carry, None


def normal(value):
    import unicodedata

    return unicodedata.normalize("NFKC", value)


def parse_annual(payload, year, content_type="", year_evidence=None):
    """One source ledger row per outing; keep unknowns and source-stage scores."""
    from datetime import date

    from .ayu_personal_diary import AUTHOR

    text, encoding = decode_source(payload, content_type)
    heading = re.search(r"<title[^>]*>(.*?)</title>", text, re.I | re.S)
    heading_confirmed = bool(heading and str(year) in normal(heading[1]))
    grid = AnnualGrid()
    grid.feed(text)
    schema, output, unknown, excluded = None, [], [], []
    weekdays = {"月": 0, "火": 1, "水": 2, "木": 3, "金": 4, "土": 5, "日": 6}
    source_sha = hashlib.sha256(payload).hexdigest()
    year_reviewed = bool(
        year_evidence
        and year_evidence.get("year") == year
        and year_evidence.get("source_asset_sha256") == source_sha
        and year_evidence.get("status") == "supported_by_dated_detail_anchors_and_calendar"
    )
    year_confirmed = heading_confirmed or year_reviewed
    for raw in grid.rows:
        compact = [re.sub(r"\s+", "", normal(c)) for c in raw]
        if "釣行日" in compact and "釣果" in compact:
            schema = {value: i for i, value in enumerate(compact) if value}
            continue
        if not raw:
            continue
        ordinal = compact[0]
        if not re.fullmatch(r"\d+", ordinal):
            if any(re.search(r"\d+月\d+日", c) for c in compact):
                excluded.append(
                    {
                        "source_row_sha256": hashlib.sha256(
                            json.dumps(raw, ensure_ascii=False).encode()
                        ).hexdigest(),
                        "reason": "unnumbered_article_not_outing_ledger",
                        "quantity_is_blank": not any(re.fullmatch(r"\d+匹", c) for c in compact),
                    }
                )
            continue
        row_sha = hashlib.sha256(json.dumps(raw, ensure_ascii=False).encode()).hexdigest()
        if (
            schema is None
            or len(raw) != 9
            or not {"釣行日", "釣行河川", "釣果", "時間"} <= set(schema)
        ):
            unknown.append(
                {"ordinal": int(ordinal), "source_row_sha256": row_sha, "reason": "unknown_schema"}
            )
            continue

        def field(key, source_row=raw, source_schema=schema):
            return source_row[source_schema[key]] if key in source_schema else None

        printed_day = re.sub(r"\s+", "", normal(field("釣行日")))
        match = re.fullmatch(r"(\d+)月(\d+)日[\(〈<]([月火水木金土日])[\)〉>]", printed_day)
        day, conflict = None, None
        if match:
            try:
                day = date(year, int(match[1]), int(match[2]))
                conflict = day.weekday() != weekdays[match[3]]
            except ValueError:
                pass
        quantity = normal(field("釣果"))
        single = re.fullmatch(r"\s*(\d+)\s*匹\s*", quantity)
        note = normal(field("備考") or "")
        competition = any(term in note for term in ["大会", "予選", "カップ", "G杯"])
        timing = normal(field("時間"))
        windows = []
        for h1, m1, h2, m2 in re.findall(r"(\d{1,2}):(\d{2})[~〜～](\d{1,2}):(\d{2})", timing):
            start, end = int(h1) * 60 + int(m1), int(h2) * 60 + int(m2)
            if max(int(h1), int(h2)) < 24 and max(int(m1), int(m2)) < 60 and end > start:
                windows.append(
                    {
                        "start": f"{int(h1):02}:{m1}",
                        "end": f"{int(h2):02}:{m2}",
                        "reported_window_seconds": (end - start) * 60,
                    }
                )
        count = int(single[1]) if single else None
        duration = declared_duration(timing)
        output.append(
            {
                "source_id": "jpn_ayu_dendou",
                "unit_key": hashlib.sha256(f"{year}:{ordinal}:{row_sha}".encode()).hexdigest(),
                "kind": "personal_diary_outing",
                "source_year": year,
                "source_ordinal": int(ordinal),
                "local_date": day.isoformat() if day and year_confirmed else None,
                "source_year_heading_confirmed": heading_confirmed,
                "source_year_independently_reviewed": year_reviewed,
                "weather_date_eligible": bool(day and year_confirmed and conflict is False),
                "source_printed_date": printed_day,
                "calendar_conflict": conflict if year_confirmed else None,
                "expected_year_weekday_conflict": conflict,
                "country": None,
                "source_waterbody_label": field("釣行河川"),
                "source_common_target_label": "アユ",
                "target_taxa": [],
                "actor_scope": "personal",
                "actor_scope_basis": "single-author annual outing ledger",
                "source_reported_quantity": count,
                "source_quantity_text": quantity,
                "quantity_basis": "source_reported",
                "decoy_inclusion": "unknown",
                "inventory_adjustments": "unknown",
                "source_printed_zero": count == 0,
                "whole_zero_confirmed": False,
                "competition_context": competition,
                "reported_clock_windows": windows,
                "source_timing_text": timing,
                "reported_elapsed_seconds": sum(x["reported_window_seconds"] for x in windows)
                if windows
                else duration,
                "source_declared_duration_seconds": duration,
                "active_rod_seconds": None,
                "reported_weather": field("天気"),
                "reported_size": field("サイズ"),
                "reported_water_level": field("水位"),
                "research_reported_count_elapsed": count is not None
                and (bool(windows) or duration is not None),
                "rate_ready": False,
                "product_export_enabled": False,
                "context": {
                    "author_cluster_sha256": AUTHOR,
                    "site_day_cluster_sha256": hashlib.sha256(
                        f"{field('釣行河川')}:{day}".encode()
                    ).hexdigest()
                    if day
                    else None,
                    "source_asset_sha256": source_sha,
                    "source_row_sha256": row_sha,
                    "selection": "published_personal_archive_not_probability_sample",
                    "source_location_field_sha256": hashlib.sha256(
                        (field("漁協・ポイント") or "").encode()
                    ).hexdigest()
                    if "漁協・ポイント" in schema
                    else None,
                },
            }
        )
    return output, {
        "year": year,
        "encoding": encoding,
        "title_year_confirmed": heading_confirmed,
        "source_title": heading[1] if heading else None,
        "rows": len(output),
        "unknown_schema_rows": unknown,
        "excluded_unnumbered_rows": excluded,
        "missing_dates": sum(r["local_date"] is None for r in output),
        "calendar_conflicts": sum(r["calendar_conflict"] is True for r in output),
        "missing_single_count": sum(r["source_reported_quantity"] is None for r in output),
        "source_printed_zeros": sum(r["source_printed_zero"] for r in output),
        "missing_clock": sum(not r["reported_clock_windows"] for r in output),
        "reported_count_elapsed_candidates": sum(
            r["research_reported_count_elapsed"] for r in output
        ),
        "competition_rows": sum(r["competition_context"] for r in output),
    }


def declared_duration(value):
    """Only a single printed duration; do not add competition stage durations."""
    compact = re.sub(r"\s+", "", normal(value))
    match = re.fullmatch(r"(?:実釣|合計)?(\d+(?:\.\d+)?)時間(半|\d+分)?", compact)
    if not match:
        return None
    hours = float(match[1])
    suffix = match[2]
    minutes = 30 if suffix == "半" else int(suffix[:-1]) if suffix else 0
    if hours > 24 or minutes >= 60 or hours + minutes / 60 > 24:
        return None
    return int(hours * 3600 + minutes * 60)


def consolidate_days(rows):
    """Same author's same-date subrows are one outing with unadded segments."""
    groups = {}
    for row in rows:
        key = (row["source_year"], row["local_date"] or row["source_printed_date"])
        groups.setdefault(key, []).append(row)
    result = []
    for segments in groups.values():
        if len(segments) == 1:
            result.extend(segments)
            continue
        import copy

        merged = copy.deepcopy(segments[0])
        merged["unit_key"] = hashlib.sha256(
            json.dumps(sorted(x["unit_key"] for x in segments)).encode()
        ).hexdigest()
        merged["segments"] = copy.deepcopy(segments)
        merged["source_reported_quantity"] = None
        merged["source_quantity_text"] = None
        merged["source_timing_text"] = None
        merged["reported_clock_windows"] = []
        merged["reported_elapsed_seconds"] = None
        merged["source_declared_duration_seconds"] = None
        merged["source_waterbody_label"] = None
        merged["source_printed_zero"] = False
        merged["competition_context"] = any(x["competition_context"] for x in segments)
        merged["research_reported_count_elapsed"] = False
        merged["weather_date_eligible"] = False
        merged["context"]["multi_segment_day"] = True
        merged["context"]["site_day_cluster_sha256"] = None
        merged["context"]["segment_row_sha256"] = [
            x["context"]["source_row_sha256"] for x in segments
        ]
        result.append(merged)
    return result


def load_rollout(job, review_path=None):
    """Verify all frozen assets before returning any normalized annual rows."""
    job = Path(job)
    review_path = Path(review_path) if review_path else Path(__file__).with_suffix(".json")
    review = json.loads(review_path.read_text())
    ledger_bytes = (job / "ledger.json").read_bytes()
    if hashlib.sha256(ledger_bytes).hexdigest() != review["ledger_sha256"]:
        raise ValueError("Rollout ledger changed")
    ledger = json.loads(ledger_bytes)
    if (
        ledger["status"] != "complete"
        or ledger["new_get_attempts"] > MAX_GETS
        or ledger["new_body_bytes"] > MAX_BYTES
    ):
        raise ValueError("Incomplete or over-budget rollout")
    if len(ledger["assets"]) != 26 or len({a["url"] for a in ledger["assets"]}) != 26:
        raise ValueError("Duplicate or incomplete annual selection")
    if sum(a["bytes"] for a in ledger["assets"]) != ledger["new_body_bytes"]:
        raise ValueError("Actual wire ledger byte mismatch")
    verified = []
    for asset in ledger["assets"]:
        if asset["reused"] or Path(asset["path"]).name != asset["path"]:
            raise ValueError("Unreviewed reused or unsafe asset path")
        payload = (job / asset["path"]).read_bytes()
        if (
            len(payload) != asset["bytes"]
            or len(payload) > MAX_PAGE
            or hashlib.sha256(payload).hexdigest() != asset["sha256"]
        ):
            raise ValueError("Annual source asset changed")
        verified.append((asset, payload))
    all_rows, audits = [], []
    for asset, payload in verified:
        rows, audit = parse_annual(
            payload,
            asset["year"],
            asset["content_type"],
            review["year_reviews"].get(str(asset["year"])),
        )
        all_rows.extend(rows)
        audits.append(audit)
    units = consolidate_days(all_rows)
    if (
        len(all_rows) != review["expected_source_rows"]
        or len(units) != review["expected_outing_days"]
    ):
        raise ValueError("Annual normalized coverage changed")
    if len({r["unit_key"] for r in units}) != len(units):
        raise ValueError("Duplicate normalized identity")
    audit = {
        "source_rows": len(all_rows),
        "outing_days": len(units),
        "year_coverage": sorted(a["year"] for a in ledger["assets"]),
        "single_source_count": sum(r["source_reported_quantity"] is not None for r in units),
        "source_printed_zeros": sum(r["source_printed_zero"] for r in units),
        "missing_count": sum(r["source_reported_quantity"] is None for r in units),
        "missing_elapsed": sum(r["reported_elapsed_seconds"] is None for r in units),
        "research_reported_count_elapsed_candidates": sum(
            r["research_reported_count_elapsed"] for r in units
        ),
        "calendar_conflicts": sum(r["calendar_conflict"] is True for r in units),
        "missing_local_dates": sum(r["local_date"] is None for r in units),
        "multi_segment_outings": sum("segments" in r for r in units),
        "author_clusters": 1,
        "years": audits,
        "new_quota": 0,
        "new_get_attempts": ledger["new_get_attempts"],
        "new_body_bytes": ledger["new_body_bytes"],
    }
    return units, audit, ledger["assets"]
