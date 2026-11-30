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
from .noaa_2000_2004_pilot import COMPRESSED_CAP, MEMBER_CAP, UNPACKED_CAP

ROOT = Path(__file__).resolve().parents[2]
REVIEW = Path(__file__).with_suffix(".json")
JOB = "noaa-2000-2004-pilot-20261201"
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


PROTOCOL_NS = "noaa_2000_2004_exact_target_protocol"


def pairs(trip):
    return [
        (
            "noaa_sp_code:" + str(trip.get(field, "")).strip(),
            sessions.text(trip.get(field + "_common")),
        )
        for field in ["prim1", "prim2"]
        if sessions.text(trip.get(field))
    ]


def selected_names(trip, targets):
    return {
        code: targets[code]["scientific_name"]
        for code, label in pairs(trip)
        if code in targets and label == targets[code]["source_label"]
    }


def partial_row(trip, catches, year, wave, ordinal, targets, reason):
    identifier = sessions.text(trip.get("id_code"))
    key = (
        sessions.hashed(f"noaa_mrip|{year}|{wave}|{identifier}")
        if identifier
        else sessions.hashed(
            f"unsupported_trip|{year}|{wave}|{ordinal}|" + json.dumps(trip, sort_keys=True)
        )
    )
    source_pairs = pairs(trip)
    outcomes = {}
    for index, catch in enumerate(catches):
        parts = [
            sessions.number(catch.get(f)) for f in ["claim_unadj", "harvest_unadj", "release_unadj"]
        ]
        outcomes[f"source_catch_row:{index}"] = {
            "source_species_code": sessions.text(catch.get("sp_code")),
            "source_species_label": sessions.text(catch.get("common")),
            "source_unadjusted_count": sum(parts) if all(v is not None for v in parts) else None,
            "source_adjusted_count": sessions.number(catch.get("tot_cat")),
            "count": None,
        }
    return mixed.draft_factory(
        f"noaa_mrip{year}",
        key,
        "angling_report",
        sessions.region(trip.get("st")),
        f"US:marine:unresolved:state_fips:{sessions.text(trip.get('st')) or 'unknown'}",
        country=None,
        local_date=None,
        outcomes=outcomes,
        effort=sessions.number(trip.get("hrsf")),
        effort_unit="respondent_hours_at_intercept",
        rate_ready=False,
        flags=[
            "unsupported_source_protocol_retained_nonready",
            "intercept_site_is_not_fishing_location",
            "marine_survey",
            "source_target_taxonomy_unresolved",
        ],
        context={
            "source_target_codes": [code for code, _ in source_pairs],
            "source_target_labels": [label for _, label in source_pairs],
            "source_state_fips": sessions.text(trip.get("st")),
            "source_gear_code": sessions.text(trip.get("gear")),
            "source_fishing_mode_code": sessions.text(trip.get("mode_fx")),
            "party_cluster_hash": sessions.interview_link(trip.get("prt_code"), year, wave),
            "individual_unadjusted_total": None,
            "individual_catch_allocation_confirmed": False,
            "source_catch_rows": len(catches),
            "survey_design": {
                "wave": wave,
                "interview_weight": sessions.number(trip.get("wp_int")),
            },
            "unsupported_protocol_reason": reason,
            "source_unit_grain": "interview_source_row_not_independent_if_identity_unresolved",
            "source_row_sha256": hashlib.sha256(
                json.dumps(trip, sort_keys=True).encode()
            ).hexdigest(),
        },
    )


def normalize_partition(trips, catches, year, wave, targets):
    selected = [
        (i, t)
        for i, t in enumerate(trips)
        if t.get("month") != "99" and any(code in targets for code, _ in pairs(t))
    ]
    source_ids = {sessions.text(t.get("id_code")) for _, t in selected}
    linked = {identifier: [] for identifier in source_ids}
    for catch in catches:
        identifier = sessions.text(catch.get("id_code"))
        if identifier in linked and identifier is not None:
            linked[identifier].append(catch)
    good = []
    bad = []
    by_key = {}
    for ordinal, trip in selected:
        identifier = sessions.text(trip.get("id_code"))
        month = sessions.number(trip.get("month"))
        supported = (
            identifier is not None
            and month is not None
            and month.is_integer()
            and 1 <= month <= 12
            and sessions.number(trip.get("year")) == year
            and sessions.number(trip.get("wave")) == wave
        )
        if supported:
            good.append(trip)
            by_key[sessions.hashed(f"noaa_mrip|{year}|{wave}|{identifier}")] = trip
        else:
            bad.append((ordinal, trip, "source_identity_or_partition_fields_unsupported"))
    output = []
    if good:
        good_ids = {t["id_code"] for t in good}
        relevant = [c for c in catches if c.get("id_code") in good_ids]
        try:

            def factory(_source, *args, **kwargs):
                return mixed.draft_factory(f"noaa_mrip{year}", *args, **kwargs)

            output, _ = sessions.normalize(good, relevant, factory, year=year, wave=wave)
        except ValueError:
            bad.extend(
                (i, t, "source_normalizer_contract_conflict_retained_unknown")
                for i, t in enumerate(good)
            )
            output = []
    for ordinal, trip, reason in bad:
        row = partial_row(
            trip,
            linked.get(sessions.text(trip.get("id_code")), []),
            year,
            wave,
            ordinal,
            targets,
            reason,
        )
        output.append(row)
        by_key[row["unit_key"]] = trip
    for row in output:
        trip = by_key[row["unit_key"]]
        identifier = sessions.text(trip.get("id_code"))
        statuses = {
            recent.imp_status(c.get("imp_rec"), "imp_rec" in c) for c in linked.get(identifier, [])
        }
        proof = mixed.observed_provenance(trip, statuses, row, year) if identifier else False
        known = selected_names(trip, targets)
        conflicts = [
            {"source_code": code, "source_label": label}
            for code, label in pairs(trip)
            if code in targets and label != targets[code]["source_label"]
        ]
        source_ready = row["rate_ready"]
        row["rate_ready"] = source_ready and proof and not conflicts
        row["target_taxa"] = sorted(set(known.values()))
        if not proof:
            row["flags"] = sorted(
                set(row["flags"]) | {"historical_observed_provenance_unresolved_or_imputed"}
            )
        if conflicts:
            row["flags"] = sorted(
                set(row["flags"]) | {"source_target_identity_conflict_retained_nonready"}
            )
        state = sessions.number(trip.get("st"))
        state_code = int(state) if state is not None and state.is_integer() else None
        territories = {60: "AS", 66: "GU", 69: "MP", 72: "PR", 78: "VI"}
        row["country"] = territories.get(
            state_code, "US" if state_code in (sessions.CONTINENTAL_FIPS | {15}) else None
        )
        row["region"] = sessions.region(trip.get("st"))
        row["context"].update(
            source_country_role="intercept_jurisdiction_not_verified_fishing_location",
            source_country_basis="actual_ST_FIPS_not_web_host",
            source_completion_cell_code=sessions.text(trip.get("celltype")),
            source_interviewer_role_code=sessions.text(trip.get("compflag")),
            source_interviewer_role_meaning={"1": "primary", "2": "companion"}.get(
                sessions.text(trip.get("compflag"))
            ),
            source_dock_to_dock_hours=sessions.number(trip.get("hrs_dtd")),
            dock_to_dock_not_used_as_fishing_exposure=True,
            license_values_exported=False,
            original_interview_cluster_sha256=sessions.hashed(
                "noaa_original_interview|" + identifier
            )
            if identifier
            else None,
        )
        row["context"][PROTOCOL_NS] = {
            "source_year": year,
            "source_original_collection_year": recent.original_year(identifier),
            "source_trip_imp_status": recent.imp_status(trip.get("imp_rec"), "imp_rec" in trip),
            "source_catch_imp_statuses": sorted(statuses),
            "strict_observed_qualified": proof,
            "protocol_ready_before_originalyear_mask": source_ready,
            "exact_reviewed_targets": known,
            "unreviewed_target_identity_parts": conflicts,
            "typical_groups_by_taxon": {
                name: targets[code]["candidate_typical_group"] for code, name in known.items()
            },
            "individual_size_diet_stage": "unknown; broad typical profile not measured individual diet",
            "method_limits": "Only reviewedindividualcompletedhookline/provenance qualifies; possiblefoulsnagging alone notblanketveto. Othergear/partial preserved.",
        }
    if len({mixed.identity(r) for r in output}) != len(output):
        raise ValueError("Source interview identity conflict; no independent-row promotion")
    return output


def prepare_archive(path, targets, archive_sha):
    output = []
    audits = []
    with zipfile.ZipFile(path) as original:
        if (
            len(original.infolist()) > MEMBER_CAP
            or sum(m.file_size for m in original.infolist()) > UNPACKED_CAP
        ):
            raise ValueError("Combined archive scoped limits")
        for year in range(2000, 2005):
            partition, evidence = year_partition(original, year)
            partition_sha = hashlib.sha256(partition).hexdigest()
            members = {(e["kind"], e["wave"]): e for e in evidence}
            year_rows = []
            raw_trip_rows = 0
            synthetic_effort_rows = 0
            synthetic_selected_target_rows = 0
            with zipfile.ZipFile(io.BytesIO(partition)) as source:
                for wave in range(1, 7):
                    trips = list(sessions.csv_rows(source, members["trip", wave]["name"], set()))
                    catches = list(sessions.csv_rows(source, members["catch", wave]["name"], set()))
                    raw_trip_rows += len(trips)
                    synthetic_effort_rows += sum(t.get("month") == "99" for t in trips)
                    synthetic_selected_target_rows += sum(
                        t.get("month") == "99" and any(code in targets for code, _ in pairs(t))
                        for t in trips
                    )
                    rows = normalize_partition(trips, catches, year, wave, targets)
                    for row in rows:
                        row["context"]["source_original_archive"] = {
                            "sha256": archive_sha,
                            "path": "ps_2000_2004_csv.zip",
                            "year_partition": year,
                            "derived_partition_sha256": partition_sha,
                            "derived_is_not_new_source_asset": True,
                            "input_members": [
                                {k: e[k] for k in ["name", "bytes", "sha256", "kind"]}
                                for e in [members["trip", wave], members["catch", wave]]
                            ],
                        }
                    year_rows.extend(rows)
            output.extend(year_rows)
            audits.append(
                {
                    "year": year,
                    "raw_trip_rows_scanned": raw_trip_rows,
                    "synthetic_effort_rows_not_sessions": synthetic_effort_rows,
                    "synthetic_selected_target_rows_not_sessions": synthetic_selected_target_rows,
                    "member_evidence": evidence,
                    "derived_partition_sha256": partition_sha,
                    "scoped_unpacked_bytes": sum(e["bytes"] for e in evidence),
                    "targeted_records": len(year_rows),
                    "strict_ready": sum(r["rate_ready"] for r in year_rows),
                    "source_date_present": sum(r["local_date"] is not None for r in year_rows),
                    "original_collection_years": dict(
                        Counter(
                            str(r["context"][PROTOCOL_NS]["source_original_collection_year"])
                            for r in year_rows
                        )
                    ),
                    "trip_imputation_statuses": dict(
                        Counter(
                            r["context"][PROTOCOL_NS]["source_trip_imp_status"] for r in year_rows
                        )
                    ),
                    "source_gear_codes": dict(
                        Counter(r["context"]["source_gear_code"] or "unknown" for r in year_rows)
                    ),
                    "completion_bases": dict(
                        Counter(
                            r["context"].get("completion_basis") or "unknown" for r in year_rows
                        )
                    ),
                    "party_missing_records": sum(
                        r["context"]["party_cluster_hash"] is None for r in year_rows
                    ),
                    "unsupported_nonready_records": sum(
                        "unsupported_protocol_reason" in r["context"] for r in year_rows
                    ),
                    "source_interviewer_roles_not_completion": dict(
                        Counter(
                            r["context"]["source_interviewer_role_code"] or "absent_or_blank"
                            for r in year_rows
                        )
                    ),
                    "countries": dict(Counter(r["country"] or "unknown" for r in year_rows)),
                    "regions": dict(Counter(r["region"] for r in year_rows)),
                    "non_halfhour_reported_effort_records": sum(
                        r["effort"] is not None
                        and abs(r["effort"] * 2 - round(r["effort"] * 2)) > 1e-7
                        for r in year_rows
                    ),
                }
            )
    if len({mixed.identity(r) for r in output}) != len(output):
        raise ValueError("Duplicate targeted interview")
    return output, audits


def summarize(rows, targets):
    by_target = {code: Counter() for code in targets}
    target_parties = {code: set() for code in targets}
    parties = set()
    groups = {group: set() for group in ["mixed_feeders", "herbivores"]}
    for row in rows:
        source_pairs = set(
            zip(
                row["context"]["source_target_codes"],
                row["context"]["source_target_labels"],
                strict=True,
            )
        )
        party = row["context"]["party_cluster_hash"]
        for code in {c for c, _ in source_pairs if c in targets}:
            by_target[code]["raw_target_interviews"] += 1
            by_target[code]["strict_ready_observed_interviews"] += (
                row["rate_ready"] and (code, targets[code]["source_label"]) in source_pairs
            )
            if (
                row["rate_ready"]
                and party
                and (code, targets[code]["source_label"]) in source_pairs
            ):
                target_parties[code].add(party)
                groups[targets[code]["candidate_typical_group"]].add(party)
        if row["rate_ready"] and party:
            parties.add(party)
    return {
        "candidate_interviews": len(rows),
        "strict_ready_observed_interviews": sum(r["rate_ready"] for r in rows),
        "strict_ready_observed_party_clusters": len(parties),
        "candidate_by_year": dict(Counter(r["context"][PROTOCOL_NS]["source_year"] for r in rows)),
        "strict_ready_by_year": dict(
            Counter(r["context"][PROTOCOL_NS]["source_year"] for r in rows if r["rate_ready"])
        ),
        "by_target": [
            {
                "source_code": code,
                "source_label": t["source_label"],
                "raw_target_interviews": by_target[code]["raw_target_interviews"],
                "strict_ready_observed_interviews": by_target[code][
                    "strict_ready_observed_interviews"
                ],
                "strict_ready_observed_party_clusters": len(target_parties[code]),
            }
            for code, t in targets.items()
        ],
        "group_ready_party_clusters": {g: len(v) for g, v in groups.items()},
        "all_partial_nonready_preserved": sum(not r["rate_ready"] for r in rows),
        "ready_whole_interview_zeros": sum(
            r["rate_ready"] and r["context"]["individual_unadjusted_total"] == 0 for r in rows
        ),
        "target_specific_zero_assumed": False,
    }


def load_batch(root, factory, *, data_root=None, review_path=REVIEW):
    root = Path(root)
    data_root = Path(data_root) if data_root is not None else root / "research-data"
    review = json.loads(Path(review_path).read_text())
    path, ledger = checked_inputs(root, data_root, review)
    plan = json.loads((root / "tools/bite_research/noaa_2000_2004_plan_20261201.json").read_text())
    if review["targets"] != plan["targets"]:
        raise ValueError("Frozen six-target selection changed")
    profiles = json.loads((root / "tools/bite_research/feeding_profiles.json").read_text())[
        "profiles"
    ]
    mappings = json.loads((root / "tools/bite_research/noaa_target_review.json").read_text())[
        "mappings"
    ]
    for collection, key, pins in [
        (profiles, "scientific_name", review["semantic_profile_pins"]),
        (mappings, "source_code", review["semantic_mapping_pins"]),
    ]:
        for pin in pins:
            selected = [entry for entry in collection if entry[key] == pin[key]]
            if (
                len(selected) != 1
                or hashlib.sha256(
                    json.dumps(selected[0], sort_keys=True, ensure_ascii=False).encode()
                ).hexdigest()
                != pin["entry_sha256"]
            ):
                raise ValueError("Selected semantic identity or profile changed")
    drafts, years = prepare_archive(path, review["targets"], review["archive_sha256"])
    audit = summarize(drafts, review["targets"])
    audit["year_schema_protocol_audits"] = years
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
        new_metadata_bytes=0,
        reused_metadata_bytes=ledger["reused_suffix_bytes"],
        source_archive_sha256=review["archive_sha256"],
        new_HTTP_requests_during_load=0,
        quota_claimed=0,
    )
    return (
        records,
        audit,
        [
            {
                "path": "ps_2000_2004_csv.zip",
                "url": ledger["url"],
                "bytes": ledger["archive_body_bytes"],
                "sha256": review["archive_sha256"],
                "source": "noaa_mrip2000_2004_exact_six_targets",
                "source_years": list(range(2000, 2005)),
                "license": "US-government-public-use",
                "attribution": "NOAAFisheriesMRIPpublicusedata; oneoriginalcombined2000–2004 archive, fiveactualyearpartitions.",
            }
        ],
    )
