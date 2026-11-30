"""Audit existing sessions and a bounded, pinned expansion corpus without fitting models.

python3 -m tools.bite_research.session_corpus [--fetch]
Optional RData inspection: install requirements-rds.txt. Raw data stay in research-data.
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import math
import re
import urllib.parse
import urllib.request
import warnings
import zipfile
from collections import Counter, defaultdict
from datetime import datetime, time, timedelta
from pathlib import Path

from .discovery import datasets
from .discovery.schema import FITTING_BLOCKERS, modelling_exposure

HERE = Path(__file__).resolve().parent
CATALOGUE = HERE / "session_sources.json"
ROOT = HERE.parents[1] / "research-data"
SPECIES = {
    "bream": "Abramis brama",
    "roach": "Rutilus rutilus",
    "rudd": "Scardinius erythrophthalmus",
    "carp": "Cyprinus carpio",
    "tench": "Tinca tinca",
    "white bream": "Blicca bjoerkna",
    "perch": "Perca fluviatilis",
    "pike": "Esox lucius",
}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def verify(data, asset):
    if len(data) != asset["bytes"] or digest(data) != asset["sha256"]:
        raise ValueError(f"Source bytes changed: {asset['path']}")


def _get(url, limit):
    if urllib.parse.urlsplit(url).scheme != "https":
        raise ValueError("HTTPS required")
    with urllib.request.urlopen(url, timeout=30) as response:  # noqa: S310
        if urllib.parse.urlsplit(response.url).scheme != "https":
            raise ValueError("Insecure redirect")
        data = response.read(limit + 1)
    if len(data) > limit:
        raise ValueError("Download size cap exceeded")
    return data


def fetch_asset(root, asset):
    """Use a public article's shared OSF view link; never store that view parameter."""
    path = root / asset["path"]
    if path.exists():
        verify(path.read_bytes(), asset)
        return False
    url = asset["url"]
    if article := asset.get("published_view_article"):
        text = _get(article, 2_000_000).decode()
        match = re.search(r"osf\.io/kecb2/\?view_only=([a-f0-9]{32})", text)
        if not match:
            raise ValueError("Published OSF view link unavailable; no alternate access attempted")
        url += "?view_only=" + match[1]
    data = _get(url, asset["bytes"])
    verify(data, asset)
    path.parent.mkdir(parents=True, exist_ok=True)
    pending = path.with_suffix(path.suffix + ".download")
    try:
        pending.write_bytes(data)
        pending.replace(path)
    finally:
        pending.unlink(missing_ok=True)
    return True


def csv_rows(data):
    return list(csv.DictReader(io.StringIO(data.decode("utf-8-sig"))))


def number(value, *, integer=False):
    n = float(value)
    if not math.isfinite(n) or n < 0 or (integer and not n.is_integer()):
        raise ValueError("Invalid nonnegative measurement")
    return int(n) if integer else n


def union_seconds(intervals):
    end = None
    total = 0.0
    for a, b in sorted(intervals):
        if b <= a:
            raise ValueError("Nonpositive effort interval")
        total += max(0.0, (b - max(a, end or a)).total_seconds())
        end = max(b, end or b)
    return total


def monk_audit(effort, captures):
    """Build daily candidates; overlapping rods do not duplicate fish or person time.

    Unknown timestamps quarantine every day of that fisher/site. Unmatched or unidentified
    catches quarantine their day. No rod allocation is invented for an unknown rod.
    """
    cells = defaultdict(list)
    intervals = defaultdict(list)
    rods = defaultdict(list)
    for row in effort:
        a = datetime.strptime(row["Begin.Date"] + " " + row["Begin.Time"], "%d.%m.%Y %H:%M")
        b = datetime.strptime(row["End.Date"] + " " + row["End.Time"], "%d.%m.%Y %H:%M")
        if b <= a:
            raise ValueError("Nonpositive source effort")
        pair = (row["Fisher"], row["Site"])
        intervals[pair].append((a, b))
        rods[(*pair, row["Rod"].lower())].append((a, b))
        while a < b:
            boundary = datetime.combine(a.date() + timedelta(days=1), time())
            end = min(b, boundary)
            cells[(*pair, a.date().isoformat())].append((a, end))
            a = end
    bad_pairs, bad_cells = set(), set()
    overlaps = 0
    duplicate_rods = sum(len(spans) - len(set(spans)) for spans in rods.values())
    for rod, spans in rods.items():
        for i, (a, b) in enumerate(spans):
            for c, d in spans[i + 1 :]:
                start, end = max(a, c), min(b, d)
                if start >= end:
                    continue
                overlaps += 1
                while start < end:
                    bad_cells.add((*rod[:2], start.date().isoformat()))
                    start = datetime.combine(start.date() + timedelta(days=1), time())
    landed, lost = defaultdict(Counter), defaultdict(Counter)
    joins = Counter()
    for row in captures:
        pair = (row["Fisher"], row["Site"])
        try:
            moment = datetime.strptime(row["Capture Time"], "%Y-%m-%d %H:%M:%S")
        except ValueError:
            joins["unknown_time"] += 1
            bad_pairs.add(pair)
            continue
        cell = (*pair, moment.date().isoformat())
        active = any(a <= moment <= b for a, b in intervals.get(pair, []))
        species = SPECIES.get(row["Species Captured"])
        if not active or cell not in cells or species is None:
            joins["outside_effort" if not active or cell not in cells else "unknown_taxon"] += 1
            bad_cells.add(cell)
            continue
        fate = row["Landed or Lost"].lower()
        if fate not in ("landed", "lost"):
            raise ValueError("Unknown landing outcome")
        (landed if fate == "landed" else lost)[cell][species] += 1
        joins["matched_once"] += 1
    records = []
    for key, spans in sorted(cells.items()):
        if key[:2] in bad_pairs or key in bad_cells:
            continue
        rod_seconds = sum((b - a).total_seconds() for a, b in spans)
        presence_seconds = union_seconds(spans)
        records.append(
            {
                "session_key": digest(("monk2017|" + "|".join(key)).encode()),
                "waterbody_key": "DE:kleiner-doellnsee",
                "site_key": key[1],
                "local_date": key[2],
                "rod_effort_seconds": rod_seconds,
                "person_presence_seconds": presence_seconds,
                "mean_active_rods": rod_seconds / presence_seconds,
                "landed": {s: landed[key][s] for s in SPECIES.values()},
                "lost": dict(sorted(lost[key].items())),
                "timezone": None,
                "eligible_for_release": False,
            }
        )
    return {
        "effort_rows": len(effort),
        "capture_rows": len(captures),
        "raw_rod_hours": sum(
            (b - a).total_seconds() / 3600 for ss in cells.values() for a, b in ss
        ),
        "daily_fisher_site_cells": len(cells),
        "duplicate_rod_intervals": duplicate_rods,
        "overlapping_rod_pairs": overlaps,
        "join_status": dict(joins),
        "quarantined_cells": len(cells) - len(records),
        "candidate_daily_sessions": len(records),
        "candidate_species_outcome_rows": len(records) * len(SPECIES),
        "waterbodies": 1,
        "species": {
            s: {
                "landed": sum(r["landed"][s] for r in records),
                "zero_daily_sessions": sum(r["landed"][s] == 0 for r in records),
            }
            for s in SPECIES.values()
        },
        "readiness": "within_waterbody_candidates_exposure_review_required",
        "limitations": [
            "Daily fisher/site units, not original rods or independent fish observations.",
            "Rod time and person presence are distinct; no effort scale chosen for pooling.",
            "Bycatch on carp/tench tackle is not species-directed effort.",
            "Baited sites; no assumption of natural forage or measured vegetation/oxygen.",
            "No coordinate CRS or timezone inferred; excluded cells may be nonrandom.",
        ],
        "records": records,
    }


def escanaba_audit(canonical, views):
    """Use incidental-catch view once, never sum overlapping species-targeted files."""
    keys = [(r["date"], r["party"], r["start"], r["end"]) for r in canonical]
    if len(keys) != len(set(keys)):
        raise ValueError("Duplicate canonical trip key; manual review required")
    for row in canonical:
        if number(row["effort"]) <= 0:
            raise ValueError("Nonpositive angler-hour effort")
        number(row["wae"], integer=True)
        number(row["musky"], integer=True)
    by_species = {}
    for species, field, target in [
        ("Sander vitreus", "wae", "walleye"),
        ("Esox masquinongy", "musky", "musky"),
    ]:
        selected = [r for r in canonical if r["target"] == target]
        by_species[species] = {
            "all_trip_outcomes": len(canonical),
            "all_trip_zero_outcomes": sum(number(r[field]) == 0 for r in canonical),
            "exclusively_targeted_trips": len(selected),
            "exclusively_targeted_zeros": sum(number(r[field]) == 0 for r in selected),
        }
    canonical_keys = set(keys)
    view_summary = {}
    for name, rows in views.items():
        vk = {(r["date"], r["party"], r["start"], r["end"]) for r in rows}
        view_summary[name] = {
            "rows": len(rows),
            "keys_in_canonical": len(vk & canonical_keys),
            "keys_not_in_canonical": len(vk - canonical_keys),
        }
    return {
        "unique_boat_trips": len(canonical),
        "waterbodies": 1,
        "date_span": [
            min(datetime.strptime(r["date"], "%m/%d/%y").date() for r in canonical).isoformat(),
            max(datetime.strptime(r["date"], "%m/%d/%y").date() for r in canonical).isoformat(),
        ],
        "effort_unit": "angler_hours_per_boat_trip",
        "species": by_species,
        "target_categories": dict(sorted(Counter(r["target"] for r in canonical).items())),
        "overlapping_views": view_summary,
        "raw_fields": sorted(canonical[0]),
        "readiness": "single_waterbody_licence_and_source_view_review",
        "limitations": [
            "Published paper reports 2005 walleye-only trips; canonical file contains 2006.",
            "Species-specific views differ; no fabricated merged supersample.",
            "Data licence not stated in public node metadata; article CC BY is not assumed for files.",
            "Party is a trip/permit code, not a persistent angler identity.",
            "Pressure/wind/illumination source fields require unit and derivation review.",
        ],
    }


def iznajar_audit(data):
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        if len(z.infolist()) > 30 or sum(f.file_size for f in z.infolist()) > 10_000_000:
            raise ValueError("Unexpected archive size")
        contests = csv_rows(z.read("data/competitions_2008_2025.csv"))
        counts = csv_rows(z.read("data/competition_counts_2008_2025.csv"))
        quality = csv_rows(z.read("data/water_quality_Iznajar_1994_2025.csv"))
        levels = csv_rows(z.read("data/water_level_Iznajar_2007_2025.csv"))
    dates = {r["contest_date"] for r in contests}
    if len(dates) != len(contests) or any(r["contest_date"] not in dates for r in counts):
        raise ValueError("Competition date mismatch")
    for row in counts:
        number(row["n_carp"], integer=True)
        number(row["n_barbel"], integer=True)
    return {
        "competition_units": len(contests),
        "species_count_competitions": len(counts),
        "angler_participations": sum(number(r["anglers"], integer=True) for r in contests),
        "species": ["Cyprinus carpio", "Luciobarbus sclateri"],
        "waterbodies": 1,
        "zero_catch_percent_reported_competitions": sum(r["zero_pct"] != "" for r in contests),
        "water_quality_rows": len(quality),
        "water_quality_parameters": sorted({r["NOMBRE"] for r in quality}),
        "water_level_days": len(levels),
        "duration_basis": "all_competitions_four_hours_per_source_protocol",
        "readiness": "competition_aggregate_context_separate_response_required",
        "limitations": [
            "Angler participations are not individual session rows; no pseudo-expansion.",
            "Mass, species counts and zero percentages are separate outcomes.",
            "Water-quality samples are not simultaneous per-angler measurements.",
        ],
    }


def kaunas_audit(path):
    try:
        import rdata
    except ImportError:
        return {"readiness": "optional_reader_missing", "requires": "requirements-rds.txt"}
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", UserWarning)
        frame = rdata.read_rda(path)["catch_id"]
    taxa = [
        "Silver_bream",
        "Bream",
        "Žiobris",
        "Pugžlys",
        "Roach",
        "Perch",
        "Karosas",
        "Šamas",
        "Šapalas",
        "Pikeperch",
        "Karpis",
        "Lydeka",
        "Salatis",
        "Raude",
    ]
    mass = frame[taxa].astype(float)
    duration = frame["duration"].astype(float)
    if mass.isna().any().any() or (mass < 0).any().any():
        raise ValueError("Invalid reported catch mass")
    return {
        "interview_rows": len(frame),
        "taxon_columns": len(taxa),
        "all_taxon_zero_mass_rows": int((mass.sum(axis=1) == 0).sum()),
        "rows_with_positive_duration": int((duration.notna() & (duration > 0)).sum()),
        "date_fields": [c for c in frame.columns if "date" in c.lower()],
        "waterbodies": 1,
        "year_values": sorted(set(frame["year"].astype(str))),
        "source_taxon_columns": taxa,
        "readiness": "mass_response_only_no_daily_date_licence_review",
        "limitations": [
            "Source response is grams, not integer fish counts.",
            "Year and season do not allow daily weather or lunar reconstruction.",
            "No repository licence; article/supplement terms require separate verification.",
            "Taxon aliases and interview censoring/completed-trip status need source review.",
        ],
    }


def symons_audit(rows):
    lakes = defaultdict(list)
    for row in rows:
        lakes[row["LakeID"]].append(row)
    return {
        "sampled_fish_rows": len(rows),
        "lake_ids": len(lakes),
        "species_source_labels": dict(sorted(Counter(r["Species"] for r in rows).items())),
        "unique_lake_cpue_values": {
            lake: sorted({number(r["CPUEfperh"]) for r in group})
            for lake, group in sorted(lakes.items())
        },
        "measured_fields": ["surface.temp.c", "doc.mgL", "chla.ugL", "TN.mgL", "TP.mgL"],
        "readiness": "lake_rate_context_count_effort_frame_missing",
        "limitations": [
            "CPUE is repeated on fish rows; not independent session responses.",
            "Raw file has 22 lake IDs whereas publication description says 21 populations.",
            "Sampled-fish count is not necessarily total catch; do not infer effort as count/CPUE.",
            "No zero-session frame or measured duration in the exported table.",
        ],
    }


def existing_summary(root):
    loaded, missing = datasets.load_catalogue(root)
    sessions = [
        o for v in loaded.values() for o in v["rows"] if o.evidence_kind == "angling_session"
    ]
    ready = [
        o for o in sessions if not set(o.blockers) & FITTING_BLOCKERS and modelling_exposure(o)
    ]
    requested = {
        "position_within_waterbody": lambda o: o.site_key is not None,
        "depth": lambda o: "depth" in o.covariates or "water_depth" in o.covariates,
        "vegetation": lambda o: "vegetation" in o.covariates,
        "forage": lambda o: "forage" in o.covariates,
        "oxygen": lambda o: any("oxygen" in k for k in o.covariates),
        "transparency": lambda o: "secchi_depth" in o.covariates,
        "coordinates": lambda o: o.latitude is not None,
        "clock_time": lambda o: o.local_start_minute is not None,
    }
    return {
        "existing_session_rows": len(sessions),
        "input_sha256": {k: v["input_sha256"] for k, v in sorted(loaded.items())},
        "usable_measured_effort_rows": len(ready),
        "usable_zero_catch_rows": sum(o.catch_count == 0 for o in ready),
        "usable_species": dict(sorted(Counter(o.scientific_name for o in ready).items())),
        "usable_covariate_coverage": datasets._coverage(ready),
        "requested_factor_rows": {k: sum(test(o) for o in ready) for k, test in requested.items()},
        "all_requested_factors_joint_rows": sum(
            all(t(o) for t in requested.values()) for o in ready
        ),
        "missing_datasets": missing,
        "note": "Rows, sites, species outcomes, sources and independent waterbodies are distinct units.",
    }


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
    tmp.replace(path)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=ROOT)
    parser.add_argument("--fetch", action="store_true")
    args = parser.parse_args(argv)
    catalogue = json.loads(CATALOGUE.read_text())
    root = args.data / "session-expansion"
    assets = [f for s in catalogue["sources"] for f in s["files"]]
    if sum(f["bytes"] for f in assets) > 10_000_000:
        raise ValueError("Expansion budget exceeded; review catalogue")
    for asset in assets:
        path = root / asset["path"]
        if args.fetch:
            fetch_asset(root, asset)
        if not path.exists():
            raise FileNotFoundError(f"Missing {asset['path']}; run --fetch")
        verify(path.read_bytes(), asset)

    def read(path):
        return csv_rows((root / path).read_bytes())

    monk = monk_audit(read("monk2018/effort.csv"), read("monk2018/catch.csv"))
    records = monk.pop("records")
    write_json(
        root / "monk-daily-candidates.json", {"records": records, "eligible_for_release": False}
    )
    report = {
        "format": "fishtactix.session-corpus-audit/v1",
        "catalogue_sha256": digest(CATALOGUE.read_bytes()),
        "existing": existing_summary(args.data),
        "expansion": {
            "monk2017": monk,
            "escanaba2021": escanaba_audit(
                read("escanaba2021/incidental.csv"),
                {n: read(f"escanaba2021/{n}.csv") for n in ("walleye", "muskellunge")},
            ),
            "iznajar2026": iznajar_audit((root / "iznajar2026/zenodo_deposit.zip").read_bytes()),
            "kaunas2022": kaunas_audit(root / "kaunas2022/recrCatch_data.RData"),
            "symons2018": symons_audit(read("symons2018/data.csv")),
        },
        "downloaded_pinned_files": len(assets),
        "downloaded_pinned_bytes": sum(a["bytes"] for a in assets),
        "additional_screened_sources": catalogue["candidates"],
        "readiness_scope": "requested_full_joint_model_not_all_possible_partial_models",
        "active_functions_added": 0,
    }
    absent = [k for k, n in report["existing"]["requested_factor_rows"].items() if n == 0]
    report["sufficient_for_joint_multifactor_transfer"] = False if absent else None
    report["unobserved_requested_factors_in_existing_ready_sessions"] = absent
    write_json(root / "corpus-audit.json", report)
    print(
        json.dumps(
            {"existing": report["existing"], "expansion": report["expansion"]}, ensure_ascii=False
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
