"""Research-only, source-bound bridge for a first held-out-year Escanaba test."""

from __future__ import annotations

import argparse
import hashlib
import json
import sqlite3
from pathlib import Path

from ..corpus_quality_audit import sha256
from ..escanaba_covariates import ARTICLE_SHA, SOURCE_SHA
from . import datasets, environment, experiment
from .schema import Covariate, Observation

SOURCE = "escanaba2021"
SPECIES = ("Sander vitreus", "Esox masquinongy")


def convert(rows):
    """Use exact declared targets and counts, never incidental captures as intent."""
    result = []
    seen = set()
    for row in rows:
        if row["source_id"] != SOURCE:
            continue
        if row["unit_key"] in seen:
            raise ValueError("Repeated source interview")
        seen.add(row["unit_key"])
        if row["waterbody_key"] != "US:escanaba":
            raise ValueError("Unexpected source waterbody")
        review = row["context"]["escanaba_source_covariates_review"]
        if (
            review["source_csv_sha256"] != SOURCE_SHA
            or review["primary_methods_sha256"] != ARTICLE_SHA
        ):
            raise ValueError("Unreviewed source or primary methods")
        if not row["rate_ready"] or row["effort_unit"] != "person_seconds":
            raise ValueError("Unexpected source exposure contract")
        bait = review["source_columns"].get("bait")
        covariates = (
            {
                "bait": Covariate(
                    bait, None, "measured", "source CSV bait label, not inferred tackle"
                )
            }
            if bait not in (None, "")
            else {}
        )
        for name in SPECIES:
            if name not in row["target_taxa"]:
                continue
            result.append(
                Observation(
                    source_id=SOURCE,
                    source_key=f"{row['unit_key']}:{name}",
                    evidence_kind="angling_session",
                    scientific_name=name,
                    country="US",
                    waterbody_key="US:escanaba",
                    method="rod_and_line",
                    local_date=row["local_date"],
                    catch_count=row["outcomes"][name]["count"],
                    effort=row["effort"],
                    effort_unit="seconds",
                    effort_basis="row_measured",
                    covariates=covariates,
                    blockers=("licence_unresolved", "single_waterbody"),
                )
            )
    return result


def load_corpus(path):
    path = Path(path)
    for suffix in ("-wal", "-journal"):
        sidecar = Path(str(path) + suffix)
        if sidecar.exists() and sidecar.stat().st_size:
            raise ValueError("Active corpus journal")
    before = sha256(path)
    with sqlite3.connect(f"file:{path.resolve()}?mode=ro", uri=True) as db:
        db.execute("PRAGMA query_only=ON")
        db.execute("BEGIN")
        rows = [
            json.loads(r[0])
            for r in db.execute("SELECT payload FROM units WHERE source_id=?", (SOURCE,))
        ]
    if not rows:
        raise ValueError("Reviewed source missing from corpus")
    result = convert(rows)
    if before != sha256(path):
        raise ValueError("Corpus changed during analytical export")
    return result, before


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data"))
    parser.add_argument(
        "--spec", type=Path, default=Path(__file__).parent / "experiments/heldout-first-v1.json"
    )
    args = parser.parse_args(argv)
    corpus_rows, corpus_sha = load_corpus(args.data / "pooled-corpus/corpus.sqlite")
    manifest, raw = datasets.read_store(args.data / "discovery/observations.sqlite")
    observations = datasets.observations_from_dicts(raw)
    if any(o.source_id == SOURCE for o in observations):
        raise ValueError("Source already present in analytical store")
    observations, coverage = environment.reconstruct(observations)
    observations += corpus_rows
    manifest["datasets"][SOURCE] = {
        "study_group": "escanaba_creel",
        "licence": None,
        "release_blockers": ["licence_unresolved", "single_waterbody"],
        "corpus_sha256": corpus_sha,
        "source_csv_sha256": SOURCE_SHA,
        "adapter_sha256": sha256(Path(__file__)),
        "observations": len(corpus_rows),
        "response_contract": "Exact target species count per reported person-second; species rows from one source session are not independent new outings.",
        "waterbody_contract": "Single named lake only; interview districts and publication IDs are never treated as waterbodies.",
    }
    manifest["content_sha256"] = hashlib.sha256(
        datasets.canonical(
            {"manifest": manifest, "rows": [o.to_dict() for o in observations]}
        ).encode()
    ).hexdigest()
    result = experiment.run(
        json.loads(args.spec.read_text()),
        json.loads((Path(__file__).parent / "policy.json").read_text()),
        args.data / "discovery/observations.sqlite",
        Path(__file__).resolve().parents[3],
        observations=observations,
        manifest=manifest,
    )
    result["reconstruction_coverage"] = coverage
    path, _ = experiment.write_run(result, args.data / "discovery/runs")
    print(json.dumps({"run_id": result["run_id"], "path": str(path), "summary": result["summary"]}))


if __name__ == "__main__":
    main()
