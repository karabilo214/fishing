"""Portable research assessment contract with reasons, provenance and separate coverage."""

import argparse
import hashlib
import json
from collections import Counter
from pathlib import Path
from uuid import UUID

if __package__:
    from .candidate_sandbox import build_pack, evaluate, number
    from .evidence_registry import validate
else:
    from candidate_sandbox import build_pack, evaluate, number
    from evidence_registry import validate


REASONS = {
    "missing_facts": "MISSING_REQUIRED_FACTS",
    "out_of_scope": "OUTSIDE_RESEARCH_SCOPE",
    "applicable_in_sandbox": "APPLICABLE_RESEARCH_CANDIDATE",
}


def assess(pack, registry, facts, gain, baseline=None):
    if (
        pack.get("format") != "fishtactix.candidate-sandbox/v1"
        or pack.get("eligible_for_index") is not False
    ):
        raise ValueError("Expected inactive research sandbox")
    validate(registry)
    if pack["registry_version"] != registry["version"]:
        raise ValueError("Pack and registry versions differ")
    gain = number(gain)
    baseline = number(baseline) if baseline is not None else None
    if not 0 < gain <= 100 or (baseline is not None and not 0 <= baseline <= 100):
        raise ValueError("Invalid explicit gain or baseline")
    facts = {**facts, "species_id": str(UUID(facts["species_id"]))}
    if len({r["id"] for r in pack["rules"]}) != len(pack["rules"]):
        raise ValueError("Duplicate candidate ID")
    entries = {e["id"]: e for e in registry["entries"]}
    factors = []
    for rule in pack["rules"]:
        if entries[rule["id"]]["species_id"] != facts["species_id"]:
            continue
        evaluation = evaluate(rule, facts, gain, baseline)
        sources = []
        for name in sorted({e["artifact"] for e in entries[rule["id"]]["evidence"]}):
            source = registry["sources"][name]
            sources.append(
                {
                    "artifact": name,
                    "report_sha256": source["report_sha256"],
                    "dataset_doi": source.get("dataset_doi"),
                }
            )
        factors.append(
            {
                **evaluation,
                "reason_codes": [REASONS[evaluation["status"]]],
                "observed_direction": entries[rule["id"]]["direction"],
                "scope": entries[rule["id"]]["scope"],
                "source_refs": sources,
                "limitations": rule["limitations"],
            }
        )
    counts = Counter(f["status"] for f in factors)
    applied = [f for f in factors if f["status"] == "applicable_in_sandbox"]
    missing = sorted(
        {field for f in factors if f["status"] == "missing_facts" for field in f["missing_fields"]}
    )
    reasons = ["RESEARCH_ONLY", "STRENGTH_NOT_CALIBRATED"]
    preview = None
    if not factors:
        status = "no_candidates"
        reasons.append("NO_SPECIES_CANDIDATES")
    elif len(applied) > 1:
        status = "unresolved_overlap"
        reasons.append("UNREVIEWED_FACTOR_COMBINATION")
    elif applied:
        status = "factor_assessment_available"
        if baseline is None:
            reasons.append("BASELINE_NOT_PROVIDED")
        else:
            preview = applied[0]["preview_interval"]
    elif counts["missing_facts"]:
        status = "insufficient_data"
    else:
        status = "outside_scope"
    return {
        "format": "fishtactix.research-assessment/v1",
        "species_id": facts["species_id"],
        "status": status,
        "index": None,
        "eligible_for_index": False,
        "preview_interval": preview,
        "assumptions": {"gain": gain, "baseline": baseline, "strength_status": "scenario_only"},
        "reason_codes": reasons,
        "factors": factors,
        "data_coverage": {
            "scope": "selected_research_candidates_only",
            "candidate_count": len(factors),
            "applicable_count": len(applied),
            "missing_count": counts["missing_facts"],
            "excluded_count": counts["out_of_scope"],
            "missing_fields": missing,
        },
        "confidence": {"status": "not_calibrated", "score": None},
        "provenance": {
            "pack_version": pack["version"],
            "registry_version": pack["registry_version"],
            "registry_sha256": pack["registry_sha256"],
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--registry", type=Path, required=True)
    parser.add_argument("--facts", type=Path, required=True)
    parser.add_argument("--gain", type=float, required=True)
    parser.add_argument("--baseline", type=float)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.output.resolve() in {args.registry.resolve(), args.facts.resolve()}:
        raise ValueError("Output cannot overwrite inputs")
    data = args.registry.read_bytes()
    registry = json.loads(data)
    pack = build_pack(registry, hashlib.sha256(data).hexdigest())
    result = assess(pack, registry, json.loads(args.facts.read_text()), args.gain, args.baseline)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    print(
        json.dumps({"status": result["status"], "coverage": result["data_coverage"], "index": None})
    )


if __name__ == "__main__":
    main()
