"""Strict adapters. Missing values and unknown units never become zero."""

from datetime import date
from math import isfinite

from .model import Forcing
from .radiation import estimate_radiation as radiation_from_weather

SYKE = "https://rajapinnat.ymparisto.fi/api/Hydrologiarajapinta/1.2/odata/"
POWER = "https://power.larc.nasa.gov/api/temporal/daily/point"
POWER_PARAMETERS = "T2M,T2M_MIN,T2M_MAX,RH2M,WS10M,PS,ALLSKY_SFC_SW_DWN,ALLSKY_SFC_LW_DWN"


def number(value: object) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float, str)):
        raise ValueError("Not a finite source number")
    result = float(value)
    if not isfinite(result):
        raise ValueError("Not a finite source number")
    return result


def syke_observations(payload: dict, station: int) -> dict[str, float]:
    """Daily reporting dates are retained; midnight is not an observation time.

    The surface series supplies no per-row depth/uncertainty/quality flags. Those
    fields must stay unknown. Conflicting duplicates are rejected as a whole day.
    """
    observations: dict[str, float] = {}
    conflicts: set[str] = set()
    for row in payload["value"]:
        if row.get("Paikka_Id") != station:
            raise ValueError("SYKE station mismatch")
        day = date.fromisoformat(row["Aika"][:10]).isoformat()
        try:
            value = number(row.get("Arvo")) + 273.15
        except ValueError:
            continue
        if not 273.15 <= value <= 313.15:
            continue
        if day in observations and observations[day] != value:
            conflicts.add(day)
        observations[day] = value
    return {day: value for day, value in observations.items() if day not in conflicts}


def power_forcings(payload: dict, *, estimate_radiation: bool = False) -> dict[str, Forcing]:
    if payload["header"]["time_standard"] != "UTC":
        raise ValueError("POWER forcing requires UTC days")
    units = {
        "T2M": "C",
        "RH2M": "%",
        "WS10M": "m/s",
        "PS": "kPa",
    }
    units.update(
        {"T2M_MIN": "C", "T2M_MAX": "C"}
        if estimate_radiation
        else {"ALLSKY_SFC_SW_DWN": "kW-hr/m^2/day", "ALLSKY_SFC_LW_DWN": "kW-hr/m^2/day"}
    )
    for key, unit in units.items():
        if payload["parameters"][key]["units"] != unit:
            raise ValueError(f"Unexpected POWER unit: {key}")
    raw = payload["properties"]["parameter"]
    fill = payload["header"]["fill_value"]
    result = {}
    for day in raw["T2M"]:
        try:
            values = {key: number(raw[key].get(day)) for key in units}
            if any(value == fill for value in values.values()):
                continue
            parsed_day = date.fromisoformat(f"{day[:4]}-{day[4:6]}-{day[6:8]}")
            if estimate_radiation:
                sw, lw = radiation_from_weather(
                    parsed_day,
                    number(payload["geometry"]["coordinates"][1]),
                    values["T2M"],
                    values["T2M_MIN"],
                    values["T2M_MAX"],
                    values["RH2M"] / 100,
                )
            else:
                sw, lw = (
                    values["ALLSKY_SFC_SW_DWN"] * 1000 / 24,
                    values["ALLSKY_SFC_LW_DWN"] * 1000 / 24,
                )
            forcing = Forcing(
                values["T2M"] + 273.15,
                values["RH2M"] / 100,
                values["WS10M"],
                values["PS"] * 1000,
                sw,
                lw,
            )
        except ValueError:
            continue
        result[date.fromisoformat(f"{day[:4]}-{day[4:6]}-{day[6:8]}").isoformat()] = forcing
    return result
