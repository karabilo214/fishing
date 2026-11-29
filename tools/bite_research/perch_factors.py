"""Prespecified exploratory screens of ice-perch time, oxygen and light proxies."""

import argparse
import json
from pathlib import Path

if __package__:
    from .empirical_factor import screen
    from .perch_ice import prepare
else:
    from empirical_factor import screen
    from perch_ice import prepare


FACTORS = {
    "time_midpoint": ("midpoint_minutes", 240),
    "oxygen_saturation": ("oxygen_saturation_fraction", 0.1),
    "secchi_depth": ("secchi_depth_m", 1),
    "snow_thickness": ("snow_thickness_m", 0.05),
    "ice_thickness": ("ice_thickness_m", 0.1),
}


def screen_subset(records):
    output = {}
    for factor, (field, scale) in FACTORS.items():
        rows = [
            {
                "cluster": r["source_lake_name"],
                "effort_seconds": r["effort_seconds"],
                "catch_count": r["catch_count"],
                "value": (
                    (r["local_start_minute"] + r["local_end_minute"]) / 2
                    if field == "midpoint_minutes"
                    else r[field]
                )
                / scale,
            }
            for r in records
        ]
        output[factor] = {"feature_unit": field, "coefficient_unit_size": scale, **screen(rows)}
    return {
        "observations": len(records),
        "lakes": len({r["source_lake_name"] for r in records}),
        "catch_count": sum(r["catch_count"] for r in records),
        "factors": output,
    }


def analyze(prepared):
    direct = [
        r
        for r in prepared["records"]
        if r["oxygen_status"] == "measured_winter_bottom"
        and r["secchi_status"] != "measured_summer_2020"
    ]
    return {
        "format": "fishtactix.perch-factor-screen/v1",
        **{k: prepared[k] for k in ("dataset_doi", "source_sha256", "license", "attribution")},
        "all_observations": screen_subset(prepared["records"]),
        "without_estimated_conditions": screen_subset(direct),
        "numerical_coefficient_bounds": [-4, 4],
        "index_delta": None,
        "eligible_for_index": False,
        "limitations": prepared["limitations"]
        + [
            "Five separate prespecified single-factor screens, not a selected multivariable causal model.",
            "Held-out lakes use pooled training intercepts; unknown lake abundance is not controlled there.",
            "Within-lake fixed effects cannot identify predictors constant within each lake.",
            "All-zero lakes are retained with zero conditional fitted rates; they do not identify slopes.",
            "Snow, ice and Secchi are proxies, not measured underwater illumination.",
            "Clock midpoint is not solar time or a resolved hourly catch curve.",
            "Angler, date and prey differences remain potential confounders.",
            "Exclusion ranges are sensitivity, not confidence intervals; no significance claims or index weights.",
        ],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.workbook.resolve() == args.output.resolve():
        raise ValueError("Output cannot overwrite source")
    result = analyze(prepare(args.workbook))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    summary = {}
    for key in ("all_observations", "without_estimated_conditions"):
        summary[key] = {
            name: {
                "within": f["within_cluster_fit"],
                "range": f["within_cluster_exclusion_range"],
                "loss": f["held_out_deviance"],
            }
            for name, f in result[key]["factors"].items()
        }
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
