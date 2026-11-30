"""Command line: build-store, audit, reconstruct, run, package.

python3 -m tools.bite_research.discovery build-store
python3 -m tools.bite_research.discovery audit
python3 -m tools.bite_research.discovery run tools/bite_research/discovery/experiments/x.json
python3 -m tools.bite_research.discovery package <run_id> --version 0.1.0
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from . import datasets, environment, experiment, package

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
DATA = REPO / "research-data"
OUT = DATA / "discovery"
POLICY = HERE / "policy.json"


def _load(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def _write(path: Path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    text = (
        value
        if isinstance(value, str)
        else json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    )
    tmp.write_text(text, encoding="utf-8")
    tmp.replace(path)


def enriched_observations(store, weather_cache=None):
    manifest, rows = datasets.read_store(store)
    observations = datasets.observations_from_dicts(rows)
    provider = environment.OpenMeteoArchive(weather_cache) if weather_cache else None
    observations, coverage = environment.reconstruct(observations, weather=provider)
    return manifest, observations, coverage


def main(argv=None):
    parser = argparse.ArgumentParser(prog="discovery", description=__doc__)
    parser.add_argument("--data", type=Path, default=DATA)
    parser.add_argument("--out", type=Path, default=OUT)
    parser.add_argument("--policy", type=Path, default=POLICY)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("build-store")
    sub.add_parser("audit")
    rec = sub.add_parser("reconstruct")
    rec.add_argument("--weather", action="store_true", help="query the ERA5 archive (network)")
    run = sub.add_parser("run")
    run.add_argument("spec", type=Path)
    run.add_argument("--weather", action="store_true", help="query the ERA5 archive (network)")
    pkg = sub.add_parser("package")
    pkg.add_argument("run_id")
    pkg.add_argument("--version", required=True)
    args = parser.parse_args(argv)
    policy = _load(args.policy)
    store = args.out / "observations.sqlite"
    weather_cache = args.out / "weather-cache"

    if args.command == "build-store":
        manifest = datasets.build_store(args.data, store)
        print(
            json.dumps(
                {k: manifest[k] for k in ("content_sha256", "observations", "missing_datasets")}
            )
        )
    elif args.command == "audit":
        report = datasets.audit(args.data, policy)
        _write(args.out / "dataset-audit.json", report)
        _write(args.out / "dataset-audit.md", datasets.audit_markdown(report))
        print(json.dumps(report["fit_ready_datasets_by_species"], ensure_ascii=False))
    elif args.command == "reconstruct":
        _, _, coverage = enriched_observations(store, weather_cache if args.weather else None)
        _write(args.out / "reconstruction-coverage.json", coverage)
        print(json.dumps(coverage, ensure_ascii=False))
    elif args.command == "run":
        spec = _load(args.spec)
        manifest, observations, coverage = enriched_observations(
            store, weather_cache if args.weather else None
        )
        result = experiment.run(
            spec, policy, store, REPO, observations=observations, manifest=manifest
        )
        result["reconstruction_coverage"] = coverage
        path, created = experiment.write_run(result, args.out / "runs")
        print(
            json.dumps(
                {
                    "run_id": result["run_id"],
                    "path": str(path),
                    "created": created,
                    **result["summary"],
                }
            )
        )
    elif args.command == "package":
        result = _load(args.out / "runs" / args.run_id / "result.json")
        built = package.build(result, policy, args.version)
        path = args.out / "packages" / f"discovery-package-{args.version}.json"
        if path.exists():
            print(f"Package {args.version} already exists; bump the version.", file=sys.stderr)
            return 1
        _write(path, built)
        print(
            json.dumps(
                {
                    "path": str(path),
                    "functions": len(built["functions"]),
                    "experimental": len(built["experimental"]),
                }
            )
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
