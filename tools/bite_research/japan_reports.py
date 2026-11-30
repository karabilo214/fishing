"""Collect bounded Japanese staff reports; publication is not a complete trip sampling frame."""

from __future__ import annotations

import argparse
import hashlib
import html
import json
import re
import time
import unicodedata
import urllib.error
import urllib.request
from collections import Counter
from datetime import date
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import parse_qs, urlencode, urljoin, urlsplit
from urllib.robotparser import RobotFileParser

from .session_corpus import fetch_asset, verify, write_json

BASE = "https://castingnet.jp"
FISH = {
    "wakasagi": "ワカサギ",
    "ayu": "アユ",
    "herabuna": "ヘラブナ",
    "carp": "コイ",
    "sillago": "シロギス",
}
CATALOGUE = Path(__file__).with_name("japan_report_sources.json")


class Text(HTMLParser):
    def __init__(self):
        super().__init__()
        self.parts = []

    def handle_data(self, data):
        self.parts.append(data)


def plain(value):
    parser = Text()
    parser.feed(value)
    return " ".join(" ".join(parser.parts).split())


def digest(value):
    return hashlib.sha256(unicodedata.normalize("NFKC", value).encode()).hexdigest()[:24]


def target_readiness(rows):
    """Describe reviewable fields by reported intent, without inferring feeding groups."""
    labels = {}
    for row in rows:
        context = row["context"]
        label = context["source_target_label"]
        if not label:
            continue
        counts = labels.setdefault(
            label,
            {
                "reports": 0,
                "with_clock_window": 0,
                "with_any_exact_taxon_count": 0,
                "with_clock_and_any_exact_taxon_count": 0,
                "companions_reported": 0,
                "possible_overlap": 0,
            },
        )
        clock = bool(context["reported_window_seconds"])
        exact = any(
            c["reported_total"] is not None for c in row["outcomes"]["reported_catches"]["entries"]
        )
        counts["reports"] += 1
        counts["with_clock_window"] += clock
        counts["with_any_exact_taxon_count"] += exact
        counts["with_clock_and_any_exact_taxon_count"] += clock and exact
        counts["companions_reported"] += context["companions_reported"]
        counts["possible_overlap"] += "possible_same_author_site_day_report_overlap" in row["flags"]
    return {
        "meaning": "Source intent labels only; exact counts may describe bycatch or parties. "
        "These field combinations do not establish independent sessions or feeding groups.",
        "missing_source_target_label": sum(not r["context"]["source_target_label"] for r in rows),
        "source_target_labels": dict(sorted(labels.items())),
    }


def duration(value):
    value = unicodedata.normalize("NFKC", value).upper().replace("：", ":")
    value = value.replace("から", "~").replace("午前", "AM").replace("午後", "PM")
    value = re.sub(
        r"(\d{1,2})時(?:(\d{1,2})分|(半))?",
        lambda m: f"{m[1]}:{int(m[2]) if m[2] else 30 if m[3] else 0:02}",
        value,
    )
    match = re.fullmatch(
        r"\s*(AM|PM)?\s*(\d{1,2}):(\d{2})\s*[~〜～－-]\s*(AM|PM)?\s*(\d{1,2}):(\d{2})\s*",
        value,
    )
    if not match:
        return None
    clocks = []
    for marker, hour, minute in (match.groups()[:3], match.groups()[3:]):
        hour, minute = int(hour), int(minute)
        if minute > 59 or hour > 23 or (marker and not 1 <= hour <= 12):
            return None
        if marker:
            hour = hour % 12 + (12 if marker == "PM" else 0)
        clocks.append(hour * 60 + minute)
    return (clocks[1] - clocks[0]) * 60 if clocks[1] > clocks[0] else None


def reports(document):
    """Extract factual tables only; never export prose, photographs or personal names."""
    for block in document.split('<div class="result_detail">')[1:]:
        identifier = re.search(r"choka_detail\.php\?s=(\d+)&(?:amp;)?no=(\d+)", block)
        if not identifier:
            raise ValueError("Source report identity missing")
        shop, key = identifier.groups()
        day_match = re.search(r'class="day">(\d{4})年(\d{1,2})月(\d{1,2})日', block)
        local_date = None
        if day_match:
            try:
                local_date = date(*map(int, day_match.groups())).isoformat()
            except ValueError:
                pass
        fields = {}
        conflicts = {}
        catch = []
        for table in re.findall(
            r'<table[^>]*class="(result_table|location_table)"[^>]*>(.*?)</table>', block, re.S
        ):
            for row in re.findall(r"<tr\b[^>]*>(.*?)</tr>", table[1], re.S):
                cells = [plain(c) for c in re.findall(r"<t[hd]\b[^>]*>(.*?)</t[hd]>", row, re.S)]
                if not cells:
                    continue
                if table[0] == "result_table":
                    if len(cells) != 3:
                        raise ValueError("Unexpected catch table schema")
                    label, size, raw = cells
                    normalized = unicodedata.normalize("NFKC", raw).replace(",", "")
                    point = re.fullmatch(r"合計\s*(\d+)\s*匹", normalized)
                    bounds = re.fullmatch(r"(\d+)\s*-\s*(\d+)\s*匹", normalized)
                    catch.append(
                        {
                            "source_taxon": label,
                            "source_size": size,
                            "source_count": raw,
                            "reported_total": int(point[1]) if point else None,
                            "reported_range": list(map(int, bounds.groups())) if bounds else None,
                        }
                    )
                elif len(cells) == 2:
                    if cells[0] not in {
                        "釣行者",
                        "同行者",
                        "天気",
                        "釣り場など",
                        "釣種",
                        "時間",
                        "エサ",
                        "針",
                        "ルアー/仕掛け",
                    }:
                        continue
                    if cells[0] in fields and fields[cells[0]] != cells[1]:
                        conflicts.setdefault(cells[0], set()).update([fields[cells[0]], cells[1]])
                    else:
                        fields[cells[0]] = cells[1]
        for key_conflict in conflicts:
            fields.pop(key_conflict, None)
        person = fields.pop("釣行者", "")
        companion_declaration = unicodedata.normalize("NFKC", fields.pop("同行者", "")).strip()
        if "同行者" in conflicts:
            companion_status = "conflicting"
        elif not companion_declaration:
            companion_status = "not_reported"
        elif companion_declaration in {"なし", "ひとり", "単独", "1人"}:
            companion_status = "explicit_none"
        else:
            companion_status = "nonempty_declaration"
        companions = companion_status == "nonempty_declaration"
        kept = {
            k: v
            for k, v in fields.items()
            if k
            in {
                "天気",
                "釣り場など",
                "釣種",
                "時間",
                "エサ",
                "針",
                "ルアー/仕掛け",
            }
        }
        yield {
            "source_id": "casting_staff_reports",
            "report_id": key,
            "source_url": f"{BASE}/shop/choka_detail.php?s={shop}&no={key}",
            "region": "Eurasia",
            "country": "JP",
            "local_date": local_date,
            "author_hash": digest("casting-author:" + person) if person else None,
            "source_shop_id": shop,
            "companions_reported": companions,
            "companions_status": companion_status,
            "source_fields": kept,
            "source_field_conflicts": {
                k: sorted(values)
                for k, values in conflicts.items()
                if k not in {"釣行者", "同行者"}
            },
            "catches": catch,
            "reported_window_seconds": duration(fields.get("時間", "")),
            "flags": [
                "self_selected_staff_publication",
                "unreported_trips_unknown",
                "catch_scope_requires_review",
                "target_not_inferred_from_catch_or_search",
                "licence_unresolved",
                "not_quota_qualified",
            ],
        }


def allowed(url, fish, year=None, month=None):
    parts = urlsplit(url)
    query = parse_qs(parts.query, keep_blank_values=True)
    return (
        parts.scheme == "https"
        and parts.netloc == "castingnet.jp"
        and parts.path == "/choka/search.php"
        and not parts.fragment
        and set(query) <= {"pref", "fish", "choko_ys", "choko_ms", "page"}
        and query.get("fish") == [fish]
        and len(query.get("page", ["1"])) == 1
        and query.get("pref", [""]) == [""]
        and query.get("choko_ms", [""]) == [f"{month:02}" if month else ""]
        and query.get("choko_ys", [""]) == [str(year) if year else ""]
        and bool(re.fullmatch(r"[1-9]\d*", query.get("page", ["1"])[0]))
    )


def get(url, cap):
    if urlsplit(url).netloc != "castingnet.jp" or urlsplit(url).scheme != "https":
        raise ValueError("Unexpected origin")
    with urllib.request.urlopen(url, timeout=40) as response:  # noqa: S310 - fixed origin
        if urlsplit(response.url).netloc != "castingnet.jp":
            raise ValueError("Unexpected redirect")
        data = response.read(cap + 1)
    if len(data) > cap:
        raise ValueError("Page budget exceeded")
    return data


def harvest(
    root,
    fish,
    *,
    max_pages=100,
    max_bytes=30_000_000,
    delay=2,
    getter=get,
    pause=time.sleep,
    year=None,
    month=None,
):
    if (
        fish not in FISH
        or not 1 <= max_pages <= 3000
        or max_bytes <= 0
        or delay < 2
        or ((year is None) != (month is None))
        or (year is not None and not (2010 <= year <= 2026 and 1 <= month <= 12))
    ):
        raise ValueError("Invalid collection budget")
    robots = RobotFileParser()
    robots_status = 200
    try:
        robots.parse(getter(BASE + "/robots.txt", 100_000).decode().splitlines())
    except urllib.error.HTTPError as error:
        if error.code != 404:
            raise
        robots_status = 404
        robots.parse([])
    root.mkdir(parents=True, exist_ok=True)
    checkpoint = root / "harvest.json"
    old = json.loads(checkpoint.read_text()) if checkpoint.exists() else {"assets": []}
    known = {a["path"]: a for a in old["assets"]}
    assets, records, total = [], {}, 0
    query = {"fish": FISH[fish]}
    if year:
        query["choko_ys"] = str(year)
        query["choko_ms"] = f"{month:02}"
    url = BASE + "/choka/search.php?" + urlencode(query)
    for page in range(1, max_pages + 1):
        if not allowed(url, FISH[fish], year, month) or not robots.can_fetch("*", url):
            raise ValueError("Source URL not permitted")
        path = root / f"page-{page:04}.html"
        if path.exists():
            if path.name not in known or known[path.name]["url"] != url:
                raise ValueError("Cached page lacks matching provenance")
            data = path.read_bytes()
            verify(data, known[path.name])
        else:
            if page > 1:
                pause(delay)
            data = getter(url, min(1_000_000, max_bytes - total))
        total += len(data)
        if total > max_bytes:
            raise ValueError("Collection budget exceeded")
        document = data.decode("utf-8")
        last_pages = re.findall(r"current\.page\s*>=\s*parseInt\('(\d+)',10\)", document)
        current = list(reports(document))
        confirmed_empty = (
            not current
            and last_pages == ["0"]
            and "この検索条件に該当する釣果はありません。" in document
        )
        if not current and not confirmed_empty:
            raise ValueError("No reports: source may have changed or returned an error page")
        if year and any(
            r["local_date"] and not r["local_date"].startswith(f"{year}-{month:02}-")
            for r in current
        ):
            raise ValueError("Source ignored requested calendar filter")
        for record in current:
            key = record["report_id"]
            if key in records and records[key] != record:
                raise ValueError("Conflicting source report")
            records[key] = record
        if not path.exists():
            pending = path.with_suffix(".download")
            pending.write_bytes(data)
            pending.replace(path)
        assets.append(
            {
                "source": "casting_staff_reports",
                "path": path.name,
                "url": url,
                "bytes": len(data),
                "sha256": hashlib.sha256(data).hexdigest(),
            }
        )
        write_json(
            checkpoint,
            {
                "assets": list({**known, **{a["path"]: a for a in assets}}.values()),
                "robots_http_status": robots_status,
                "fish_filter": FISH[fish],
                "year_filter": year,
                "month_filter": month,
                "rights_status": "public_factual_research_only_licence_unresolved",
            },
        )
        write_json(root / "reports.json", list(records.values()))
        print(
            json.dumps({"fish": fish, "pages": page, "reports": len(records), "bytes": total}),
            flush=True,
        )
        if last_pages and page >= int(last_pages[0]):
            break
        links = re.findall(r'<a\b[^>]*href="([^"]+)"[^>]*>次の10件を表示</a>', document)
        if not links:
            break
        if len(links) != 1:
            raise ValueError("Ambiguous next page")
        url = urljoin(url, html.unescape(links[0]))
        if parse_qs(urlsplit(url).query).get("page") != [str(page + 1)]:
            raise ValueError("Unexpected pagination")
    return {"pages": len(assets), "reports": len(records), "bytes": total}


def load_batch(root, factory, *, fetch=False, catalogue=None):
    catalogue = json.loads(CATALOGUE.read_text()) if catalogue is None else catalogue
    if sum(a["bytes"] for a in catalogue["assets"]) > catalogue["download_budget_bytes"]:
        raise ValueError("Japanese source budget exceeded")
    records = {}
    for asset in catalogue["assets"]:
        if fetch:
            fetch_asset(root, asset)
        data = (root / asset["path"]).read_bytes()
        verify(data, asset)
        for record in reports(data.decode("utf-8")):
            key = record["report_id"]
            if key in records and record != records[key]:
                raise ValueError("Conflicting Japanese source report identity")
            records[key] = record
    output = []
    for key, record in records.items():
        fields = record["source_fields"]
        location = fields.get("釣り場など")
        cluster = ":".join(
            [
                record["author_hash"] or "unknown",
                record["local_date"] or "unknown",
                digest(location or "unknown"),
            ]
        )
        output.append(
            factory(
                "casting_staff_reports",
                key,
                "angling_report",
                "Eurasia",
                "JP:source-label:" + digest(location) if location else "JP:unresolved:" + key,
                country="JP",
                local_date=record["local_date"],
                flags=record["flags"],
                outcomes={"reported_catches": {"entries": record["catches"]}},
                context={
                    "source_url": record["source_url"],
                    "author_hash": record["author_hash"],
                    "possible_author_site_day_cluster": cluster,
                    "source_location_label": location,
                    "source_target_label": fields.get("釣種"),
                    "reported_window_seconds": record["reported_window_seconds"],
                    "companions_reported": record["companions_reported"],
                    "companions_status": record["companions_status"],
                    "source_fields": fields,
                    "source_field_conflicts": record["source_field_conflicts"],
                },
            )
        )
    clusters = Counter(r["context"]["possible_author_site_day_cluster"] for r in output)
    for row in output:
        if clusters[row["context"]["possible_author_site_day_cluster"]] > 1:
            row["flags"].append("possible_same_author_site_day_report_overlap")
    audit = {
        "unique_source_reports": len(output),
        "reports_with_date": sum(bool(r["local_date"]) for r in output),
        "reports_with_clock_window": sum(
            bool(r["context"]["reported_window_seconds"]) for r in output
        ),
        "reports_with_explicit_target_label": sum(
            bool(r["context"]["source_target_label"]) for r in output
        ),
        "reports_with_count_range": sum(
            any(c["reported_range"] is not None for c in r["catches"]) for r in records.values()
        ),
        "reports_with_explicit_zero_total": sum(
            any(c["reported_total"] == 0 for c in r["catches"]) for r in records.values()
        ),
        "companion_declarations": dict(Counter(r["companions_status"] for r in records.values())),
        "reports_with_possible_same_author_site_day_overlap": sum(
            "possible_same_author_site_day_report_overlap" in r["flags"] for r in output
        ),
        "taxon_labels": dict(
            Counter(c["source_taxon"] for r in records.values() for c in r["catches"])
        ),
        "target_readiness": target_readiness(output),
        "quota_added": 0,
        "rights_status": catalogue["rights_status"],
        "meaning": "Self-selected published reports, not a census of complete independent fishing trips.",
    }
    return (
        output,
        audit,
        [
            {**a, "license": None, "attribution": catalogue["attribution"]}
            for a in catalogue["assets"]
        ],
    )


def snapshot_catalogue(root, catalogue_path=CATALOGUE):
    """Promote verified checkpoints atomically; never replace a pinned source revision."""
    candidate = json.loads(catalogue_path.read_text())
    assets = {a["path"]: a for a in candidate["assets"]}
    if len(assets) != len(candidate["assets"]):
        raise ValueError("Duplicate pinned source path")
    excluded = []
    for folder in sorted(root.iterdir()):
        checkpoint_path = folder / "harvest.json"
        if not folder.is_dir() or not checkpoint_path.exists():
            continue
        match = re.fullmatch(r"([a-z]+)(?:-(20\d{2})-(\d{2}))?", folder.name)
        if match is None or match[1] not in FISH:
            excluded.append(folder.name)
            continue
        fish = FISH[match[1]]
        year, month = (int(match[2]), int(match[3])) if match[2] else (None, None)
        if year is not None and not (2010 <= year <= 2026 and 1 <= month <= 12):
            raise ValueError("Checkpoint calendar outside collection scope")
        checkpoint = json.loads(checkpoint_path.read_text())
        if (
            checkpoint.get("fish_filter") != fish
            or checkpoint.get("year_filter") != year
            or checkpoint.get("month_filter") != month
        ):
            raise ValueError("Checkpoint filter differs from folder calendar")
        for asset in checkpoint["assets"]:
            if (
                asset.get("source") != "casting_staff_reports"
                or not re.fullmatch(r"page-\d{4}\.html", asset["path"])
                or not allowed(asset["url"], fish, year, month)
            ):
                raise ValueError("Checkpoint page provenance invalid")
            data = (folder / asset["path"]).read_bytes()
            verify(data, asset)
            if year and any(
                r["local_date"] and not r["local_date"].startswith(f"{year}-{month:02}-")
                for r in reports(data.decode("utf-8"))
            ):
                raise ValueError("Checkpoint response ignores calendar filter")
            pinned = {**asset, "path": folder.name + "/" + asset["path"]}
            previous = assets.get(pinned["path"])
            if previous is not None and previous != pinned:
                raise ValueError("Checkpoint would overwrite pinned source revision")
            assets[pinned["path"]] = pinned
    if not assets:
        raise ValueError("No verified checkpoints available")
    candidate["assets"] = sorted(assets.values(), key=lambda a: a["path"])
    # Validation needs factual fields only; the corpus adapter remains the unit factory.
    _, audit, _ = load_batch(root, lambda *_args, **values: values, catalogue=candidate)
    audit.update(
        source_assets=len(assets),
        source_bytes=sum(a["bytes"] for a in assets.values()),
        excluded_checkpoint_names=excluded,
    )
    write_json(catalogue_path, candidate)
    write_json(root / "snapshot-audit.json", audit)
    return audit


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fish", choices=FISH, nargs="?")
    parser.add_argument("--out", type=Path, default=Path("research-data/japan-reports-20261130"))
    parser.add_argument(
        "--snapshot", action="store_true", help="Verify and pin cached checkpoints."
    )
    parser.add_argument("--max-pages", type=int, default=100)
    parser.add_argument("--max-bytes", type=int, default=30_000_000)
    parser.add_argument("--year", type=int, choices=range(2010, 2027))
    parser.add_argument("--month", type=int, choices=range(1, 13))
    args = parser.parse_args(argv)
    if args.snapshot:
        if args.fish or args.year or args.month:
            parser.error("Snapshot mode cannot be combined with a fish or calendar filter")
        audit = snapshot_catalogue(args.out)
        print(
            json.dumps(
                {k: v for k, v in audit.items() if k not in {"taxon_labels", "target_readiness"}}
            )
        )
        return
    if not args.fish:
        parser.error("Fish filter required unless --snapshot is used")
    harvest(
        args.out
        / (args.fish + (f"-{args.year}-{args.month:02}" if args.year and args.month else "")),
        args.fish,
        max_pages=args.max_pages,
        max_bytes=args.max_bytes,
        year=args.year,
        month=args.month,
    )


if __name__ == "__main__":
    main()
