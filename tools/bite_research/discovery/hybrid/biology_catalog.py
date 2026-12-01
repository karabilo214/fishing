"""Source profiles from normalized FishBase fields; missing descriptors remain absent."""

import json
import sqlite3
from collections import defaultdict
from statistics import median

from ..validation_data import finite


def definition(kind, field, source, references=None, **parameters):
    return {
        "kind": kind,
        "field": field,
        "source": source,
        "references": references or {},
        **parameters,
    }


def build(catalog_path, empirical_path):
    names, profiles = {}, {}
    with sqlite3.connect(f"file:{catalog_path.resolve()}?mode=ro", uri=True) as db:
        for name, payload in db.execute(
            "SELECT scientific_name,payload FROM species WHERE extinct IS NULL OR extinct=0"
        ):
            item = json.loads(payload)
            names[item["id"]] = name
            fields = {
                t["source_field"]: t["source_value"] for t in item.get("biological_traits", [])
            }
            source_id = next(
                (
                    s.get("provider_id") or s.get("taxon_id", "").split(":")[-1]
                    for s in item.get("source_records", [])
                    if s.get("provider") == "fishbase"
                ),
                None,
            )
            if not source_id:
                source_id = next(
                    (
                        t.get("source_id", "").split(":")[-1]
                        for t in item.get("biological_traits", [])
                        if t.get("source_id", "").startswith("fishbase:")
                    ),
                    None,
                )
            if not source_id:
                continue
            source = "https://www.fishbase.se/summary/" + str(source_id)
            lo, hi = fields.get("DepthRangeComShallow"), fields.get("DepthRangeComDeep")
            if lo is None or hi is None:
                lo, hi = fields.get("DepthRangeShallow"), fields.get("DepthRangeDeep")
            if finite(lo) and finite(hi) and 0 <= lo < hi:
                profiles.setdefault(name, {})["habitat_depth"] = definition(
                    "range",
                    "habitat_layer_depth_m",
                    source,
                    preferred_range=[lo, hi],
                    unit="m",
                    scope="published_species_depth_range_not_waterbody_average",
                )
    grouped = defaultdict(lambda: defaultdict(list))
    with sqlite3.connect(f"file:{empirical_path.resolve()}?mode=ro", uri=True) as db:
        for (payload,) in db.execute("SELECT payload FROM records WHERE kind='biological_fact'"):
            record = json.loads(payload)
            name = names.get(record.get("species_id"))
            if name and record["source_table"] in {"spawning", "popgrowth", "diet_items", "oxygen"}:
                grouped[name][record["source_table"]].append(record)
    for name, tables in grouped.items():
        profile = profiles.setdefault(name, {})
        for table, records in tables.items():
            source = (
                "https://www.fishbase.se/summary/" + records[0]["provider_taxon_id"].split(":")[-1]
            )
            refs = {str(r["source_row_id"]): r.get("references", {}) for r in records}
            if table == "popgrowth":
                values = [
                    r["values"]["K"]
                    for r in records
                    if finite(r["values"].get("K")) and r["values"]["K"] > 0
                ]
                if values:
                    profile["growth_metabolism"] = definition(
                        "growth",
                        "fish_age_years",
                        source,
                        refs,
                        growth_k_per_year=median(values),
                        unit="year",
                        scope="relative_von_Bertalanffy_growth_derivative_energy_proxy_not_feeding_rate",
                    )
            elif table == "spawning":
                pairs = [(r["values"].get("TempLow"), r["values"].get("TempHigh")) for r in records]
                pairs = [(a, b) for a, b in pairs if finite(a) and finite(b) and -2 <= a < b <= 45]
                if pairs:
                    profile["reproductive_phase"] = definition(
                        "range",
                        "water_temperature",
                        source,
                        refs,
                        preferred_range=[
                            median(a for a, _ in pairs) + 273.15,
                            median(b for _, b in pairs) + 273.15,
                        ],
                        unit="K",
                        scope="published_spawning_temperature_correspondence_not_observed_spawning",
                    )
            elif table == "diet_items":
                food = sorted(
                    {
                        r["values"]["FoodII"]
                        for r in records
                        if isinstance(r["values"].get("FoodII"), str)
                        and r["values"].get("DietPercent", 0) > 0
                    }
                )
                if food:
                    profile["food_base"] = definition(
                        "food_overlap",
                        "available_food",
                        source,
                        refs,
                        preferred=food,
                        scope="published_diet_categories_not_observed_local_food",
                    )
            elif table == "oxygen":
                # OxygenCons is mg/kg/hour and cannot become a water concentration.
                # Retain only actual concentration in unstressed routine/standard studies.
                concentrations = [
                    r["values"]["Oxygenmgl"] * 0.001
                    for r in records
                    if finite(r["values"].get("Oxygenmgl"))
                    and r["values"]["Oxygenmgl"] > 0
                    and r["values"].get("AppliedStress") in ("none", "no stress")
                    and r["values"].get("MetabolicLevel") in ("routine", "standard")
                ]
                if len(set(concentrations)) > 1:
                    profile["oxygen"] = definition(
                        "range",
                        "dissolved_oxygen",
                        source,
                        refs,
                        preferred_range=[min(concentrations), max(concentrations)],
                        unit="kg/m3",
                        scope="concentrations_in_unstressed_metabolic_studies_not_lethal_limits_or_feeding_optimum",
                    )
    return profiles
