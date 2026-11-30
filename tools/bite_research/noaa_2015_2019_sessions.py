"""Scoped deterministic year partitions of one pinned combined MRIP archive."""

from __future__ import annotations

import csv
import hashlib
import io
import json
import re
import zipfile
from collections import Counter
from pathlib import Path

from . import noaa_mixed_extension as mixed
from . import noaa_recent_pilot as recent
from . import noaa_sessions as sessions
from .noaa_2015_2019_pilot import COMPRESSED_CAP, MEMBER_CAP, UNPACKED_CAP

ROOT = Path(__file__).resolve().parents[2]
REVIEW = Path(__file__).with_suffix(".json")
JOB = "noaa-2015-2019-pilot-20261130"
YEAR_UNPACKED_CAP = 200_000_000


def year_partition(archive, year):
    """Copy exact member bytes, no rewritten headers or synthesized values."""
    selected = []
    for member in archive.infolist():
        match = re.fullmatch(
            r"(trip|catch)_" + str(year) + r"([1-6])\.csv", Path(member.filename).name.lower()
        )
        if match:
            selected.append((member, match[1], int(match[2])))
    if len(selected) != 12 or len({(kind, wave) for _, kind, wave in selected}) != 12:
        raise ValueError("Year needs six unique trip/catch pairs")
    if sum(m.file_size for m, _, _ in selected) > YEAR_UNPACKED_CAP:
        raise ValueError("Scoped year unpacked cap")
    output = io.BytesIO()
    evidence = []
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_STORED) as derived:
        for member, kind, wave in sorted(selected, key=lambda item: item[0].filename):
            payload = archive.read(member)
            if len(payload) != member.file_size:
                raise ValueError("Unpacked member size differs")
            headers = next(csv.reader(io.StringIO(payload.decode("utf-8-sig", errors="strict"))))
            lower = [h.lower() for h in headers]
            if len(lower) != len(set(lower)):
                raise ValueError("Duplicate source CSV headers")
            required = recent.CORE_FIELDS if kind == "trip" else {"id_code", "sp_code", "tot_cat"}
            missing = sorted(required - set(lower))
            protocol_missing = (
                sorted(recent.PROTOCOL_FIELDS - set(lower)) if kind == "trip" else None
            )
            info = zipfile.ZipInfo(member.filename, date_time=(1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_STORED
            info.external_attr = 0o600 << 16
            derived.writestr(info, payload)
            evidence.append(
                {
                    "name": member.filename,
                    "kind": kind,
                    "wave": wave,
                    "bytes": len(payload),
                    "sha256": hashlib.sha256(payload).hexdigest(),
                    "original_header_fields": headers,
                    "missing_core_fields": missing,
                    "missing_protocol_fields": protocol_missing,
                }
            )
    return output.getvalue(), evidence


def checked_inputs(root, data_root, review):
    for pin in review["pins"]:
        path = Path(pin["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe evidence path")
        actual = (
            data_root.joinpath(*path.parts[1:]) if path.parts[0] == "research-data" else root / path
        )
        if hashlib.sha256(actual.read_bytes()).hexdigest() != pin["sha256"]:
            raise ValueError("Frozen input pin changed")
    if (
        hashlib.sha256((data_root / "noaa-20261130/readme.pdf").read_bytes()).hexdigest()
        != recent.READ_ME_SHA
    ):
        raise ValueError("Original-year source protocol pin changed")
    job = data_root / JOB
    ledger = json.loads((job / "ledger.json").read_text())
    if (
        ledger["status"] != "archive_complete"
        or ledger["archive_get_attempts"] != 1
        or ledger["archive_body_bytes"] > COMPRESSED_CAP
    ):
        raise ValueError("Archive job incomplete or over budget")
    if ledger["plan_sha256"] != review["plan_sha256"]:
        raise ValueError("Pre-GET plan changed")
    archive = job / ledger["archive_path"]
    if (
        archive.stat().st_size != ledger["archive_body_bytes"]
        or hashlib.sha256(archive.read_bytes()).hexdigest() != review["archive_sha256"]
    ):
        raise ValueError("Original archive changed")
    return archive, ledger


def prepare_archive(path, targets, archive_sha):
    output = []
    audits = []
    with zipfile.ZipFile(path) as original:
        if (
            len(original.infolist()) > MEMBER_CAP
            or sum(m.file_size for m in original.infolist()) > UNPACKED_CAP
        ):
            raise ValueError("Combined archive scoped limits")
        for year in range(2015, 2020):
            partition, evidence = year_partition(original, year)
            partition_sha = hashlib.sha256(partition).hexdigest()
            incompatible = [e for e in evidence if e["missing_core_fields"]]
            if incompatible:
                audits.append(
                    {
                        "year": year,
                        "schema_status": "unsupported_core_schema_preserved_not_fabricated",
                        "member_evidence": evidence,
                        "targeted_records": 0,
                    }
                )
                continue
            normalized = mixed.prepare_archive(partition, year, targets)
            member_lookup = {(e["kind"], e["wave"]): e for e in evidence}
            by_key = {}
            needed = {r["unit_key"] for r in normalized}
            # Hash original identifiers only for cross-archive dependency linkage; never export values.
            with zipfile.ZipFile(io.BytesIO(partition)) as source:
                for e in evidence:
                    if e["kind"] != "trip":
                        continue
                    for trip in sessions.csv_rows(source, e["name"], recent.CORE_FIELDS):
                        key = sessions.hashed(f"noaa_mrip|{year}|{e['wave']}|{trip['id_code']}")
                        if key in needed:
                            by_key[key] = sessions.hashed(
                                "noaa_original_interview|" + trip["id_code"]
                            )
            for row in normalized:
                wave = row["context"]["survey_design"]["wave"]
                row["context"]["source_original_archive"] = {
                    "sha256": archive_sha,
                    "path": "ps_2015_2019_csv.zip",
                    "year_partition": year,
                    "derived_partition_sha256": partition_sha,
                    "derived_is_not_new_source_asset": True,
                    "input_members": [
                        {k: e[k] for k in ["name", "bytes", "sha256", "kind"]}
                        for e in [member_lookup["trip", wave], member_lookup["catch", wave]]
                    ],
                }
                row["context"]["original_interview_cluster_sha256"] = by_key[row["unit_key"]]
                output.append(row)
            audits.append(
                {
                    "year": year,
                    "schema_status": "compatible_exact_member_bytes_no_imputation_column_synthesized",
                    "member_evidence": evidence,
                    "derived_partition_sha256": partition_sha,
                    "derived_partition_bytes": len(partition),
                    "scoped_unpacked_bytes": sum(e["bytes"] for e in evidence),
                    "targeted_records": len(normalized),
                    "strict_ready": sum(r["rate_ready"] for r in normalized),
                    "source_date_present": sum(r["local_date"] is not None for r in normalized),
                    "original_collection_years": dict(
                        Counter(
                            str(
                                r["context"][mixed.CONTEXT_FIELD]["source_original_collection_year"]
                            )
                            for r in normalized
                        )
                    ),
                    "trip_imputation_statuses": dict(
                        Counter(
                            r["context"][mixed.CONTEXT_FIELD]["source_trip_imp_status"]
                            for r in normalized
                        )
                    ),
                    "party_missing_records": sum(
                        r["context"]["party_cluster_hash"] is None for r in normalized
                    ),
                }
            )
    if len({mixed.identity(r) for r in output}) != len(output):
        raise ValueError("Duplicate targeted year/interview")
    return output, audits


def load_batch(root, factory, *, data_root=None, review_path=REVIEW):
    root = Path(root)
    data_root = Path(data_root) if data_root is not None else root / "research-data"
    review = json.loads(Path(review_path).read_text())
    path, ledger = checked_inputs(root, data_root, review)
    if {
        code: (r["source_label"], r["scientific_name"]) for code, r in review["targets"].items()
    } != mixed.EXACT_TARGETS:
        raise ValueError("Frozen target selection changed")
    drafts, years = prepare_archive(path, review["targets"], review["archive_sha256"])
    audit = mixed.summarize(drafts, review["targets"])
    audit["year_schema_audits"] = years
    if (
        review.get("expected_counts")
        and {k: audit[k] for k in review["expected_counts"]} != review["expected_counts"]
    ):
        raise ValueError("Frozen extraction counts changed")
    records = []
    for row in drafts:
        values = {
            k: v
            for k, v in row.items()
            if k not in {"source_id", "unit_key", "kind", "region", "waterbody_key"}
        }
        records.append(
            factory(
                row["source_id"],
                row["unit_key"],
                row["kind"],
                row["region"],
                row["waterbody_key"],
                **values,
            )
        )
    audit.update(
        new_archive_assets=1,
        compressed_bytes=ledger["archive_body_bytes"],
        new_metadata_bytes=ledger["metadata_body_bytes"],
        source_archive_sha256=review["archive_sha256"],
        new_HTTP_requests_during_load=0,
        quota_claimed=0,
    )
    inventory = [
        {
            "path": "ps_2015_2019_csv.zip",
            "url": ledger["url"],
            "bytes": ledger["archive_body_bytes"],
            "sha256": review["archive_sha256"],
            "source": "noaa_mrip2015_2019_exact_mixed_targets",
            "source_years": list(range(2015, 2020)),
            "license": "US-government-public-use",
            "attribution": "NOAA Fisheries MRIP public-use survey, original combined2015–2019CSVarchive; five yearpartitions reuse one originalasset.",
        }
    ]
    return records, audit, inventory
