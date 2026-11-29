"""Build a compact, reviewed evidence registry; deliberately not executable bite rules."""

import argparse
import hashlib
import json
import re
from collections import Counter
from pathlib import Path
from uuid import UUID

FORMAT = "fishtactix.evidence-registry/v1"
DISPOSITIONS = {
    "contextual_candidate",
    "transfer_not_supported",
    "not_identifiable",
    "sensitive_to_exclusions",
    "association_only",
}


def read_json(path):
    data = path.read_bytes()
    return json.loads(data), hashlib.sha256(data).hexdigest()


def select(payload, path):
    value = payload
    for part in path:
        if isinstance(value, list) and type(part) is int and part >= 0:
            value = value[part]
        elif isinstance(value, dict) and isinstance(part, str):
            value = value[part]
        else:
            raise ValueError("Invalid evidence selector")
    return value


def validate(bundle):
    if bundle.get("format") != FORMAT or not re.fullmatch(
        r"\d+\.\d+\.\d+", bundle.get("version", "")
    ):
        raise ValueError("Expected versioned evidence registry")
    if bundle.get("eligible_for_index") is not False:
        raise ValueError("Evidence registry cannot activate index rules")
    sources = bundle["sources"]
    for name, source in sources.items():
        if not re.fullmatch(r"[a-zA-Z0-9_-]+\.json", name):
            raise ValueError("Unsafe artifact name")
        if not re.fullmatch(r"[0-9a-f]{64}", source["report_sha256"]):
            raise ValueError("Missing report checksum")
    seen = set()
    for entry in bundle["entries"]:
        if entry["id"] in seen:
            raise ValueError("Duplicate evidence ID")
        seen.add(entry["id"])
        UUID(entry["species_id"])
        if entry["disposition"] not in DISPOSITIONS or entry["direction"] not in (
            "increase",
            "decrease",
            "unknown",
        ):
            raise ValueError("Unknown disposition or direction")
        if entry["disposition"] == "contextual_candidate" and entry["direction"] == "unknown":
            raise ValueError("Candidate needs an observed direction")
        if not entry["scope"] or not entry["limitations"] or not entry["next_requirement"]:
            raise ValueError("Scope, limitations and next requirement are mandatory")
        if entry["eligible_for_index"] is not False or entry["index_delta"] is not None:
            raise ValueError("Research coefficients cannot become index deltas")
        if not entry["evidence"]:
            raise ValueError("Missing source evidence")
        for evidence in entry["evidence"]:
            if evidence["artifact"] not in sources or not evidence["selector"]:
                raise ValueError("Unknown evidence source or empty selector")
    json.dumps(bundle, allow_nan=False)


def build(plan, directory, notes):
    if plan.get("format") != "fishtactix.evidence-registry-plan/v1":
        raise ValueError("Unexpected registry plan")
    sources, payloads = {}, {}
    for name, expected in plan["artifacts"].items():
        if not re.fullmatch(r"[a-zA-Z0-9_-]+\.json", name):
            raise ValueError("Unsafe artifact name")
        path = notes if name == "perch_study_notes.json" else directory / name
        payload, checksum = read_json(path)
        if checksum != expected:
            raise ValueError("Reviewed report changed; review required: " + name)
        payloads[name] = payload
        sources[name] = {
            "report_sha256": checksum,
            "dataset_doi": payload.get("dataset_doi"),
            "source_sha256": payload.get("source_sha256"),
            "license": payload.get("license"),
        }
    entries = []
    for definition in plan["entries"]:
        evidence = []
        for ref in definition["evidence"]:
            try:
                value = select(payloads[ref["artifact"]], ref["selector"])
            except (KeyError, IndexError) as error:
                raise ValueError("Reviewed evidence selector no longer exists") from error
            evidence.append({**ref, "value": value})
        entries.append(
            {**definition, "evidence": evidence, "eligible_for_index": False, "index_delta": None}
        )
    bundle = {
        "format": FORMAT,
        "version": plan["version"],
        "plan_sha256": hashlib.sha256(
            json.dumps(plan, sort_keys=True, allow_nan=False).encode()
        ).hexdigest(),
        "eligible_for_index": False,
        "sources": sources,
        "entries": sorted(entries, key=lambda e: e["id"]),
    }
    validate(bundle)
    return bundle


def markdown(bundle):
    lines = [
        "# Evidence review registry",
        "",
        f"Version: {bundle['version']}. Executable index rules: 0.",
        "",
        "| Species | Factor | Direction | Disposition |",
        "|---|---|---|---|",
    ]
    for entry in bundle["entries"]:
        lines.append(
            f"| {entry['scientific_name']} | {entry['factor']} | {entry['direction']} | {entry['disposition']} |"
        )
    for entry in bundle["entries"]:
        lines += [
            "",
            f"## {entry['id']}",
            "",
            entry["conclusion"],
            "",
            "Scope: " + json.dumps(entry["scope"], ensure_ascii=False),
            "Next: " + entry["next_requirement"],
        ]
        lines += ["- " + item for item in entry["limitations"]]
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--studies-directory", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument(
        "--plan", type=Path, default=Path(__file__).with_name("evidence_registry_plan.json")
    )
    parser.add_argument(
        "--notes", type=Path, default=Path(__file__).with_name("perch_study_notes.json")
    )
    args = parser.parse_args()
    plan, _ = read_json(args.plan)
    inputs = {args.plan.resolve(), args.notes.resolve()} | {
        (args.studies_directory / name).resolve() for name in plan["artifacts"]
    }
    targets = [args.output, args.output.with_suffix(".md")]
    if len({p.resolve() for p in targets}) != 2 or any(p.resolve() in inputs for p in targets):
        raise ValueError("Outputs must be distinct and cannot overwrite inputs")
    bundle = build(plan, args.studies_directory, args.notes)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(bundle, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    targets[1].write_text(markdown(bundle))
    print(
        json.dumps(
            {
                "entries": len(bundle["entries"]),
                "dispositions": dict(Counter(e["disposition"] for e in bundle["entries"])),
                "executable_rules": 0,
            }
        )
    )


if __name__ == "__main__":
    main()
