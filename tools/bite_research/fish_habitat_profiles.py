"""Source-backed admission profiles for unconfirmed inland basin candidates."""

from __future__ import annotations

import argparse
import hashlib
import json
import sqlite3
from pathlib import Path


def support(rows, field):
    values = [row[field] for row in rows if row.get(field) is not None]
    return any(bool(value) for value in values) if values else None


def sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def profile(payload, ecology):
    environment = payload.get("environment", {})
    freshwater = environment.get("freshwater", {}).get("value")
    if freshwater is not True:
        return None
    migrations = sorted(
        {
            row["source_value"].strip().lower()
            for row in payload.get("biological_traits", [])
            if row.get("source_field") == "AnaCat" and isinstance(row.get("source_value"), str)
        }
    )
    return {
        "freshwater": True,
        "marine": environment.get("marine", {}).get("value"),
        "lakes": support(ecology, "Lakes"),
        "streams": support(ecology, "Stream"),
        "migration": migrations,
        "migration_references": [
            {
                "source_id": row.get("source_id"),
                "reference": row.get("reference_id"),
                "value": row["source_value"],
            }
            for row in payload.get("biological_traits", [])
            if row.get("source_field") == "AnaCat" and isinstance(row.get("source_value"), str)
        ],
        "references": [
            {"species_id": row["SpecCode"], "habitats_reference": row.get("HabitatsRef")}
            for row in ecology
        ],
    }


def export(table: Path, catalog: Path, output: Path, checksum: str):
    import pyarrow.parquet as parquet

    digest = sha256(table)
    if digest != checksum:
        raise ValueError("Ecology table checksum mismatch")
    ecology = {}
    for row in parquet.read_table(
        table, columns=["SpecCode", "Lakes", "Stream", "HabitatsRef"]
    ).to_pylist():
        ecology.setdefault(row["SpecCode"], []).append(row)
    profiles = {}
    with sqlite3.connect(f"file:{catalog}?mode=ro", uri=True) as connection:
        for scientific, raw in connection.execute("SELECT scientific_name,payload FROM species"):
            payload = json.loads(raw)
            ids = {
                int(s["taxon_id"].split(":")[1])
                for s in payload.get("source_records", [])
                if s.get("provider") == "fishbase" and s.get("taxon_id", "").startswith("fishbase:")
            }
            rows = [row for identifier in sorted(ids) for row in ecology.get(identifier, [])]
            value = profile(payload, rows)
            if value is not None:
                profiles[scientific] = value
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(
        json.dumps(
            {
                "format": "inland-fish-habitats/v1",
                "source": {
                    "url": "https://data.source.coop/cboettig/fishbase/fb/v26.06/parquet/ecology.parquet",
                    "sha256": digest,
                    "catalog_sha256": sha256(catalog),
                    "usage_authorization": "owner-confirmed:2026-11-29",
                    "scope": "habitat_admission_not_local_presence_or_learned_weight",
                },
                "profiles": dict(sorted(profiles.items())),
            },
            ensure_ascii=False,
            separators=(",", ":"),
        )
        + "\n"
    )
    return {
        "freshwater_profiles": len(profiles),
        "lake_supported": sum(p["lakes"] is True for p in profiles.values()),
        "river_supported": sum(p["streams"] is True for p in profiles.values()),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("table", type=Path)
    parser.add_argument("catalog", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--sha256", required=True)
    args = parser.parse_args()
    print(export(args.table, args.catalog, args.output, args.sha256))


if __name__ == "__main__":
    main()
