"""Import paired-lure rounds and contact-conditioned landing records separately."""

from __future__ import annotations

import csv
import json
import re
from collections import Counter, defaultdict
from pathlib import Path

from .field_surveys import number
from .session_corpus import fetch_asset, verify

CATALOGUE = Path(__file__).with_name("lure_trial_sources.json")
TAXA = {
    "Perch": "Perca fluviatilis",
    "Pike": "Esox lucius",
    "Catfish": "Silurus glanis",
    "Round_goby": "Neogobius melanostomus",
}


def minutes(value):
    if not re.fullmatch(r"\d{2}:\d{2}", value):
        raise ValueError("Invalid source clock")
    hours, mins = map(int, value.split(":"))
    if hours > 23 or mins > 59:
        raise ValueError("Invalid source clock")
    return hours * 60 + mins


def perch_units(rounds, fish, factory):
    by_round = {}
    for row in rounds:
        key = row["Round.ID"]
        if key in by_round:
            raise ValueError("Duplicate fishing round")
        if minutes(row["End.time"]) - minutes(row["Starting.time"]) != 30:
            raise ValueError("Round differs from documented 30-minute protocol")
        by_round[key] = row
    catches, conflicts, fish_ids = defaultdict(list), defaultdict(list), set()
    for row in fish:
        key = row["Round.ID"]
        if key not in by_round:
            raise ValueError("Capture has no fishing round")
        if row["Fish.ID"] in fish_ids:
            raise ValueError("Duplicate captured fish")
        fish_ids.add(row["Fish.ID"])
        if row["Species"] not in TAXA or row["Color"] not in {"fluo", "non_fluo"}:
            raise ValueError("Unknown capture species or lure code")
        for field in ("Date", "Waterbody", "Lure_size"):
            if row[field] != by_round[key][field]:
                raise ValueError("Capture/round context conflict")
        if row["Angler"] != by_round[key]["Angler"]:
            conflicts[key].append(
                {
                    "fish_id": row["Fish.ID"],
                    "round_angler": by_round[key]["Angler"],
                    "fish_angler": row["Angler"],
                }
            )
        catches[key].append(row)
    result = []
    for key, row in by_round.items():
        counts = Counter(TAXA[x["Species"]] for x in catches[key])
        # Perch was explicitly targeted; absence from the complete catch log is a valid round zero.
        counts.setdefault("Perca fluviatilis", 0)
        flags = [
            "experimental_round_not_full_outing",
            "calendar_year_missing",
            "paired_lures_share_one_angler_effort",
            "anonymous_waterbody",
        ]
        if conflicts[key]:
            flags.append("capture_round_angler_conflict")
        result.append(
            factory(
                "perch_fluorescence",
                "round:" + key,
                "angling_gear_trial",
                "Eurasia",
                "perch_fluorescence:" + row["Waterbody"],
                country="DE",
                target_taxa=["Perca fluviatilis"],
                effort=1800,
                effort_unit="person_seconds",
                rate_ready=not bool(conflicts[key]),
                outcomes={name: {"count": count} for name, count in counts.items()},
                flags=flags,
                context={
                    "source_date_mm_dd": row["Date"],
                    "source_month_label": row["Month"],
                    "date_precision": "month_day_without_year",
                    "source_angler_code": row["Angler"],
                    "source_start_clock": row["Starting.time"],
                    "source_end_clock": row["End.time"],
                    "timezone_status": "local_clock_offset_unresolved",
                    "sampling_cluster": row["Waterbody"] + ":" + row["Date"],
                    "lure_size": row["Lure_size"],
                    "fluorescent_lure_position": row["Position_fluo_lure"],
                    "simultaneous_lures": 2,
                    "cloud_cover_percent": number(row["Cloud_cover"]),
                    "mean_surface_illuminance_lux": number(row["Avg_light_intensity"]),
                    "estimated_round_mean_depth_m": number(row["Depth"]),
                    "source_turbidity_label": row["Turbidity"],
                    "source_secchi_depth": number(row["Secci_depth"]),
                    "shadow_percent": number(row["Perc_in_shadow"]),
                    "perch_counts_by_lure": {
                        color: sum(
                            x["Species"] == "Perch" and x["Color"] == color for x in catches[key]
                        )
                        for color in ("fluo", "non_fluo")
                    },
                    "angler_conflicts": conflicts[key],
                    "capture_details": [
                        {
                            "fish_id": x["Fish.ID"],
                            "species": TAXA[x["Species"]],
                            "length_mm": number(x["Length_mm"]),
                            "source_clock": x["Time"],
                            "lure_color": x["Color"],
                            "lure_position": x["Lure_position"],
                            "capture_depth_m": number(x["Depth"]),
                            "hooking_depth_label": x["Hooking_depth"],
                            "surface_illuminance_lux": number(x["Light_intensity"]),
                        }
                        for x in catches[key]
                    ],
                },
            )
        )
    return result, {
        "rounds": len(result),
        "captured_fish": len(fish_ids),
        "species_counts": dict(Counter(TAXA[x["Species"]] for x in fish)),
        "zero_perch_rounds": sum(r["outcomes"]["Perca fluviatilis"]["count"] == 0 for r in result),
        "zero_all_fish_rounds": sum(not catches[k] for k in by_round),
        "angler_conflicting_rounds": sum(bool(v) for v in conflicts.values()),
        "angler_conflicting_fish": sum(len(v) for v in conflicts.values()),
        "missing_illuminance_rounds": sum(
            r["context"]["mean_surface_illuminance_lux"] is None for r in result
        ),
        "total_person_hours": len(result) / 2,
        "full_calendar_dates": 0,
    }


def pike_units(rows, factory):
    result = []
    for index, row in rows:
        if index < 20:
            continue
        if any(
            row.get(key) not in values
            for key, values in {
                "B": {"1", "2"},
                "C": {"1", "2"},
                "D": {"1", "2"},
                "G": {"0", "1"},
            }.items()
        ):
            raise ValueError("Unknown pike rig or outcome code")
        if not re.fullmatch(r"\d{4}-(?:[1-9]|1[0-2])", row["E"]):
            raise ValueError("Invalid pike contact year/month")
        result.append(
            factory(
                "pike_rig",
                f"sheet1:row:{index}",
                "fish_contact",
                "Eurasia",
                "pike_rig:baltic_coast_unresolved",
                outcomes={"Esox lucius": {"landed": row["G"] == "1"}},
                flags=[
                    "contact_conditioned_sample_not_session",
                    "fishing_effort_unreported",
                    "date_month_only",
                    "temperature_is_season_code",
                ],
                context={
                    "source_year_month": row["E"],
                    "source_fisher_code": row["F"],
                    "lure_type": {"1": "softbait", "2": "hardbait"}[row["B"]],
                    "rig": {"1": "release_rig_small_hooks", "2": "normal_mount_big_hooks"}[
                        row["C"]
                    ],
                    "season_code": row["D"],
                    "season": {"1": "winter_nov_apr", "2": "summer_may_oct"}[row["D"]],
                    "water_temperature_c": None,
                    "unhooking_seconds": number(row.get("H")),
                    "hook_wound_ordinal": number(row.get("I")),
                    "bleeding_ordinal": number(row.get("J")),
                    "country_scope": ["DK", "DE"],
                    "date_precision": "month",
                },
            )
        )
    return result


def load_batch(root, factory, workbook_reader, *, fetch=False):
    catalogue = json.loads(CATALOGUE.read_text())
    if sum(a["bytes"] for a in catalogue["assets"]) > catalogue["download_budget_bytes"]:
        raise ValueError("Lure-trial download budget exceeded")
    for asset in catalogue["assets"]:
        if fetch:
            fetch_asset(root, asset)
        verify((root / asset["path"]).read_bytes(), asset)

    def read(name):
        with (root / name).open(newline="", encoding="utf-8-sig") as stream:
            return list(csv.DictReader(stream))

    records, audit = perch_units(
        read("Fishing_round_data_master_df.csv"), read("Fish_Ind_master_df.csv"), factory
    )
    pike = pike_units(
        workbook_reader(root / "rawdata-citizenscience-bursell-arlinghaus-april2018.xlsx"), factory
    )
    records += pike
    audit["pike_contacts"] = len(pike)
    audit["pike_landed"] = sum(r["outcomes"]["Esox lucius"]["landed"] for r in pike)
    audit["quota_added"] = 0
    meta = {s["id"]: s for s in catalogue["sources"]}
    inventory = [
        {
            **a,
            "license": meta[a["source"]]["license"],
            "attribution": meta[a["source"]]["attribution"],
        }
        for a in catalogue["assets"]
    ]
    return records, audit, inventory
