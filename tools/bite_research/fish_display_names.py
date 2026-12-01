"""Build display-only fish names from FishBase COMNAMES; model weights are untouched."""

from __future__ import annotations

import argparse
import hashlib
import html
import json
import re
import sqlite3
from pathlib import Path

LANGUAGES = {"Russian": "ru", "Ukrainian": "uk", "English": "en", "German": "de"}
SOURCE_URL = "https://data.source.coop/cboettig/fishbase/fb/v26.06/parquet/comnames.parquet"


def candidate(row):
    language = LANGUAGES.get(row.get("Language"))
    if language is None or row.get("Misspelling") or row.get("TradeName"):
        return None
    if row.get("Size") not in {None, "", "juveniles and adults"}:
        return None
    if row.get("Sex") not in {None, "", "females and males"}:
        return None
    name = html.unescape(row.get("UnicodeText") or row.get("ComName") or "").strip()
    if not name:
        return None
    if language in {"ru", "uk"} and (
        not re.search(r"[А-Яа-яЁёІіЇїЄєҐґ]", name) or re.search(r"[A-Za-z]", name)
    ):
        return None
    name = name[0].upper() + name[1:]
    rank = row.get("Rank") if row.get("Rank") is not None else 999
    priority = (rank, row.get("NameType") != "FAO", not row.get("PreferredName"), name)
    return language, name, priority


def _catalog_sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def export(table: Path, catalog: Path, output: Path, expected_sha256: str):
    import pyarrow.parquet as parquet

    digest = hashlib.sha256(table.read_bytes()).hexdigest()
    if digest != expected_sha256:
        raise ValueError("Common-name table checksum mismatch")
    by_id = {}
    with sqlite3.connect(f"file:{catalog}?mode=ro", uri=True) as connection:
        for scientific, payload in connection.execute(
            "SELECT scientific_name, payload FROM species"
        ):
            for source in json.loads(payload).get("source_records", []):
                key = source.get("taxon_id", "")
                if source.get("provider") == "fishbase" and key.startswith("fishbase:"):
                    by_id.setdefault(int(key.split(":")[1]), set()).add(scientific)
    columns = [
        "SpecCode",
        "autoctr",
        "Language",
        "UnicodeText",
        "ComName",
        "Rank",
        "NameType",
        "Misspelling",
        "TradeName",
        "PreferredName",
        "Size",
        "Sex",
        "ComNamesRefNo",
    ]
    chosen = {}
    for batch in parquet.ParquetFile(table).iter_batches(columns=columns):
        for row in batch.to_pylist():
            value = candidate(row)
            if value is None:
                continue
            language, name, priority = value
            for scientific in by_id.get(row["SpecCode"], []):
                key = scientific, language
                if key not in chosen or priority < chosen[key][0]:
                    chosen[key] = priority, name, row
    names = {}
    provenance = {}
    for (scientific, language), (_, name, row) in sorted(chosen.items()):
        names.setdefault(scientific, {})[language] = name
        provenance.setdefault(scientific, {})[language] = {
            "species_id": row["SpecCode"],
            "common_name_id": row["autoctr"],
            "reference": row["ComNamesRefNo"],
        }
    result = {
        "format": "fish-display-names/v1",
        "source": {
            "url": SOURCE_URL,
            "version": "26.06",
            "catalog_sha256": _catalog_sha256(catalog),
            "sha256": digest,
            "usage_authorization": "owner-confirmed:2026-11-29",
            "scope": "vernacular_names_only_no_model_coefficients",
        },
        "names": names,
        "provenance": provenance,
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")) + "\n")
    return {language: sum(language in n for n in names.values()) for language in LANGUAGES.values()}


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
