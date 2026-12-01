"""Estimated radiation from daily weather (FAO-56 eq. 21, 36, 39, 50).

Hargreaves' inland coefficient is 0.16. Elevation is unknown here: clear-sky
transmittance assumes sea level. Longwave is reconstructed from FAO net outgoing
radiation and the air-temperature blackbody flux; this is an approximation,
not a measured radiative flux over a lake. It is validated as a separate mode.
"""

from datetime import date
from math import acos, cos, exp, pi, sin, sqrt, tan

from .model import STEFAN_BOLTZMANN, bounded


def estimate_radiation(
    day: date, latitude: float, mean_c: float, minimum_c: float, maximum_c: float, humidity: float
) -> tuple[float, float]:
    bounded("latitude", latitude, -90, 90)
    bounded("minimum_temperature_c", minimum_c, -80, 60)
    bounded("maximum_temperature_c", maximum_c, minimum_c, 60)
    bounded("mean_temperature_c", mean_c, minimum_c, maximum_c)
    bounded("humidity", humidity, 0, 1)
    j = day.timetuple().tm_yday
    phi = latitude * pi / 180
    dr = 1 + 0.033 * cos(2 * pi * j / 365)
    decl = 0.409 * sin(2 * pi * j / 365 - 1.39)
    sunset = acos(max(-1, min(1, -tan(phi) * tan(decl))))
    extraterrestrial = max(
        0,
        24
        * 60
        / pi
        * 0.0820
        * dr
        * (sunset * sin(phi) * sin(decl) + cos(phi) * cos(decl) * sin(sunset)),
    )
    clear = 0.75 * extraterrestrial
    short_mj = min(clear, 0.16 * sqrt(maximum_c - minimum_c) * extraterrestrial)
    # FAO-56 bounds the cloud correction ratio; in polar night its value
    # cannot be recovered from sunlight. That domain is explicitly unsupported.
    if clear < 0.01:
        raise ValueError("Radiation estimation unavailable in polar night")
    ratio = max(0.3, min(1, short_mj / clear))

    def saturation(c: float) -> float:
        return 0.6108 * exp(17.27 * c / (c + 237.3))

    vapour_kpa = humidity * (saturation(minimum_c) + saturation(maximum_c)) / 2
    humidity_factor = 0.34 - 0.14 * sqrt(vapour_kpa)
    if humidity_factor < 0:
        raise ValueError("Outside FAO longwave humidity domain")
    outgoing_mj = (
        4.903e-9
        * ((maximum_c + 273.15) ** 4 + (minimum_c + 273.15) ** 4)
        / 2
        * humidity_factor
        * (1.35 * ratio - 0.35)
    )
    longwave_down = STEFAN_BOLTZMANN * (mean_c + 273.15) ** 4 - outgoing_mj * 1e6 / 86400
    return short_mj * 1e6 / 86400, longwave_down
