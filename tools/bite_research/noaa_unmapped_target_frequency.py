"""Offline exact declared-target inventory; no catch-as-intent or diet assignments."""

from __future__ import annotations

import hashlib
import io
import json
import re
import zipfile
from collections import Counter, defaultdict
from pathlib import Path

from . import noaa_recent_pilot as recent
from . import noaa_sessions as sessions


def factory(_source, key, kind, region, waterbody, **values):
    return {
        "unit_key": key,
        "kind": kind,
        "region": region,
        "rate_ready": values["rate_ready"],
        "local_date": values.get("local_date"),
        "context": values["context"],
    }


def observed_provenance(trip, catch_statuses, row, year):
    status = recent.imp_status(trip.get("imp_rec"), "imp_rec" in trip)
    original = recent.original_year(trip["id_code"])
    observed = status == "observed_explicit_zero" and all(
        s == "observed_explicit_zero" for s in catch_statuses
    )
    compatible = {
        "observed_explicit_zero",
        "unknown_absent_column",
        "unknown_blank",
        "unknown_missing_sentinel",
    }
    id_proof = (
        original == year
        and row["local_date"] is not None
        and status in compatible
        and all(s in compatible for s in catch_statuses)
    )
    missing = (recent.CORE_FIELDS | recent.PROTOCOL_FIELDS) - set(trip)
    blocking = missing - ({"imp_rec"} if id_proof else set())
    return (observed or id_proof) and original == year and not blocking


def archive_counts(payload, year):
    counters = defaultdict(Counter)
    parties = defaultdict(lambda: defaultdict(set))
    total = synthetic = 0
    seen = set()
    with zipfile.ZipFile(io.BytesIO(payload)) as archive:
        if sum(a.file_size for a in archive.infolist()) > sessions.UNPACKED_LIMIT:
            raise ValueError("Unpacked limit")
        members = {}
        for name in archive.namelist():
            m = re.fullmatch(
                r"(trip|catch)_" + str(year) + r"([1-6])\.csv", Path(name).name.lower()
            )
            if m:
                k = (m[1], int(m[2]))
                if k in members:
                    raise ValueError("Repeated wave member")
                members[k] = name
        waves = sorted({w for _, w in members})
        if not waves:
            raise ValueError("No year partitions")
        for wave in waves:
            if not all((k, wave) in members for k in ["trip", "catch"]):
                raise ValueError("Missing pair")
            trips = list(sessions.csv_rows(archive, members["trip", wave], recent.CORE_FIELDS))
            catches = list(
                sessions.csv_rows(
                    archive, members["catch", wave], {"id_code", "sp_code", "tot_cat"}
                )
            )
            raw = {sessions.hashed(f"noaa_mrip|{year}|{wave}|{t['id_code']}"): t for t in trips}
            statuses = defaultdict(set)
            for c in catches:
                statuses[c["id_code"]].add(recent.imp_status(c.get("imp_rec"), "imp_rec" in c))
            rows, excluded = sessions.normalize(trips, catches, factory, year=year, wave=wave)
            synthetic += excluded
            for row in rows:
                if row["unit_key"] in seen:
                    raise ValueError("Repeated interview across partitions")
                seen.add(row["unit_key"])
                total += 1
                trip = raw[row["unit_key"]]
                observed = observed_provenance(trip, statuses[trip["id_code"]], row, year)
                ctx = row["context"]
                party = ctx["party_cluster_hash"]
                pairs = set(
                    zip(ctx["source_target_codes"], ctx["source_target_labels"], strict=True)
                )
                for pair in pairs:
                    c = counters[pair]
                    c["raw_target_interviews"] += 1
                    c["protocol_ready_interviews"] += row["rate_ready"]
                    c["observed_same_collection_year_interviews"] += observed
                    c["strict_ready_observed_interviews"] += observed and row["rate_ready"]
                    c["raw_party_missing_interviews"] += party is None
                    if party:
                        parties[pair]["raw_party_clusters"].add(party)
                        if row["rate_ready"]:
                            parties[pair]["protocol_ready_party_clusters"].add(party)
                        if observed and row["rate_ready"]:
                            parties[pair]["strict_ready_observed_party_clusters"].add(party)
    result = []
    for (code, label), count in counters.items():
        result.append(
            {
                "source_code": code,
                "source_label": label,
                **dict(count),
                **{
                    k: len(parties[(code, label)].get(k, set()))
                    for k in [
                        "raw_party_clusters",
                        "protocol_ready_party_clusters",
                        "strict_ready_observed_party_clusters",
                    ]
                },
            }
        )
    return result, {
        "year": year,
        "interview_units": total,
        "excluded_synthetic_effort": synthetic,
        "declared_target_code_label_pairs": len(result),
    }


def generic_reason(row):
    label = row.get("source_label") or ""
    code = row["source_code"].removeprefix("noaa_sp_code:")
    if re.search(r"GENUS|FAMILY|UNIDENTIFIED|UNSPECIFIED", label):
        return "source_explicit_generic_label"
    if code.endswith("00"):
        return "source_code_generic_level_requires_dictionary_review"
    if label == "TILAPIA":
        return "source_unspecified_tilapia_not_an_exact_species"
    return None


def run(repo_root):
    root = Path(repo_root)
    base = root / "tools/bite_research"
    specs = []
    for manifest, job in [
        ("noaa_historical_pilot_snapshot_20261130.json", "noaa-historical-pilot-20261130"),
        ("noaa_recent_pilot_snapshot_20261130.json", "noaa-recent-pilot-20261130"),
    ]:
        specs.extend(
            {**a, "path": "research-data/" + job + "/" + a["path"]}
            for a in json.loads((base / manifest).read_text())["archives"]
        )
    specs.append(
        {
            "year": 2024,
            "path": "research-data/noaa-20261130/ps_2024_csv.zip",
            "sha256": "3e6a4e3436b5a102236627c4450a70f07be77f31d9b64e4f6f4962052f2e4e89",
        }
    )
    if len({a["year"] for a in specs}) != 6:
        raise ValueError("Year selection duplicate")
    # Validate all archives and the original-year protocol before computing any result.
    if (
        hashlib.sha256((root / "research-data/noaa-20261130/readme.pdf").read_bytes()).hexdigest()
        != recent.READ_ME_SHA
    ):
        raise ValueError("Readme changed")
    for a in specs:
        p = root / a["path"]
        if hashlib.sha256(p.read_bytes()).hexdigest() != a["sha256"]:
            raise ValueError("Archive changed")
    mapping = json.loads((base / "noaa_target_review.json").read_text())["mappings"]
    approved = {
        ("noaa_sp_code:" + m["source_code"], m["expected_source_label"]): m for m in mapping
    }
    combined = defaultdict(Counter)
    per_year = defaultdict(list)
    audits = []
    for a in sorted(specs, key=lambda a: a["year"]):
        rows, audit = archive_counts((root / a["path"]).read_bytes(), a["year"])
        audits.append(audit)
        for r in rows:
            pair = r["source_code"], r["source_label"]
            per_year[pair].append({"year": a["year"], **r})
            combined[pair].update({k: v for k, v in r.items() if isinstance(v, int)})
    output = []
    for pair, count in combined.items():
        output.append(
            {
                "source_code": pair[0],
                "source_label": pair[1],
                **dict(count),
                "exact_mapping_status": "reviewed_exact_source_target"
                if pair in approved
                else "UNMAPPED_no_scientific_or_diet_assignment",
                "reviewed_scientific_name": approved[pair]["scientific_name"]
                if pair in approved
                else None,
                "per_year": per_year[pair],
            }
        )
    output.sort(
        key=lambda r: (
            -r["strict_ready_observed_party_clusters"],
            -r["raw_target_interviews"],
            r["source_code"],
            r["source_label"] or "",
        )
    )
    unmapped = [r for r in output if r["exact_mapping_status"].startswith("UNMAPPED")]
    exact = [r for r in unmapped if generic_reason(r) is None]
    return {
        "archives": specs,
        "top30_unmapped_nongeneric_source_labels": exact[:30],
        "unmapped_generic_labels": [
            {**r, "generic_reason": generic_reason(r)} for r in unmapped if generic_reason(r)
        ],
        "year_audits": audits,
        "all_exact_target_pairs": output,
        "top30_unmapped_by_strict_observed_party_clusters": unmapped[:30],
        "top30_unmapped_by_raw_interviews": sorted(
            unmapped, key=lambda r: (-r["raw_target_interviews"], r["source_code"])
        )[:30],
    }
