"""Dataset catalogue, unified observation store and suitability audit."""

from __future__ import annotations

import hashlib
import json
import sqlite3
from collections import Counter, defaultdict
from dataclasses import dataclass
from pathlib import Path

from . import adapters
from .schema import FITTING_BLOCKERS, SCHEMA_VERSION, Observation, modelling_exposure

STORE_FORMAT = "fishtactix.discovery-store/v1"
AUDIT_FORMAT = "fishtactix.discovery-dataset-audit/v1"

# Blockers that allow research fitting but forbid shipping a derived function.
RELEASE_BLOCKERS = frozenset({"licence_unresolved"})


@dataclass(frozen=True)
class Dataset:
    id: str
    path: str
    adapter: str
    licence: str | None
    citation: str
    study_group: str


CATALOGUE = (
    Dataset(
        "turunen2026-pike-cpue",
        "primary-studies/pike-survey.json",
        "from_pike_survey",
        "CC BY 4.0",
        "Turunen et al. 2026, doi:10.1111/fme.70090; data doi:10.6084/m9.figshare.28430537.v1",
        "turunen-finland",
    ),
    Dataset(
        "turunen2022-perch-ice",
        "primary-studies/perch-ice-audit.json",
        "from_perch_ice",
        "CC BY 4.0",
        "Turunen et al., doi:10.1111/fme.12603; data doi:10.6084/m9.figshare.20065646.v1",
        "turunen-finland",
    ),
    Dataset(
        "karlsson2025-byviken",
        "primary-studies/byviken-audit.json",
        "from_byviken",
        "CC BY 4.0",
        "Karlsson, Andersson and Sundblad, doi:10.1093/tafafs/vnaf053; "
        "data doi:10.5281/zenodo.15662958",
        "slu-byviken",
    ),
    Dataset(
        "baltic-pike-osf-cfj7x",
        "primary-studies/baltic-pike-audit.json",
        "from_baltic_pike",
        None,
        "doi:10.1111/fme.12769; https://osf.io/cfj7x/ (deposit licence unspecified)",
        "baltic-germany",
    ),
    Dataset(
        "lucas2026-pike-learning",
        "primary-studies/pike-learning-audit.json",
        "from_pike_learning",
        "CC BY 4.0",
        "Lucas et al. 2026, doi:10.1111/fme.70108; data doi:10.6084/m9.figshare.33425521.v1",
        "lucas-germany",
    ),
)


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def canonical(value) -> str:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def load_catalogue(root: Path, catalogue=CATALOGUE):
    """Load every available catalogued dataset; missing inputs are reported, not skipped."""
    loaded, missing = {}, []
    for ds in catalogue:
        path = root / ds.path
        if not path.exists():
            missing.append(ds.id)
            continue
        prepared = json.loads(path.read_text(encoding="utf-8"))
        rows = getattr(adapters, ds.adapter)(prepared)
        if any(o.source_id != ds.id for o in rows):
            raise ValueError(f"Adapter source id mismatch for {ds.id}")
        loaded[ds.id] = {"dataset": ds, "input_sha256": sha256_file(path), "rows": rows}
    return loaded, missing


def content_hash(observations) -> str:
    digest = hashlib.sha256()
    for payload in sorted(canonical(o.to_dict()) for o in observations):
        digest.update(payload.encode())
        digest.update(b"\n")
    return digest.hexdigest()


def build_store(root: Path, output: Path, catalogue=CATALOGUE):
    """Write the unified observation store atomically and return its manifest."""
    loaded, missing = load_catalogue(root, catalogue)
    observations = [o for item in loaded.values() for o in item["rows"]]
    ids = [o.observation_id for o in observations]
    if len(ids) != len(set(ids)):
        raise ValueError("Duplicate observation identifiers")
    manifest = {
        "format": STORE_FORMAT,
        "observation_schema": SCHEMA_VERSION,
        "content_sha256": content_hash(observations),
        "observations": len(observations),
        "missing_datasets": missing,
        "datasets": {
            k: {
                "input": v["dataset"].path,
                "input_sha256": v["input_sha256"],
                "licence": v["dataset"].licence,
                "citation": v["dataset"].citation,
                "study_group": v["dataset"].study_group,
                "rows": len(v["rows"]),
            }
            for k, v in sorted(loaded.items())
        },
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    tmp = output.with_suffix(".tmp")
    tmp.unlink(missing_ok=True)
    con = sqlite3.connect(tmp)
    try:
        con.executescript(
            """
            CREATE TABLE metadata(key TEXT PRIMARY KEY, payload TEXT NOT NULL);
            CREATE TABLE observations(
                id TEXT PRIMARY KEY, source_id TEXT NOT NULL, evidence_kind TEXT NOT NULL,
                scientific_name TEXT NOT NULL, payload TEXT NOT NULL);
            CREATE INDEX observations_kind ON observations(evidence_kind, scientific_name);
            """
        )
        con.executemany(
            "INSERT INTO observations VALUES (?,?,?,?,?)",
            sorted(
                (
                    o.observation_id,
                    o.source_id,
                    o.evidence_kind,
                    o.scientific_name,
                    canonical(o.to_dict()),
                )
                for o in observations
            ),
        )
        con.execute("INSERT INTO metadata VALUES ('manifest', ?)", (canonical(manifest),))
        con.commit()
    finally:
        con.close()
    tmp.replace(output)
    return manifest


def read_store(path: Path):
    """Return (manifest, observation dicts) and verify the stored content hash."""
    con = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    try:
        manifest = json.loads(
            con.execute("SELECT payload FROM metadata WHERE key='manifest'").fetchone()[0]
        )
        rows = [json.loads(p) for (p,) in con.execute("SELECT payload FROM observations")]
    finally:
        con.close()
    digest = hashlib.sha256()
    for payload in sorted(canonical(r) for r in rows):
        digest.update(payload.encode())
        digest.update(b"\n")
    if digest.hexdigest() != manifest["content_sha256"]:
        raise ValueError("Observation store content hash mismatch")
    return manifest, rows


def _coverage(rows: list[Observation]):
    keys = sorted({k for o in rows for k in o.covariates})
    out = {}
    for key in keys:
        present = [o.covariates[key] for o in rows if key in o.covariates]
        out[key] = {
            "available_rows": len(present),
            "missing_rows": len(rows) - len(present),
            "statuses": dict(sorted(Counter(c.status for c in present).items())),
            "unit": present[0].unit,
        }
    return out


def assess(rows: list[Observation], licence, policy) -> dict:
    """Suitability of one dataset's angling sessions for outcome modelling."""
    sessions = [o for o in rows if o.evidence_kind == "angling_session"]
    kinds = Counter(o.evidence_kind for o in rows)
    if not sessions:
        return {
            "evidence_kinds": dict(sorted(kinds.items())),
            "modelling_role": "context_only",
            "suitability": "not_an_angling_outcome",
            "reasons": ["No angling sessions: usable only as abundance context, not as bite rate."],
        }
    blockers = Counter(b for o in sessions for b in o.blockers)
    offsets = [o for o in sessions if modelling_exposure(o) is not None]
    waterbodies = {o.waterbody_key for o in sessions}
    dates = {o.local_date for o in sessions if o.local_date}
    years = {d[:4] for d in dates}
    countries = {o.country for o in sessions}
    reasons = []
    fitting = sorted(set(blockers) & FITTING_BLOCKERS)
    if fitting:
        suitability = "blocked"
        reasons.append(f"Fitting blocked until reviewed: {', '.join(fitting)}.")
    elif not offsets:
        suitability = "no_measured_effort"
        reasons.append("No row-measured effort: catch rates cannot use an exposure offset.")
    elif len(waterbodies) < policy["min_groups_per_scheme"]:
        suitability = "within_waterbody_only"
        reasons.append(
            f"{len(waterbodies)} waterbody group(s) < {policy['min_groups_per_scheme']}: "
            "transfer to other waterbodies cannot be validated."
        )
    else:
        suitability = "cross_waterbody_ready"
    release = []
    if licence is None or set(blockers) & RELEASE_BLOCKERS:
        release.append("licence_unresolved")
    schemes = {
        "waterbody": len(waterbodies) >= policy["min_groups_per_scheme"],
        "time": len(years) >= 2 or len(dates) >= policy["min_groups_per_scheme"],
        "region": len(countries) >= 2,
        "source": False,
    }
    return {
        "evidence_kinds": dict(sorted(kinds.items())),
        "modelling_role": "angling_outcome",
        "suitability": suitability,
        "reasons": reasons,
        "release_blockers": release,
        "sessions": len(sessions),
        "zero_catch_sessions": sum(o.catch_count == 0 for o in sessions),
        "catch_count": sum(o.catch_count for o in sessions),
        "effort_bases": dict(sorted(Counter(o.effort_basis for o in sessions).items())),
        "effort_units": sorted({o.effort_unit for o in sessions if o.effort_unit}),
        "rows_with_offset": len(offsets),
        "waterbodies": len(waterbodies),
        "countries": sorted(countries),
        "dates": len(dates),
        "years": sorted(years),
        "rows_without_date": sum(o.local_date is None for o in sessions),
        "rows_with_clock_time": sum(o.local_start_minute is not None for o in sessions),
        "rows_with_timezone": sum(o.timezone is not None for o in sessions),
        "rows_with_coordinates": sum(o.latitude is not None for o in sessions),
        "species": sorted({o.scientific_name for o in sessions}),
        "blockers": dict(sorted(blockers.items())),
        "validation_schemes_available": schemes,
        "covariates": _coverage(sessions),
    }


def population_summary(path: Path) -> dict | None:
    if not path.exists():
        return None
    con = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    try:
        by = defaultdict(lambda: {"rows": 0, "locations": set()})
        for provider, name, rows, locations in con.execute(
            "SELECT l.provider, e.scientific_name, COUNT(*), COUNT(DISTINCT e.location_id) "
            "FROM evidence e JOIN locations l ON l.id=e.location_id "
            "GROUP BY l.provider, e.scientific_name"
        ):
            by[provider]["rows"] += rows
            by[provider].setdefault("species", {})[name] = {"rows": rows, "locations": locations}
        span = con.execute("SELECT MIN(observed_date), MAX(observed_date) FROM evidence").fetchone()
    finally:
        con.close()
    return {
        "input": path.name,
        "input_sha256": sha256_file(path),
        "evidence_kind": "population_survey",
        "modelling_role": "abundance_context",
        "suitability": "not_an_angling_outcome",
        "reasons": [
            "Standardised survey indices (NPUE/WPUE, IPR input counts) describe relative "
            "abundance with survey gear; they are not rod-and-line bite rates.",
            "Usable as a waterbody-level biological covariate only after linking survey "
            "locations to the same waterbody as angling sessions.",
        ],
        "date_span": list(span),
        "providers": {
            p: {"rows": v["rows"], "species": dict(sorted(v["species"].items()))}
            for p, v in sorted(by.items())
        },
    }


def audit(root: Path, policy, catalogue=CATALOGUE) -> dict:
    loaded, missing = load_catalogue(root, catalogue)
    datasets = {}
    for key, item in sorted(loaded.items()):
        ds = item["dataset"]
        datasets[key] = {
            "input": ds.path,
            "input_sha256": item["input_sha256"],
            "licence": ds.licence,
            "citation": ds.citation,
            "study_group": ds.study_group,
            **assess(item["rows"], ds.licence, policy),
        }
    by_species = defaultdict(list)
    for key, d in datasets.items():
        if d["modelling_role"] == "angling_outcome":
            for name in d["species"]:
                by_species[name].append(key)
    return {
        "format": AUDIT_FORMAT,
        "policy_version": policy["version"],
        "missing_datasets": missing,
        "evidence_separation": {
            "presence": "No presence-only dataset is loaded; presence never enters count models.",
            "population_survey": "Survey gear indices; abundance context only.",
            "angling_session": "Rod-and-line outcomes with zeros and effort; model response.",
        },
        "datasets": datasets,
        "population_surveys": population_summary(root / "population.sqlite"),
        "angling_datasets_by_species": {k: sorted(v) for k, v in sorted(by_species.items())},
        "fit_ready_datasets_by_species": {
            name: sorted(k for k in keys if datasets[k]["suitability"] == "cross_waterbody_ready")
            for name, keys in sorted(by_species.items())
        },
    }


def audit_markdown(report) -> str:
    lines = [
        "# Аудит наборов данных — Statistical Discovery Engine",
        "",
        f"Политика доказательств: {report['policy_version']}. Отчёт сгенерирован автоматически.",
        "",
        "| Набор | Роль | Пригодность | Сессии | Нули | Водоёмы | Усилие | Блокеры |",
        "| --- | --- | --- | ---: | ---: | ---: | --- | --- |",
    ]
    for key, d in report["datasets"].items():
        lines.append(
            "| {} | {} | {} | {} | {} | {} | {} | {} |".format(
                key,
                d["modelling_role"],
                d["suitability"],
                d.get("sessions", "—"),
                d.get("zero_catch_sessions", "—"),
                d.get("waterbodies", "—"),
                ", ".join(f"{k}: {v}" for k, v in d.get("effort_bases", {}).items()) or "—",
                ", ".join(sorted(d.get("blockers", {}))) or "—",
            )
        )
    lines += ["", "## Готовые к подбору наборы по видам", ""]
    for name, keys in report["fit_ready_datasets_by_species"].items():
        lines.append(f"- *{name}*: {', '.join(keys) if keys else 'нет'}")
    pop = report["population_surveys"]
    if pop:
        lines += [
            "",
            "## Популяционные обследования",
            "",
            f"`{pop['input']}`: роль — {pop['modelling_role']}; "
            + "; ".join(f"{p}: {v['rows']} строк" for p, v in pop["providers"].items())
            + ". Не используются как отклик модели клёва.",
        ]
    if report["missing_datasets"]:
        lines += ["", f"Нет локальных входов: {', '.join(report['missing_datasets'])}."]
    return "\n".join(lines) + "\n"


def observations_from_dicts(rows) -> list[Observation]:
    """Rebuild typed observations from store payloads (validation runs again)."""
    from .schema import Covariate

    out = []
    for r in rows:
        out.append(
            Observation(
                **{
                    k: r[k]
                    for k in (
                        "source_id",
                        "source_key",
                        "evidence_kind",
                        "scientific_name",
                        "country",
                        "waterbody_key",
                        "method",
                        "local_date",
                        "local_start_minute",
                        "local_end_minute",
                        "timezone",
                        "latitude",
                        "longitude",
                        "location_status",
                        "site_key",
                        "sampling_stratum",
                        "catch_count",
                        "effort",
                        "effort_unit",
                        "effort_basis",
                    )
                },
                clusters=r["clusters"],
                covariates={k: Covariate(**v) for k, v in r["covariates"].items()},
                measures=r["measures"],
                blockers=tuple(r["blockers"]),
            )
        )
    return out
