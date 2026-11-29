"""Source-scoped taxon snapshots; never synthesize biology or resolve conflicts with AI."""

import json
import re
import urllib.parse
from html import unescape
from pathlib import Path

RANKS = ("kingdom", "phylum", "class", "order", "family", "genus")
PROVIDERS = {
    "gbif": {"url": "https://api.gbif.org/v1", "rights_url": "https://www.gbif.org/terms"},
    "worms": {
        "url": "https://www.marinespecies.org/rest",
        "rights_url": "https://www.marinespecies.org/aphia.php?p=disclaimer",
    },
    "col": {
        "url": "https://api.checklistbank.org",
        "rights_url": "https://www.catalogueoflife.org/about/terms-of-use",
    },
}


def names_from_args(args):
    names = list(args.name)
    if args.names_file:
        path = Path(args.names_file)
        if path.stat().st_size > 2 * 1024 * 1024:
            raise ValueError("Species names file exceeds size limit")
        names.extend(json.loads(path.read_text()))
    if not names or len(names) > 50000:
        raise ValueError("Species collection requires 1..50000 scientific names")
    if not all(isinstance(n, str) and re.fullmatch(r"[A-Z][a-z-]+ [a-z-]+", n) for n in names):
        raise ValueError("Species input must contain binomial scientific names")
    return sorted(set(names))


def snapshot(provider, query, item, version=None):
    """Keep provider identities distinct, including synonym and accepted-name links."""
    if provider == "gbif":
        identifier = item.get("usageKey")
        name = item.get("canonicalName")
        status = item.get("status")
        accepted_id = item.get("acceptedUsageKey", identifier)
        accepted_name = item.get("acceptedScientificName", item.get("scientificName"))
        exact = item.get("matchType") == "EXACT" and item.get("rank") == "SPECIES"
        classification = {rank: item.get(rank) for rank in RANKS}
        environment = None
        common_names = []
    elif provider == "worms":
        identifier = item.get("AphiaID")
        name = item.get("scientificname")
        status = item.get("status")
        accepted_id = item.get("valid_AphiaID")
        accepted_name = item.get("valid_name")
        exact = name == query and item.get("rank", "").lower() == "species"
        classification = {rank: item.get(rank) for rank in RANKS}
        environment = {
            kind: None if item.get(field) is None else bool(item[field])
            for kind, field in (
                ("marine", "isMarine"),
                ("freshwater", "isFreshwater"),
                ("brackish", "isBrackish"),
            )
        }
        common_names = []
    else:
        usage = item.get("usage", {})
        nomenclature = usage.get("name", {})
        identifier = usage.get("id", item.get("id"))
        name = nomenclature.get("scientificName")
        status = usage.get("status")
        accepted_id = usage.get("acceptedId", identifier if status == "accepted" else None)
        accepted_name = name if status == "accepted" else None
        exact = name == query and nomenclature.get("rank") == "species"
        classification = {rank: None for rank in RANKS}
        for level in item.get("classification", []):
            if level.get("rank") in classification:
                classification[level["rank"]] = level.get("name")
        environment = {
            kind: True if kind in usage.get("environments", []) else None
            for kind in ("freshwater", "marine", "brackish")
        }
        common_names = [
            {"name": entry["name"], "language": entry.get("language")}
            for entry in item.get("vernacularNames", [])
            if isinstance(entry.get("name"), str)
        ]
    if not identifier or not exact or name != query:
        return None
    return {
        "taxon_id": f"{provider}:{version + ':' if version else ''}{identifier}",
        "provider": provider,
        "provider_version": version,
        "query_name": query,
        "scientific_name": name,
        "taxonomic_status": status,
        "accepted_provider_id": str(accepted_id) if accepted_id is not None else None,
        "accepted_name": accepted_name,
        "classification": classification,
        "environment": environment,
        "common_names": common_names,
        "biological_traits": [],
        "eligible_for_production": False,
        "rights_review": "required_before_release",
    }


def collect_species(store, http, names, providers, col_dataset="3LR", refresh=False):
    results = []
    for provider in providers:
        if provider not in PROVIDERS:
            raise ValueError("Unknown species provider")
        base = PROVIDERS[provider]["url"]
        version = None
        if provider == "col":
            if not re.fullmatch(r"[A-Za-z0-9_-]{1,80}", col_dataset):
                raise ValueError("Invalid Catalogue of Life dataset")
            metadata = json.loads(http.get(base + "/dataset/" + col_dataset))
            version = str(metadata["key"])
        for name in names:
            encoded = urllib.parse.quote(name, safe="")
            if provider == "gbif":
                url = base + "/species/match?strict=true&name=" + encoded
            elif provider == "worms":
                url = base + "/AphiaRecordsByName/" + encoded + "?like=false&marine_only=false"
            else:
                url = base + "/dataset/" + version + "/nameusage/search?limit=100&q=" + encoded
            previous = store.db.execute(
                "SELECT COUNT(r.id) FROM assets a LEFT JOIN records r ON r.asset_id=a.id "
                "WHERE a.source_id=? AND a.url=? GROUP BY a.id",
                ("species_" + provider, url),
            ).fetchone()
            if previous is not None and not refresh:
                results.append(
                    {"provider": provider, "name": name, "records": previous[0], "status": "cached"}
                )
                continue
            raw = http.get(url, 4 * 1024 * 1024)
            data = json.loads(raw) if raw.strip() else None
            items = (
                [data]
                if provider == "gbif"
                else ((data or []) if provider == "worms" else data.get("result", []))
            )
            if provider == "col" and data.get("total", 0) > 100:
                raise ValueError("Species search truncated; refine or inspect the source manually")
            records = []
            for item in items:
                record = snapshot(provider, name, item, version)
                if record:
                    record["source_locator"] = url
                    records.append(("species", record["taxon_id"], record))
            source = {
                "id": "species_" + provider,
                "category": "government_study" if provider == "gbif" else "scientific_publication",
                "url": base,
                "rights": "metadata_only",
                "rights_url": PROVIDERS[provider]["rights_url"],
            }
            count = store.replace_asset(source, url, raw, records)
            results.append(
                {
                    "provider": provider,
                    "name": name,
                    "records": count,
                    "status": "collected" if count else "unresolved",
                }
            )
    return results


def species_catalog(store):
    groups = {}
    for payload, url, checksum, fetched_at in store.db.execute(
        "SELECT r.payload,a.url,a.sha256,a.fetched_at FROM records r "
        "JOIN assets a ON a.id=r.asset_id WHERE r.kind='species'"
    ):
        record = json.loads(payload)
        record["provenance"] = {"asset_url": url, "sha256": checksum, "fetched_at": fetched_at}
        groups.setdefault(record["query_name"], []).append(record)
    return {
        "schema": "fishtactix.species-review/v1",
        "eligible_for_production": False,
        "sources": [
            json.loads(row[0])
            for row in store.db.execute(
                "SELECT DISTINCT s.metadata FROM sources s JOIN assets a ON a.source_id=s.id "
                "JOIN records r ON r.asset_id=a.id WHERE r.kind='species' ORDER BY s.id"
            )
        ],
        "species": [
            {
                "query_name": name,
                "source_records": sorted(records, key=lambda r: r["taxon_id"]),
                "review_status": "requires_review",
                "conflicts": [
                    field
                    for field in ("taxonomic_status", *RANKS)
                    if len(
                        {
                            str(
                                r["classification"].get(field) if field in RANKS else r.get(field)
                            ).lower()
                            for r in records
                            if (r["classification"].get(field) if field in RANKS else r.get(field))
                            not in (None, "not_verified")
                        }
                    )
                    > 1
                ],
            }
            for name, records in sorted(groups.items())
        ],
    }


def fishbase_record(row, version):
    name = str(row.get("Genus", "")) + " " + str(row.get("Species", ""))
    if not re.fullmatch(r"[A-Z][a-z-]+ [a-z-]+", name) or not row.get("SpecCode"):
        return None
    record = {
        "taxon_id": "fishbase:" + str(row["SpecCode"]),
        "provider": "fishbase",
        "provider_version": version,
        "query_name": name,
        "scientific_name": name,
        "taxonomic_status": "not_verified",
        "accepted_provider_id": None,
        "accepted_name": None,
        "classification": {rank: row.get("Genus") if rank == "genus" else None for rank in RANKS},
        "environment": {
            kind: None if row.get(field) is None else bool(row[field])
            for kind, field in (
                ("marine", "Saltwater"),
                ("freshwater", "Fresh"),
                ("brackish", "Brack"),
            )
        },
        "common_names": ([{"name": row["FBname"], "language": "en"}] if row.get("FBname") else []),
        "biological_traits": [],
        "eligible_for_production": False,
        "rights_review": "noncommercial_source_requires_permission_for_commercial_release",
        "source_locator": "https://www.fishbase.se/summary/" + str(row["SpecCode"]),
    }
    # Preserve source fields and references. Do not guess units or length measurement models.
    for field, reference in (
        ("DemersPelag", "SpeciesRefNo"),
        ("AnaCat", "MigratRef"),
        ("DepthRangeShallow", "DepthRangeRef"),
        ("DepthRangeDeep", "DepthRangeRef"),
        ("DepthRangeComShallow", "DepthComRef"),
        ("DepthRangeComDeep", "DepthComRef"),
        ("LongevityWild", "LongevityWildRef"),
        ("Length", "MaxLengthRef"),
        ("LengthFemale", "MaxLengthRef"),
        ("CommonLength", "CommonLengthRef"),
        ("Weight", "MaxWeightRef"),
        ("WeightFemale", "MaxWeightRef"),
    ):
        value = row.get(field)
        if value is not None:
            record["biological_traits"].append(
                {
                    "source_field": field,
                    "source_value": value,
                    "reference_id": row.get(reference),
                    "unit": None,
                    "normalization_status": "source_units_require_validation",
                }
            )
    record["measurement_types"] = {
        field: row.get(field) for field in ("LTypeMaxM", "LTypeMaxF", "LTypeComM", "LTypeComF")
    }
    return record


def collect_fishbase(store, http, version):
    if not re.fullmatch(r"\d{2}\.\d{2}", version):
        raise ValueError("Invalid FishBase snapshot version; use YY.MM")
    try:
        import pyarrow as pa
        import pyarrow.parquet as pq
    except ImportError:
        raise ValueError("Species FishBase import requires requirements-species.txt") from None
    url = f"https://data.source.coop/cboettig/fishbase/fb/v{version}/parquet/species.parquet"
    raw = http.get(url, 100 * 1024 * 1024)
    table = pq.read_table(pa.BufferReader(raw))
    if not {"SpecCode", "Genus", "Species", "Fresh", "Brack", "Saltwater"} <= set(
        table.column_names
    ):
        raise ValueError("Species FishBase schema has changed")
    records = []
    for row in table.to_pylist():
        record = fishbase_record(row, version)
        if record:
            records.append(("species", record["taxon_id"], record))
    source = {
        "id": "species_fishbase",
        "category": "scientific_publication",
        "url": "https://data.source.coop/cboettig/fishbase/",
        "rights": "research_only",
        "rights_url": "https://fishbaseapi.readme.io/reference/license",
    }
    return {
        "records": store.replace_asset(source, url, raw, records),
        "source_rows": table.num_rows,
        "skipped_rows": table.num_rows - len(records),
        "snapshot": version,
        "production_release": "blocked_pending_source_permission_and_review",
    }


FISH_ROOTS = ("Actinopterygii", "Chondrichthyes", "Myxini", "Petromyzonti", "Dipnoi", "Actinistia")


def collect_col_base(store, http, dataset, pages, page_size, roots=None):
    """Collect an independently licensed foundation, without any FishBase-derived seed list."""
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,80}", dataset):
        raise ValueError("Invalid Catalogue of Life dataset")
    if not 1 <= pages <= 200 or not 1 <= page_size <= 1000:
        raise ValueError("Species page bounds exceeded")
    base = PROVIDERS["col"]["url"]
    metadata_bytes = http.get(base + "/dataset/" + dataset)
    metadata = json.loads(metadata_bytes)
    license_name = str(metadata.get("license", "")).lower().replace("_", " ")
    if license_name not in {"cc by", "cc0"}:
        raise ValueError("Species foundation requires a confirmed CC BY or CC0 license")
    version = str(metadata["key"])
    source = {
        "id": "species_col_base",
        "category": "scientific_publication",
        "url": base,
        "rights": "open_license",
        "rights_url": (
            "https://creativecommons.org/licenses/by/4.0/"
            if license_name == "cc by"
            else "https://creativecommons.org/publicdomain/zero/1.0/"
        ),
    }
    store.db.execute(
        "CREATE TABLE IF NOT EXISTS species_pages ("
        "url TEXT PRIMARY KEY,total INTEGER NOT NULL,last INTEGER NOT NULL)"
    )
    store.db.commit()
    citation = unescape(re.sub(r"<[^>]+>", "", str(metadata.get("citation", ""))))
    source["attribution"] = citation[:4000]
    source["license"] = license_name
    source["version"] = metadata.get("version")
    source["doi"] = metadata.get("doi")
    store.replace_asset(source, base + "/dataset/" + version, metadata_bytes, [])
    results = []
    for root in roots or FISH_ROOTS:
        search = base + "/dataset/" + version + "/nameusage/search?limit=100&q=" + root
        matches = json.loads(http.get(search)).get("result", [])
        matches = [
            item
            for item in matches
            if item.get("usage", {}).get("name", {}).get("scientificName") == root
            and item["usage"].get("status") == "accepted"
        ]
        if len(matches) != 1:
            raise ValueError("Species root was not uniquely resolved")
        root_id = matches[0]["id"]
        imported = 0
        total = None
        for page in range(pages):
            url = (
                base
                + "/dataset/"
                + version
                + "/nameusage/search?"
                + urllib.parse.urlencode(
                    {
                        "taxonID": root_id,
                        "rank": "species",
                        "status": "accepted",
                        "sortBy": "name",
                        "limit": page_size,
                        "offset": page * page_size,
                    }
                )
            )
            previous = store.db.execute(
                "SELECT COUNT(r.id) FROM assets a LEFT JOIN records r ON r.asset_id=a.id "
                "WHERE a.source_id=? AND a.url=? GROUP BY a.id",
                (source["id"], url),
            ).fetchone()
            checkpoint = store.db.execute(
                "SELECT total,last FROM species_pages WHERE url=?", (url,)
            ).fetchone()
            if previous is not None and checkpoint is not None:
                imported += previous[0]
                total = checkpoint[0]
                if checkpoint[1]:
                    break
                continue
            raw = http.get(url, 16 * 1024 * 1024)
            data = json.loads(raw)
            total = data.get("total", 0)
            records = []
            for item in data.get("result", []):
                usage = item.get("usage", {})
                name = usage.get("name", {}).get("scientificName", "")
                if not any(level.get("id") == root_id for level in item.get("classification", [])):
                    raise ValueError("Species foundation response escaped the requested root")
                if usage.get("status") != "accepted":
                    raise ValueError("Species foundation response contains an unexpected status")
                record = snapshot("col", name, item, version)
                if record is None:
                    raise ValueError("Species foundation response is not a species")
                record.update(
                    {
                        "source_locator": url,
                        "extinct": usage.get("extinct"),
                        "dataset_license": license_name,
                        "dataset_doi": metadata.get("doi"),
                        "dataset_title": metadata.get("title"),
                        "upstream_dataset_key": item.get("sectorDatasetKey"),
                    }
                )
                records.append(("species", record["taxon_id"], record))
            imported += store.replace_asset(source, url, raw, records)
            last = bool(data.get("last") or (page + 1) * page_size >= total)
            with store.db:
                store.db.execute(
                    "INSERT INTO species_pages VALUES (?,?,?) ON CONFLICT(url) "
                    "DO UPDATE SET total=excluded.total,last=excluded.last",
                    (url, total, int(last)),
                )
            if last:
                break
        results.append(
            {
                "root": root,
                "records": imported,
                "total": total,
                "complete": total is not None and imported >= total,
                "dataset": version,
                "license": license_name,
            }
        )
    return results
