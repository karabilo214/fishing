"""Bulk source adapters and a local evidence store for waterbody stock research."""

import argparse
import csv
import gzip
import hashlib
import json
import math
import os
import sqlite3
import tempfile
import urllib.request
from collections import Counter
from datetime import UTC, datetime
from pathlib import Path

FR_API = (
    "https://www.data.gouv.fr/api/1/datasets/"
    "donnees-relatives-aux-peuplements-piscicoles-en-cours-deau-de-france-hexagonale-et-corse/"
)
SE_API = "https://aqua.slu.se"
NAME_SOURCE = "https://artedi.nrm.se/fishbase_se/sverige/allfish.shtml.se"
SWEDISH = dict(
    zip(
        ["Sarv", "Mört", "Ruda", "Karp", "Braxen", "Abborre", "Gädda", "Gös", "Sutare", "Mal"],
        [
            "Scardinius erythrophthalmus",
            "Rutilus rutilus",
            "Carassius carassius",
            "Cyprinus carpio",
            "Abramis brama",
            "Perca fluviatilis",
            "Esox lucius",
            "Sander lucioperca",
            "Tinca tinca",
            "Silurus glanis",
        ],
        strict=True,
    )
)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def download(url, path, limit):
    if not url.startswith(
        ("https://www.data.gouv.fr/", "https://static.data.gouv.fr/", "https://aqua.slu.se/")
    ):
        raise ValueError("Unregistered source URL")
    temporary = path.with_suffix(path.suffix + ".part")
    size = 0
    try:
        with urllib.request.urlopen(url, timeout=60) as response, temporary.open("wb") as output:  # noqa: S310
            while block := response.read(1024 * 1024):
                size += len(block)
                if size > limit:
                    raise ValueError("Source exceeds download limit")
                output.write(block)
        os.replace(temporary, path)
    finally:
        temporary.unlink(missing_ok=True)
    return size


def fetch(directory, limit=64 * 1024 * 1024, refresh=False):
    directory.mkdir(parents=True, exist_ok=True)
    manifest_path = directory / "manifest.json"
    previous = json.loads(manifest_path.read_text()) if manifest_path.exists() else {"assets": {}}
    assets = {}

    def asset(name, url, provider, rights):
        path = directory / name
        old = previous["assets"].get(name)
        cached = (
            not refresh
            and old
            and old["url"] == url
            and path.exists()
            and digest(path) == old["sha256"]
        )
        if not cached:
            download(url, path, limit)
        assets[name] = {
            "url": url,
            "sha256": digest(path),
            "bytes": path.stat().st_size,
            "provider": provider,
            "rights": rights,
            "retrieved_at": old.get("retrieved_at", previous.get("fetched_at"))
            if cached
            else datetime.now(UTC).isoformat(),
        }
        # Completed assets are reusable if a later request fails.
        manifest_path.write_text(json.dumps({"assets": assets}, indent=2) + "\n")

    asset("fr-metadata.json", FR_API, "fr-aspe", "metadata")
    metadata = json.loads((directory / "fr-metadata.json").read_text())
    if metadata.get("license") != "lov2":
        raise ValueError("French source license changed; review required")
    resources = {r["title"]: r["url"] for r in metadata["resources"]}
    for name in ("stations", "operations", "indicateurs"):
        asset(name + ".csv.gz", resources[name], "fr-aspe", "Open Licence 2.0")
    for name, endpoint in {
        "se-swagger.json": "/swagger/v1/swagger.json",
        "se-nors.json": "/api/V1/nors/fangst-per-anstrangning/rapport-as-json",
        "se-nors-sites.csv": "/api/V1/nors/data-aggregerad/rapport?rapportNamn=FishTactix",
        "se-nors-metadata.csv": "/api/V1/nors/metadata/rapport?rapportNamn=FishTactix",
        "se-sers-sites.csv": "/api/V1/sers/data-aggregerad/rapport?rapportNamn=FishTactix",
    }.items():
        asset(name, SE_API + endpoint, "se-slu", "public access; reuse terms require review")
    result = {"fetched_at": datetime.now(UTC).isoformat(), "assets": assets}
    manifest_path.write_text(json.dumps(result, indent=2) + "\n")
    return result


def csv_rows(path):
    opener = gzip.open if path.suffix == ".gz" else open
    with opener(path, "rt", encoding="utf-8-sig", newline="") as stream:
        # SLU exports contain two BOMs; remove only BOMs from the first header.
        reader = csv.DictReader(stream, delimiter=";")
        reader.fieldnames = [key.lstrip("\ufeff") for key in reader.fieldnames]
        yield from reader


def numeric(value, integer=False):
    if value is None or str(value).strip() == "":
        return None
    number = float(value)
    if not math.isfinite(number) or number < 0 or (integer and not number.is_integer()):
        raise ValueError("Invalid nonnegative measurement")
    return int(number) if integer else number


def sample_date(value, fmt):
    parsed = datetime.fromisoformat(value) if fmt == "%Y-%m-%d" else datetime.strptime(value, fmt)
    return parsed.date().isoformat()


def french_taxa(row):
    fields = ["ipr_codes_taxon", "ipr_noms_latins_taxon", "ipr_effectifs_taxon"]
    if not any(row.get(key) for key in fields):
        return []
    columns = [row.get(key, "").split("/") for key in fields]
    if len({len(column) for column in columns}) != 1:
        raise ValueError("Misaligned IPR taxa/count arrays")
    if len(set(columns[0])) != len(columns[0]):
        raise ValueError("Duplicate IPR taxon codes")
    result = []
    for code, name, value in zip(*columns, strict=True):
        count = numeric(value, integer=True)
        if not code or not name or count is None:
            raise ValueError("Missing IPR taxon/count")
        result.append((code, name, count))
    return result


def create_schema(db):
    db.executescript("""
        PRAGMA foreign_keys=ON;
        CREATE TABLE sources(id TEXT PRIMARY KEY,payload TEXT NOT NULL);
        CREATE TABLE locations(id TEXT PRIMARY KEY,provider TEXT NOT NULL,
            waterbody_key TEXT NOT NULL,name TEXT,scope TEXT NOT NULL,payload TEXT NOT NULL);
        CREATE TABLE contexts(id TEXT PRIMARY KEY,payload TEXT NOT NULL);
        CREATE TABLE evidence(id TEXT PRIMARY KEY,source_id TEXT NOT NULL REFERENCES sources(id),
            source_row INTEGER NOT NULL,location_id TEXT NOT NULL REFERENCES locations(id),
            source_taxon TEXT NOT NULL,species_id TEXT NOT NULL,scientific_name TEXT NOT NULL,
            observed_date TEXT NOT NULL,metrics TEXT NOT NULL,
            context_id TEXT NOT NULL REFERENCES contexts(id),
            population_level INTEGER CHECK(population_level BETWEEN 1 AND 5),
            review_status TEXT NOT NULL DEFAULT 'requires_review');
        CREATE INDEX evidence_lookup ON evidence(location_id,species_id,observed_date);
        CREATE VIEW latest_evidence AS SELECT * FROM (
            SELECT evidence.*,contexts.payload AS context,RANK() OVER(PARTITION BY location_id,species_id
                ORDER BY observed_date DESC) AS date_rank FROM evidence
                JOIN contexts ON contexts.id=evidence.context_id
        ) WHERE date_rank=1;
        CREATE TABLE metadata(key TEXT PRIMARY KEY,payload TEXT NOT NULL);
    """)


def location(db, provider, key, waterbody, name, scope, payload):
    if not key:
        raise ValueError("Missing source location ID")
    identifier = provider + ":" + key
    values = (identifier, provider, waterbody, name, scope, json.dumps(payload, ensure_ascii=False))
    old = db.execute("SELECT * FROM locations WHERE id=?", (identifier,)).fetchone()
    if old and tuple(old) != values:
        raise ValueError("Conflicting source location metadata")
    db.execute("INSERT OR IGNORE INTO locations VALUES(?,?,?,?,?,?)", values)
    return identifier


def evidence(db, source, row, loc, taxon, scientific, species, observed, metrics, context):
    identifier = hashlib.sha256(f"{source}:{row}:{taxon}".encode()).hexdigest()
    context_payload = json.dumps(context, ensure_ascii=False, sort_keys=True)
    context_id = hashlib.sha256(context_payload.encode()).hexdigest()
    db.execute("INSERT OR IGNORE INTO contexts VALUES(?,?)", (context_id, context_payload))
    db.execute(
        "INSERT INTO evidence(id,source_id,source_row,location_id,source_taxon,"
        "species_id,scientific_name,observed_date,metrics,context_id) VALUES(?,?,?,?,?,?,?,?,?,?)",
        (
            identifier,
            source,
            row,
            loc,
            taxon,
            species,
            scientific,
            observed,
            json.dumps(metrics, ensure_ascii=False),
            context_id,
        ),
    )


def build(directory, output, catalog):
    manifest = json.loads((directory / "manifest.json").read_text())
    for name, asset in manifest["assets"].items():
        if digest(directory / name) != asset["sha256"]:
            raise ValueError(f"Source checksum mismatch: {name}")
    required = {"stations.csv.gz", "indicateurs.csv.gz", "se-nors.json"}
    if not required <= manifest["assets"].keys():
        raise ValueError("Required source archives are missing from manifest")
    with sqlite3.connect(f"file:{catalog.resolve()}?mode=ro", uri=True) as taxa_db:
        taxa = dict(
            taxa_db.execute("SELECT scientific_name,id FROM species WHERE extinct IS NOT 1")
        )
    if not set(SWEDISH.values()) <= taxa.keys():
        raise ValueError("Pilot species missing from catalog")
    output.parent.mkdir(parents=True, exist_ok=True)
    handle, temporary = tempfile.mkstemp(prefix="population-", suffix=".sqlite", dir=output.parent)
    os.close(handle)
    report = Counter()
    try:
        with sqlite3.connect(temporary) as db:
            create_schema(db)
            for name, asset in manifest["assets"].items():
                db.execute("INSERT INTO sources VALUES(?,?)", (name, json.dumps(asset)))
            import_fr(directory, db, taxa, report)
            import_se(directory, db, taxa, report)
            if not report["fr_pilot_evidence"] or not report["se_pilot_evidence"]:
                raise ValueError("A national adapter produced no pilot evidence; review required")
            result = dict(report)
            result["evidence_rows"] = db.execute("SELECT COUNT(*) FROM evidence").fetchone()[0]
            result["locations"] = db.execute("SELECT COUNT(*) FROM locations").fetchone()[0]
            result["species"] = db.execute(
                "SELECT COUNT(DISTINCT species_id) FROM evidence"
            ).fetchone()[0]
            result["latest_date_rows"] = db.execute(
                "SELECT COUNT(*) FROM latest_evidence"
            ).fetchone()[0]
            result["population_levels_assigned"] = 0
            result["scope"] = (
                "10 pilot species; source station/section scope, not whole-river stocks"
            )
            result["name_mapping_source"] = NAME_SOURCE
            db.execute("INSERT INTO metadata VALUES('report',?)", (json.dumps(result),))
        os.replace(temporary, output)
        return result
    finally:
        Path(temporary).unlink(missing_ok=True)


def import_fr(directory, db, taxa, report):
    sites = {}
    for row in csv_rows(directory / "stations.csv.gz"):
        key = row["code_point_prelevement_aspe"]
        value = {
            key: row.get(key)
            for key in (
                "code_station",
                "code_masse_eau",
                "code_entite_hydrographique",
                "libelle_entite_hydrographique",
            )
        }
        if key in sites and sites[key] != value:
            raise ValueError("Ambiguous French sampling point")
        sites[key] = value
    for index, row in enumerate(csv_rows(directory / "indicateurs.csv.gz"), 2):
        report["fr_indicator_rows"] += 1
        try:
            observations = french_taxa(row)
            observed = sample_date(row["date_operation"], "%Y-%m-%d")
        except ValueError:
            report["fr_blocked_rows"] += 1
            continue
        chosen = [
            (code, name, count) for code, name, count in observations if name in SWEDISH.values()
        ]
        if not chosen:
            continue
        point = row["code_point_prelevement_aspe"]
        if not point or point not in sites:
            report["fr_missing_station_rows"] += 1
            continue
        loc = location(
            db,
            "fr-aspe",
            point,
            sites[point].get("code_entite_hydrographique") or point,
            sites[point].get("libelle_entite_hydrographique"),
            "sampling_section",
            sites[point],
        )
        context = {
            key: row.get(key)
            for key in (
                "code_operation",
                "protocole_peche",
                "code_qualification_operation",
                "ipr_version",
                "ipr_surface_prospectee",
            )
        }
        context["source_local_datetime"] = row["date_operation"]
        context["limitations"] = (
            "IPR input sample counts; no population census or density conversion"
        )
        for code, name, count in chosen:
            evidence(
                db,
                "indicateurs.csv.gz",
                index,
                loc,
                code,
                name,
                taxa[name],
                observed,
                {"count_in_ipr_input": count},
                context,
            )
            report["fr_pilot_evidence"] += 1
            report["fr_explicit_sample_zeros"] += count == 0


def import_se(directory, db, taxa, report):
    for index, row in enumerate(json.loads((directory / "se-nors.json").read_text()), 1):
        report["se_nors_rows"] += 1
        name = SWEDISH.get(row["art"])
        if not name:
            report["se_outside_pilot_rows"] += 1
            continue
        try:
            observed = sample_date(row["datum"], "%Y%m%d")
            metrics = {
                key: numeric(row.get(key)) for key in ("npueBo", "wpueBo", "npuePe", "wpuePe")
            }
            if row["stationsId"] is None or not row["vatten"]:
                raise ValueError("Missing NORS identity")
        except ValueError:
            report["se_blocked_rows"] += 1
            continue
        # The source water key contains an identifier and name; never merge by name alone.
        key = str(row["stationsId"]) + ":" + row["vatten"]
        loc = location(
            db,
            "se-nors",
            key,
            row["vatten"],
            row["vatten"],
            "survey_location",
            {"stations_id": row["stationsId"]},
        )
        evidence(
            db,
            "se-nors.json",
            index,
            loc,
            row["art"],
            name,
            taxa[name],
            observed,
            metrics,
            {
                "locality_source_label": row["lokal"],
                "corrected_source_code": row.get("korrigerat"),
                "name_mapping_source": NAME_SOURCE,
                "unit_status": "native NPUE/WPUE fields; method/units require review",
                "limitations": "Bo/Pe kept separate; total-community metrics excluded",
            },
        )
        report["se_pilot_evidence"] += 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["fetch", "build"])
    parser.add_argument("--directory", type=Path, default=Path("research-data/population"))
    parser.add_argument("--output", type=Path, default=Path("research-data/population.sqlite"))
    parser.add_argument(
        "--catalog", type=Path, default=Path("research-data/fishtactix-species.sqlite")
    )
    parser.add_argument("--refresh", action="store_true", help="Fetch fresh source snapshots")
    args = parser.parse_args()
    result = (
        fetch(args.directory, refresh=args.refresh)
        if args.command == "fetch"
        else build(args.directory, args.output, args.catalog)
    )
    print(json.dumps(result, ensure_ascii=False, indent=2))
