"""Reproducible, versioned discovery experiments."""

from __future__ import annotations

import hashlib
import json
import platform
import shutil
import subprocess  # noqa: S404 - fixed git invocation for provenance only
from datetime import UTC, datetime
from importlib import metadata
from pathlib import Path

import numpy as np

from . import evaluation
from .additive import RANDOM_EFFECTS, Component
from .datasets import canonical, observations_from_dicts, read_store
from .features import FEATURES, build_frame, describe_feature
from .models import FAMILIES

EXPERIMENT_FORMAT = "fishtactix.discovery-experiment/v1"
RESULT_FORMAT = "fishtactix.discovery-result/v1"
# A smooth needs enough distinct values to keep at least four in every training fold.
MIN_SMOOTH_VALUES = 5
LIBRARIES = ("numpy", "scipy", "statsmodels", "catboost", "pandas")


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode()).hexdigest()


def validate_spec(spec):
    if spec.get("format") != EXPERIMENT_FORMAT:
        raise ValueError("Unsupported experiment format")
    for family in spec["families"]:
        if family not in FAMILIES:
            raise ValueError(f"Unknown family: {family}")
    for block in spec.get("species", []):
        for name in block.get("factors", []) + block.get("adjustments", []):
            if name not in FEATURES:
                raise ValueError(f"Unknown feature: {name}")
        for pair in block.get("interactions", []):
            if len(pair) != 2 or any(p not in FEATURES for p in pair):
                raise ValueError("Interactions are pairs of known features")
            if any(FEATURES[p].kind != "numeric" for p in pair):
                raise ValueError("Interactions are defined for numeric features")
        if set(block.get("factors", [])) & set(block.get("adjustments", [])):
            raise ValueError("A factor cannot also be an adjustment")
    for block in spec.get("full_models", []):
        components = [Component.from_dict(c) for c in block["components"]]
        if len({c.name for c in components}) != len(components):
            raise ValueError("Component names must be unique")
        for re in block.get("random_effects", []):
            if re not in RANDOM_EFFECTS:
                raise ValueError(f"Unknown random effect: {re}")
        if block.get("engine", "additive") not in ("additive", "neural_additive"):
            raise ValueError("Full model engine must be additive or neural_additive")


def source_digest():
    """SHA-256 over the engine's own source files, so uncommitted edits change the run id."""
    digest = hashlib.sha256()
    here = Path(__file__).resolve().parent
    for path in sorted(here.glob("*.py")):
        digest.update(path.name.encode())
        digest.update(path.read_bytes())
    return digest.hexdigest()


def code_version(repo: Path):
    source = source_digest()
    git = shutil.which("git")
    if git is None:
        return {"commit": None, "dirty": None, "engine_source_sha256": source}
    try:
        head = subprocess.run(  # noqa: S603 - fixed arguments, no shell
            [git, "rev-parse", "HEAD"], cwd=repo, capture_output=True, text=True, check=True
        ).stdout.strip()
        status = subprocess.run(  # noqa: S603 - fixed arguments, no shell
            [git, "status", "--porcelain", "--", "tools/bite_research"],
            cwd=repo,
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return {"commit": None, "dirty": None, "engine_source_sha256": source}
    return {"commit": head, "dirty": bool(status), "engine_source_sha256": source}


def environment():
    versions = {}
    for lib in LIBRARIES:
        try:
            versions[lib] = metadata.version(lib)
        except metadata.PackageNotFoundError:
            versions[lib] = None
    return {"python": platform.python_version(), "libraries": versions}


def run(spec, policy, store_path: Path, repo: Path, observations=None, manifest=None):
    """Run an experiment and return a result whose ``run_id`` is a content address."""
    validate_spec(spec)
    if observations is None:
        manifest, rows = read_store(store_path)
        observations = observations_from_dicts(rows)
    study_groups = {k: v["study_group"] for k, v in manifest["datasets"].items()}
    rng = np.random.Generator(np.random.PCG64(policy["seed"]))
    species_results = []
    for block in spec.get("species", []):
        per_dataset = {}
        frames = {}
        for dataset in block["datasets"]:
            selected = [
                o
                for o in observations
                if o.source_id == dataset and o.scientific_name == block["scientific_name"]
            ]
            items = []
            candidates = [("factor", f) for f in block.get("factors", [])] + [
                ("interaction", tuple(p)) for p in block.get("interactions", [])
            ]
            for kind, candidate in candidates:
                needed = list(block.get("adjustments", [])) + (
                    [candidate] if kind == "factor" else list(candidate)
                )
                frame, excluded = build_frame(selected, needed, study_groups)
                key = ",".join(needed)
                if frame is None:
                    items.append(
                        {
                            "candidate": candidate if kind == "factor" else ":".join(candidate),
                            "status": "insufficient_data",
                            "reason": "no_complete_rows",
                            "excluded_rows": excluded,
                        }
                    )
                    continue
                ids = set(frame.observation_ids)
                used = [o for o in selected if o.observation_id in ids]
                frames[key] = {
                    "rows": len(frame),
                    "excluded_rows": excluded,
                    "domain": {
                        "countries": sorted({o.country for o in used}),
                        "methods": sorted({o.method for o in used}),
                        "months": sorted({int(o.local_date[5:7]) for o in used if o.local_date}),
                        "effort_unit": frame.effort_unit,
                        "waterbodies": len({o.waterbody_key for o in used}),
                    },
                    "typical": typical_conditions(frame, needed),
                }
                for family in spec["families"]:
                    item = evaluation.evaluate(
                        frame,
                        family,
                        block.get("adjustments", []),
                        policy,
                        rng,
                        factor=candidate if kind == "factor" else None,
                        interaction=candidate if kind == "interaction" else None,
                    )
                    item["frame"] = key
                    items.append(item)
            per_dataset[dataset] = items
        confirmed = evaluation.confirm(per_dataset, study_groups, policy)
        species_results.append(
            {
                "scientific_name": block["scientific_name"],
                "adjustments": block.get("adjustments", []),
                "frames": frames,
                "datasets": per_dataset,
                "confirmed_candidates": sorted(f"{c}|{f}" for c, f in confirmed),
            }
        )
    full_results = [
        run_full(block, observations, study_groups, policy, rng)
        for block in spec.get("full_models", [])
    ]
    features_used = sorted(
        {
            n
            for b in spec.get("species", [])
            for n in b.get("factors", [])
            + b.get("adjustments", [])
            + [p for pair in b.get("interactions", []) for p in pair]
        }
        | {f for b in spec.get("full_models", []) for c in b["components"] for f in c["features"]}
    )
    inputs = {
        "experiment_sha256": sha256_text(canonical(spec)),
        "policy_sha256": sha256_text(canonical(policy)),
        "store_content_sha256": manifest["content_sha256"],
        "code": code_version(repo),
        "environment": environment(),
    }
    run_id = sha256_text(canonical(inputs))[:16]
    body = {
        "format": RESULT_FORMAT,
        "run_id": run_id,
        "experiment_id": spec["id"],
        "inputs": inputs,
        "policy_version": policy["version"],
        "datasets": {
            k: manifest["datasets"][k]
            for k in sorted({d for b in spec.get("species", []) for d in b["datasets"]})
            if k in manifest["datasets"]
        },
        "features": [describe_feature(n) for n in features_used],
        "species": species_results,
        "full_models": full_results,
        "summary": summarize(species_results, full_results),
    }
    body["result_sha256"] = sha256_text(canonical(body))
    body["generated_at"] = datetime.now(UTC).isoformat(timespec="seconds")
    return body


def summarize(species_results, full_results=()):
    counts = {}
    for block in full_results:
        for r in (
            [block.get("model")] + block.get("components", []) + block.get("not_estimable", [])
        ):
            if r:
                key = f"full_model:{r['status']}"
                counts[key] = counts.get(key, 0) + 1
    for s in species_results:
        for items in s["datasets"].values():
            for r in items:
                counts[r["status"]] = counts.get(r["status"], 0) + 1
    return {
        "status_counts": dict(sorted(counts.items())),
        "confirmed": sum(len(s["confirmed_candidates"]) for s in species_results),
        "active_rules": 0,
    }


def typical_conditions(frame, features):
    """Typical factor values behind mu_typ (ADR-0013): medians over the evidence sessions,
    overall and per calendar month. Categorical features have no typical value here."""
    months = np.array([int(d[5:7]) if d else 0 for d in frame.order])
    out = {}
    for name in features:
        if FEATURES[name].kind == "categorical":
            continue
        values = frame.values[name].astype(float)
        out[name] = {
            "value": float(np.median(values)),
            "by_month": {
                str(m): float(np.median(values[months == m]))
                for m in sorted(set(months.tolist()))
                if m
            },
            "basis": "median_of_evidence_sessions",
        }
    return out


def run_full(block, observations, study_groups, policy, rng):
    """Fit one full additive model; components without usable data are reported, not filled."""
    components = [Component.from_dict(c) for c in block["components"]]
    # Several fish categories may be trained jointly ("species"): shared factor curves,
    # a separate base level per species.
    species = set(block.get("species", [block["scientific_name"]]))
    selected = [
        o for o in observations if o.source_id in block["datasets"] and o.scientific_name in species
    ]
    usable, not_estimable = [], []
    for c in components:
        frame, excluded = build_frame(selected, list(c.features), study_groups)
        if (
            frame is not None
            and len(frame) >= policy["min_observations"]
            and c.kind in ("smooth", "tensor", "interaction")
            and min(len(np.unique(frame.values[f])) for f in c.features) < MIN_SMOOTH_VALUES
        ):
            not_estimable.append(
                {
                    "candidate": c.name,
                    "group": c.group,
                    "features": list(c.features),
                    "status": "insufficient_data",
                    "reason": "too_few_distinct_values_for_smooth",
                    "rows": len(frame),
                    "suggestion": "declare the component as linear",
                }
            )
            continue
        if frame is None or len(frame) < policy["min_observations"]:
            not_estimable.append(
                {
                    "candidate": c.name,
                    "group": c.group,
                    "features": list(c.features),
                    "status": "insufficient_data",
                    "reason": "feature_not_available_in_datasets"
                    if frame is None
                    else "too_few_rows",
                    "rows": 0 if frame is None else len(frame),
                    "excluded_rows": excluded,
                }
            )
        else:
            usable.append(c)
    out = {
        "id": block["id"],
        "scientific_name": block["scientific_name"],
        "datasets": block["datasets"],
        "random_effects": block.get("random_effects", []),
        "not_estimable": not_estimable,
    }
    if not usable:
        out["model"] = {
            "candidate": "full_model",
            "status": "insufficient_data",
            "reason": "no_estimable_components",
        }
        out["components"] = []
        return out
    features = sorted({f for c in usable for f in c.features})
    frame, excluded = build_frame(selected, features, study_groups)
    out["frame"] = {
        "rows": 0 if frame is None else len(frame),
        "excluded_rows": excluded,
        "features": features,
    }
    if frame is None or len(frame) < policy["min_observations"]:
        out["model"] = {
            "candidate": "full_model",
            "status": "insufficient_data",
            "reason": "too_few_complete_rows",
        }
        out["components"] = []
        return out
    out["engine"] = block.get("engine", "additive")
    out.update(
        evaluation.evaluate_full(
            frame, usable, block.get("random_effects", []), policy, rng, engine=out["engine"]
        )
    )
    return out


def write_run(result, runs_dir: Path):
    """Store a run under its id and append it to the versioned index; never overwrite."""
    target = runs_dir / result["run_id"]
    path = target / "result.json"
    if path.exists():
        existing = json.loads(path.read_text(encoding="utf-8"))
        if existing["result_sha256"] != result["result_sha256"]:
            raise ValueError("Same inputs produced a different result: not reproducible")
        return path, False
    target.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(
        json.dumps(result, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    tmp.replace(path)
    index_path = runs_dir / "index.json"
    index = json.loads(index_path.read_text(encoding="utf-8")) if index_path.exists() else []
    index.append(
        {
            "run_id": result["run_id"],
            "experiment_id": result["experiment_id"],
            "result_sha256": result["result_sha256"],
            "generated_at": result["generated_at"],
            "inputs": result["inputs"],
            "summary": result["summary"],
        }
    )
    index_path.write_text(json.dumps(index, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return path, True
