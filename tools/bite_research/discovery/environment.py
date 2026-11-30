"""Reconstruction of historical astronomical, weather and hydrological conditions.

Reconstruction needs a verified location and a date. Observations without coordinates, or
with only a local wall-clock time and no time zone, get explicit missing reasons instead of
guessed values. Astronomy is computed locally (NOAA solar and Meeus lunar approximations);
weather comes from a pinned archive provider through an adapter with a local cache.
"""

from __future__ import annotations

import hashlib
import json
import math
import urllib.parse
import urllib.request
from datetime import UTC, date, datetime, timedelta
from pathlib import Path
from typing import Protocol

from .schema import Covariate, Observation

ASTRONOMY_PROVENANCE = "fishtactix:astronomy NOAA solar / Meeus lunar approximation"


def _julian_day(moment: datetime) -> float:
    moment = moment.astimezone(UTC)
    return moment.timestamp() / 86400.0 + 2440587.5


def solar_position(moment: datetime, latitude: float, longitude: float) -> float:
    """Solar elevation in degrees (NOAA spreadsheet algorithm, ~0.1° for 1950–2050)."""
    jc = (_julian_day(moment) - 2451545.0) / 36525.0
    geom_mean_long = (280.46646 + jc * (36000.76983 + jc * 0.0003032)) % 360
    geom_mean_anom = 357.52911 + jc * (35999.05029 - 0.0001537 * jc)
    ecc = 0.016708634 - jc * (0.000042037 + 0.0000001267 * jc)
    m = math.radians(geom_mean_anom)
    center = (
        math.sin(m) * (1.914602 - jc * (0.004817 + 0.000014 * jc))
        + math.sin(2 * m) * (0.019993 - 0.000101 * jc)
        + math.sin(3 * m) * 0.000289
    )
    true_long = geom_mean_long + center
    omega = 125.04 - 1934.136 * jc
    app_long = true_long - 0.00569 - 0.00478 * math.sin(math.radians(omega))
    mean_obliq = 23 + (26 + (21.448 - jc * (46.815 + jc * (0.00059 - jc * 0.001813))) / 60) / 60
    obliq = mean_obliq + 0.00256 * math.cos(math.radians(omega))
    decl = math.asin(math.sin(math.radians(obliq)) * math.sin(math.radians(app_long)))
    y = math.tan(math.radians(obliq / 2)) ** 2
    l0 = math.radians(geom_mean_long)
    eq_time = 4 * math.degrees(
        y * math.sin(2 * l0)
        - 2 * ecc * math.sin(m)
        + 4 * ecc * y * math.sin(m) * math.cos(2 * l0)
        - 0.5 * y * y * math.sin(4 * l0)
        - 1.25 * ecc * ecc * math.sin(2 * m)
    )
    utc = moment.astimezone(UTC)
    minutes = utc.hour * 60 + utc.minute + utc.second / 60
    true_solar = (minutes + eq_time + 4 * longitude) % 1440
    hour_angle = true_solar / 4 - 180 if true_solar >= 0 else true_solar / 4 + 180
    lat = math.radians(latitude)
    cos_zenith = math.sin(lat) * math.sin(decl) + math.cos(lat) * math.cos(decl) * math.cos(
        math.radians(hour_angle)
    )
    return 90 - math.degrees(math.acos(max(-1.0, min(1.0, cos_zenith))))


def day_length_seconds(day: date, latitude: float) -> float:
    """Astronomical day length (sun centre above -0.833°), 0 in polar night, 86400 in polar day."""
    n = day.timetuple().tm_yday
    decl = math.radians(23.44) * math.sin(2 * math.pi * (284 + n) / 365)
    lat = math.radians(latitude)
    cos_h = (math.sin(math.radians(-0.833)) - math.sin(lat) * math.sin(decl)) / (
        math.cos(lat) * math.cos(decl)
    )
    if cos_h <= -1:
        return 86400.0
    if cos_h >= 1:
        return 0.0
    return 2 * math.degrees(math.acos(cos_h)) / 15 * 3600


def moon_phase(moment: datetime) -> dict:
    """Lunar phase angle and illuminated fraction (Meeus ch. 48 low-precision terms)."""
    t = (_julian_day(moment) - 2451545.0) / 36525.0
    d = math.radians((297.8501921 + 445267.1114034 * t) % 360)
    m = math.radians((357.5291092 + 35999.0502909 * t) % 360)
    mp = math.radians((134.9633964 + 477198.8675055 * t) % 360)
    phase_angle = (
        180
        - math.degrees(d)
        - 6.289 * math.sin(mp)
        + 2.100 * math.sin(m)
        - 1.274 * math.sin(2 * d - mp)
        - 0.658 * math.sin(2 * d)
        - 0.214 * math.sin(2 * mp)
        - 0.110 * math.sin(d)
    ) % 360
    illuminated = (1 + math.cos(math.radians(phase_angle))) / 2
    elongation = (math.degrees(d) % 360) / 360  # 0 new moon, 0.5 full moon
    return {"illuminated_fraction": illuminated, "synodic_fraction": elongation}


def astronomy_covariates(o: Observation) -> tuple[dict[str, Covariate], list[str]]:
    """Astronomical covariates available for an observation, plus reasons for gaps."""
    missing = []
    if o.local_date is None:
        return {}, ["date_unknown"]
    day = date.fromisoformat(o.local_date)
    noon = datetime(day.year, day.month, day.day, 12, tzinfo=UTC)
    out = {
        "moon_illuminated_fraction": Covariate(
            moon_phase(noon)["illuminated_fraction"], "1", "reconstructed", ASTRONOMY_PROVENANCE
        ),
    }
    if o.latitude is None:
        missing.append("location_unknown")
    else:
        out["day_length"] = Covariate(
            day_length_seconds(day, o.latitude), "s", "reconstructed", ASTRONOMY_PROVENANCE
        )
    if o.local_start_minute is None:
        missing.append("clock_time_unknown")
    elif o.timezone is None:
        missing.append("timezone_unknown")
    elif o.latitude is not None:
        from zoneinfo import ZoneInfo

        mid = (o.local_start_minute + o.local_end_minute) / 2
        local = datetime(day.year, day.month, day.day, tzinfo=ZoneInfo(o.timezone)) + timedelta(
            minutes=mid
        )
        out["solar_elevation_midpoint"] = Covariate(
            solar_position(local, o.latitude, o.longitude),
            "deg",
            "reconstructed",
            ASTRONOMY_PROVENANCE,
        )
    return out, missing


class WeatherProvider(Protocol):
    provider_id: str

    def daily(self, latitude: float, longitude: float, start: date, end: date) -> dict: ...

    def hourly(self, latitude: float, longitude: float, start: date, end: date) -> dict: ...


class HydrologyProvider(Protocol):
    provider_id: str

    def daily(self, waterbody_key: str, start: date, end: date) -> dict: ...


class OpenMeteoArchive:
    """ERA5 reanalysis through the Open-Meteo historical API (CC BY 4.0), cached by request.

    Daily aggregates are requested in UTC days, hourly values for tendencies at the session
    midpoint. Values are converted to base units.
    """

    provider_id = "open-meteo-archive-era5"
    URL = "https://archive-api.open-meteo.com/v1/archive"
    DAILY = (
        "temperature_2m_mean",
        "surface_pressure_mean",
        "wind_speed_10m_mean",
        "cloud_cover_mean",
        "precipitation_sum",
    )

    def __init__(self, cache: Path, opener=urllib.request.urlopen):
        self.cache = cache
        self.opener = opener

    HOURLY = ("surface_pressure", "temperature_2m")

    def _request_url(self, latitude, longitude, start, end, resolution="daily"):
        query = urllib.parse.urlencode(
            {
                "latitude": f"{latitude:.4f}",
                "longitude": f"{longitude:.4f}",
                "start_date": start.isoformat(),
                "end_date": end.isoformat(),
                resolution: ",".join(self.DAILY if resolution == "daily" else self.HOURLY),
                "timezone": "UTC",
                "wind_speed_unit": "ms",
            }
        )
        return f"{self.URL}?{query}"

    def _fetch(self, url):
        key = hashlib.sha256(url.encode()).hexdigest()
        path = self.cache / f"{key}.json"
        if path.exists():
            return json.loads(path.read_text(encoding="utf-8"))
        with self.opener(url, timeout=60) as response:  # noqa: S310 - fixed https host
            body = response.read()
        envelope = {
            "url": url,
            "sha256": hashlib.sha256(body).hexdigest(),
            "fetched_at": datetime.now(UTC).isoformat(timespec="seconds"),
            "body": json.loads(body),
        }
        self.cache.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(envelope, sort_keys=True), encoding="utf-8")
        tmp.replace(path)
        return envelope

    def daily(self, latitude, longitude, start, end):
        envelope = self._fetch(self._request_url(latitude, longitude, start, end))
        conversions = {
            "temperature_2m_mean": ("air_temperature", "K", lambda v: v + 273.15),
            "surface_pressure_mean": ("surface_pressure", "Pa", lambda v: v * 100),
            "wind_speed_10m_mean": ("wind_speed", "m/s", lambda v: v),
            "cloud_cover_mean": ("cloud_cover", "1", lambda v: v / 100),
            "precipitation_sum": ("precipitation", "m", lambda v: v / 1000),
        }
        return {
            "provenance": f"{self.provider_id}:{envelope['sha256']}",
            "days": _series(envelope["body"]["daily"], conversions),
        }

    def hourly(self, latitude, longitude, start, end):
        envelope = self._fetch(self._request_url(latitude, longitude, start, end, "hourly"))
        conversions = {
            "surface_pressure": ("surface_pressure", "Pa", lambda v: v * 100),
            "temperature_2m": ("air_temperature", "K", lambda v: v + 273.15),
        }
        return {
            "provenance": f"{self.provider_id}:{envelope['sha256']}",
            "hours": _series(envelope["body"]["hourly"], conversions),
        }


def _series(block, conversions):
    out = {}
    for i, stamp in enumerate(block["time"]):
        values = {}
        for source, (name, unit, convert) in conversions.items():
            raw = block.get(source, [None] * len(block["time"]))[i]
            if raw is not None:
                values[name] = (convert(raw), unit)
        out[stamp] = values
    return out


def weather_covariates(o: Observation, provider: WeatherProvider):
    """Same-day (UTC day) weather aggregates; only with known location and date."""
    if o.local_date is None:
        return {}, ["date_unknown"]
    if o.latitude is None:
        return {}, ["location_unknown"]
    day = date.fromisoformat(o.local_date)
    series = provider.daily(o.latitude, o.longitude, day, day)
    today = series["days"].get(day.isoformat(), {})
    out = {
        name: Covariate(value, unit, "reconstructed", series["provenance"])
        for name, (value, unit) in today.items()
    }
    missing = [] if out else ["provider_returned_no_values"]
    return out, missing


PRESSURE_WINDOWS_H = (3, 6, 12, 24, 48)


def session_midpoint_utc(o: Observation) -> datetime | None:
    if o.local_date is None or o.local_start_minute is None or o.timezone is None:
        return None
    from zoneinfo import ZoneInfo

    day = date.fromisoformat(o.local_date)
    mid = (o.local_start_minute + o.local_end_minute) / 2
    local = datetime(day.year, day.month, day.day, tzinfo=ZoneInfo(o.timezone)) + timedelta(
        minutes=mid
    )
    return local.astimezone(UTC)


def tendency_covariates(o: Observation, provider):
    """Pressure tendencies over 3/6/12/24/48 h and 24 h air-temperature change at the
    session midpoint. Requires coordinates, clock time and a time zone."""
    if o.latitude is None:
        return {}, ["location_unknown"]
    moment = session_midpoint_utc(o)
    if moment is None:
        return {}, ["session_time_unknown"]
    hour = (moment + timedelta(minutes=30)).replace(minute=0, second=0, microsecond=0)
    series = provider.hourly(
        o.latitude, o.longitude, (hour - timedelta(hours=48)).date(), hour.date()
    )
    hours = series["hours"]

    def at(t, name):
        value = hours.get(t.strftime("%Y-%m-%dT%H:%M"), {}).get(name)
        return None if value is None else value[0]

    out = {}
    now_p = at(hour, "surface_pressure")
    if now_p is not None:
        for h in PRESSURE_WINDOWS_H:
            before = at(hour - timedelta(hours=h), "surface_pressure")
            if before is not None:
                out[f"pressure_change_{h}h"] = Covariate(
                    now_p - before, "Pa", "reconstructed", series["provenance"]
                )
    now_t, before_t = at(hour, "air_temperature"), at(hour - timedelta(hours=24), "air_temperature")
    if now_t is not None and before_t is not None:
        out["air_temperature_change_24h"] = Covariate(
            now_t - before_t, "K", "reconstructed", series["provenance"]
        )
    return out, ([] if out else ["provider_returned_no_values"])


def reconstruct(observations, weather: WeatherProvider | None = None, hydrology=None):
    """Return observations enriched with reconstructed covariates and a coverage report.

    Source measurements always win: a reconstructed value never overwrites a covariate of
    the same name that the original study measured.
    """
    enriched, reasons = [], {}
    for o in observations:
        extra, missing = astronomy_covariates(o)
        if weather is not None:
            w, wm = weather_covariates(o, weather)
            extra.update(w)
            missing += [f"weather_{m}" for m in wm]
            t, tm = tendency_covariates(o, weather)
            extra.update(t)
            missing += [f"tendency_{m}" for m in tm]
        else:
            missing.append("weather_provider_not_configured")
        if hydrology is None:
            missing.append("hydrology_provider_not_configured")
        merged = dict(extra)
        merged.update(o.covariates)
        enriched.append(_with_covariates(o, merged))
        for m in sorted(set(missing)):
            reasons[m] = reasons.get(m, 0) + 1
    names = sorted(
        {k for o in enriched for k, c in o.covariates.items() if c.status == "reconstructed"}
    )
    coverage = {
        n: sum(
            1 for o in enriched if n in o.covariates and o.covariates[n].status == "reconstructed"
        )
        for n in names
    }
    return enriched, {
        "rows": len(enriched),
        "reconstructed": coverage,
        "missing_reasons": dict(sorted(reasons.items())),
    }


def _with_covariates(o: Observation, covariates):
    from dataclasses import replace

    return replace(o, covariates=covariates)
