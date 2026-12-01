"""Deterministic experimental experience adjustments; never trained coefficients."""

import math

SCHEMA = "fishing-experience-rules/v1"


def matches(conditions, facts):
    missing = []
    for condition in conditions:
        field = condition["field"]
        actual = facts.get(field)
        if actual is None:
            missing.append(field)
            continue
        op, expected = condition["op"], condition["value"]
        if op == "eq":
            good = type(actual) is type(expected) and actual == expected
        elif op == "in":
            good = actual in expected
        elif op == "overlaps":
            good = isinstance(actual, (list, tuple)) and bool(set(actual) & set(expected))
        elif op in ["gte", "lte", "between"]:
            if (
                isinstance(actual, bool)
                or not isinstance(actual, (int, float))
                or not math.isfinite(actual)
            ):
                missing.append(field)
                continue
            good = (
                actual >= expected
                if op == "gte"
                else actual <= expected
                if op == "lte"
                else expected[0] <= actual <= expected[1]
            )
        else:
            raise ValueError("Unsupported experience condition")
        if not good:
            return "not_matched", []
    return ("missing", sorted(set(missing))) if missing else ("matched", [])


def evaluate(package, family, species, facts, occupied_groups=()):
    if package.get("schema") != SCHEMA or package.get("experimental") is not True:
        raise ValueError("Unsupported experience rules")
    candidates, skipped, missing = {}, [], set()
    for rule in package["rules"]:
        if family not in rule["families"] or species in rule.get("excluded_species", []):
            continue
        if rule.get("species") and species not in rule["species"]:
            continue
        group = rule["mechanism_group"]
        if group in occupied_groups:
            skipped.append({"id": rule["id"], "reason": "factor_already_used"})
            continue
        if rule.get("status") != "experimental_expert_rule":
            skipped.append({"id": rule["id"], "reason": "not_released"})
            continue
        state, fields = matches(rule["conditions"], facts)
        if state != "matched":
            if state == "missing":
                missing.update(fields)
                skipped.append({"id": rule["id"], "reason": "missing_conditions", "fields": fields})
            continue
        membership = 1.0
        observed = rule.get("observed_species", [])
        if observed and species not in observed:
            if not rule.get("family_transfer_allowed", False):
                continue
            membership = package["policy"]["family_transfer_membership"]
        transferred = membership != 1
        event_fields = {
            "preceding_hot_days",
            "rain_duration_hours",
            "water_temperature_trend",
            "water_temperature_change_24h",
            "warming_duration_days",
        }
        modelled_history = facts.get(
            "_experience_history_kind"
        ) == "saved_forecast_intervals" and any(
            c["field"] in event_fields for c in rule["conditions"]
        )
        if modelled_history:
            membership *= package["policy"].get("modelled_history_membership", 0.5)
        weight, confidence = rule["initial_weight"], rule["confidence"]
        if weight not in [-10, -5, -2, 0, 2, 5, 10] or not 0 <= confidence <= 1:
            raise ValueError("Invalid experimental weight")
        candidate = {
            "id": rule["id"],
            "mechanism_group": group,
            "weight": weight,
            "confidence": confidence,
            "membership": membership,
            "delta": weight * confidence * membership,
            "source_ids": rule["source_ids"],
            "family_transferred": transferred,
            "modelled_history": modelled_history,
        }
        candidates.setdefault(group, []).append(candidate)
    applied = []
    for _group, items in sorted(candidates.items()):
        signs = {math.copysign(1, item["delta"]) for item in items if item["delta"]}
        if len(signs) > 1:
            skipped.extend({"id": item["id"], "reason": "conflicting_directions"} for item in items)
            continue
        # One shared mechanism has one contribution, never one vote per source.
        winner = sorted(items, key=lambda row: (-abs(row["delta"]), row["id"]))[0]
        applied.append(winner)
        skipped.extend(
            {"id": item["id"], "reason": "correlated_rule"} for item in items if item is not winner
        )
    cap = package["policy"]["maximum_absolute_adjustment"]
    delta = max(-cap, min(cap, sum(item["delta"] for item in applied)))
    return {
        "schema": "fishing-experience-assessment/v1",
        "version": package["version"],
        "experimental": True,
        "delta": delta,
        "applied": applied,
        "skipped": skipped,
        "missing": sorted(missing),
    }


def apply_index(base, result):
    if base is None:
        return None
    if not math.isfinite(base) or not 10 <= base <= 85:
        raise ValueError("Existing activity scale required")
    return max(10, min(85, base + result["delta"]))
