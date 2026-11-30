#!/usr/bin/env python3
"""Collect traceable fishing observations for offline research, never index weights.

Python 3.11+, standard library only. Full text, authors and private locations
are not persisted. See docs/BITE_RESEARCH.md for units and source limitations.
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import math
import os
import re
import sqlite3
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from datetime import UTC, date, datetime
from pathlib import Path

if __package__:
    from .audit import audit_biology
    from .batch import run_fishbase_batch
    from .bulk import TABLES, collect_bulk
    from .extractor import extract_claims
    from .knowledge import compile_reviewed, distill, write_json
    from .merge_species import build_catalog
    from .packed import run_packed
    from .pilot import generate_pilot
    from .species import (
        collect_col_base,
        collect_fishbase,
        collect_species,
        names_from_args,
        species_catalog,
    )
else:
    from audit import audit_biology
    from batch import run_fishbase_batch
    from bulk import TABLES, collect_bulk
    from extractor import extract_claims
    from knowledge import compile_reviewed, distill, write_json
    from merge_species import build_catalog
    from packed import run_packed
    from pilot import generate_pilot
    from species import (
        collect_col_base,
        collect_fishbase,
        collect_species,
        names_from_args,
        species_catalog,
    )

VERSION = 1
NOAA_BASE = "https://apps-st.fisheries.noaa.gov/st1/recreational/MRIP_Survey_Data/CSV/"
REGISTRY = json.loads(Path(__file__).with_name("sources.json").read_text())
CATEGORIES = REGISTRY["categories"]
MAX_DOWNLOAD = 100 * 1024 * 1024
MAX_UNPACKED = 512 * 1024 * 1024
FACTORS = {
    "water_temperature_c",
    "air_temperature_c",
    "pressure_pa",
    "pressure_change_pa",
    "wind_speed_m_s",
    "water_level_m",
    "flow_m3_s",
    "dissolved_oxygen_mg_l",
    "moon_illumination",
    "precipitation_mm",
    "season",
    "time_of_day",
    "spawning",
    "habitat",
    "salinity_psu",
    "water_clarity_m",
    "fishing_method",
}
CLAIM_NUMERIC_FIELDS = FACTORS - {
    "season",
    "time_of_day",
    "spawning",
    "habitat",
    "fishing_method",
} | {
    "depth_m",
    "distance_from_shore_m",
    "rain_duration_hours",
}
CLAIM_CODE_FIELDS = {
    "habitat",
    "cover",
    "wind_from",
    "pressure_state",
    "spawning",
    "fishing_method",
}


def utc_now():
    return datetime.now(UTC).isoformat()


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def canonical(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, allow_nan=False)


def number(value, *, minimum=None):
    if value is None or str(value).strip() in {"", ".", "NA", "N/A"}:
        return None
    if isinstance(value, bool):
        raise ValueError("Boolean is not a measurement")
    result = float(value)
    if not math.isfinite(result) or (minimum is not None and result < minimum):
        raise ValueError("Invalid numeric measurement")
    return result


def public_url(value):
    parsed = urllib.parse.urlsplit(value)
    if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password:
        raise ValueError("Source URL must be HTTPS without credentials")
    return value


class SafeRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        public_url(newurl)
        target = urllib.parse.urlsplit(newurl)
        if (
            target.scheme != "https"
            or target.hostname != urllib.parse.urlsplit(req.full_url).hostname
        ):
            raise ValueError("Cross-host or insecure redirect rejected")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


class Http:
    def __init__(self):
        self.opener = urllib.request.build_opener(SafeRedirect())
        self.last_request = 0.0

    def get(self, url, max_bytes=MAX_DOWNLOAD):
        public_url(url)
        for attempt in range(3):
            time.sleep(max(0, 1 - (time.monotonic() - self.last_request)))
            self.last_request = time.monotonic()
            # public_url() above rejects file/custom schemes and URL credentials.
            request = urllib.request.Request(  # noqa: S310
                url,
                headers={
                    "User-Agent": "FishTactixResearch/1.0 (+https://github.com/karabilo214/fishing)",
                    "Accept": "application/json, application/zip, text/html;q=0.8",
                },
            )
            try:
                with self.opener.open(request, timeout=30) as response:
                    data = response.read(max_bytes + 1)
                    if len(data) > max_bytes:
                        raise ValueError("Download exceeds size limit")
                    return data
            except urllib.error.HTTPError as error:
                if error.code not in {429, 500, 502, 503, 504} or attempt == 2:
                    raise ValueError(f"Source returned HTTP {error.code}") from None
                retry_after = error.headers.get("Retry-After", "")
                delay = (
                    min(30, max(1, int(retry_after)))
                    if retry_after.isdigit()
                    else 2 ** (attempt + 1)
                )
                time.sleep(delay)
            except (urllib.error.URLError, TimeoutError):
                if attempt == 2:
                    raise ValueError("Source connection failed after three attempts") from None
                time.sleep(2 ** (attempt + 1))
        raise AssertionError("Unreachable")


class Store:
    def __init__(self, path):
        path = Path(path)
        self.path = path.resolve()
        path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        fd = os.open(path, os.O_CREAT | os.O_RDWR, 0o600)
        os.close(fd)
        os.chmod(path, 0o600)
        self.db = sqlite3.connect(path, timeout=30)
        self.db.execute("PRAGMA foreign_keys=ON")
        self.db.executescript("""
            CREATE TABLE IF NOT EXISTS sources (
                id TEXT PRIMARY KEY, category TEXT NOT NULL, metadata TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS assets (
                id TEXT PRIMARY KEY, source_id TEXT NOT NULL REFERENCES sources(id),
                url TEXT NOT NULL, sha256 TEXT NOT NULL, fetched_at TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS records (
                id TEXT PRIMARY KEY, asset_id TEXT NOT NULL REFERENCES assets(id),
                kind TEXT NOT NULL, payload TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS records_kind ON records(kind);
        """)
        self.db.commit()

    def close(self):
        self.db.close()

    def replace_asset(self, source, url, data, records):
        """Validate the entire batch before commit; replace a revised source atomically."""
        category = source["category"]
        if category not in CATEGORIES:
            raise ValueError("Unknown source category")
        public_url(source["url"])
        if not re.fullmatch(r"[a-z0-9_-]{1,80}", source["id"]):
            raise ValueError("Invalid source id")
        if source.get("rights") not in {
            "public_use",
            "open_license",
            "permission",
            "consented",
            "metadata_only",
            "research_only",
        }:
            raise ValueError("Source usage rights must be documented")
        if category == "fishtactix" and (
            source.get("rights") != "consented" or source.get("research_consent") is not True
        ):
            raise ValueError("FishTactix research export requires explicit research consent")
        source = {
            key: source[key]
            for key in (
                "id",
                "category",
                "url",
                "rights",
                "rights_url",
                "research_consent",
                "attribution",
                "permission_reference",
                "license",
                "version",
                "doi",
            )
            if key in source
        }
        asset_id = digest(source["id"] + "|" + url)
        count = 0
        with self.db:
            previous = self.db.execute(
                "SELECT category,metadata FROM sources WHERE id=?", (source["id"],)
            ).fetchone()
            if previous and (
                previous[0] != category or json.loads(previous[1])["url"] != source["url"]
            ):
                raise ValueError("Source id already belongs to a different source")
            self.db.execute(
                """INSERT INTO sources VALUES (?,?,?) ON CONFLICT(id)
                DO UPDATE SET metadata=excluded.metadata""",
                (source["id"], category, canonical(source)),
            )
            self.db.execute(
                """INSERT INTO assets VALUES (?,?,?,?,?) ON CONFLICT(id)
                DO UPDATE SET sha256=excluded.sha256,fetched_at=excluded.fetched_at""",
                (
                    asset_id,
                    source["id"],
                    url,
                    hashlib.sha256(data).hexdigest(),
                    utc_now(),
                ),
            )
            self.db.execute("DELETE FROM records WHERE asset_id=?", (asset_id,))
            for kind, key, payload in records:
                payload = {
                    **payload,
                    "schema_version": VERSION,
                    "source_id": source["id"],
                    "source_category": category,
                    "collection_priority": CATEGORIES[category],
                    "review_status": "requires_review",
                }
                self.db.execute(
                    "INSERT INTO records VALUES (?,?,?,?)",
                    (
                        digest(asset_id + "|" + key),
                        asset_id,
                        kind,
                        canonical(payload),
                    ),
                )
                count += 1
        return count

    def summary(self):
        result = {"schema_version": VERSION, "counts": [], "measurement_coverage": {}}
        for category, kind, count in self.db.execute("""
            SELECT s.category,r.kind,COUNT(*) FROM records r JOIN assets a ON a.id=r.asset_id
            JOIN sources s ON s.id=a.source_id GROUP BY s.category,r.kind ORDER BY 1,2
        """):
            result["counts"].append({"category": category, "kind": kind, "records": count})
        fields = ["species_id", "effort_hours", "catch_count", "date", "region", *sorted(FACTORS)]
        coverage = dict.fromkeys(fields, 0)
        trip_ids = set()
        species_ids = set()
        regions = set()
        for (payload,) in self.db.execute("SELECT payload FROM records WHERE kind='observation'"):
            record = json.loads(payload)
            if record.get("trip_id"):
                trip_ids.add(record["trip_id"])
            if record.get("species_id"):
                species_ids.add(record["species_id"])
            if record.get("region"):
                regions.add(record["region"])
            for field in fields:
                value = record.get(field, record.get("conditions", {}).get(field))
                if value is not None:
                    coverage[field] += 1
        result["measurement_coverage"] = coverage
        result["dimensions"] = {
            "known_distinct_trips": len(trip_ids),
            "species_codes": len(species_ids),
            "regions": len(regions),
        }
        return result


def csv_rows(archive, name, required):
    with archive.open(name) as stream:
        reader = csv.DictReader(io.TextIOWrapper(stream, encoding="utf-8-sig"))
        if not required.issubset(set(reader.fieldnames or [])):
            raise ValueError(f"NOAA schema changed in {name}")
        for row in reader:
            yield {key.lower(): value.strip() for key, value in row.items() if key is not None}


def noaa_records(data, year, wave=None):
    """Keep survey design and adjusted/unadjusted catch separate; infer no weather."""
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        entries = archive.infolist()
        if len(entries) > 1000 or sum(item.file_size for item in entries) > MAX_UNPACKED:
            raise ValueError("Archive exceeds unpacked size limit")
        members = {}
        for name in archive.namelist():
            match = re.fullmatch(
                r"(trip|catch)_(\d{4})([1-6])\.csv", Path(name).name, re.IGNORECASE
            )
            if match and int(match[2]) == year and (wave is None or int(match[3]) == wave):
                key = (match[1].lower(), int(match[3]))
                if key in members:
                    raise ValueError("Duplicate NOAA archive member")
                members[key] = name
        waves = sorted({key[1] for key in members})
        if not waves:
            raise ValueError("No matching NOAA year/wave")
        for current in waves:
            if not all((kind, current) in members for kind in ("trip", "catch")):
                raise ValueError("Both NOAA trip and catch files are required")
            trips = {}
            for row in csv_rows(
                archive,
                members["trip", current],
                {"ID_CODE", "HRSF", "YEAR", "MONTH", "ST", "WAVE"},
            ):
                key = row["id_code"]
                if not key or key in trips:
                    raise ValueError("Missing or duplicate NOAA trip key")
                trips[key] = row
            catches = list(
                csv_rows(
                    archive,
                    members["catch", current],
                    {"ID_CODE", "SP_CODE", "TOT_CAT", "WP_CATCH", "STRAT_ID", "PSU_ID"},
                )
            )
            reported = {row["id_code"] for row in catches}
            catches.extend(
                {
                    "id_code": key,
                    "sp_code": "",
                    "_missing_catch_record": True,
                    # CATCH=2 means no available catch; released fish can still exist.
                    # A missing species record does not itself confirm a blank trip.
                    "tot_cat": "",
                }
                for key, trip in trips.items()
                if key not in reported
            )
            for catch in catches:
                trip = trips.get(catch["id_code"])
                if trip is None:
                    raise ValueError("NOAA catch has no matching trip")
                month = int(trip["month"])
                if month == 99:
                    continue  # Synthetic effort-only records are not observed fishing trips.
                if (
                    not 1 <= month <= 12
                    or int(trip["year"]) != year
                    or int(trip["wave"]) != current
                ):
                    raise ValueError("Invalid NOAA time partition")
                species = catch["sp_code"] or None
                hours = number(trip["hrsf"], minimum=0)
                count = number(catch["tot_cat"], minimum=0)
                flags = [
                    "marine_survey",
                    "survey_design_required",
                    "no_environmental_covariates",
                    "date_month_only",
                    "catch_may_be_adjusted",
                ]
                if hours is None or hours == 0:
                    flags.append("effort_missing_or_zero")
                if trip.get("imp_rec") == "1":
                    flags.append("imputed_interview")
                if species is None:
                    flags.append("species_unspecified")
                if catch.get("_missing_catch_record"):
                    flags.append("catch_record_missing")
                interview_date = None
                identifier = trip["id_code"]
                if re.fullmatch(r"\d{16}", identifier):
                    encoded = identifier[5:13]
                    try:
                        decoded = date(int(encoded[:4]), int(encoded[4:6]), int(encoded[6:8]))
                        if decoded.year == year and decoded.month == month:
                            interview_date = decoded.isoformat()
                        else:
                            flags.append("interview_date_partition_mismatch")
                    except ValueError:
                        flags.append("interview_date_unreadable")
                else:
                    flags.append("interview_date_unreadable")
                if interview_date:
                    flags.append("interview_date_not_verified_fishing_start_date")
                if trip.get("gear") != "1":
                    flags.append("hook_and_line_not_confirmed")
                if trip.get("celltype") != "1":
                    flags.append("trip_completion_requires_review")
                if trip.get("catch") == "3":
                    flags.append("available_catch_on_another_interview_form")
                if trip.get("sep_fish") == "2":
                    flags.append("group_catch_not_separable")
                key = f"{year}:{current}:{catch['id_code']}:{species or 'unspecified'}"
                yield (
                    "observation",
                    key,
                    {
                        "observation_id": digest("noaa_mrip|" + key),
                        "trip_id": digest(f"noaa_mrip|{year}|{current}|{catch['id_code']}"),
                        "species_id": f"noaa_sp_code:{species}" if species else None,
                        "species_label": catch.get("common") or None,
                        "region": f"US:state_fips:{trip['st']}",
                        "water_type": "marine",
                        "date": f"{year}-{month:02}",
                        "date_precision": "month",
                        "interview_date": interview_date,
                        "interview_date_meaning": "Day encoded in source interview identifier; not fishing start.",
                        "gear_code": trip.get("gear") or None,
                        "trip_completion_cell_code": trip.get("celltype") or None,
                        "available_catch_code": trip.get("catch") or None,
                        "interview_site_code": trip.get("intsite") or None,
                        "catch_allocation": {
                            "contributors_source_code": trip.get("cntrbtrs") or None,
                            "group_catch_separable_source_code": trip.get("sep_fish") or None,
                        },
                        "effort_hours": hours,
                        "effort_basis": "respondent_hours_at_intercept",
                        "expected_additional_hours": number(trip.get("add_hrs"), minimum=0),
                        "catch_count": count,
                        "catch_basis": "noaa_adjusted_A_B1_B2",
                        "unadjusted_catch": {
                            field: number(catch.get(field), minimum=0)
                            for field in ("claim_unadj", "harvest_unadj", "release_unadj")
                        },
                        "target_species_ids": [
                            f"noaa_sp_code:{trip[field]}"
                            for field in ("prim1", "prim2")
                            if trip.get(field)
                        ],
                        "target_species_labels": [
                            trip.get(field + "_common") or None
                            for field in ("prim1", "prim2")
                            if trip.get(field)
                        ],
                        "conditions": {},
                        "quality_flags": flags,
                        "survey_design": {
                            field: catch.get(field) or trip.get(field) or None
                            for field in (
                                "strat_id",
                                "psu_id",
                                "var_id",
                                "wp_catch",
                                "wp_int",
                                "alt_flag",
                                "imp_rec",
                                "mode_fx",
                                "area_x",
                                "sub_reg",
                                "wave",
                            )
                        },
                    },
                )


def collect_noaa(store, http, year):
    listing = http.get(NOAA_BASE, max_bytes=1024 * 1024).decode()
    names = re.findall(r'href="(ps_(\d{4})(?:_(\d{4}))?(_preliminary)?_csv\.zip)"', listing)
    candidates = [
        name for name, start, end, preliminary in names if int(start) <= year <= int(end or start)
    ]
    if len(candidates) != 1:
        raise ValueError("NOAA year unavailable or ambiguous in official directory")
    url = NOAA_BASE + candidates[0]
    data = http.get(url)
    source = next(item for item in REGISTRY["sources"] if item["id"] == "noaa_mrip")
    records = noaa_records(data, year)
    # Historical archives may contain several years, which are independent imports.
    partition = url + f"#year={year}"
    return store.replace_asset(source, partition, data, records)


def publication_record(item):
    doi = item.get("DOI", "").lower()
    if not doi.startswith("10."):
        raise ValueError("Crossref record lacks a DOI")
    # Retain a bibliographic locator, never abstracts, authors, affiliations or full text.
    return (
        "publication",
        doi,
        {
            "doi": doi,
            "title": (item.get("title") or [None])[0],
            "url": "https://doi.org/" + doi,
            "publication_type": item.get("type"),
            "published": item.get("published", {}).get("date-parts"),
            "license_urls": [
                public_url(entry["URL"])
                for entry in item.get("license", [])
                if entry.get("URL", "").startswith("https://")
            ],
            "raw_data_access": "unverified",
            "findings_extracted": False,
        },
    )


def collect_papers(store, http, queries, dois, limit):
    source = next(item for item in REGISTRY["sources"] if item["id"] == "crossref")
    # One DOI per asset gives deduplication across search queries and repeat runs.
    items = {}
    for doi in dois:
        url = "https://api.crossref.org/works/" + urllib.parse.quote(doi, safe="")
        item = json.loads(http.get(url, 8 * 1024 * 1024))["message"]
        items[item["DOI"].lower()] = item
    for query in queries:
        url = "https://api.crossref.org/works?" + urllib.parse.urlencode(
            {
                "query.bibliographic": query,
                "rows": limit,
                "select": "DOI,title,type,published,license",
            }
        )
        for item in json.loads(http.get(url, 8 * 1024 * 1024))["message"]["items"]:
            items[item["DOI"].lower()] = item
    for doi, item in items.items():
        record = publication_record(item)
        # Hash only the persisted, non-personal projection.
        data = canonical(record[2]).encode()
        store.replace_asset(source, "https://doi.org/" + doi, data, [record])
    return len(items)


def dataset_record(attributes):
    doi = attributes["doi"].lower()
    titles = attributes.get("titles") or []
    return (
        "dataset",
        doi,
        {
            "doi": doi,
            "title": titles[0].get("title") if titles else None,
            "url": "https://doi.org/" + doi,
            "landing_url": attributes.get("url"),
            "publication_year": attributes.get("publicationYear"),
            "resource_type": attributes.get("types", {}).get("resourceTypeGeneral"),
            "license_urls": [
                entry["rightsUri"]
                for entry in attributes.get("rightsList", [])
                if entry.get("rightsUri", "").startswith("https://")
            ],
            "raw_data_access": "unverified",
            "observations_downloaded": False,
        },
    )


def collect_datasets(store, http, queries, dois, limit, pages):
    source = next(item for item in REGISTRY["sources"] if item["id"] == "datacite")
    items = {}
    for doi in dois:
        url = "https://api.datacite.org/dois/" + urllib.parse.quote(doi, safe="")
        attributes = json.loads(http.get(url, 8 * 1024 * 1024))["data"]["attributes"]
        items[attributes["doi"].lower()] = attributes
    for query in queries:
        for page in range(1, pages + 1):
            url = "https://api.datacite.org/dois?" + urllib.parse.urlencode(
                {
                    "query": f"types.resourceTypeGeneral:Dataset AND ({query})",
                    "page[size]": limit,
                    "page[number]": page,
                }
            )
            response = json.loads(http.get(url, 8 * 1024 * 1024))
            for item in response["data"]:
                attributes = item["attributes"]
                items[attributes["doi"].lower()] = attributes
            if len(response["data"]) < limit:
                break
    for doi, attributes in items.items():
        record = dataset_record(attributes)
        store.replace_asset(
            source, "https://doi.org/" + doi, canonical(record[2]).encode(), [record]
        )
    return len(items)


def check_keys(record, allowed):
    if not isinstance(record, dict) or set(record) - allowed:
        raise ValueError("Unexpected fields: raw text and personal fields are not accepted")


def dimension_code(value):
    if value is not None and (
        not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9_.:-]{1,160}", value)
    ):
        raise ValueError("Species and region must be namespaced codes")
    return value


def validate_conditions(conditions):
    if not isinstance(conditions, dict) or set(conditions) - FACTORS:
        raise ValueError("Unknown condition factor")
    output = {}
    for key, value in conditions.items():
        if key in {"season", "time_of_day", "spawning", "habitat", "fishing_method"}:
            if value is not None and (
                not isinstance(value, str) or not re.fullmatch(r"[a-z0-9_-]{1,80}", value)
            ):
                raise ValueError("Categorical conditions must be controlled codes")
            output[key] = value
        else:
            output[key] = number(value)
            if key == "moon_illumination" and output[key] is not None and not 0 <= output[key] <= 1:
                raise ValueError("Moon illumination must be between 0 and 1")
    return output


def validate_observation(row):
    check_keys(
        row,
        {
            "observation_id",
            "trip_id",
            "species_id",
            "region",
            "water_type",
            "date",
            "date_precision",
            "effort_hours",
            "effort_basis",
            "catch_count",
            "catch_basis",
            "conditions",
            "source_locator",
        },
    )
    for field in (
        "observation_id",
        "region",
        "water_type",
        "date_precision",
        "effort_basis",
        "catch_basis",
    ):
        if not isinstance(row.get(field), str) or not row[field].strip():
            raise ValueError(f"Missing observation field: {field}")
    if row["water_type"] not in {"freshwater", "marine", "brackish", "unknown"}:
        raise ValueError("Invalid water type")
    dimension_code(row.get("species_id"))
    dimension_code(row["region"])
    if row["date_precision"] == "unknown" and row.get("date") is None:
        pass
    elif row["date_precision"] == "day":
        date.fromisoformat(row["date"])
    elif row["date_precision"] == "month":
        if not re.fullmatch(r"\d{4}-\d{2}", row["date"]):
            raise ValueError("Invalid month")
        date.fromisoformat(row["date"] + "-01")
    else:
        raise ValueError("Date precision must be day, month or unknown")
    if row["effort_basis"] not in {"angler_hours", "rod_hours", "party_hours", "unknown"}:
        raise ValueError("Effort basis must be explicit")
    if row["catch_basis"] not in {"all_caught", "retained_only", "unknown"}:
        raise ValueError("Catch basis must be explicit")
    if row.get("source_locator"):
        public_url(row["source_locator"])
    result = {
        **row,
        "observation_id": digest(row["observation_id"]),
        "conditions": validate_conditions(row.get("conditions", {})),
        "effort_hours": number(row.get("effort_hours"), minimum=0),
        "catch_count": number(row.get("catch_count"), minimum=0),
    }
    if row.get("trip_id"):
        result["trip_id"] = digest(row["trip_id"])
    result["quality_flags"] = [
        flag
        for flag, applies in (
            ("species_unspecified", not row.get("species_id")),
            ("effort_missing_or_zero", not result["effort_hours"]),
            ("catch_missing", result["catch_count"] is None),
            ("date_missing", row.get("date") is None),
            ("date_month_only", row["date_precision"] == "month"),
            ("retained_only", row["catch_basis"] == "retained_only"),
            (
                "no_environmental_covariates",
                not any(value is not None for value in result["conditions"].values()),
            ),
        )
        if applies
    ]
    return "observation", result["observation_id"], result


def validate_finding(row):
    check_keys(
        row,
        {
            "finding_id",
            "species_id",
            "region",
            "factor",
            "direction",
            "outcome",
            "sample_size",
            "sample_unit",
            "effect_estimate",
            "effect_measure",
            "conditions",
            "source_locator",
            "effect_ci_lower",
            "effect_ci_upper",
            "confidence_level",
        },
    )
    for field in ("finding_id", "species_id", "region", "effect_measure", "source_locator"):
        if not isinstance(row.get(field), str) or not row[field]:
            raise ValueError(f"Missing finding field: {field}")
    public_url(row["source_locator"])
    dimension_code(row["species_id"])
    dimension_code(row["region"])
    if row.get("factor") not in FACTORS or row.get("direction") not in {
        "positive",
        "negative",
        "null",
        "mixed",
        "unknown",
    }:
        raise ValueError("Invalid factor or direction")
    if row.get("outcome") not in {
        "catch_probability",
        "cpue",
        "feeding_activity",
        "movement",
        "physiology",
    }:
        raise ValueError("Outcome must distinguish catch from biological proxies")
    if row["effect_measure"] not in {
        "odds_ratio",
        "risk_ratio",
        "rate_ratio",
        "mean_difference",
        "correlation",
        "direction_only",
    }:
        raise ValueError("Unknown effect measure")
    if row.get("sample_unit", "unknown") not in {
        "trips",
        "fish",
        "waterbodies",
        "experiments",
        "unknown",
    }:
        raise ValueError("Unknown sample unit")
    result = {
        **row,
        "finding_id": digest(row["finding_id"]),
        "conditions": validate_conditions(row.get("conditions", {})),
        "effect_estimate": number(row.get("effect_estimate")),
        "sample_size": number(row.get("sample_size"), minimum=1),
    }
    for field in ("effect_ci_lower", "effect_ci_upper", "confidence_level"):
        result[field] = number(row.get(field))
    lower, upper = result["effect_ci_lower"], result["effect_ci_upper"]
    if (lower is None) != (upper is None) or (lower is not None and lower > upper):
        raise ValueError("Confidence interval must have ordered lower and upper bounds")
    if result["confidence_level"] is not None and not 0 < result["confidence_level"] < 1:
        raise ValueError("Confidence level must be between 0 and 1")
    if result["sample_size"] is not None and not result["sample_size"].is_integer():
        raise ValueError("Sample size must be an integer")
    return "finding", result["finding_id"], result


def validate_predicate(node, depth=0):
    """A small condition tree, not executable Python or a silently invented rule."""
    if not isinstance(node, dict) or depth > 6:
        raise ValueError("Invalid or overly deep condition tree")
    if "all" in node or "any" in node:
        key = "all" if "all" in node else "any"
        check_keys(node, {key})
        children = node[key]
        if not isinstance(children, list) or not 1 <= len(children) <= 16:
            raise ValueError("Condition groups require 1 to 16 predicates")
        return {key: [validate_predicate(child, depth + 1) for child in children]}
    check_keys(node, {"field", "operator", "value", "clock"})
    field, operator, value = node.get("field"), node.get("operator"), node.get("value")
    if field in CLAIM_NUMERIC_FIELDS:
        if operator == "between":
            if not isinstance(value, list) or len(value) != 2:
                raise ValueError("Numeric range requires two bounds")
            value = [number(bound) for bound in value]
            if any(bound is None for bound in value) or value[0] > value[1]:
                raise ValueError("Invalid numeric range")
        elif operator in {"eq", "lt", "lte", "gt", "gte", "approx"}:
            value = number(value)
            if value is None:
                raise ValueError("Numeric predicate cannot have an unknown value")
        else:
            raise ValueError("Invalid numeric operator")
    elif field in CLAIM_CODE_FIELDS:
        if operator not in {"eq", "in"}:
            raise ValueError("Invalid categorical operator")
        values = value if operator == "in" else [value]
        if (
            not isinstance(values, list)
            or not values
            or not all(
                isinstance(code, str) and re.fullmatch(r"[A-Za-z0-9_-]{1,80}", code)
                for code in values
            )
        ):
            raise ValueError("Invalid categorical predicate")
    elif field == "local_time":
        if (
            operator != "between"
            or node.get("clock") != "waterbody_local"
            or not isinstance(value, list)
            or len(value) != 2
        ):
            raise ValueError("Local time needs a waterbody-local window")
        if not all(
            isinstance(t, str) and re.fullmatch(r"(?:[01]\d|2[0-3]):[0-5]\d", t) for t in value
        ):
            raise ValueError("Invalid local time")
    elif field == "calendar_window":
        if operator != "within" or not isinstance(value, dict) or set(value) != {"start", "end"}:
            raise ValueError("Invalid calendar window")
        for endpoint in value.values():
            check_keys(endpoint, {"month", "part", "day"})
            month = endpoint.get("month")
            if type(month) is not int or not 1 <= month <= 12:
                raise ValueError("Invalid calendar month")
            if "part" in endpoint and "day" not in endpoint:
                if endpoint["part"] not in {"start", "middle", "end"}:
                    raise ValueError("Invalid approximate month part")
            elif "day" in endpoint and "part" not in endpoint:
                date(2000, month, endpoint["day"])
            else:
                raise ValueError("Use an exact day or an approximate month part")
    else:
        raise ValueError("Unknown claim factor")
    return {**node, "value": value}


def validate_claim(row):
    check_keys(
        row,
        {
            "claim_id",
            "species_id",
            "species_label",
            "region",
            "water_type",
            "when",
            "effects",
            "evidence_origin",
            "evidence_status",
            "source_locator",
            "unresolved_terms",
        },
    )
    for field in ("claim_id", "species_id", "region"):
        if not isinstance(row.get(field), str) or not row[field]:
            raise ValueError(f"Missing claim field: {field}")
    dimension_code(row["species_id"])
    dimension_code(row["region"])
    if row.get("water_type") not in {"freshwater", "marine", "brackish", "unknown"}:
        raise ValueError("Unknown claim water type")
    if row.get("evidence_origin") not in {"user_example", "source_report", "scientific_study"}:
        raise ValueError("Invalid evidence origin")
    if row.get("evidence_status") not in {"hypothesis", "reported_observation", "study_result"}:
        raise ValueError("Invalid evidence status")
    if row["evidence_origin"] == "user_example":
        if row["evidence_status"] != "hypothesis":
            raise ValueError("Illustrative examples cannot be promoted to scientific findings")
    else:
        public_url(row.get("source_locator", ""))
    terms = row.get("unresolved_terms", [])
    if not isinstance(terms, list) or not all(
        isinstance(term, str) and re.fullmatch(r"[a-z0-9_]{1,80}", term) for term in terms
    ):
        raise ValueError("Unresolved terms must be controlled codes")
    effects = row.get("effects")
    if not isinstance(effects, list) or not 1 <= len(effects) <= 16:
        raise ValueError("Claims require one or more effects")
    for effect in effects:
        check_keys(effect, {"target", "direction"})
        if effect.get("target") not in {
            "bite_activity",
            "habitat_suitability",
            "depth_m",
            "distance_from_shore_m",
        } or effect.get("direction") not in {"increase", "decrease"}:
            raise ValueError("Invalid behavioral effect")
    return (
        "claim",
        digest(row["claim_id"]),
        {
            **row,
            "claim_id": digest(row["claim_id"]),
            "when": validate_predicate(row.get("when")),
            "unresolved_terms": terms,
            "eligible_for_index": False,
            "index_delta": None,
            "effect_strength": None,
        },
    )


def import_jsonl(store, source_path, input_path, kind):
    source = json.loads(Path(source_path).read_text())
    if Path(input_path).stat().st_size > MAX_DOWNLOAD:
        raise ValueError("Input exceeds size limit; split into smaller files")
    data = Path(input_path).read_bytes()
    validator = {
        "observation": validate_observation,
        "finding": validate_finding,
        "claim": validate_claim,
    }[kind]

    def records():
        for line_number, line in enumerate(data.decode("utf-8-sig").splitlines(), 1):
            if not line.strip():
                continue
            try:
                yield validator(json.loads(line))
            except (ValueError, TypeError, KeyError) as error:
                raise ValueError(f"Invalid {kind} at line {line_number}: {error}") from None

    if source.get("rights") == "metadata_only":
        raise ValueError("Metadata-only sources cannot supply observations or findings")
    return store.replace_asset(
        source, "local:" + digest(str(Path(input_path).resolve())), data, records()
    )


def export_jsonl(store, output, kind):
    path = Path(output)
    if path.resolve() == store.path:
        raise ValueError("Export cannot overwrite the research database")
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", dir=path.parent, delete=False
    ) as stream:
        temporary = Path(stream.name)
        try:
            for record_id, payload, url, sha, fetched, source in store.db.execute(
                """
            SELECT r.id,r.payload,a.url,a.sha256,a.fetched_at,s.metadata FROM records r
            JOIN assets a ON a.id=r.asset_id JOIN sources s ON s.id=a.source_id
            WHERE r.kind=? ORDER BY r.id
            """,
                (kind,),
            ):
                record = {
                    **json.loads(payload),
                    "record_id": record_id,
                    "provenance": {
                        "asset_url": url,
                        "sha256": sha,
                        "fetched_at": fetched,
                        "source": json.loads(source),
                    },
                }
                stream.write(canonical(record) + "\n")
        except BaseException:
            temporary.unlink(missing_ok=True)
            raise
    os.replace(temporary, path)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", default="research-data/bite.sqlite")
    parser.add_argument(
        "--env-file", help="Read only explicitly supported AI settings from a local file"
    )
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("sources")
    pilot = sub.add_parser("pilot-cards")
    pilot.add_argument("--catalog", required=True)
    pilot.add_argument("--audit", required=True)
    pilot.add_argument("--output-dir", required=True)
    pilot.add_argument("--pilot-file")
    audit = sub.add_parser("audit-biology")
    audit.add_argument("--snapshot", required=True)
    audit.add_argument("--output", required=True)
    audit.add_argument("--report", required=True)
    packed = sub.add_parser("packed-fishbase")
    packed.add_argument("--catalog", required=True)
    packed.add_argument("--snapshot", required=True)
    packed.add_argument("--limit", type=int, default=1000)
    packed.add_argument("--offset", type=int, default=0)
    packed.add_argument("--batch-size", type=int, default=10)
    packed.add_argument("--max-chars", type=int, default=12000)
    packed.add_argument("--execute", action="store_true")
    packed.add_argument("--max-calls", type=int, default=1)
    packed.add_argument("--max-total-tokens", type=int, default=40000)
    packed.add_argument("--report", required=True)
    packed.add_argument("--stop-file", required=True)
    packed.add_argument("--model", default="gpt-6.2-sol")
    packed.add_argument("--cli-timeout", type=int, default=180)
    packed.add_argument("--permission-reference", required=True)
    bulk = sub.add_parser("bulk-fishbase")
    bulk.add_argument("--catalog", required=True)
    bulk.add_argument("--snapshot", required=True)
    bulk.add_argument("--table", choices=list(TABLES), action="append")
    bulk.add_argument("--permission-reference", required=True)
    bulk.add_argument("--report", required=True)
    batch = sub.add_parser("batch-fishbase-claims")
    batch.add_argument("--catalog", required=True)
    batch.add_argument("--snapshot", required=True)
    batch.add_argument("--limit", type=int, default=1000)
    batch.add_argument("--offset", type=int, default=0)
    batch.add_argument("--progress", required=True)
    batch.add_argument("--stop-file", required=True)
    batch.add_argument("--permission-reference", required=True)
    batch.add_argument("--model", default="gpt-6.2-sol")
    batch.add_argument("--cli-timeout", type=int, default=180)
    merge = sub.add_parser("merge-species")
    merge.add_argument("--fishbase-db", required=True)
    merge.add_argument("--output", required=True)
    merge.add_argument("--report")
    merge.add_argument("--permission-reference", required=True)
    species = sub.add_parser("species")
    species.add_argument("--name", action="append", default=[])
    species.add_argument("--names-file")
    species.add_argument("--offset", type=int, default=0)
    species.add_argument("--limit", type=int, default=100)
    species.add_argument("--refresh", action="store_true")
    species.add_argument("--provider", choices=["gbif", "worms", "col"], action="append")
    species.add_argument("--col-dataset", default="3LR")
    col_base = sub.add_parser("col-species")
    col_base.add_argument("--dataset", default="3LR")
    col_base.add_argument("--pages", type=int, default=100)
    col_base.add_argument("--page-size", type=int, default=1000)
    col_base.add_argument(
        "--root",
        choices=[
            "Actinopterygii",
            "Chondrichthyes",
            "Myxini",
            "Petromyzonti",
            "Dipnoi",
            "Actinistia",
        ],
        action="append",
    )
    fishbase = sub.add_parser("fishbase-species")
    fishbase.add_argument("--snapshot", required=True, help="Pinned FishBase snapshot YY.MM")
    catalog = sub.add_parser("species-catalog")
    catalog.add_argument("--output", required=True)
    names = sub.add_parser("species-names")
    names.add_argument("--output", required=True)
    noaa = sub.add_parser("noaa")
    noaa.add_argument("--year", type=int, required=True)
    papers = sub.add_parser("papers")
    papers.add_argument("--query", action="append", default=[])
    papers.add_argument("--queries-file")
    papers.add_argument("--doi", action="append", default=[])
    papers.add_argument("--limit", type=int, default=20)
    datasets = sub.add_parser("datasets")
    datasets.add_argument("--query", action="append", default=[])
    datasets.add_argument("--queries-file")
    datasets.add_argument("--doi", action="append", default=[])
    datasets.add_argument("--limit", type=int, default=25)
    datasets.add_argument("--pages", type=int, default=1)
    extract = sub.add_parser("extract")
    extract.add_argument("--source", required=True)
    content = extract.add_mutually_exclusive_group(required=True)
    content.add_argument("--url")
    content.add_argument("--input")
    extract.add_argument("--content-class")
    extract.add_argument("--content-id", action="append", default=[])
    extract.add_argument("--encoding", default="utf-8")
    extract.add_argument("--provider", choices=["codex-cli", "api"], default="codex-cli")
    extract.add_argument("--cli-timeout", type=int, default=180)
    extract.add_argument("--model")
    extract.add_argument("--api-base")
    extract.add_argument("--max-chars", type=int, default=20000)
    extract.add_argument("--max-output-tokens", type=int, default=8000)
    review = sub.add_parser("distill")
    review.add_argument("--output", required=True)
    compile_command = sub.add_parser("compile-reviewed")
    compile_command.add_argument("--reviews", required=True)
    compile_command.add_argument("--version", required=True)
    compile_command.add_argument("--output", required=True)
    for kind in ("observations", "findings", "claims"):
        command = sub.add_parser("import-" + kind)
        command.add_argument("--source", required=True)
        command.add_argument("--input", required=True)
    export = sub.add_parser("export")
    export.add_argument(
        "--kind",
        choices=[
            "observation",
            "finding",
            "publication",
            "dataset",
            "claim",
            "species",
            "biological_fact",
            "pilot_note",
        ],
        required=True,
    )
    export.add_argument("--output", required=True)
    sub.add_parser("summary")
    args = parser.parse_args(argv)
    if args.command == "sources":
        candidates = json.loads(Path(__file__).with_name("source_candidates.json").read_text())
        species_sources = json.loads(Path(__file__).with_name("species_sources.json").read_text())
        print(
            json.dumps(
                {
                    **REGISTRY,
                    "candidates": candidates,
                    "species_sources": species_sources["sources"],
                },
                ensure_ascii=False,
                indent=2,
            )
        )
        return 0
    store = None
    try:
        if args.env_file:
            allowed = {
                "CODEX_API_KEY",
                "OPENAI_API_KEY",
                "FISHTACTIX_RESEARCH_API_KEY",
                "FISHTACTIX_RESEARCH_MODEL",
                "FISHTACTIX_RESEARCH_API_BASE",
            }
            for line in Path(args.env_file).read_text().splitlines():
                if line.lstrip().startswith("#") or "=" not in line:
                    continue
                key, value = line.split("=", 1)
                key = key.strip()
                if key in allowed:
                    os.environ.setdefault(key, value.strip().strip('"').strip("'"))
            if not os.environ.get("FISHTACTIX_RESEARCH_API_KEY"):
                os.environ["FISHTACTIX_RESEARCH_API_KEY"] = os.environ.get(
                    "OPENAI_API_KEY"
                ) or os.environ.get("CODEX_API_KEY", "")
        store = Store(args.db)
        if args.command in {"papers", "datasets"}:
            if args.queries_file:
                queries = json.loads(Path(args.queries_file).read_text())
                if not isinstance(queries, list) or not all(
                    isinstance(q, str) and 0 < len(q) <= 200 for q in queries
                ):
                    raise ValueError("Queries file must be a list of short search strings")
                args.query.extend(queries)
            if not 1 <= args.limit <= 100:
                raise ValueError("Result limit must be between 1 and 100")
        if args.command == "pilot-cards":
            count = generate_pilot(store, args)
        elif args.command == "audit-biology":
            report = audit_biology(store, Http(), args)
            write_json(args.report, report, store.path)
            count = {
                key: report[key]
                for key in (
                    "records",
                    "normalization_status",
                    "candidate_kinds",
                    "candidate_status",
                    "ai_calls",
                )
            }
        elif args.command == "packed-fishbase":
            report = run_packed(store, Http(), args, validate_claim)
            count = {
                key: report[key]
                for key in (
                    "status",
                    "selected",
                    "reused",
                    "pending",
                    "planned_calls",
                    "token_usage",
                )
            }
        elif args.command == "bulk-fishbase":
            if Path(args.report).resolve() in {store.path, Path(args.catalog).resolve()}:
                raise ValueError("Bulk report must not overwrite a database")
            report = collect_bulk(store, Http(), args)
            write_json(args.report, report, store.path)
            count = report
        elif args.command == "batch-fishbase-claims":
            count = run_fishbase_batch(store, Http(), args, validate_claim)
        elif args.command == "merge-species":
            if args.report and Path(args.report).resolve() in {
                store.path,
                Path(args.fishbase_db).resolve(),
                Path(args.output).resolve(),
            }:
                raise ValueError("Species report must not overwrite a database")
            report = build_catalog(store, args.fishbase_db, args.output, args.permission_reference)
            if args.report:
                write_json(args.report, report, store.path)
            count = {
                "statistics": report["statistics"],
                "catalog_sha256": report["catalog_sha256"],
                "output": args.output,
            }
        elif args.command == "species":
            if not 0 <= args.offset <= 50000 or not 1 <= args.limit <= 1000:
                raise ValueError("Species batch requires offset 0..50000 and limit 1..1000")
            names = names_from_args(args)[args.offset : args.offset + args.limit]
            count = collect_species(
                store,
                Http(),
                names,
                list(dict.fromkeys(args.provider or ["gbif", "worms", "col"])),
                args.col_dataset,
                args.refresh,
            )
        elif args.command == "col-species":
            count = collect_col_base(
                store, Http(), args.dataset, args.pages, args.page_size, args.root
            )
        elif args.command == "fishbase-species":
            count = collect_fishbase(store, Http(), args.snapshot)
        elif args.command == "species-names":
            names = sorted(
                {
                    json.loads(row[0])["query_name"]
                    for row in store.db.execute("SELECT payload FROM records WHERE kind='species'")
                }
            )
            write_json(args.output, names, store.path)
            count = None
        elif args.command == "species-catalog":
            write_json(args.output, species_catalog(store), store.path)
            count = None
        elif args.command == "noaa":
            count = collect_noaa(store, Http(), args.year)
        elif args.command == "extract":
            count = extract_claims(store, Http(), args, validate_claim)
        elif args.command in {"distill", "compile-reviewed"}:
            report = distill(store)
            if args.command == "compile-reviewed":
                report = compile_reviewed(
                    report, json.loads(Path(args.reviews).read_text()), args.version
                )
            write_json(args.output, report, store.path)
            count = None
        elif args.command == "papers":
            dois = args.doi or (
                [
                    item["doi"]
                    for item in REGISTRY["sources"]
                    if "doi" in item and item["adapter"] == "crossref"
                ]
                if not args.query
                else []
            )
            count = collect_papers(store, Http(), args.query, dois, args.limit)
        elif args.command == "datasets":
            if not 1 <= args.pages <= 10:
                raise ValueError("Page count must be between 1 and 10")
            dois = args.doi or (
                [
                    item["doi"]
                    for item in REGISTRY["sources"]
                    if "doi" in item and item["adapter"] == "datacite"
                ]
                if not args.query
                else []
            )
            count = collect_datasets(store, Http(), args.query, dois, args.limit, args.pages)
        elif args.command.startswith("import-"):
            count = import_jsonl(
                store,
                args.source,
                args.input,
                {
                    "import-observations": "observation",
                    "import-findings": "finding",
                    "import-claims": "claim",
                }[args.command],
            )
        elif args.command == "export":
            export_jsonl(store, args.output, args.kind)
            count = None
        else:
            count = None
        print(json.dumps({"imported": count, **store.summary()}, ensure_ascii=False, indent=2))
        return 0
    except (ValueError, KeyError, sqlite3.Error, zipfile.BadZipFile, OSError) as error:
        # Do not print source rows, credentials, tokens, or downloaded bodies.
        print(
            f"Collection failed ({type(error).__name__}). No partial asset was committed.",
            file=sys.stderr,
        )
        safe_prefixes = (
            "AI ",
            "Supporting fragment",
            "Every claim",
            "Unknown claim factor",
            "Invalid extracted",
            "Invalid numeric operator",
            "Invalid categorical",
            "Missing claim field",
            "Invalid behavioral effect",
            "Invalid evidence",
            "Unexpected fields",
            "Species and region",
            "Numeric predicate",
            "Unknown condition",
            "Invalid calendar",
            "Use an exact",
            "Unresolved terms",
        )
        if type(error) is ValueError and str(error).startswith(safe_prefixes):
            print(str(error), file=sys.stderr)
        return 1
    finally:
        if store is not None:
            store.close()


if __name__ == "__main__":
    sys.exit(main())
