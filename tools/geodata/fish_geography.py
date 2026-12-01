"""Build country admission lists and reviewed river refinements, never local absence claims."""

import argparse
import hashlib
import json
import re
import sqlite3
from pathlib import Path

BASE_URL = "https://data.source.coop/cboettig/fishbase/fb/v26.06/parquet/"
PRESENT_STATUS = {"native", "endemic", "introduced", "reintroduced", "established"}


def sha(path):
    with Path(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def eligible(row):
    return (
        str(row.get("CurrentPresence", "")).lower() == "present"
        and str(row.get("Status", "")).lower() in PRESENT_STATUS
        and row.get("Freshwater") == 1
    )


def prepare(directory, catalog, rivers, output):
    import pyarrow.parquet as parquet

    by_id, taxa = {}, {}
    with sqlite3.connect(f"file:{catalog}?mode=ro", uri=True) as connection:
        for identity, name, extinct, payload in connection.execute("SELECT * FROM species"):
            if extinct == 1:
                continue
            row = json.loads(payload)
            for source in row.get("source_records", []):
                key = source.get("taxon_id", "")
                if source.get("provider") == "fishbase" and key.startswith("fishbase:"):
                    by_id.setdefault(int(key.split(":")[1]), set()).add(name)
                    taxa[name] = {
                        "biological_species_id": identity,
                        "family": row.get("classification", {}).get("family"),
                    }
    countries, codes = {}, {}
    for row in parquet.read_table(directory / "countref.parquet").to_pylist():
        iso = row["ISO2Alpha"]
        if isinstance(iso, str) and re.fullmatch("[A-Z]{2}", iso):
            codes[row["C_Code"]] = iso
            countries[iso] = {
                "name": row["PAESE"],
                "source_country_code": row["C_Code"],
                "source_claims_complete_freshwater": bool(row["CompleteFresh"]),
                "species": {},
            }
    rejected = 0
    for row in parquet.read_table(directory / "country.parquet").to_pylist():
        if not eligible(row) or row["C_Code"] not in codes:
            rejected += 1
            continue
        country = countries[codes[row["C_Code"]]]["species"]
        for name in by_id.get(row["SpecCode"], []):
            country[name] = {
                "country_record_id": row["autoctr"],
                "fishbase_species_id": row["SpecCode"],
                "reference": row["CountryRefNo"],
                "status": row["Status"].lower(),
            }
    countries = {
        k: {**v, "species": dict(sorted(v["species"].items()))}
        for k, v in sorted(countries.items())
        if v["species"]
    }
    reviewed = json.loads(rivers.read_text())
    refined = []
    aliases = {"Aspius aspius": "Leuciscus aspius"}
    for river in reviewed["rivers"]:
        index = reviewed["columns"].index(river["id"])
        records = {}
        for row in reviewed["rows"]:
            cell = row["cells"][index]
            if (
                "+" not in cell
                or "?" in cell
                or row.get("uncertain_identification")
                or row.get("unresolved_genus")
            ):
                continue
            reported = row["scientific_name"]
            name = aliases.get(reported, reported)
            if name not in taxa:
                raise ValueError(f"Unresolved river taxon: {reported}")
            records[name] = {
                "reported_name": reported,
                "source_cell": cell,
                "reach_scope": "lower_reaches_only"
                if cell.startswith("-/")
                else "surveyed_river_context",
            }
        refined.append(
            {**river, "source": reviewed["source"], "species": dict(sorted(records.items()))}
        )
    data = {
        "format": "geographic-fish-admission/v1",
        "policy": "inland-geography/v1",
        "scope": "country_and_named_river_context_not_selected_point_presence",
        "source": {
            "version": "26.06",
            "url": BASE_URL,
            "country_sha256": sha(directory / "country.parquet"),
            "countref_sha256": sha(directory / "countref.parquet"),
            "catalog_sha256": sha(catalog),
            "rivers_sha256": sha(rivers),
            "river_document_sha256": sha(directory / "mykolaiv-2024.pdf"),
        },
        "countries": countries,
        "rivers": refined,
        "taxa": {name: taxa[name] for name in sorted({n for r in refined for n in r["species"]})},
        "excluded_source_rows": rejected,
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n")
    return {
        "countries": len(countries),
        "country_links": sum(len(c["species"]) for c in countries.values()),
        "rivers": {r["id"]: len(r["species"]) for r in refined},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, required=True)
    parser.add_argument("--catalog", type=Path, required=True)
    parser.add_argument(
        "--rivers", type=Path, default=Path(__file__).with_name("fish_geography_rivers.json")
    )
    parser.add_argument(
        "--output", type=Path, default=Path("backend/resources/data/fish_geography.json")
    )
    args = parser.parse_args()
    print(prepare(args.directory, args.catalog, args.rivers, args.output))


if __name__ == "__main__":
    main()
