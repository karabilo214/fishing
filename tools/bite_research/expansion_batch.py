"""Adapters for a pinned expansion batch: reports, censored bait trials and occurrences.

Incomplete observations remain in the corpus. No missing catch, date or effort is invented.
"""

from __future__ import annotations

import csv
import hashlib
import json
import math
import re
import sqlite3
from collections import Counter
from datetime import date, datetime
from html.parser import HTMLParser
from pathlib import Path

from .session_corpus import fetch_asset, verify

HERE = Path(__file__).resolve().parent
CATALOGUE = HERE / "expansion_sources.json"
VOID_TAGS = frozenset(
    {
        "area",
        "base",
        "br",
        "col",
        "embed",
        "hr",
        "img",
        "input",
        "link",
        "meta",
        "param",
        "source",
        "track",
        "wbr",
    }
)


class Node:
    def __init__(self, tag, attrs=()):
        self.tag = tag
        self.attrs = dict(attrs)
        self.children = []

    def has_class(self, name):
        return name in self.attrs.get("class", "").split()

    def nodes(self):
        yield self
        for child in self.children:
            if isinstance(child, Node):
                yield from child.nodes()

    def text(self):
        if self.tag in {"script", "style", "form", "nav", "aside"}:
            return ""
        return " ".join(
            part
            for child in self.children
            if (part := child.text() if isinstance(child, Node) else child).strip()
        )


class ListingParser(HTMLParser):
    """Small DOM for read-only parsing; scripts, images, author profiles are never followed."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.root = Node("root")
        self.stack = [self.root]

    def handle_starttag(self, tag, attrs):
        node = Node(tag, attrs)
        self.stack[-1].children.append(node)
        if tag not in VOID_TAGS:
            self.stack.append(node)

    def handle_endtag(self, tag):
        for i in range(len(self.stack) - 1, 0, -1):
            if self.stack[i].tag == tag:
                del self.stack[i:]
                break

    def handle_data(self, data):
        self.stack[-1].children.append(data)


def clean_text(value):
    return " ".join(value.split())


def fishing_date(value):
    if not re.fullmatch(r"\d{2}\.\d{2}\.\d{4}", value.strip()):
        return None
    try:
        return datetime.strptime(value.strip(), "%d.%m.%Y").date().isoformat()
    except ValueError:
        return None


def clock_window(value):
    match = re.fullmatch(
        r"\s*(?:[Сс]\s*)?(\d{1,2})[:.-](\d{2})\s*(?:до|[-–—])\s*(\d{1,2})[:.-](\d{2})\s*", value
    )
    if not match:
        return None
    h1, m1, h2, m2 = map(int, match.groups())
    if max(h1, h2) > 23 or max(m1, m2) > 59:
        return None
    start, end = h1 * 60 + m1, h2 * 60 + m2
    if end <= start:
        return None
    return {"start_minute": start, "end_minute": end, "window_seconds": (end - start) * 60}


def parse_reports(html):
    parser = ListingParser()
    parser.feed(html)
    out = []
    for section in parser.root.nodes():
        if section.tag != "section" or not section.has_class("articleFS"):
            continue
        articles = [
            n for n in section.nodes() if n.tag == "article" and n.has_class("articleFS__content")
        ]
        if len(articles) != 1:
            continue
        article = articles[0]
        paths = [n.attrs.get("href", "") for n in article.nodes() if n.tag == "a"]
        path = next((p for p in paths if re.fullmatch(r"/tidings/view/\d+/", p)), None)
        if path is None:
            continue
        details = next((n for n in section.nodes() if n.has_class("tidings-details")), None)
        fields = {}
        if details:
            for item in details.nodes():
                if not item.has_class("tidings-details__item"):
                    continue
                key = next(
                    (
                        c.removeprefix("tidings-details__item--")
                        for c in item.attrs.get("class", "").split()
                        if c.startswith("tidings-details__item--")
                    ),
                    None,
                )
                description = next(
                    (n for n in item.nodes() if n.has_class("tidings-details__description")), None
                )
                if key and description:
                    fields[key] = clean_text(description.text())
        author_path = next(
            (
                n.attrs.get("href", "")
                for n in section.nodes()
                if n.has_class("author__block__name")
            ),
            "",
        )
        author_cluster = (
            hashlib.sha256(("fishingsib-author:" + author_path).encode()).hexdigest()[:24]
            if re.fullmatch(r"/users/profile/\d+/", author_path)
            else None
        )
        source_region = next(
            (
                clean_text(n.text())
                for n in article.nodes()
                if n.has_class("contentFS__header__category")
            ),
            None,
        )
        narrative = next((n for n in article.nodes() if n.has_class("js-readmore")), article)
        out.append(
            {
                "report_id": path.split("/")[-2],
                "url": "https://www.fishingsib.ru" + path,
                "fields": fields,
                "source_region": source_region,
                "author_cluster": author_cluster,
                "text_sha256": hashlib.sha256(clean_text(narrative.text()).encode()).hexdigest(),
                "narrative_requires_review": True,
            }
        )
    return out


def report_units(pages, factory):
    reports = {}
    duplicates, conflicts = 0, 0
    for asset, html in pages:
        for report in parse_reports(html):
            key = report["report_id"]
            if key in reports:
                duplicates += 1
                previous = reports[key]
                if previous["fields"] != report["fields"]:
                    conflicts += 1
                    previous.setdefault("alternate_fields", []).append(report["fields"])
                previous["snapshots"].append(asset["sha256"])
                continue
            reports[key] = {**report, "snapshots": [asset["sha256"]]}
    rows = []
    for key, report in sorted(reports.items()):
        fields = report["fields"]
        window = clock_window(fields.get("time", ""))
        flags = [
            "self_reported",
            "taxa_and_catch_require_review",
            "actual_effort_scope_unresolved",
            "licence_unresolved",
        ]
        if report.get("alternate_fields"):
            flags.append("conflicting_snapshot_fields")
        row = factory(
            "fishingsib2026",
            key,
            "angler_report",
            "Eurasia",
            "fishingsib2026:unresolved:" + key,
            country="RU"
            if report.get("source_region")
            in {
                "Новосибирская область",
                "Алтайский край",
                "Томская область",
                "Кемеровская область",
                "Липецкая область",
                "Ханты-Мансийский автономный округ",
                "Омская область",
                "Республика Алтай",
            }
            else None,
            local_date=fishing_date(fields.get("date", "")),
            flags=flags,
            context={
                "source_url": report["url"],
                "source_region": report.get("source_region"),
                "source_author_cluster": report.get("author_cluster"),
                "author_cluster_meaning": "report_author_not_verified_individual_angler",
                "source_fields": fields,
                "reported_clock_window": window,
                "actual_effort_seconds": None,
                "waterbody_identity_status": "source_place_text_not_geocoded",
                "text_sha256": report["text_sha256"],
                "source_snapshots": sorted(set(report["snapshots"])),
                "alternate_fields": report.get("alternate_fields", []),
                "extractor_status": "structured_fields_only_narrative_not_interpreted",
            },
        )
        rows.append(row)
    return rows, {
        "distinct_report_ids": len(rows),
        "duplicate_listing_entries": duplicates,
        "conflicting_listing_fields": conflicts,
        "explicit_fishing_dates": sum(r["local_date"] is not None for r in rows),
        "explicit_clock_windows": sum(
            r["context"]["reported_clock_window"] is not None for r in rows
        ),
    }


def optional_number(value):
    text = str(value).strip()
    if not re.fullmatch(r"[-+]?\d+(?:\.\d+)?", text):
        return None
    result = float(text)
    return result if math.isfinite(result) else None


def occurrence_units(rows, factory):
    out = []
    for index, row in enumerate(rows, 2):
        source_date = None
        try:
            source_date = date(int(row["Year"]), int(row["Month"]), int(row["Day"])).isoformat()
        except (ValueError, TypeError):
            pass
        latitude, longitude = optional_number(row["Latitude"]), optional_number(row["Longitude"])
        if (
            latitude is None
            or longitude is None
            or not -90 <= latitude <= 90
            or not -180 <= longitude <= 180
        ):
            latitude = longitude = None
        name = row["Species name (FishBase)"].strip()
        if name in ("", "NA"):
            name = "source-label:" + row["Common name"]
        out.append(
            factory(
                "ct_occurrences2021",
                f"row:{index}",
                "non_fish_presence"
                if name in {"Callinectes sapidus", "Doryteuthis pealeii"}
                else "presence",
                "North America",
                "ct_occurrences2021:place:"
                + hashlib.sha256(row["Location"].encode()).hexdigest()[:20],
                country="US",
                outcomes={name: {"presence": True}},
                flags=[
                    "newsletter_or_trophy_occurrence_not_session",
                    "sampling_effort_missing",
                    "report_date_meaning_unresolved",
                ],
                context={
                    "source_date": source_date,
                    "source_date_fields": {k: row[k] for k in ("Year", "Month", "Day")},
                    "source_location": row["Location"],
                    "source_coordinates": {
                        "latitude": latitude,
                        "longitude": longitude,
                        "scope": "compiled_occurrence_location_not_fishing_point",
                    },
                    "raw_measures": {
                        k: row[k] for k in ("Weight (lbs)", "Length (in)", "Surface Temp")
                    },
                    "source_type": row["Source"],
                },
            )
        )
    return out


def bait_trial_units(path, factory):
    try:
        import xlrd
    except ImportError:
        return [], {
            "status": "optional_legacy_excel_reader_missing",
            "requires": "requirements-legacy-excel.txt",
        }
    book = xlrd.open_workbook(path)
    sheet = book.sheet_by_name("Tabelle1")
    headers = sheet.row_values(0)
    expected = [
        "Species",
        "Event",
        "Density (number)",
        "LT (s)",
        "Day",
        "Distance (m)",
        "PCA1",
        "PCA2",
    ]
    if headers != expected:
        raise ValueError("Bait experiment headers changed")
    out = []
    for index in range(1, sheet.nrows):
        r = dict(zip(headers, sheet.row_values(index), strict=True))
        event = float(r["Event"])
        latency = float(r["LT (s)"])
        if event not in (0, 1) or not math.isfinite(latency) or latency < 0:
            raise ValueError("Invalid censored bait-event record")
        name = str(r["Species"]).split()
        name = name[0].capitalize() + " " + name[1].lower()
        out.append(
            factory(
                "alos2015",
                f"row:{index + 1}",
                "bait_exposure_trial",
                "Eurasia",
                "ES:palma-bay-mpa-study",
                country="ES",
                outcomes={
                    name: {
                        "bait_ingestion_event": bool(event),
                        "latency_seconds": latency,
                        "right_censored": event == 0,
                    }
                },
                flags=[
                    "bait_latency_not_trip_cpue",
                    "ordinal_day_not_calendar_date",
                    "individual_identity_not_exported",
                ],
                context={
                    "experiment_day": r["Day"],
                    "distance_to_mpa_m": r["Distance (m)"],
                    "source_density_number": r["Density (number)"],
                    "habitat_pca1": r["PCA1"],
                    "habitat_pca2": r["PCA2"],
                    "sampling_cluster": str(r["Day"]) + ":" + str(r["Distance (m)"]),
                },
            )
        )
    return out, {
        "status": "loaded_censored_bait_trials",
        "rows": len(out),
        "species": dict(Counter(next(iter(r["outcomes"])) for r in out)),
        "events": sum(next(iter(r["outcomes"].values()))["bait_ingestion_event"] for r in out),
    }


def attach_catalogue_ids(records, path):
    """Exact matches only; keep source names and ambiguous taxa without fuzzy guesses."""
    if not path.exists():
        return {"status": "optional_species_catalogue_missing"}
    candidates = {}
    with sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True) as db:
        for species_id, name in db.execute("SELECT id, scientific_name FROM species"):
            candidates.setdefault(name, []).append(species_id)
    found, unresolved = set(), set()
    for row in records:
        taxa = {}
        for name in row["outcomes"]:
            ids = candidates.get(name, [])
            if len(ids) == 1:
                taxa[name] = {"species_id": ids[0], "status": "exact_catalogue_match"}
                found.add(name)
            else:
                taxa[name] = {
                    "species_id": None,
                    "status": "ambiguous_catalogue_name" if ids else "unresolved_source_name",
                }
                unresolved.add(name)
        if taxa:
            row["context"]["taxon_mapping"] = taxa
    return {
        "status": "exact_matching_only",
        "matched_names": len(found),
        "unresolved_names": sorted(unresolved),
        "catalogue_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
    }


def load_batch(root, factory, *, fetch=False):
    catalogue = json.loads(CATALOGUE.read_text())
    if sum(a["bytes"] for a in catalogue["assets"]) > catalogue["download_budget_bytes"]:
        raise ValueError("Expansion download budget exceeded")
    for asset in catalogue["assets"]:
        if fetch:
            fetch_asset(root, asset)
        verify((root / asset["path"]).read_bytes(), asset)
    pages = [
        (a, (root / a["path"]).read_text())
        for a in catalogue["assets"]
        if a["source"] == "fishingsib2026"
    ]
    records, report_audit = report_units(pages, factory)
    with (root / "ct-occurrences.csv").open(encoding="utf-8-sig", newline="") as stream:
        records += occurrence_units(list(csv.DictReader(stream)), factory)
    bait, bait_audit = bait_trial_units(root / "alos2015-data.xls", factory)
    records += bait
    taxonomy_audit = attach_catalogue_ids(records, root.parent / "fishtactix-species.sqlite")
    source_meta = {source["id"]: source for source in catalogue["sources"]}
    inventory = [
        {
            **asset,
            "license": source_meta[asset["source"]]["license"],
            "attribution": source_meta[asset["source"]].get("attribution"),
        }
        for asset in catalogue["assets"]
    ]
    return (
        records,
        {
            "version": catalogue["version"],
            "harvest": catalogue.get("harvest"),
            "fishingsib": report_audit,
            "alos2015": bait_audit,
            "taxonomy": taxonomy_audit,
            "archived_context": ["ua_dnipro2020", "cefas21673_metadata"],
        },
        inventory,
    )
