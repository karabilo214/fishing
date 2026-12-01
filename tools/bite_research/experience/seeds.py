"""Owner-proposed hypotheses; thresholds and weights are engineering policy."""

import json
from pathlib import Path

POLICY = json.loads(Path(__file__).with_name("policy.json").read_text())

OWNER = "owner-experience-proposal:2026-12-01"


def eq(field, value):
    return {"field": field, "op": "eq", "value": value}


def gte(field, value):
    return {"field": field, "op": "gte", "value": value}


def seeds(policy=None):
    policy = POLICY if policy is None else policy
    # One row per proposed observation, not per taxon in its scope.
    records = []

    def add(key, families, group, weight, conditions, species=(), target="activity", unresolved=()):
        records.append(
            {
                "id": "owner:" + key,
                "families": list(families),
                "species": list(species),
                "mechanism_group": group,
                "initial_weight": weight,
                "confidence": policy["expert_confidence"],
                "conditions": conditions,
                "source_ids": [OWNER],
                "response_target": target,
                "source_type": "angler_experience",
                "status": "experimental_expert_rule"
                if families and not unresolved and target == "activity"
                else "hypothesis_not_operational",
                "unresolved": list(unresolved),
                "trainable": True,
            }
        )

    carp = ["Cyprinidae", "Tincidae"]
    warm_species = ["Carassius carassius", "Carassius gibelio", "Cyprinus carpio", "Tinca tinca"]
    add(
        "rain_after_heat",
        carp,
        "rain_recovery",
        10,
        [
            gte("preceding_hot_days", policy["preceding_hot_days"]),
            eq("rain_intensity", "moderate"),
            gte("water_temperature_k", policy["warm_water_min_k"]),
        ],
        warm_species,
    )
    add(
        "tench_prolonged_rain",
        ["Tincidae"],
        "rain_recovery",
        10,
        [
            gte("rain_duration_hours", policy["prolonged_rain_hours"]),
            eq("rain_intensity", "moderate"),
            eq("water_temperature_trend", "stable"),
            gte("water_temperature_k", policy["warm_water_min_k"]),
        ],
    )
    add(
        "washed_terrestrial_insects",
        ["Cyprinidae"],
        "food_pulse",
        10,
        [eq("terrestrial_insects_washed_in", True)],
        ["Scardinius erythrophthalmus", "Squalius cephalus", "Leuciscus idus"],
    )
    add(
        "storm_turbidity_visual_predators",
        ["Esocidae", "Percidae", "Centrarchidae"],
        "visibility",
        -5,
        [eq("turbidity_change", "strong_increase"), eq("visual_predator", True)],
    )
    add(
        "slight_turbidity_clear_water",
        [],
        "visibility",
        2,
        [eq("previous_water_clarity", "clear"), eq("turbidity_change", "slight_increase")],
        unresolved=["which_predators"],
    )
    add(
        "summer_rapid_cooling",
        carp,
        "thermal_event",
        -10,
        [eq("local_season", "summer"), eq("water_temperature_change_24h", "rapid_cooling")],
        warm_species,
    )
    add(
        "spring_sustained_warming",
        carp,
        "thermal_event",
        10,
        [
            eq("local_season", "spring"),
            gte("warming_duration_days", policy["warming_duration_days"]),
        ],
        warm_species,
    )
    add("pike_surface_waves", ["Esocidae"], "surface_mixing", 2, [eq("surface_waves", "moderate")])
    add(
        "heat_hypoxia",
        [],
        "oxygen_stress",
        -10,
        [gte("preceding_hot_days", policy["preceding_hot_days"]), eq("oxygen_state", "deficit")],
        unresolved=["oxygen_sensitive_taxa"],
    )
    add(
        "clouds_clear_water",
        [],
        "visibility",
        2,
        [eq("water_clarity", "clear"), eq("cloud_cover_class", "overcast")],
        unresolved=["which_predators"],
    )
    add("tench_dawn", ["Tincidae"], "daily_activity", 10, [eq("diel_phase", "dawn")])
    add(
        "zander_twilight",
        ["Percidae"],
        "daily_activity",
        10,
        [eq("diel_phase", "dusk")],
        ["Sander lucioperca"],
    )
    add("pike_twilight", ["Esocidae"], "daily_activity", 2, [eq("diel_phase", "dusk")])
    add(
        "catfish_summer_night",
        ["Siluridae"],
        "daily_activity",
        10,
        [eq("local_season", "summer"), eq("diel_phase", "night")],
        ["Silurus glanis"],
    )
    add(
        "crucian_spring_shallows",
        ["Cyprinidae"],
        "thermal_event",
        10,
        [eq("local_season", "spring"), eq("shallow_water_warming", True)],
        ["Carassius carassius", "Carassius gibelio"],
    )
    add(
        "pike_hot_midday_shallows",
        ["Esocidae"],
        "thermal_event",
        -5,
        [eq("diel_phase", "day"), eq("midday_heat", True), eq("open_shallow_spot", True)],
    )
    add(
        "pike_autumn_cooling",
        ["Esocidae"],
        "thermal_event",
        2,
        [eq("local_season", "autumn"), eq("cooling_after_summer_heat", True)],
    )
    add(
        "burbot_seasonal_cold_water",
        ["Lotidae"],
        "thermal_event",
        10,
        [eq("temperature_in_natural_cold_range", True)],
        ["Lota lota"],
    )
    add(
        "aquatic_insect_hatch",
        [],
        "food_pulse",
        10,
        [eq("aquatic_insect_hatch", True)],
        unresolved=["insect_feeding_guild"],
    )
    add(
        "bream_warm_night",
        ["Cyprinidae"],
        "daily_activity",
        2,
        [eq("diel_phase", "night"), gte("water_temperature_k", policy["warm_water_min_k"])],
        ["Abramis brama"],
    )
    add(
        "moderate_rise_flooded_vegetation",
        carp,
        "flood_pulse",
        2,
        [eq("water_level_change", "moderate_rise"), eq("vegetation_newly_flooded", True)],
    )
    add(
        "rapid_current_stillwater_fish",
        [],
        "flow_stress",
        -10,
        [eq("current_change", "rapid_increase")],
        unresolved=["stillwater_guild"],
    )
    add(
        "tributary_invertebrate_supply",
        [],
        "food_pulse",
        2,
        [eq("tributary_invertebrate_pulse", True)],
        unresolved=["invertebrate_feeding_guild"],
    )
    add(
        "rudd_warm_vegetated_backwater",
        ["Cyprinidae"],
        "habitat_cover",
        10,
        [
            eq("vegetation", True),
            eq("current_class", "slow"),
            gte("water_temperature_k", policy["warm_water_min_k"]),
        ],
        ["Scardinius erythrophthalmus"],
    )
    add("pike_vegetation_edge", ["Esocidae"], "habitat_cover", 10, [eq("vegetation_edge", True)])
    add(
        "tench_slow_vegetated_water",
        ["Tincidae"],
        "habitat_cover",
        10,
        [eq("current_class", "slow"), eq("vegetation", True)],
    )
    add(
        "fry_concentration",
        [],
        "food_pulse",
        10,
        [eq("fry_concentration", True)],
        unresolved=["piscivore_guild"],
    )
    add(
        "mixing_oxygen_deficit",
        [],
        "oxygen_recovery",
        2,
        [eq("oxygen_state", "deficit"), eq("surface_mixing", "moderate")],
        unresolved=["taxonomic_scope"],
    )
    add(
        "rapid_drop_littoral_fish",
        [],
        "flow_stress",
        -5,
        [eq("water_level_change", "rapid_drop"), eq("littoral_spot", True)],
        unresolved=["littoral_guild"],
    )
    for key, condition in [
        ("mayfly_imitation", "mass_mayfly_hatch"),
        ("terrestrial_insect_imitation", "terrestrial_insect_fall"),
        ("fry_imitation", "seasonal_fry_abundance"),
        ("grain_runoff", "agricultural_grain_inflow"),
        ("garlic_harvest", "regional_garlic_harvest"),
        ("familiar_lure_pressure", "sustained_angling_pressure"),
        ("turbid_scent_vibration", "turbid_water"),
    ]:
        add(
            key,
            [],
            "bait_choice",
            None,
            [eq(condition, True)],
            target="bait_effectiveness",
            unresolved=["taxonomic_scope", "activity_effect_not_established"],
        )
    return records
