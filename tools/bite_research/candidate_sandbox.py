"""Research-only candidate conditions and explicit gain sensitivity; no index activation."""

import argparse
import hashlib
import json
import math
import re
from pathlib import Path

if __package__:
    from .evidence_registry import validate
else:
    from evidence_registry import validate


PIKE = "43f63685-68c0-5df2-9a77-e56d42d82765"
PERCH = "c6a7af30-b042-55a1-9e26-ab81a244a4a2"


def metric(entry, artifact, selector):
    for item in entry["evidence"]:
        if item["artifact"] == artifact and item["selector"] == selector:
            return item["value"]
    raise ValueError("Required reviewed metric not found")


def conditions(species, country, method, context):
    return [
        {"field": key, "operator": "eq", "value": value}
        for key, value in {
            "species_id": species,
            "country": country,
            "method": method,
            "evidence_context": context,
            "water_type": "freshwater_lake",
        }.items()
    ]


def build_pack(registry, checksum):
    validate(registry)
    if not re.fullmatch(r"[0-9a-f]{64}", checksum):
        raise ValueError("Registry checksum must be SHA-256")
    entries = {e["id"]: e for e in registry["entries"]}
    ids = ("pike-density-fi", "perch-ice-time_midpoint", "perch-autumn-food")
    if any(entries[k]["disposition"] != "contextual_candidate" for k in ids):
        raise ValueError("Only contextual candidates can enter the sandbox")
    density = metric(entries[ids[0]], "pike-baseline.json", ["models", 0, "full_fit"])
    clock = metric(
        entries[ids[1]],
        "perch-factor-screen.json",
        ["all_observations", "factors", "time_midpoint", "within_cluster_fit"],
    )
    if not (density["density_exponent"] > 0 and clock["coefficient"] < 0):
        raise ValueError("Reviewed candidate directions changed")
    density_ranges = [
        metric(
            entries[ids[0]],
            "pike-baseline.json",
            ["models", i, "leave_one_lake_out_exponent_range"],
        )
        for i in (0, 1)
    ]
    clock_ranges = [
        metric(
            entries[ids[1]],
            "perch-factor-screen.json",
            [subset, "factors", "time_midpoint", "within_cluster_exclusion_range"],
        )
        for subset in ("all_observations", "without_estimated_conditions")
    ]
    lo, hi = density["training_density_range_per_m2"]
    rules = [
        {
            "id": ids[0],
            "conditions": conditions(PIKE, "FI", "survey_angling", "fi-pike-density-study")
            + [{"field": "calendar_month", "operator": "in", "value": [6, 8, 9]}],
            "signal": {
                "mode": "log_ratio",
                "field": "density_per_m2",
                "range": [lo, hi],
                "reference": density["reference_density_per_m2"],
                "coefficient": density["density_exponent"],
                "coefficient_sensitivity_range": [
                    min(r[0] for r in density_ranges),
                    max(r[1] for r in density_ranges),
                ],
                "unit": "log_expected_catch_relative_to_training_reference",
            },
            "limitations": [
                "Measured study density is required; five population levels are not density.",
                "Source context confirmation does not establish general geographic transfer.",
            ],
        },
        {
            "id": ids[1],
            "conditions": conditions(PERCH, "FI", "ice_angling", "fi-perch-ice-april-2021")
            + [{"field": "calendar_month", "operator": "eq", "value": 4}],
            "signal": {
                "mode": "linear",
                "field": "midpoint_local_minute",
                "range": [540, 990],
                "reference": clock["reference_value"] * 240,
                "coefficient": clock["coefficient"] / 240,
                "coefficient_sensitivity_range": [
                    min(r[0] for r in clock_ranges) / 240,
                    max(r[1] for r in clock_ranges) / 240,
                ],
                "unit": "log_expected_catch_relative_to_training_reference",
            },
            "limitations": [
                "Clock midpoint is not solar time or a resolved hourly curve.",
                "Within-lake association did not improve held-out lake predictions.",
            ],
        },
        {
            "id": ids[2],
            "conditions": conditions(PERCH, "DE", "angling", "heermann2013-study-setting")
            + [
                {"field": "season", "operator": "eq", "value": "autumn"},
                {"field": "food_limitation_confirmed", "operator": "eq", "value": True},
            ],
            "signal": {"mode": "direction_only", "direction": "increase", "unit": "direction_only"},
            "limitations": [
                "Magnitude is not established by the reviewed abstract.",
                "Autumn alone does not confirm local food limitation.",
            ],
        },
    ]
    return {
        "format": "fishtactix.candidate-sandbox/v1",
        "version": "0.1.0",
        "registry_sha256": checksum,
        "registry_version": registry["version"],
        "eligible_for_index": False,
        "index": None,
        "rules": rules,
        "signal_cap": 1,
        "gain_status": "explicit_sensitivity_assumption_not_empirical_index_weight",
        "limitations": [
            "Training reference is a mathematical centering point, not biologically neutral conditions.",
            "Context labels are explicit research scenario assertions, not automatically inferred facts.",
            "The pack does not implement a complete bite index or a probability of capture.",
            "Signals from different protocols or species are not pooled or ranked together.",
            "Coefficient perturbations retain the full-fit reference; envelopes are not confidence intervals or joint refit predictions.",
        ],
    }


def number(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        raise ValueError("Expected finite number")
    return value


def match_conditions(conditions, facts):
    if not conditions:
        raise ValueError("Rule conditions cannot be empty")
    missing = []
    mismatches = []
    for condition in conditions:
        field = condition["field"]
        if not isinstance(field, str) or not re.fullmatch(r"[a-z][a-z0-9_]*", field):
            raise ValueError("Invalid fact field")
        operator, expected = condition["operator"], condition["value"]
        values = [expected] if operator == "eq" else expected
        if operator not in ("eq", "in", "between") or not isinstance(values, list) or not values:
            raise ValueError("Invalid condition values")
        if any(
            type(v) not in (str, int, float, bool) or isinstance(v, float) and not math.isfinite(v)
            for v in values
        ):
            raise ValueError("Condition values must be finite scalars")
        if operator == "between":
            if len(values) != 2 or number(values[0]) > number(values[1]):
                raise ValueError("Invalid fact bounds")
        if (
            field in facts
            and facts[field] is not None
            and type(facts[field]) not in (str, int, float, bool)
        ):
            raise ValueError("Fact must be scalar")
        if field not in facts or facts[field] is None:
            missing.append(field)
        elif isinstance(facts[field], float) and not math.isfinite(facts[field]):
            raise ValueError("Facts must be finite")
        elif condition["operator"] == "between":
            value = number(facts[field])
            if not condition["value"][0] <= value <= condition["value"][1]:
                mismatches.append(field)
        elif condition["operator"] == "in":
            if not any(
                type(facts[field]) is type(v) and facts[field] == v for v in condition["value"]
            ):
                mismatches.append(field)
        elif condition["operator"] != "eq":
            raise ValueError("Unsupported condition")
        elif (
            type(facts[field]) is not type(condition["value"]) or facts[field] != condition["value"]
        ):
            mismatches.append(field)
    missing, mismatches = sorted(set(missing)), sorted(set(mismatches))
    return {
        "status": "out_of_scope" if mismatches else "missing_facts" if missing else "matched",
        "missing_fields": missing,
        "mismatched_fields": mismatches,
    }


def evaluate(rule, facts, gain, baseline=None):
    gain = number(gain)
    baseline = number(baseline) if baseline is not None else None
    if not 0 < gain <= 100 or (baseline is not None and not 0 <= baseline <= 100):
        raise ValueError("Invalid explicit gain or baseline")
    matched = match_conditions(rule["conditions"], facts)
    missing = matched["missing_fields"]
    mismatches = matched["mismatched_fields"]
    signal = rule["signal"]
    value = None
    if signal["mode"] != "direction_only":
        field = signal["field"]
        if field not in facts or facts[field] is None:
            missing.append(field)
        else:
            value = number(facts[field])
            if not signal["range"][0] <= value <= signal["range"][1]:
                mismatches.append(field)
    result = {
        "candidate_id": rule["id"],
        "eligible_for_index": False,
        "index": None,
        "assumed_gain": gain,
        "assumed_baseline": baseline,
        "missing_fields": sorted(set(missing)),
        "mismatched_fields": sorted(set(mismatches)),
        "delta_interval": None,
        "preview_interval": None,
    }
    if mismatches or missing:
        return {**result, "status": "out_of_scope" if mismatches else "missing_facts"}
    if signal["mode"] == "direction_only":
        low, high = 0.0, gain
        raw = None
    else:
        predictor = (
            math.log(value) - math.log(signal["reference"])
            if signal["mode"] == "log_ratio"
            else value - signal["reference"]
        )
        predictor = number(predictor)
        raw = number(signal["coefficient"] * predictor)
        endpoints = [
            gain * max(-1, min(1, number(coefficient * predictor)))
            for coefficient in signal["coefficient_sensitivity_range"]
        ]
        low, high = min(endpoints), max(endpoints)
    return {
        **result,
        "status": "applicable_in_sandbox",
        "raw_signal": raw,
        "delta_interval": [low, high],
        "preview_interval": [max(0, min(100, baseline + v)) for v in (low, high)]
        if baseline is not None
        else None,
    }


def scenarios(pack):
    rules = {r["id"]: r for r in pack["rules"]}
    output = []
    for rule in pack["rules"]:
        facts = {
            c["field"]: c["value"][0] if c["operator"] == "in" else c["value"]
            for c in rule["conditions"]
        }
        signal = rule["signal"]
        if signal["mode"] == "direction_only":
            cases = [
                ("food_confirmed", facts),
                ("food_unknown", {**facts, "food_limitation_confirmed": None}),
                ("food_not_limited", {**facts, "food_limitation_confirmed": False}),
            ]
        else:
            field = signal["field"]
            low, high = signal["range"]
            cases = [
                ("lower_observed_bound", {**facts, field: low}),
                ("training_reference", {**facts, field: signal["reference"]}),
                ("upper_observed_bound", {**facts, field: high}),
                ("factor_unknown", facts),
                ("outside_observed_range", {**facts, field: high + 1}),
            ]
        for name, case in cases:
            for gain in (2, 5, 10):
                for baseline in (0, 50, 100):
                    output.append(
                        {"scenario": name, **evaluate(rules[rule["id"]], case, gain, baseline)}
                    )
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("registry", type=Path)
    parser.add_argument("output_directory", type=Path)
    args = parser.parse_args()
    targets = [args.output_directory / name for name in ("candidate-pack.json", "sensitivity.json")]
    if any(p.resolve() == args.registry.resolve() for p in targets):
        raise ValueError("Output cannot overwrite registry")
    data = args.registry.read_bytes()
    pack = build_pack(json.loads(data), hashlib.sha256(data).hexdigest())
    cases = scenarios(pack)
    args.output_directory.mkdir(parents=True, exist_ok=True)
    targets[0].write_text(json.dumps(pack, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    targets[1].write_text(
        json.dumps(
            {
                "format": "fishtactix.candidate-sensitivity/v1",
                "eligible_for_index": False,
                "cases": cases,
            },
            indent=2,
            allow_nan=False,
        )
        + "\n"
    )
    print(
        json.dumps(
            {"candidates": len(pack["rules"]), "scenarios": len(cases), "active_index_rules": 0}
        )
    )


if __name__ == "__main__":
    main()
