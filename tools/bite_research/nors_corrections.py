"""Compare a bounded sample of raw NORS net catches with published derived metrics."""

import argparse
import json
import os
from collections import defaultdict
from pathlib import Path

if __package__:
    from .population import csv_rows, digest, download, numeric
else:
    from population import csv_rows, digest, download, numeric


SPECIES = ("Abborre", "Mört")
MANUAL = "https://www.slu.se/globalassets/ew/org/inst/aqua/externwebb/databaser/nors/manual-datainmatning-sjoprovfiske2.pdf"


def fetch_samples(directory):
    registry = json.loads(Path(__file__).with_name("nors_correction_samples.json").read_text())
    directory.mkdir(parents=True, exist_ok=True)
    for asset in registry["assets"]:
        path = directory / asset["file"]
        if path.exists() and digest(path) == asset["sha256"]:
            continue
        pending = path.with_suffix(".download")
        try:
            download(asset["url"], pending, 2 * 1024 * 1024)
            if digest(pending) != asset["sha256"]:
                raise ValueError("Raw sample version changed; source review required")
            os.replace(pending, path)
        finally:
            pending.unlink(missing_ok=True)
    (directory / "manifest.json").write_text(
        json.dumps(registry, ensure_ascii=False, indent=2) + "\n"
    )
    return {"verified_samples": len(registry["assets"])}


def raw_summary(rows, water, observed):
    selected = [
        r for r in rows if r["Vatten"] == water and r["Datum"] == observed and r["B_P"] == "B"
    ]
    if not selected:
        raise ValueError("No raw bottom-net rows for requested survey")
    nets = {}
    catches = defaultdict(dict)
    for row in selected:
        key = (row["Lokal"], row["Nätnummer"])
        geometry = (row["Nätkod"], numeric(row["Nätarea"]), row["Djupzon"])
        if key in nets and nets[key] != geometry:
            raise ValueError("Conflicting net metadata")
        nets[key] = geometry
        if key in catches[row["Art"]]:
            raise ValueError("Duplicate net/species row")
        count = numeric(row["Antal"], integer=True)
        weight = numeric(row["Vikt"])
        if count is None or weight is None:
            raise ValueError("Missing count/weight cannot become zero")
        catches[row["Art"]][key] = (count, weight)
    result = {
        "observed_bottom_nets": len(nets),
        "net_codes": sorted({v[0] for v in nets.values()}),
        "net_areas_m2": sorted({v[1] for v in nets.values()}),
        "species": {},
    }
    for species in SPECIES:
        records = catches.get(species, {})
        complete = records.keys() == nets.keys()
        total_n = sum(value[0] for value in records.values())
        total_w = sum(value[1] for value in records.values())
        result["species"][species] = {
            "explicit_net_rows": len(records),
            "observed_net_coverage_complete": complete,
            "total_caught": total_n,
            "simple_npue": total_n / len(nets) if complete else None,
            "simple_wpue_g": total_w / len(nets) if complete else None,
        }
    return result


def audit(directory, population_directory):
    manifest = json.loads((directory / "manifest.json").read_text())
    source_manifest = json.loads((population_directory / "manifest.json").read_text())
    source_file = population_directory / "se-nors.json"
    if digest(source_file) != source_manifest["assets"]["se-nors.json"]["sha256"]:
        raise ValueError("NORS source snapshot checksum mismatch")
    published = json.loads(source_file.read_text())
    samples = []
    for asset in manifest["assets"]:
        path = directory / asset["file"]
        if digest(path) != asset["sha256"]:
            raise ValueError("Raw sample checksum mismatch")
        result = raw_summary(csv_rows(path), asset["waterbody_key"], asset["observed_date"])
        for species, summary in result["species"].items():
            matching = [
                r
                for r in published
                if r["vatten"] == asset["waterbody_key"]
                and r["datum"] == asset["observed_date"].replace("-", "")
                and r["art"] == species
            ]
            if len(matching) != 1:
                raise ValueError("Published survey/species match is not unique")
            row = matching[0]
            summary["source_correction_code"] = row["korrigerat"]
            summary["published_npue"] = numeric(row["npueBo"])
            summary["published_wpue_g"] = numeric(row["wpueBo"])
            for kind, original, reported in [
                ("npue", "simple_npue", "published_npue"),
                ("wpue", "simple_wpue_g", "published_wpue_g"),
            ]:
                valid = summary[original] is not None and summary[reported] is not None
                summary[f"{kind}_matches_within_2_decimal_rounding"] = (
                    abs(summary[original] - summary[reported]) <= 0.0050001 if valid else None
                )
        samples.append({"source_asset": asset, **result})
    return {
        "manual": MANUAL,
        "manual_checked_section": "Admin / depth map, printed page 12",
        "published_source_asset": source_manifest["assets"]["se-nors.json"],
        "samples": samples,
        "limits": [
            "Observed raw net IDs are not an independent deployment-effort registry.",
            "Manual documents possible depth-zone reweighting; the exact API flag "
            "formula and weights are not provided per survey.",
            "Three selected surveys are a diagnostic sample, not validation of all corrections.",
            "Do not invert or apply a universal correction factor to population evidence.",
        ],
        "population_levels_assigned": 0,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["fetch", "audit"], nargs="?", default="audit")
    parser.add_argument(
        "--directory", type=Path, default=Path("research-data/population/correction-audit")
    )
    parser.add_argument(
        "--population-directory", type=Path, default=Path("research-data/population")
    )
    parser.add_argument(
        "--output", type=Path, default=Path("research-data/nors-raw-correction-audit.json")
    )
    args = parser.parse_args()
    if args.command == "fetch":
        print(json.dumps(fetch_samples(args.directory)))
    else:
        result = audit(args.directory, args.population_directory)
        args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
        print(
            json.dumps({"sample_surveys": len(result["samples"]), "population_levels_assigned": 0})
        )
