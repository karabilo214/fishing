"""Compact review groups and explicit, versioned releases; no raw observation export."""

import hashlib
import json
import math
import os
import re
import tempfile
from pathlib import Path


def canonical(value):
    return json.dumps(value, sort_keys=True, ensure_ascii=False, allow_nan=False)


def condition_key(node):
    if "all" in node or "any" in node:
        key = "all" if "all" in node else "any"
        return {key: sorted([condition_key(child) for child in node[key]], key=canonical)}
    return node


def blockers(node):
    if "all" in node or "any" in node:
        issues = {
            issue for children in node.values() for child in children for issue in blockers(child)
        }
        if "all" in node:
            equalities = {}
            for child in node["all"]:
                if child.get("operator") == "eq":
                    equalities.setdefault(child["field"], set()).add(canonical(child["value"]))
            if any(len(values) > 1 for values in equalities.values()):
                issues.add("incompatible_equalities")
        return sorted(issues)
    issues = []
    if node.get("operator") == "approx":
        issues.append("approximation_needs_bounds")
    if node.get("field") == "pressure_state":
        issues.append("pressure_state_needs_numeric_definition")
    if node.get("field") == "calendar_window" and any(
        "part" in endpoint for endpoint in node["value"].values()
    ):
        issues.append("season_needs_day_boundaries")
    return issues


def distill(store):
    groups = {}
    illustrative = []
    for record_id, payload, source_url in store.db.execute("""
        SELECT r.id,r.payload,s.metadata FROM records r JOIN assets a ON a.id=r.asset_id
        JOIN sources s ON s.id=a.source_id WHERE r.kind='claim' ORDER BY r.id
    """):
        claim = json.loads(payload)
        if claim["evidence_origin"] == "user_example":
            illustrative.append(record_id)
            continue
        for effect in claim["effects"]:
            context = {key: claim[key] for key in ("species_id", "region", "water_type")}
            context.update({"when": condition_key(claim["when"]), "target": effect["target"]})
            group_id = hashlib.sha256(canonical(context).encode()).hexdigest()
            group = groups.setdefault(
                group_id,
                {
                    "group_id": group_id,
                    **context,
                    "directions": [],
                    "claim_ids": [],
                    "source_urls": [],
                    "blocking_issues": [],
                },
            )
            group["directions"].append(effect["direction"])
            group["claim_ids"].append(record_id)
            group["source_urls"].append(
                claim.get("source_locator") or json.loads(source_url)["url"]
            )
            issues = claim.get("unresolved_terms", []) + blockers(claim["when"])
            if claim["species_id"].startswith("unresolved:"):
                issues.append("species_taxonomy_unresolved")
            if claim["region"] == "unknown":
                issues.append("regional_scope_unknown")
            group["blocking_issues"].extend(issues)
    for group in groups.values():
        for key in ("directions", "claim_ids", "source_urls", "blocking_issues"):
            group[key] = sorted(set(group[key]))
        if len(group["directions"]) != 1:
            group["blocking_issues"].append("conflicting_directions")
        group["status"] = "blocked" if group["blocking_issues"] else "requires_review"
    return {
        "format": "fishtactix.knowledge-review/v1",
        "groups": sorted(groups.values(), key=lambda g: g["group_id"]),
        "excluded_illustrative_claims": illustrative,
        "note": "Counts do not establish independent confirmation. Overlapping contexts require semantic review.",
    }


def compile_reviewed(report, decisions, version):
    if report.get("format") != "fishtactix.knowledge-review/v1":
        raise ValueError("Only knowledge-review reports can be compiled into index rules")
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise ValueError("Rule version must be semantic (e.g. 0.1.0)")
    by_id = {group["group_id"]: group for group in report["groups"]}
    if not isinstance(decisions, list):
        raise ValueError("Reviews must be a list of explicit decisions")
    rules = []
    seen = set()
    for decision in decisions:
        if not isinstance(decision, dict) or set(decision) != {
            "group_id",
            "decision",
            "index_delta",
            "basis",
        }:
            raise ValueError("Each review requires group_id, decision, index_delta and basis")
        group_id = decision["group_id"]
        if group_id in seen or group_id not in by_id:
            raise ValueError("Duplicate or unknown review group")
        seen.add(group_id)
        if decision["decision"] == "rejected":
            continue
        if (
            decision["decision"] != "approved"
            or not isinstance(decision["basis"], str)
            or not decision["basis"].strip()
        ):
            raise ValueError("Approval requires documented justification")
        group = by_id[group_id]
        if group["blocking_issues"]:
            raise ValueError("Blocked evidence cannot be released")
        delta = decision["index_delta"]
        if group["target"] in {"bite_activity", "habitat_suitability"}:
            if (
                isinstance(delta, bool)
                or not isinstance(delta, (int, float))
                or not math.isfinite(delta)
                or not 0 < abs(delta) <= 100
            ):
                raise ValueError("Index modifier requires an explicit finite signed delta")
            expected = "increase" if delta > 0 else "decrease"
            if group["directions"] != [expected]:
                raise ValueError("Delta sign contradicts the reviewed relationship")
        elif delta is not None:
            raise ValueError("Movement hints must not silently become index modifiers")
        rules.append(
            {**group, "status": "approved", "index_delta": delta, "basis": decision["basis"]}
        )
    if not rules:
        raise ValueError("No approved rules to release")
    return {
        "format": "fishtactix.bite-rules/v1",
        "version": version,
        "rules": rules,
        "review_sha256": hashlib.sha256(canonical(decisions).encode()).hexdigest(),
    }


def write_json(path, value, database_path):
    path = Path(path)
    if path.resolve() == database_path:
        raise ValueError("Output cannot overwrite the research database")
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", dir=path.parent, delete=False
    ) as stream:
        temporary = Path(stream.name)
        try:
            stream.write(json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
        except BaseException:
            temporary.unlink(missing_ok=True)
            raise
    os.replace(temporary, path)
