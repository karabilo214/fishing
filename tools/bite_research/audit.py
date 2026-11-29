"""Documented unit conversions and scoped biological candidates; never automatic index weights."""

import hashlib
import json
import math
import os
import re
import sqlite3
import tempfile
from collections import Counter, defaultdict
from contextlib import closing
from pathlib import Path

DOCS = {
    "length_weight": "https://docs.ropensci.org/rfishbase/reference/length_weight.html",
    "spawning": "https://www.fishbase.org/manual/english/FishBaseThe_SPAWNING_Table.htm",
    "oxygen": "https://fishbase.se/manual/english/PDF/FB_Book_ATorres_Oxygen_11Jul11.pdf",
    "diet": "https://www.fishbase.net.br/manual/english/FishbaseThe_Diet_Table.htm",
    "ecology": "https://www.fishbase.org/manual/english/FishBaseThe_ECOLOGY_Table.htm",
}
MONTHS = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split()
FATAL = {
    "invalid_numeric_value",
    "inverted_length_range",
    "inverted_temperature_range",
    "invalid_percentage_or_unknown_sentinel",
    "invalid_length_weight_parameters",
}


def canonical(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, allow_nan=False)


def country_index(rows):
    result = {}
    for row in rows:
        if row.get("C_Code") is None:
            continue
        code = str(row["C_Code"])
        iso = row.get("ISO2Alpha")
        iso = iso if isinstance(iso, str) and re.fullmatch(r"[A-Z]{2}", iso) else None
        value = {"source_country_code": code, "iso_alpha2": iso, "country_label": row.get("Note")}
        if code in result and result[code] != value:
            raise ValueError("Audit country codes are ambiguous")
        result[code] = value
    return result


def scope_for(fact, countries):
    context, values = fact.get("context", {}), fact["values"]
    code = context.get("C_Code")
    country = countries.get(str(code), {})
    return {
        "source_country_code": str(code) if code is not None else None,
        "country_iso_alpha2": country.get("iso_alpha2"),
        "stock_code": context.get("StockCode"),
        "ecosystem_code": context.get("E_CODE", context.get("E_Code")),
        "sex": str(values.get("Sex", context.get("Sex", "unknown"))).lower(),
        "sample_stage": context.get("SampleStage"),
        "year_start": values.get("YearStart", context.get("YearStart")),
        "year_end": values.get("YearEnd", context.get("YearEnd")),
        "locality_status": "not_available_in_imported_fields",
        "method": values.get("Method", values.get("MethodGrowth", values.get("MethodType"))),
    }


def normalize_fact(fact, countries):
    table, values = fact["source_table"], fact["values"]
    result = {
        "species_id": fact["species_id"],
        "source_table": table,
        "scope": scope_for(fact, countries),
        "normalized_values": {},
        "references": fact.get("references", {}),
        "issues": [],
        "unmapped_fields": [],
        "eligible_for_index": False,
        "index_delta": None,
    }
    issues, normalized, consumed = result["issues"], result["normalized_values"], set()
    candidates = []
    if not result["scope"]["country_iso_alpha2"]:
        issues.append("country_unknown_or_unmapped")
    valid_references = {
        key: value
        for key, value in result["references"].items()
        if not isinstance(value, bool)
        and (
            (
                isinstance(value, int | float)
                and math.isfinite(value)
                and value > 0
                and float(value).is_integer()
            )
            or (isinstance(value, str) and value.isdigit() and int(value) > 0)
        )
    }
    result["valid_reference_ids"] = valid_references
    if not valid_references:
        issues.append("primary_reference_missing")

    def convert(field, output, unit, scale=1, offset=0, minimum=None, doc=None):
        if field not in values:
            return None
        consumed.add(field)
        value = values[field]
        if (
            isinstance(value, bool)
            or not isinstance(value, int | float)
            or not math.isfinite(value)
            or (minimum is not None and value < minimum)
        ):
            issues.append("invalid_numeric_value")
            return None
        converted = value * scale + offset
        if not math.isfinite(converted) or (unit == "K" and converted < 0):
            issues.append("invalid_numeric_value")
            return None
        normalized[output] = {
            "value": converted,
            "unit": unit,
            "source_field": field,
            "source_value": value,
            "documentation_id": doc,
        }
        return converted

    def candidate(kind, data, extra_issues=None):
        expected = (
            {"PopLWRef", "DataRef"}
            if kind == "length_weight_model"
            else {"CircadianRef", "CircadianAlsoRef"}
            if kind == "feeding_activity_phase"
            else {"SpawningRefNo", "SourceRef"}
        )
        specific = {key: value for key, value in valid_references.items() if key in expected}
        additional = list(extra_issues or [])
        if not specific:
            additional.append("relationship_specific_reference_missing")
        candidates.append(
            {
                "kind": kind,
                "species_id": fact["species_id"],
                "scope": result["scope"],
                "data": data,
                "references": specific,
                "blocking_issues": sorted(set(issues + additional)),
                "eligible_for_index": False,
                "index_delta": None,
            }
        )

    if table == "poplw":
        lower = convert("LengthMin", "length_min_m", "m", 0.01, minimum=0, doc="length_weight")
        upper = convert("LengthMax", "length_max_m", "m", 0.01, minimum=0, doc="length_weight")
        if lower is not None and upper is not None and lower > upper:
            issues.append("inverted_length_range")
        consumed.update({"a", "b", "Type", "Sex"})
        a, b, kind = values.get("a"), values.get("b"), values.get("Type")
        valid = (
            not isinstance(a, bool)
            and not isinstance(b, bool)
            and isinstance(a, int | float)
            and isinstance(b, int | float)
            and math.isfinite(a)
            and math.isfinite(b)
            and a > 0
            and b > 0
        )
        if valid:
            try:
                coefficient = a * 100**b / 1000
                valid = math.isfinite(coefficient) and coefficient > 0
            except OverflowError:
                valid = False
        if not valid:
            issues.append("invalid_length_weight_parameters")
        else:
            normalized["mass_length_model"] = {
                "formula": "mass_kg = a * length_m ** b",
                "a": coefficient,
                "b": b,
                "source_a_g_cm_power": a,
                "source_b": b,
                "length_type": kind,
                "length_min_m": lower,
                "length_max_m": upper,
                "documentation_id": "length_weight",
            }
            extra = []
            if kind not in {"TL", "FL", "SL"}:
                extra.append("length_measurement_type_unresolved")
            if lower is None or upper is None or lower <= 0 or upper <= 0:
                extra.append("length_applicability_bounds_incomplete")
            candidate("length_weight_model", normalized["mass_length_model"], extra)
    elif table == "spawning":
        lower = convert("TempLow", "spawning_temperature_min_k", "K", offset=273.15, doc="spawning")
        upper = convert(
            "TempHigh", "spawning_temperature_max_k", "K", offset=273.15, doc="spawning"
        )
        if lower is not None and upper is not None and lower > upper:
            issues.append("inverted_temperature_range")
        months = []
        for month, field in enumerate(MONTHS, 1):
            if field not in values:
                continue
            consumed.add(field)
            value = values[field]
            if value == 111 and not isinstance(value, bool):
                months.append(
                    {
                        "month": month,
                        "presence": True,
                        "fraction": None,
                        "source_value": value,
                        "basis": "presence_without_percentage",
                    }
                )
            elif (
                not isinstance(value, bool)
                and isinstance(value, int | float)
                and math.isfinite(value)
                and 0 <= value <= 100
            ):
                months.append(
                    {
                        "month": month,
                        "presence": value > 0,
                        "fraction": value / 100,
                        "source_value": value,
                        "basis": "reported_mature_female_percentage",
                    }
                )
            else:
                issues.append("invalid_percentage_or_unknown_sentinel")
        if months:
            normalized["spawning_months"] = {"value": months, "documentation_id": "spawning"}
            candidate(
                "spawning_season", {"months": months}, ["spawning_does_not_establish_bite_effect"]
            )
        if lower is not None or upper is not None:
            extra = ["spawning_does_not_establish_bite_effect"]
            if lower is None or upper is None:
                extra.append("temperature_bounds_incomplete")
            candidate("spawning_temperature", {"lower_k": lower, "upper_k": upper}, extra)
    elif table == "oxygen":
        convert("Temp", "experimental_temperature_k", "K", offset=273.15, doc="oxygen")
        convert("Weight", "experimental_fish_mass_kg", "kg", 0.001, minimum=0, doc="oxygen")
        convert(
            "Oxygenmgl", "water_oxygen_concentration_kg_m3", "kg/m3", 0.001, minimum=0, doc="oxygen"
        )
        convert(
            "OxygenCons",
            "oxygen_consumption_kg_per_kg_s",
            "kg_O2/(kg_fish*s)",
            1e-6 / 3600,
            minimum=0,
            doc="oxygen",
        )
        issues.extend(
            [
                "experimental_physiology_not_bite_threshold",
                "source_assumptions_require_primary_check",
            ]
        )
        # Partial pressure (Oxygen) and salinity remain separate, never guessed as concentration.
    elif table == "ecology":
        for index in range(1, 4):
            phase, aspect = values.get(f"Circadian{index}"), values.get(f"BioAspect{index}")
            if phase is None and aspect is None:
                continue
            consumed.update({f"Circadian{index}", f"BioAspect{index}"})
            normalized[f"activity_{index}"] = {
                "phase": phase,
                "activity": aspect,
                "documentation_id": "ecology",
            }
            if aspect == "feeding" and phase in {"diurnal", "nocturnal", "crepuscular"}:
                candidate(
                    "feeding_activity_phase",
                    {"phase": phase},
                    ["phase_not_clock_window", "feeding_activity_not_calibrated_bite_delta"],
                )
    elif table == "diet_items":
        value = convert(
            "DietPercent", "diet_contribution_fraction", "1", 0.01, minimum=0, doc="diet"
        )
        if value is not None and value > 1:
            issues.append("invalid_percentage_or_unknown_sentinel")
        issues.append("diet_weight_or_volume_basis_unresolved")
    result["unmapped_fields"] = sorted(set(values) - consumed)
    result["issues"] = sorted(set(issues))
    result["status"] = (
        "blocked" if FATAL.intersection(issues) else "partial" if normalized else "not_normalized"
    )
    for item in candidates:
        item["blocking_issues"] = sorted(set(item["blocking_issues"] + result["issues"]))
        item["status"] = "blocked" if item["blocking_issues"] else "requires_review"
    return result, candidates


def audit_biology(store, http, args):
    if not re.fullmatch(r"\d{2}\.\d{2}", args.snapshot):
        raise ValueError("Audit requires a pinned FishBase snapshot")
    target = Path(args.output).resolve()
    report_path = Path(args.report).resolve()
    if target == store.path or report_path in {store.path, target}:
        raise ValueError("Audit outputs must not overwrite input or each other")
    try:
        import pyarrow as pa
        import pyarrow.parquet as pq
    except ImportError:
        raise ValueError("Audit country reference requires requirements-species.txt") from None
    url = f"https://data.source.coop/cboettig/fishbase/fb/v{args.snapshot}/parquet/countref.parquet"
    raw = http.get(url, 5 * 1024 * 1024)
    countries = country_index(
        pq.read_table(pa.BufferReader(raw), columns=["C_Code", "ISO2Alpha", "Note"]).to_pylist()
    )
    reference = {"url": url, "sha256": hashlib.sha256(raw).hexdigest(), "bytes": len(raw)}
    return build_audit(store, countries, args, reference)


def build_audit(store, countries, args, country_reference):
    target, report_path = Path(args.output).resolve(), Path(args.report).resolve()
    if target == store.path or report_path in {store.path, target}:
        raise ValueError("Audit outputs must not overwrite input or each other")
    report = {
        "format": "fishtactix.biology-audit/v1",
        "normalization_version": "1",
        "documentation_checked_on": "2026-11-29",
        "ai_calls": 0,
        "records": 0,
        "normalization_status": Counter(),
        "issue_counts": Counter(),
        "candidate_kinds": Counter(),
        "candidate_status": Counter(),
        "examples": {},
        "potential_disagreements": [],
        "country_reference": country_reference,
        "documentation": DOCS,
        "activated_index_rules": 0,
    }
    groups = defaultdict(list)
    target.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    fd, temp = tempfile.mkstemp(prefix=".biology-audit-", suffix=".sqlite", dir=target.parent)
    os.close(fd)
    temp = Path(temp)
    try:
        with closing(sqlite3.connect(temp)) as db:
            db.executescript("""
                CREATE TABLE normalized_facts (source_record_id TEXT PRIMARY KEY,species_id TEXT,
                    source_table TEXT,status TEXT,payload TEXT NOT NULL);
                CREATE TABLE biological_candidates (id TEXT PRIMARY KEY,species_id TEXT,kind TEXT,
                    status TEXT,payload TEXT NOT NULL);
                CREATE TABLE audit_metadata (key TEXT PRIMARY KEY,value TEXT NOT NULL);
            """)
            digest = hashlib.sha256()
            with db:
                for record_id, payload, source_url, checksum, metadata in store.db.execute(
                    "SELECT r.id,r.payload,a.url,a.sha256,s.metadata FROM records r "
                    "JOIN assets a ON a.id=r.asset_id JOIN sources s ON s.id=a.source_id "
                    "WHERE r.kind='biological_fact' ORDER BY r.id"
                ):
                    if json.loads(metadata).get("version") != args.snapshot:
                        raise ValueError("Audit source snapshot does not match requested version")
                    fact = json.loads(payload)
                    normalized, candidates = normalize_fact(fact, countries)
                    normalized["provenance"] = {
                        "source_record_id": record_id,
                        "asset_url": source_url,
                        "asset_sha256": checksum,
                    }
                    digest.update((record_id + payload + checksum).encode())
                    db.execute(
                        "INSERT INTO normalized_facts VALUES (?,?,?,?,?)",
                        (
                            record_id,
                            fact["species_id"],
                            fact["source_table"],
                            normalized["status"],
                            canonical(normalized),
                        ),
                    )
                    report["records"] += 1
                    report["normalization_status"][normalized["status"]] += 1
                    for issue in normalized["issues"]:
                        report["issue_counts"][issue] += 1
                        examples = report["examples"].setdefault(issue, [])
                        if len(examples) < 5:
                            examples.append(record_id)
                    for index, candidate in enumerate(candidates):
                        candidate["source_record_id"] = record_id
                        candidate["provenance"] = normalized["provenance"]
                        key = hashlib.sha256((record_id + str(index)).encode()).hexdigest()
                        db.execute(
                            "INSERT INTO biological_candidates VALUES (?,?,?,?,?)",
                            (
                                key,
                                fact["species_id"],
                                candidate["kind"],
                                candidate["status"],
                                canonical(candidate),
                            ),
                        )
                        report["candidate_kinds"][candidate["kind"]] += 1
                        report["candidate_status"][candidate["status"]] += 1
                        if candidate["kind"] in {
                            "length_weight_model",
                            "spawning_temperature",
                            "feeding_activity_phase",
                        }:
                            scope = {
                                "species_id": fact["species_id"],
                                "kind": candidate["kind"],
                                "scope": candidate["scope"],
                            }
                            if candidate["kind"] == "length_weight_model":
                                scope["length_type"] = candidate["data"]["length_type"]
                                scope["length_min_m"] = candidate["data"]["length_min_m"]
                                scope["length_max_m"] = candidate["data"]["length_max_m"]
                            groups[canonical(scope)].append((key, candidate["data"]))
                for scope, items in groups.items():
                    if len({canonical(data) for _, data in items}) > 1:
                        report["potential_disagreements"].append(
                            {
                                "scope": json.loads(scope),
                                "candidate_ids": [key for key, _ in items],
                                "status": "requires_context_review_not_proven_contradiction",
                            }
                        )
                if not report["records"]:
                    raise ValueError("Audit input has no biological facts")
                report["input_sha256"] = digest.hexdigest()
                db.execute("INSERT INTO audit_metadata VALUES (?,?)", ("report", canonical(report)))
        os.replace(temp, target)
    finally:
        temp.unlink(missing_ok=True)
    return report
