"""Paired counterfactual forcing-age diagnostic; never an operational forecast test."""

import argparse
import json
import statistics
from collections import Counter
from datetime import date
from pathlib import Path

from .collect import fetch
from .holdout import digest
from .model import Parameters
from .operational import predict
from .sources import POWER, power_forcings, syke_observations

ROOT = Path(__file__).resolve().parents[3]


def sites(cohort: dict, seed: dict, window: list[str]) -> list[dict]:
    selected = seed["stations"]
    if cohort["selection"] == "original_test_lakes":
        selected = sorted(selected, key=lambda site: (site["lat"], site["lake"]))[1::2]
    result = []
    for site in selected:
        if cohort["source"] == "syke":
            water = syke_observations(site["water"], site["station"])
            years = [cohort["year"]]
            group = str(site["lake"])
        elif cohort["source"] == "ukceh":
            water = dict(site["water"]["1"])
            for day, value in site["water"].get("documented_buoy", {}).items():
                if day in water:
                    raise ValueError("Duplicate UKCEH primary protocol day")
                water[day] = value
            years = list(range(2014, 2019))
            group = site["lake_group"]
        else:
            raise ValueError("Unsupported observation source")
        result.append(
            {
                "id": str(site["lake"]),
                "name": site["name"],
                "lake_group": group,
                "lat": site["lat"],
                "lon": site["lon"],
                "years": years,
                "water": {
                    day: value
                    for day, value in water.items()
                    if date.fromisoformat(day).year in years and window[0] <= day[5:] <= window[1]
                },
            }
        )
    return result


def collect(plan: dict, output: Path) -> dict:
    profile = ROOT / "backend/resources/data/water_temperature.json"
    if (
        digest(profile) != plan["profile_sha256"]
        or json.loads(profile.read_bytes()) != plan["profile"]
    ):
        raise ValueError("Frozen profile differs")
    seeds = []
    for cohort in plan["cohorts"]:
        path = ROOT / cohort["path"]
        if digest(path) != cohort["sha256"]:
            raise ValueError("Pinned observation pilot differs")
        seeds.append(json.loads(path.read_bytes()))
    output.mkdir(parents=True, exist_ok=True)
    protocol = output / "protocol.json"
    encoded = json.dumps(plan, indent=2) + "\n"
    if protocol.exists() and protocol.read_text() != encoded:
        raise ValueError("Existing sensitivity protocol differs")
    protocol.write_text(encoded)
    cache = output / "sources"
    cache.mkdir(exist_ok=True)
    cohorts = []
    for cohort, seed in zip(plan["cohorts"], seeds, strict=True):
        selected = sites(cohort, seed, plan["window"])
        for index, site in enumerate(selected):
            print(f"{cohort['id']} {index + 1}/{len(selected)}: {site['name']}", flush=True)
            site["weather"] = fetch(
                cache,
                POWER,
                {
                    "parameters": "T2M,T2M_MIN,T2M_MAX,RH2M,WS10M,PS",
                    "community": "RE",
                    "latitude": round(site["lat"], 4),
                    "longitude": round(site["lon"], 4),
                    "start": f"{min(site['years'])}0516",
                    "end": f"{max(site['years'])}0929",
                    "format": "JSON",
                    "time-standard": "UTC",
                },
            )
        cohorts.append({"id": cohort["id"], "sites": selected})
    pilot = {
        "schema": "surface-temperature-forcing-sensitivity-pilot/v1",
        "protocol_sha256": digest(protocol),
        "cohorts": cohorts,
    }
    (output / "pilot.json").write_text(
        json.dumps(pilot, ensure_ascii=False, indent=2, allow_nan=False) + "\n"
    )
    return pilot


def paired_metrics(pairs: list[dict], radius: float) -> dict:
    if not pairs:
        return {
            "paired_days": 0,
            "model_mae_k": None,
            "air_memory_mae_k": None,
            "model_mae_change_k": None,
            "interval_coverage": None,
        }
    errors = {delay: [pair["errors"][delay] for pair in pairs] for delay in ("7", "0")}
    return {
        "paired_days": len(pairs),
        "model_mae_k": {
            delay: statistics.mean(abs(error) for error in values)
            for delay, values in errors.items()
        },
        "air_memory_mae_k": {
            delay: statistics.mean(abs(pair["baseline_errors"][delay]) for pair in pairs)
            for delay in errors
        },
        "model_mae_change_k": statistics.mean(
            abs(pair["errors"]["0"]) - abs(pair["errors"]["7"]) for pair in pairs
        ),
        "interval_coverage": {
            delay: statistics.mean(abs(error) <= radius for error in values)
            for delay, values in errors.items()
        },
    }


def evaluate(pilot: dict, plan: dict) -> dict:
    if plan["delays_days"] != [7, 0]:
        raise ValueError("Only the fixed 7/0-day diagnostic is supported")
    profile = plan["profile"]
    parameters = Parameters(**profile["parameters"])
    validation = profile["validation"]
    radius = validation["empirical_radius_k"]
    cohorts = []
    if [cohort["id"] for cohort in pilot["cohorts"]] != [
        cohort["id"] for cohort in plan["cohorts"]
    ]:
        raise ValueError("Cohort selection differs from protocol")
    for cohort in pilot["cohorts"]:
        pairs, audits = [], []
        for site in cohort["sites"]:
            weather = power_forcings(site["weather"], estimate_radiation=True)
            site_pairs = []
            failures = {"7": Counter(), "0": Counter()}
            valid = {"7": 0, "0": 0}
            for day, observed in sorted(site["water"].items()):
                target = date.fromisoformat(day)
                if (
                    target.year not in site["years"]
                    or not plan["window"][0] <= day[5:] <= plan["window"][1]
                ):
                    raise ValueError("Observation outside fixed diagnostic window")
                errors, baseline_errors = {}, {}
                for delay in (7, 0):
                    key = str(delay)
                    prediction = predict(weather, target, parameters, delay_days=delay)
                    reason = prediction["reason"]
                    if reason is None:
                        value = (
                            validation["energy_branch_weight"] * prediction["temperature_k"]
                            + (1 - validation["energy_branch_weight"]) * prediction["air_state_k"]
                            + profile["bias_correction_k"]
                        )
                        if not 273.15 <= value <= 313.15:
                            reason = "outside_open_water_domain"
                    if reason:
                        failures[key][reason] += 1
                        continue
                    valid[key] += 1
                    errors[key] = value - observed
                    baseline_errors[key] = (
                        prediction["air_state_k"]
                        + validation["baseline_air_memory_bias_k"]
                        - observed
                    )
                if len(errors) == 2:
                    site_pairs.append(
                        {"day": day, "errors": errors, "baseline_errors": baseline_errors}
                    )
            pairs.extend(site_pairs)
            audits.append(
                {
                    "id": site["id"],
                    "name": site["name"],
                    "lake_group": site["lake_group"],
                    "eligible_days": len(site["water"]),
                    "valid_days": valid,
                    "failures": {delay: dict(reasons) for delay, reasons in failures.items()},
                    **paired_metrics(site_pairs, radius),
                }
            )
        cohorts.append(
            {
                "id": cohort["id"],
                "sites": audits,
                "eligible_days": sum(site["eligible_days"] for site in audits),
                "selected_sites": len(audits),
                "selected_lake_groups": len({site["lake_group"] for site in audits}),
                **paired_metrics(pairs, radius),
            }
        )
    return {
        "schema": "surface-temperature-forcing-sensitivity-report/v1",
        "profile_sha256": plan["profile_sha256"],
        "parameters_refitted": False,
        "operational_accuracy_validated": False,
        "scope": plan["scope"],
        "limitations": plan["limitations"],
        "empirical_radius_k": radius,
        "cohorts": cohorts,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument(
        "--protocol",
        type=Path,
        default=Path(__file__).with_name("forcing_sensitivity_protocol.json"),
    )
    args = parser.parse_args()
    plan = json.loads(args.protocol.read_bytes())
    if plan["delays_days"] != [7, 0]:
        raise ValueError("Only the fixed 7/0-day diagnostic is supported")
    pilot = collect(plan, args.output)
    report = evaluate(pilot, plan)
    report["protocol_sha256"] = digest(args.output / "protocol.json")
    report["input_sha256"] = digest(args.output / "pilot.json")
    (args.output / "report.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False) + "\n"
    )
    print(
        json.dumps(
            [
                {key: value for key, value in cohort.items() if key != "sites"}
                for cohort in report["cohorts"]
            ],
            indent=2,
        )
    )
