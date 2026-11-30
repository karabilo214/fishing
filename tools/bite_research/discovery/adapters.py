"""Adapters from already audited research outputs to the unified observation schema.

Every adapter reads a prepared JSON produced by an earlier, SHA-256 pinned import step.
Known review findings of those imports become explicit ``blockers``; adapters do not repair
data, guess denominators or invent coordinates.
"""

from __future__ import annotations

from .schema import Covariate, Observation


def _cov(value, unit, status, provenance):
    return None if value is None else Covariate(value, unit, status, provenance)


def _drop_none(mapping):
    return {k: v for k, v in mapping.items() if v is not None}


def from_pike_survey(prepared) -> list[Observation]:
    """Turunen et al. survey angling for pike in Finnish lakes (Figshare v1, CC BY 4.0)."""
    source = "turunen2026-pike-cpue"
    out = []
    for r in prepared["records"]:
        out.append(
            Observation(
                source_id=source,
                source_key=f"row:{r['source_row']}",
                evidence_kind="angling_session",
                scientific_name=r["scientific_name"],
                country=r["region_country"],
                waterbody_key=f"{source}:{r['municipality']}:{r['lake']}",
                site_key=f"transect:{r['transect_id']}",
                method="rod_and_line",
                local_date=r["local_date"],
                timezone=r["timezone"],
                catch_count=r["catch_count"],
                effort=r["effort_seconds"],
                effort_unit="seconds",
                effort_basis="row_measured",
                clusters={"angler": r["angler_cluster"]},
                covariates=_drop_none(
                    {
                        "water_temperature": _cov(
                            r["water_temperature_k"], "K", "measured", f"{source}:CPUEdata"
                        ),
                        "pike_density": _cov(
                            r["pike_density_per_m2"],
                            "1/m2",
                            "estimated_by_source",
                            f"{source}:CPUEdata population estimate",
                        ),
                        "daily_period": _cov(
                            r["daily_period"],
                            None,
                            "measured",
                            f"{source}:CPUEdata Morning/Evening label (mapping under review)",
                        ),
                        "boat": _cov(r["boat"], None, "measured", f"{source}:CPUEdata"),
                    }
                ),
                measures=_drop_none({"cast_count": r.get("cast_count")}),
                blockers=("distance_not_recorded",),
            )
        )
    return out


def from_perch_ice(prepared) -> list[Observation]:
    """Turunen et al. ice angling for perch in Finnish lakes (Figshare v1, CC BY 4.0)."""
    source = "turunen2022-perch-ice"
    out = []
    for r in prepared["records"]:
        oxygen_measured = r["oxygen_status"] == "measured_winter_bottom"
        secchi_measured = r["secchi_status"] == "source_ice_study_measurement"
        out.append(
            Observation(
                source_id=source,
                source_key=f"row:{r['source_row']}",
                evidence_kind="angling_session",
                scientific_name=r["scientific_name"],
                country=r["region_country"],
                waterbody_key=f"{source}:{r['source_lake_name']}",
                method="ice_angling",
                local_date=r["local_date"],
                local_start_minute=r["local_start_minute"],
                local_end_minute=r["local_end_minute"],
                timezone=r["timezone"],
                catch_count=r["catch_count"],
                effort=float(r["effort_seconds"]),
                effort_unit="seconds",
                effort_basis="row_measured",
                clusters={"angler": r["angler_cluster"]},
                covariates=_drop_none(
                    {
                        "snow_thickness": _cov(r["snow_thickness_m"], "m", "measured", source),
                        "ice_thickness": _cov(r["ice_thickness_m"], "m", "measured", source),
                        "bottom_oxygen_saturation": _cov(
                            r["oxygen_saturation_fraction"],
                            "1",
                            "measured" if oxygen_measured else "estimated_by_source",
                            f"{source}:{r['oxygen_status']}",
                        ),
                        "secchi_depth": _cov(
                            r["secchi_depth_m"],
                            "m",
                            "measured" if secchi_measured else "estimated_by_source",
                            f"{source}:{r['secchi_status']}",
                        ),
                        "gillnet_reference_npue": _cov(
                            r["gillnet_reference_npue"],
                            "1/net",
                            "measured",
                            f"{source}: separate gillnet survey, other method and period",
                        ),
                    }
                ),
                measures=_drop_none({"catch_mass_kg": r.get("catch_mass_kg")}),
            )
        )
    return out


def from_byviken(prepared) -> list[Observation]:
    """Karlsson et al. Byviken pike capture occasions (Zenodo v1, CC BY 4.0).

    Effort is the published protocol (anglers × planned duration), not a measured row value;
    therefore it is stored with ``protocol_declared`` basis and never used as an offset.
    """
    source = "karlsson2025-byviken"
    out = []
    for r in prepared["records"]:
        out.append(
            Observation(
                source_id=source,
                source_key=f"{r['year']}:{r['session']}:{r['occasion']}",
                evidence_kind="angling_session",
                scientific_name="Esox lucius",
                country="SE",
                waterbody_key=f"{source}:byviken",
                method="capture_recapture_angling",
                local_date=r["date"],
                catch_count=r["catch_count"],
                effort=float(r["protocol_person_effort_seconds"]),
                effort_unit="seconds",
                effort_basis="protocol_declared",
                clusters={"team": str(r["team_source_code"]), "year": str(r["year"])},
                covariates=_drop_none(
                    {
                        "water_temperature": _cov(
                            r["water_temperature_k"],
                            "K",
                            "unresolved_by_source",
                            f"{source}:{r['temperature_status']}",
                        )
                    }
                ),
                measures={"active_detector_cells": r["active_detector_cells"]},
                blockers=("single_waterbody", "effort_protocol_not_row_measured")
                + (("date_unknown",) if r["date"] is None else ()),
            )
        )
    return out


def from_baltic_pike(prepared) -> list[Observation]:
    """Baltic coastal pike angling and gillnet surveys (OSF cfj7x, licence unspecified)."""
    source = "baltic-pike-osf-cfj7x"
    shared = ("licence_unresolved",)
    out = []
    for i, r in enumerate(prepared["angling_records"]):
        out.append(
            Observation(
                source_id=source,
                source_key=f"angling:{i}",
                evidence_kind="angling_session",
                scientific_name=prepared["scientific_name"],
                country=prepared["country"],
                waterbody_key=f"{source}:{r['area']}",
                site_key=r["site_source_code"],
                sampling_stratum=r["sampling_stratum"],
                method="rod_and_line",
                local_date=r["local_date"],
                catch_count=r["captures"],
                effort=r["source_effort_seconds"],
                effort_unit="seconds",
                effort_basis="unresolved",
                clusters={"boat": r["boat_cluster"]},
                measures=_drop_none(
                    {
                        "attacks": r.get("attacks"),
                        "recorded_anglers": r.get("recorded_anglers"),
                    }
                ),
                blockers=shared + ("effort_denominator_unresolved",),
            )
        )
    for i, r in enumerate(prepared["net_records"]):
        out.append(
            Observation(
                source_id=source,
                source_key=f"net:{i}",
                evidence_kind="population_survey",
                scientific_name=prepared["scientific_name"],
                country=prepared["country"],
                waterbody_key=f"{source}:{r['area']}",
                site_key=r["site_source_code"],
                sampling_stratum=r["net_type"],
                method="gillnet",
                local_date=r["local_date"],
                catch_count=r["captures"],
                effort=r["effort_m_seconds"],
                effort_unit="net_metre_seconds",
                effort_basis="row_measured",
                blockers=shared,
            )
        )
    return out


def from_pike_learning(prepared) -> list[Observation]:
    """Lucas et al. single-lake bait rotation (Figshare v1, CC BY 4.0); casts are the effort."""
    source = "lucas2026-pike-learning"
    blockers = ("single_waterbody",)
    if not prepared.get("calibration_ready", False):
        blockers += ("design_discrepancy_unresolved",)
    out = []
    for r in prepared["effort_records"]:
        out.append(
            Observation(
                source_id=source,
                source_key=f"row:{r['source_row']}",
                evidence_kind="angling_session",
                scientific_name=prepared["scientific_name"],
                country=prepared["country"],
                waterbody_key=f"{source}:research-lake",
                method="rod_and_line",
                local_date=r["local_date"],
                catch_count=r["captures"],
                effort=float(r["casts"]) if r["casts"] else None,
                effort_unit="casts" if r["casts"] else None,
                effort_basis="row_measured" if r["casts"] else "none",
                clusters={"angler": r["angler_cluster"], "block": str(r["source_block"])},
                covariates={
                    "bait": Covariate(r["bait"], None, "measured", source),
                    "prior_dates_captures": Covariate(
                        r["prior_dates_captures"], "1", "derived", f"{source}: strictly prior dates"
                    ),
                },
                measures={"attacks": r["attacks"]},
                blockers=blockers,
            )
        )
    return out


def population_survey_rows(connection, limit=None):
    """Stream national survey evidence (NORS, ASPE) as population-survey observations.

    Survey indices (NPUE/WPUE or IPR input counts) are kept as ``measures``; they are not
    angling catches and are never placed in ``catch_count``.
    """
    import json

    query = (
        "SELECT e.id, e.source_id, e.location_id, e.scientific_name, e.observed_date, "
        "e.metrics, l.provider FROM evidence e JOIN locations l ON l.id = e.location_id "
        "ORDER BY e.id"
    )
    if limit is not None:
        query += f" LIMIT {int(limit)}"
    for row_id, _source, location, name, date, metrics, provider in connection.execute(query):
        values = {
            k: float(v)
            for k, v in json.loads(metrics).items()
            if isinstance(v, (int, float)) and not isinstance(v, bool)
        }
        country = {"se-nors": "SE", "fr-aspe": "FR"}.get(provider)
        if country is None:
            raise ValueError(f"Unknown population provider: {provider}")
        yield Observation(
            source_id=f"population:{provider}",
            source_key=row_id,
            evidence_kind="population_survey",
            scientific_name=name,
            country=country,
            waterbody_key=location,
            method="gillnet" if provider == "se-nors" else "electrofishing",
            local_date=date,
            measures=values,
            blockers=("survey_index_not_angling_outcome",),
        )
