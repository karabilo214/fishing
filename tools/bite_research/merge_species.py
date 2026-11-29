"""Build a reproducible species catalog with source evidence and no known extinct taxa."""

import hashlib
import json
import os
import sqlite3
import tempfile
import uuid
from collections import defaultdict
from contextlib import closing
from pathlib import Path


def canonical(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, allow_nan=False)


def read_species(connection, provider):
    records = []
    for payload, url, checksum, fetched_at, metadata in connection.execute(
        "SELECT r.payload,a.url,a.sha256,a.fetched_at,s.metadata FROM records r "
        "JOIN assets a ON a.id=r.asset_id JOIN sources s ON s.id=a.source_id "
        "WHERE r.kind='species' ORDER BY r.id"
    ):
        record = json.loads(payload)
        if record.get("provider") != provider:
            continue
        record["provenance"] = {
            "asset_url": url,
            "sha256": checksum,
            "fetched_at": fetched_at,
            "source": json.loads(metadata),
        }
        records.append(record)
    return records


def merge_records(base_records, supplements, permission_reference):
    if not isinstance(permission_reference, str) or not permission_reference.strip():
        raise ValueError("Species merge requires a permission reference confirmed by the owner")
    if len(permission_reference) > 200:
        raise ValueError("Species permission reference exceeds size limit")
    if not base_records or not supplements:
        raise ValueError("Species merge requires both CoL and FishBase records")
    if any(r.get("provider") != "col" for r in base_records) or any(
        r.get("provider") != "fishbase" for r in supplements
    ):
        raise ValueError("Species merge received an unexpected provider")
    if any(
        r.get("extinct") is not None and not isinstance(r["extinct"], bool)
        for r in (*base_records, *supplements)
    ):
        raise ValueError("Species extinction evidence must be boolean or null")
    versions = {r.get("provider_version") for r in base_records}
    if len(versions) != 1 or None in versions:
        raise ValueError("Species merge requires one CoL release")
    if len({r.get("provider_version") for r in supplements}) != 1:
        raise ValueError("Species merge requires one FishBase snapshot")
    supplements = [
        {
            **record,
            "rights_review": "permission_confirmed_by_project_owner",
            "usage_authorization": {
                "status": "confirmed_by_project_owner",
                "reference": permission_reference.strip(),
            },
        }
        for record in supplements
    ]
    extinct_names = {
        r["scientific_name"] for r in (*base_records, *supplements) if r.get("extinct") is True
    }
    by_name = defaultdict(list)
    for record in supplements:
        by_name[record["scientific_name"]].append(record)
    base_names = defaultdict(list)
    for record in base_records:
        base_names[record["scientific_name"]].append(record)
    merged, unmatched, ambiguous = [], [], []
    excluded_ids = []
    matched_ids = set()
    for base in sorted(base_records, key=lambda r: r["taxon_id"]):
        name = base["scientific_name"]
        if name in extinct_names:
            excluded_ids.append(base["taxon_id"])
            continue
        if base.get("taxonomic_status", "").lower() != "accepted":
            raise ValueError("Species foundation must contain accepted taxa only")
        if len(base_names[name]) != 1:
            raise ValueError("Species foundation contains ambiguous scientific names")
        candidates = [r for r in by_name[name] if r.get("extinct") is not True]
        if len(candidates) > 1:
            ambiguous.append(
                {
                    "scientific_name": name,
                    "candidate_ids": sorted(r["taxon_id"] for r in candidates),
                }
            )
            candidates = []
        evidence = [base, *candidates]
        matched_ids.update(r["taxon_id"] for r in candidates)
        names = {}
        for record in evidence:
            for common in record.get("common_names", []):
                language = {"en": "eng", "de": "deu", "ru": "rus", "uk": "ukr"}.get(
                    common.get("language"), common.get("language")
                )
                key = (language or "", common["name"].casefold())
                item = names.setdefault(
                    key, {"name": common["name"], "language": language, "source_ids": []}
                )
                if record["taxon_id"] not in item["source_ids"]:
                    item["source_ids"].append(record["taxon_id"])
        environment, conflicts = {}, []
        for kind in ("freshwater", "marine", "brackish"):
            values = [
                {"value": r.get("environment", {}).get(kind), "source_id": r["taxon_id"]}
                for r in evidence
                if r.get("environment", {}).get(kind) is not None
            ]
            distinct = {v["value"] for v in values}
            environment[kind] = {
                "value": next(iter(distinct)) if len(distinct) == 1 else None,
                "evidence": values,
            }
            if len(distinct) > 1:
                conflicts.append("environment." + kind)
        traits = []
        for record in candidates:
            for trait in record.get("biological_traits", []):
                traits.append(
                    {
                        **trait,
                        "source_id": record["taxon_id"],
                        "measurement_types": record.get("measurement_types", {}),
                    }
                )
        provider_id = base["taxon_id"].rsplit(":", 1)[-1]
        merged.append(
            {
                "id": str(
                    uuid.uuid5(uuid.NAMESPACE_URL, "urn:fishtactix:species:col:" + provider_id)
                ),
                "scientific_name": name,
                "classification": base["classification"],
                "classification_source_id": base["taxon_id"],
                "extinct": False if base.get("extinct") is False else None,
                "extinction_status": "reported_extant"
                if base.get("extinct") is False
                else "unknown",
                "common_names": [names[key] for key in sorted(names)],
                "environment": environment,
                "biological_traits": traits,
                "source_records": evidence,
                "conflicts": conflicts,
                "review_status": "requires_review"
                if conflicts or traits
                else "source_catalog_entry",
                "eligible_for_index": False,
            }
        )
    for record in supplements:
        if record["scientific_name"] in extinct_names:
            excluded_ids.append(record["taxon_id"])
        elif record["taxon_id"] not in matched_ids:
            unmatched.append(
                {
                    "taxon_id": record["taxon_id"],
                    "scientific_name": record["scientific_name"],
                    "reason": "ambiguous_match"
                    if record["scientific_name"] in base_names
                    else "no_exact_accepted_name",
                }
            )
    stats = {
        "foundation_records": len(base_records),
        "fishbase_records": len(supplements),
        "species": len(merged),
        "enriched_species": sum(bool(r["biological_traits"]) for r in merged),
        "matched_fishbase_records": len(matched_ids),
        "excluded_extinct_foundation": len(base_records) - len(merged),
        "excluded_extinct_fishbase": len(excluded_ids) - (len(base_records) - len(merged)),
        "unmatched_fishbase_records": len(unmatched),
        "ambiguous_names": len(ambiguous),
        "species_with_conflicts": sum(bool(r["conflicts"]) for r in merged),
        "extinction_unknown": sum(r["extinct"] is None for r in merged),
    }
    return merged, {
        "schema": "fishtactix.species-merge/v1",
        "statistics": stats,
        "permission": {
            "source": "fishbase",
            "status": "confirmed_by_project_owner",
            "reference": permission_reference.strip(),
        },
        "excluded_extinct_source_ids": sorted(excluded_ids),
        "unmatched_fishbase": unmatched,
        "ambiguous_matches": ambiguous,
        "matching_policy": "exact_unique_scientific_name_in_one_accepted_col_release",
        "extinction_policy": "exclude_any_explicit_true_keep_unknown_as_unknown",
        "index_rules_activated": False,
    }


def build_catalog(store, fishbase_path, output, permission_reference):
    source = Path(fishbase_path).resolve()
    target = Path(output).resolve()
    if target in {store.path, source} or source == store.path:
        raise ValueError("Species output and input databases must be different files")
    if not source.is_file():
        raise ValueError("Species FishBase database does not exist")
    with closing(sqlite3.connect(source.as_uri() + "?mode=ro", uri=True)) as connection:
        supplements = read_species(connection, "fishbase")
    base = read_species(store.db, "col")
    merged, report = merge_records(base, supplements, permission_reference)
    target.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    fd, temporary = tempfile.mkstemp(prefix=".species-", suffix=".sqlite", dir=target.parent)
    os.close(fd)
    temporary = Path(temporary)
    try:
        with closing(sqlite3.connect(temporary)) as connection:
            connection.executescript("""
                CREATE TABLE catalog_metadata (key TEXT PRIMARY KEY,value TEXT NOT NULL);
                CREATE TABLE species (
                    id TEXT PRIMARY KEY, scientific_name TEXT NOT NULL UNIQUE,
                    extinct INTEGER CHECK(extinct IS NULL OR extinct=0),
                    payload TEXT NOT NULL CHECK(json_extract(payload,'$.extinct') IS NOT 1)
                );
            """)
            with connection:
                for record in merged:
                    connection.execute(
                        "INSERT INTO species VALUES (?,?,?,?)",
                        (
                            record["id"],
                            record["scientific_name"],
                            record["extinct"],
                            canonical(record),
                        ),
                    )
                digest = hashlib.sha256("".join(canonical(r) for r in merged).encode()).hexdigest()
                report["catalog_sha256"] = digest
                connection.execute(
                    "INSERT INTO catalog_metadata VALUES (?,?)", ("merge_report", canonical(report))
                )
        os.replace(temporary, target)
    finally:
        temporary.unlink(missing_ok=True)
    return report
