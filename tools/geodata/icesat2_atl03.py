"""Inland lake depths from ICESat-2 ATL03 photons (ADR-0062).

ATL24 bathymetry is masked to sea coasts, so inland depths are derived here from the
geolocated photons of ATL03. Per lake crossing and beam:

1. Photons inside the lake polygon are read with HTTP range requests (h5py over a ranged
   file object): only the segments whose reference photon falls in the lake's latitude band.
2. Water surface: the densest 0.1 m height bin of the crossing, refined to a local median
   along track (lake surfaces follow the geoid, not the ellipsoid).
3. Bed: in each along-track window, a subsurface histogram peak that stands out from the
   solar background (Poisson test against photons above the surface), with background-level
   density below it (an opaque bottom, not decaying volume scattering). Peaks at the known
   ATLAS after-pulse / double-echo offsets below a strong surface (0.45, 0.9, 1.35, 1.8 m:
   Lu et al. 2021, Earth and Space Science 8, e2021EA001729; ~2.3 and ~4.2 m: ATL03 known
   issues) are kept only if far stronger than the expected artefact; photons flagged in
   quality_ph are dropped. Isolated detections are removed by an along-track continuity test.
   The density-peak idea follows published ATL03 bathymetry work (e.g. Ma et al. 2020,
   Remote Sensing of Environment 250, 112047; Parrish et al. 2019).
4. Refraction: Parrish et al. 2019 (Remote Sensing 11, 1634) correction of the apparent
   depth and horizontal position for 532 nm in fresh water.

Depth = local water surface - refraction-corrected bed, so no external water level or geoid
is needed. Points are written in the ground-truth NDJSON format of sdb_ground_truth.py.

    python3 -m tools.geodata.icesat2_atl03 fetch GROUND_TRUTH_DIR CACHE_DIR
    python3 -m tools.geodata.icesat2_atl03 derive GROUND_TRUTH_DIR CACHE_DIR OUTPUT_DIR
"""

from __future__ import annotations

import argparse
import io
import json
import math
import os
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from tools.geodata.sdb_ground_truth import header, point, write_lake

SOURCE = "NASA ICESat-2 ATL03 (derived bathymetry)"
LICENCE = "NASA open data; cite Neumann et al., ATL03 v007, doi:10.5067/ATLAS/ATL03.007"
CMR = "https://cmr.earthdata.nasa.gov/search/granules.json"
OPENDAP = "https://opendap.earthdata.nasa.gov"
BEAMS = ("gt1l", "gt1r", "gt2l", "gt2r", "gt3l", "gt3r")
INLAND_WATER = 4  # column of signal_conf_ph: land, ocean, sea ice, land ice, inland water

AIR_INDEX = 1.00029
# Pure water at 532 nm and ~20 °C; Parrish et al. use 1.34116 for sea water.
WATER_INDEX = 1.3367
# Apparent (uncorrected) offsets below a strong surface where ATLAS produces artefacts.
ARTEFACT_OFFSETS_M = (0.45, 0.9, 1.35, 1.8, 2.3, 4.2)
ARTEFACT_TOLERANCE_M = 0.2
# Artefact to primary ratio used for the decision. Lu et al. (2021) report ~2e-2 for the first
# after-pulse; real night crossings over deep water (no visible bed) still produced layers at
# these offsets with 3-8 photons per 20 m window at 0.03, so a conservative 0.1 is used.
ARTEFACT_RATIO = 0.1

PARAMS = {
    "surface_bin_m": 0.1,
    "surface_band_m": 0.3,
    "surface_window_m": 100.0,
    "window_m": 20.0,
    "layer_m": 0.3,
    "step_m": 0.1,
    "min_apparent_m": 0.8,
    "max_apparent_m": 60.0,
    "min_photons": 4,
    "z": 3.0,
    "signal_along_m": 25.0,
    "signal_vertical_m": 0.35,
    "signal_p": 1e-3,
    "contrast": 3.0,
    "continuity_m": 60.0,
    "min_neighbours": 2,
}


# --- pure physics and signal processing ------------------------------------------------------


def refraction(apparent_depth, ref_elev, ref_azimuth=0.0, n_air=AIR_INDEX, n_water=WATER_INDEX):
    """Parrish et al. (2019) refraction correction.

    apparent_depth: water surface minus uncorrected photon height (m, positive down).
    ref_elev: elevation of the pointing vector (rad, ~pi/2 near nadir); ref_azimuth (rad).
    Returns (corrected depth, east shift m, north shift m).
    """
    depth = np.asarray(apparent_depth, dtype=float)
    theta1 = np.pi / 2 - np.asarray(ref_elev, dtype=float)
    theta2 = np.arcsin(n_air * np.sin(theta1) / n_water)
    slant = depth / np.cos(theta1)
    corrected_slant = slant * n_air / n_water
    gamma = np.pi / 2 - theta1
    p = np.sqrt(
        corrected_slant**2 + slant**2 - 2 * corrected_slant * slant * np.cos(theta1 - theta2)
    )
    with np.errstate(invalid="ignore", divide="ignore"):
        alpha = np.where(
            p > 0, np.arcsin(np.clip(corrected_slant * np.sin(theta1 - theta2) / p, -1, 1)), 0
        )
    beta = gamma - alpha
    dz, dy = p * np.sin(beta), p * np.cos(beta)
    return depth - dz, dy * np.sin(ref_azimuth), dy * np.cos(ref_azimuth)


def along_track(lon, lat):
    """Metres along the principal direction of a short track (local equirectangular)."""
    lon, lat = np.asarray(lon, dtype=float), np.asarray(lat, dtype=float)
    if lon.size == 0:
        return lon
    lat0 = math.radians(float(np.mean(lat)))
    x = (lon - lon.mean()) * 111_320 * math.cos(lat0)
    y = (lat - lat.mean()) * 110_574
    if lon.size < 2:
        return x * 0
    u, s, vt = np.linalg.svd(np.column_stack([x, y]), full_matrices=False)
    along = np.column_stack([x, y]) @ vt[0]
    return along - along.min()


def robust_sd(values):
    values = np.asarray(values, dtype=float)
    if values.size < 2:
        return 0.0
    return float(1.4826 * np.median(np.abs(values - np.median(values))))


def water_surface(heights, bin_m=PARAMS["surface_bin_m"], band_m=PARAMS["surface_band_m"]):
    """Global water surface of a crossing: densest height bin refined by a local median.

    Returns (height, robust sd, photon count) or None when there is no clear surface.
    """
    h = np.asarray(heights, dtype=float)
    if h.size < 20:
        return None
    edges = np.arange(np.floor(h.min() / bin_m) * bin_m, h.max() + 2 * bin_m, bin_m)
    counts, edges = np.histogram(h, edges)
    peak = int(np.argmax(counts))
    centre = (edges[peak] + edges[peak + 1]) / 2
    near = h[np.abs(h - centre) <= band_m]
    if near.size < 20:
        return None
    return float(np.median(near)), robust_sd(near), int(near.size)


def local_surface(along, heights, surface, window_m, band_m=PARAMS["surface_band_m"]):
    """Per-photon water surface: median of surface photons within +-window/2 along track."""
    along, heights = np.asarray(along), np.asarray(heights)
    is_surface = np.abs(heights - surface) <= band_m * 2
    sa, sh = along[is_surface], heights[is_surface]
    order = np.argsort(sa)
    sa, sh = sa[order], sh[order]
    result = np.full(along.shape, surface, dtype=float)
    if sa.size == 0:
        return result
    lo = np.searchsorted(sa, along - window_m / 2)
    hi = np.searchsorted(sa, along + window_m / 2)
    for i in np.unique(np.column_stack([lo, hi]), axis=0):
        a, b = int(i[0]), int(i[1])
        if b - a >= 10:
            result[(lo == a) & (hi == b)] = np.median(sh[a:b])
    return result


def poisson_threshold(expected, p):
    """Smallest count k with P(X >= k) < p for X ~ Poisson(expected)."""
    expected = max(float(expected), 1e-9)
    term = math.exp(-expected)
    cumulative, k = term, 0
    while 1 - cumulative >= p:
        k += 1
        term *= expected / k
        cumulative += term
    return k + 1


def signal_mask(along, offset, background_density, params=PARAMS):
    """Photons whose elliptical neighbourhood is denser than solar background allows.

    Neighbourhood: |d_along| / a + |d_offset| / b in an ellipse (a = signal_along_m,
    b = signal_vertical_m). Background density is photons per metre along track per metre
    of height (measured above the water surface). Adaptive-threshold density clustering in
    the spirit of Ma et al. (2020).
    """
    along, offset = np.asarray(along, dtype=float), np.asarray(offset, dtype=float)
    a, b = params["signal_along_m"], params["signal_vertical_m"]
    expected = background_density * math.pi * a * b
    threshold = max(params["min_photons"], poisson_threshold(expected, params["signal_p"]))
    order = np.argsort(along)
    sa, so = along[order], offset[order]
    lo = np.searchsorted(sa, sa - a)
    hi = np.searchsorted(sa, sa + a, "right")
    signal = np.zeros(sa.size, dtype=bool)
    for i in range(sa.size):
        da = (sa[lo[i] : hi[i]] - sa[i]) / a
        dz = (so[lo[i] : hi[i]] - so[i]) / b
        signal[i] = int((da * da + dz * dz <= 1).sum()) - 1 >= threshold
    mask = np.zeros(sa.size, dtype=bool)
    mask[order] = signal
    return mask


def detect_bed(
    offsets, surface_photons, background_per_m, params=PARAMS, column=None, column_weight=1.0
):
    """Bed apparent depth in one window from subsurface offsets (m below surface, positive).

    A bottom is a compact layer (counted in a sliding 0.3 m window) that is significant over
    the solar background and at least `contrast` times denser than the water column just
    above it and the background below it (an opaque reflector; decaying volume scattering
    has no such drop). Returns dict(apparent, sd, photons), {'rejected': ...} or None.
    """
    offsets = np.asarray(offsets, dtype=float)
    lo, hi = params["min_apparent_m"], params["max_apparent_m"]
    sub = np.sort(offsets[(offsets >= lo) & (offsets <= hi)])
    column = sub if column is None else np.sort(np.asarray(column, dtype=float))
    if sub.size < params["min_photons"]:
        return None
    half = params["layer_m"] / 2
    centres = np.arange(lo, hi + params["step_m"], params["step_m"])
    counts = np.searchsorted(sub, centres + half, "right") - np.searchsorted(sub, centres - half)
    noise = background_per_m * params["layer_m"]
    threshold = max(params["min_photons"], noise + params["z"] * math.sqrt(max(noise, 0.25)))

    floor = params["surface_band_m"] + 0.1  # the column is observed from just below the surface

    def density(a, b):
        a, b = max(a, floor), min(b, hi)
        if b - a < 0.1:
            return None
        n = np.searchsorted(column, b, "right") - np.searchsorted(column, a)
        return column_weight * n / (b - a)

    rejected = None
    for i in np.argsort(counts, kind="stable")[::-1]:
        if counts[i] < threshold:
            break
        c = centres[i]
        layer = counts[i] / params["layer_m"]
        above = density(c - 1.0, c - half)
        neighbours = [above, density(c + half, c + 2.0), background_per_m]
        # Without a water-column slab above (layer right under the surface) the decision
        # rests on the drop below alone, so it must be clearer.
        contrast = params["contrast"] * (1.0 if above is not None else 1.5)
        if layer < contrast * max(d for d in neighbours if d is not None):
            continue
        cluster = sub[np.abs(sub - c) <= half]
        apparent = float(np.median(cluster))
        near_artefact = any(abs(apparent - a) <= ARTEFACT_TOLERANCE_M for a in ARTEFACT_OFFSETS_M)
        if near_artefact and cluster.size < 3 * ARTEFACT_RATIO * surface_photons + 3 * noise:
            rejected = rejected or {"rejected": "artefact_offset", "apparent": apparent}
            continue
        return {"apparent": apparent, "sd": robust_sd(cluster), "photons": int(cluster.size)}
    return rejected


def continuity(along, apparent, window_m=PARAMS["continuity_m"], min_neighbours=2):
    """Keep detections that agree with the median of their along-track neighbours."""
    along, apparent = np.asarray(along, dtype=float), np.asarray(apparent, dtype=float)
    keep = np.zeros(along.shape, dtype=bool)
    for i in range(along.size):
        near = (np.abs(along - along[i]) <= window_m) & (np.arange(along.size) != i)
        if near.sum() < min_neighbours:
            continue
        median = np.median(apparent[near])
        keep[i] = abs(apparent[i] - median) <= max(0.5, 0.15 * median)
    return keep


def process_crossing(photons, params=PARAMS):
    """Bed points of one beam crossing. photons: dict of equal-length arrays.

    Required keys: lon, lat, h, quality, ref_elev, ref_azimuth. Returns (points, stats).
    """
    keep = np.asarray(photons["quality"]) == 0
    lon, lat = np.asarray(photons["lon"])[keep], np.asarray(photons["lat"])[keep]
    h = np.asarray(photons["h"], dtype=float)[keep]
    stats = {"photons": int(h.size), "windows": 0, "detected": 0, "artefact_rejected": 0}
    surface = water_surface(h, params["surface_bin_m"], params["surface_band_m"])
    if surface is None:
        stats["reason"] = "no_surface"
        return [], stats
    along = along_track(lon, lat)
    local = local_surface(along, h, surface[0], params["surface_window_m"])
    offset = local - h
    above = (offset <= -2) & (offset >= -30)
    windows = np.floor(along / params["window_m"]).astype(int)
    length = max(float(along.max()), params["window_m"])
    density = above.sum() / 28.0 / length  # photons per metre along per metre of height
    background = density * params["window_m"]  # per metre of height in one window
    subsurface = (offset >= params["min_apparent_m"]) & (offset <= params["max_apparent_m"])
    signal = np.zeros(offset.size, dtype=bool)
    signal[subsurface] = signal_mask(along[subsurface], offset[subsurface], density, params)
    stats["signal_photons"] = int(signal.sum())
    ref_elev = np.asarray(photons["ref_elev"], dtype=float)[keep]
    ref_az = np.asarray(photons["ref_azimuth"], dtype=float)[keep]
    candidates = []
    for w in np.unique(windows):
        in_w = windows == w
        stats["windows"] += 1
        surface_photons = int((np.abs(offset[in_w]) <= params["surface_band_m"]).sum())
        if not (signal & in_w).any():
            continue
        # Contrast is judged on a wider along-track column: volume scattering is uniform
        # along track, a bottom is not, and small windows give noisy density ratios.
        centre = (w + 0.5) * params["window_m"]
        reach = params["window_m"] / 2 + params["signal_along_m"]
        near = (
            (offset >= params["surface_band_m"] + 0.1)
            & (offset <= params["max_apparent_m"])
            & (np.abs(along - centre) <= reach)
        )
        bed = detect_bed(
            offset[in_w & signal],
            surface_photons,
            background,
            params,
            offset[near],
            params["window_m"] / (2 * reach),
        )
        if not bed:
            continue
        if "rejected" in bed:
            stats["artefact_rejected"] += 1
            continue
        members = in_w & signal & (np.abs(offset - bed["apparent"]) <= params["layer_m"] / 2)
        surf = in_w & (np.abs(offset) <= params["surface_band_m"])
        candidates.append(
            {
                "along": float(along[members].mean()),
                "apparent": bed["apparent"],
                "bed_sd": bed["sd"],
                "photons": bed["photons"],
                "lon": float(lon[members].mean()),
                "lat": float(lat[members].mean()),
                "surface_h": float(np.median(local[members])),
                "surface_sd": robust_sd(h[surf]) if surf.sum() > 1 else surface[1],
                "ref_elev": float(ref_elev[members].mean()),
                "ref_azimuth": float(ref_az[members].mean()),
            }
        )
    if not candidates:
        return [], stats
    ok = continuity(
        [c["along"] for c in candidates],
        [c["apparent"] for c in candidates],
        params["continuity_m"],
        params["min_neighbours"],
    )
    points = []
    for c, good in zip(candidates, ok, strict=True):
        if not good:
            continue
        depth, de, dn = refraction(c["apparent"], c["ref_elev"], c["ref_azimuth"])
        scale = float(depth) / c["apparent"]
        lat_shift = float(dn) / 110_574
        lon_shift = float(de) / (111_320 * math.cos(math.radians(c["lat"])))
        points.append(
            {
                "lon": c["lon"] + lon_shift,
                "lat": c["lat"] + lat_shift,
                "depth_m": round(float(depth), 2),
                "apparent_depth_m": round(c["apparent"], 2),
                "photons": c["photons"],
                "surface_h_m": round(c["surface_h"], 3),
                # Precision of this crossing (photon spread), not an accuracy estimate.
                "uncertainty_m": round(math.hypot(c["bed_sd"] * scale, c["surface_sd"]), 2),
            }
        )
    stats["detected"] = len(points)
    stats["surface_h_m"] = surface[0]
    return points, stats


# --- validation ------------------------------------------------------------------------------

DEPTH_CLASSES = ((0, 2), (2, 5), (5, 10), (10, 20), (20, None))


def class_label(depth):
    for low, high in DEPTH_CLASSES:
        if depth >= low and (high is None or depth < high):
            return f"{low}-{high}" if high is not None else f">{low}"
    return None


def local_xy(lon, lat, lat0):
    return (
        np.asarray(lon, dtype=float) * 111_320 * math.cos(math.radians(lat0)),
        np.asarray(lat, dtype=float) * 110_574,
    )


def nearest_within(px, py, tx, ty, radius):
    """Index of the nearest truth point within radius for each derived point (-1 if none)."""
    cell = radius
    grid = {}
    for i, key in enumerate(
        zip(np.floor(tx / cell).astype(int), np.floor(ty / cell).astype(int), strict=True)
    ):
        grid.setdefault(key, []).append(i)
    result = np.full(len(px), -1, dtype=int)
    for j, (x, y) in enumerate(zip(px, py, strict=True)):
        cx, cy = int(math.floor(x / cell)), int(math.floor(y / cell))
        best, best_d = -1, radius
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for i in grid.get((cx + dx, cy + dy), ()):
                    d = math.hypot(tx[i] - x, ty[i] - y)
                    if d <= best_d:
                        best, best_d = i, d
        result[j] = best
    return result


def zone_error(depth, low, high):
    """0 inside the class; signed distance to the class otherwise (positive = deeper)."""
    if depth < low:
        return depth - low
    if high is not None and depth > high:
        return depth - high
    return 0.0


def summarise(errors_by_class):
    out = {}
    for label, errors in errors_by_class.items():
        e = np.asarray(errors, dtype=float)
        if e.size:
            out[label] = {
                "n": int(e.size),
                "mae_m": round(float(np.abs(e).mean()), 2),
                "bias_m": round(float(e.mean()), 2),
                "rmse_m": round(float(np.sqrt((e**2).mean())), 2),
            }
    return out


def validate(points, truth_records, radius_m=10.0, level_offsets=None):
    """Compare derived points with a lake's ground truth (points or zones).

    level_offsets: optional {granule: metres} added to point truth (water level on the
    overpass date minus the level the truth refers to).
    """
    pts = [r for r in truth_records if r["type"] == "point"]
    zones = [r for r in truth_records if r["type"] == "zone"]
    by_class, matched = {}, 0
    if pts and points:
        lat0 = float(np.mean([p["lat"] for p in points]))
        tx, ty = local_xy([r["lon"] for r in pts], [r["lat"] for r in pts], lat0)
        px, py = local_xy([p["lon"] for p in points], [p["lat"] for p in points], lat0)
        index = nearest_within(px, py, tx, ty, radius_m)
        for p, i in zip(points, index, strict=True):
            if i < 0:
                continue
            truth = pts[i]["depth_m"] + (level_offsets or {}).get(p.get("granule"), 0.0)
            matched += 1
            by_class.setdefault(class_label(truth), []).append(p["depth_m"] - truth)
    elif zones and points:
        import shapely
        from shapely.geometry import shape

        geoms = [shape(z["geometry"]) for z in zones]
        tree = shapely.STRtree(geoms)
        for p in points:
            hits = [
                i for i in tree.query(shapely.Point(p["lon"], p["lat"]), predicate="intersects")
            ]
            if not hits:
                continue
            z = zones[int(hits[0])]
            matched += 1
            label = class_label(z["depth_min_m"])
            by_class.setdefault(label, []).append(
                zone_error(p["depth_m"], z["depth_min_m"], z["depth_max_m"])
            )
    all_errors = [e for errors in by_class.values() for e in errors]
    return {
        "derived_points": len(points),
        "matched": matched,
        "truth_kind": "points" if pts else "zones",
        "overall": summarise({"all": all_errors}).get("all"),
        "by_truth_class": summarise(by_class),
        "within_zone_share": (
            round(sum(1 for e in all_errors if e == 0) / len(all_errors), 3)
            if zones and not pts and all_errors
            else None
        ),
        "max_depth_m": max((p["depth_m"] for p in points), default=None),
    }


def truth_band(photons, truth_points, scale=AIR_INDEX / WATER_INDEX, band_m=0.4, radius_m=10.0):
    """Diagnostic only (never used for detection): photon counts at the truth bed.

    For photons within radius of a truth point (truth depth 3.5-15 m, below the surface
    artefact zone of up to ~2.3 m apparent), counts those whose
    apparent depth is within +-band of truth/scale, and the same-width control bands 3 m
    deeper and 0.8 m shallower. A clear excess at the truth band means bed returns exist.
    """
    pts = [t for t in truth_points if t["type"] == "point"]
    h = np.asarray(photons["h"], dtype=float)
    surface = water_surface(h)
    if not pts or surface is None:
        return None
    lon, lat = np.asarray(photons["lon"]), np.asarray(photons["lat"])
    lat0 = float(np.mean(lat))
    px, py = local_xy(lon, lat, lat0)
    tx, ty = local_xy([t["lon"] for t in pts], [t["lat"] for t in pts], lat0)
    index = nearest_within(px, py, tx, ty, radius_m)
    ok = index >= 0
    truth = np.full(h.size, np.nan)
    truth[ok] = np.asarray([pts[i]["depth_m"] for i in index[ok]])
    usable = ok & (truth >= 3.5) & (truth <= 15)
    apparent = truth / scale
    offset = surface[0] - h

    def count(shift):
        return int((usable & (np.abs(offset - (apparent + shift)) <= band_m)).sum())

    return {"at_truth": count(0.0), "control_deeper": count(3.0), "control_shallower": count(-0.8)}


# --- Earthdata access (OPeNDAP DAP4 subsetting) ----------------------------------------------


def earthdata_token(env_file=Path("backend/.env")):
    """Token from the environment or backend/.env. Never printed or written anywhere."""
    token = os.environ.get("EARTHDATA_TOKEN")
    if not token and env_file.exists():
        for line in env_file.read_text().splitlines():
            if line.startswith("EARTHDATA_TOKEN="):
                token = line.split("=", 1)[1].strip().strip("'\"")
    if not token:
        raise RuntimeError("EARTHDATA_TOKEN is not set")
    return token


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    """Never forward the bearer token to another host."""

    def redirect_request(self, *args, **kwargs):
        return None


_OPENER = urllib.request.build_opener(_NoRedirect)
DAP_NS = "{http://xml.opendap.org/ns/DAP/4.0#}"


def constraint(variables):
    """DAP4 constraint: [(path, [(start, stride, stop), ...] or None), ...]."""
    parts = []
    for path, slices in variables:
        parts.append(path + "".join(f"[{a}:{b}:{c}]" for a, b, c in (slices or [])))
    return ";".join(parts)


class Granule:
    """One ATL03 granule served by the Earthdata OPeNDAP (Hyrax) server.

    Requests return only the constrained slices (netCDF-4, read with h5py), so a lake
    crossing costs kilobytes to a few megabytes instead of whole multi-GB granules.
    """

    def __init__(self, collection, name, token):
        self.base = f"{OPENDAP}/collections/{collection}/granules/{name}"
        self.token, self.bytes_read, self.requests = token, 0, 0

    def _get(self, suffix, variables):
        query = urllib.parse.quote(constraint(variables), safe="/;")
        request = urllib.request.Request(  # noqa: S310 - fixed https base URL
            f"{self.base}{suffix}?dap4.ce={query}",
            headers={"Authorization": f"Bearer {self.token}"},
        )
        for attempt in range(4):
            try:
                with _OPENER.open(request, timeout=300) as response:  # noqa: S310
                    data = response.read()
                break
            except urllib.error.HTTPError as error:
                if error.code < 500 or attempt == 3:
                    raise  # 4xx (e.g. granule not yet served by OPeNDAP) will not recover
                time.sleep(5 * 2**attempt)
            except (urllib.error.URLError, TimeoutError):
                if attempt == 3:
                    raise
                time.sleep(5 * 2**attempt)
        self.bytes_read += len(data)
        self.requests += 1
        return data

    def sizes(self, paths):
        """Leading dimension size of each variable from the constrained DMR."""
        import xml.etree.ElementTree as ET  # noqa: N817

        root = ET.fromstring(self._get(".dmr", [(p, None) for p in paths]))  # noqa: S314
        dims = {}

        def walk(node, prefix):
            for child in node:
                if child.tag == DAP_NS + "Dimension":
                    dims[f"{prefix}/{child.get('name')}"] = int(child.get("size"))
                elif child.tag == DAP_NS + "Group":
                    walk(child, f"{prefix}/{child.get('name')}")

        walk(root, "")
        result = {}
        for path in paths:
            group = path.rsplit("/", 1)[0]
            result[path] = dims.get(f"{group}/delta_time")
        return result

    def read(self, variables):
        import h5py

        return h5py.File(io.BytesIO(self._get(".dap.nc4", variables)), "r")


def cmr_granules(geometry, version="007"):
    """ATL03 granules whose ground-track polygon intersects the lake's convex hull."""
    from shapely.geometry import shape
    from shapely.geometry.polygon import orient

    hull = orient(shape(geometry).convex_hull.buffer(0.002).simplify(0.001), 1.0)
    coords = ",".join(f"{x:.5f},{y:.5f}" for x, y in hull.exterior.coords)
    entries, page = [], 1
    while True:
        query = urllib.parse.urlencode(
            {"short_name": "ATL03", "version": version, "polygon": coords, "page_size": 200}
        )
        with urllib.request.urlopen(f"{CMR}?{query}&page_num={page}", timeout=60) as r:  # noqa: S310
            batch = json.load(r)["feed"]["entry"]
        entries.extend(batch)
        if len(batch) < 200:
            break
        page += 1
    granules = [
        {
            "id": e["producer_granule_id"],
            "collection": e["collection_concept_id"],
            "start": e["time_start"],
        }
        for e in entries
    ]
    return sorted(granules, key=lambda g: g["start"])


def spread(items, limit):
    """At most `limit` items evenly spread over a time-sorted list (all seasons and years)."""
    if len(items) <= limit:
        return list(items)
    picks = np.linspace(0, len(items) - 1, limit).round().astype(int)
    return [items[i] for i in sorted(set(picks))]


def band_range(lat, low, high, stride=1, offset=0):
    """Segment index range [first, last) whose (strided) latitude falls within [low, high]."""
    lat = np.asarray(lat, dtype=float)
    inside = np.flatnonzero((lat >= low) & (lat <= high))
    if inside.size == 0:
        return None
    return offset + int(inside[0]) * stride, offset + int(inside[-1]) * stride + 1


GEO_FIELDS = (
    "reference_photon_lat",
    "ph_index_beg",
    "segment_ph_cnt",
    "ref_elev",
    "ref_azimuth",
    "solar_elevation",
)
STRIDE = 200  # segments (~4 km) for the first latitude scan


def scan(granule, geometry):
    """Which beams cross the lake: segment and photon index ranges, night share, strength."""
    from shapely.geometry import shape

    west, south, east, north = shape(geometry).buffer(0.0005).bounds
    lat_paths = [f"/{b}/geolocation/reference_photon_lat" for b in BEAMS]
    sizes = granule.sizes(lat_paths)
    variables = [(p, [(0, STRIDE, sizes[p] - 1)]) for p in lat_paths if sizes.get(p)]
    variables.append(("/orbit_info/sc_orient", None))
    coarse = {}
    with granule.read(variables) as f:
        for beam in BEAMS:
            path = f"{beam}/geolocation/reference_photon_lat"
            if path in f:
                window = band_range(f[path][:], south - 0.03, north + 0.03, STRIDE)
                if window:
                    size = sizes[f"/{path}"]
                    coarse[beam] = (max(0, window[0] - STRIDE), min(size, window[1] + STRIDE))
                    coarse[beam + ":strength"] = f[beam].attrs.get("atlas_beam_type", b"")
    beams = {}
    if not any(not k.endswith(":strength") for k in coarse):
        return beams
    variables = []
    for beam, value in coarse.items():
        if beam.endswith(":strength"):
            continue
        a, b = value
        variables += [(f"/{beam}/geolocation/{n}", [(a, 1, b - 1)]) for n in GEO_FIELDS]
        variables.append((f"/{beam}/geophys_corr/geoid", [(a, 1, b - 1)]))
    with granule.read(variables) as f:
        for beam, value in coarse.items():
            if beam.endswith(":strength"):
                continue
            geo = {n: f[f"{beam}/geolocation/{n}"][:] for n in GEO_FIELDS}
            window = band_range(geo["reference_photon_lat"], south, north)
            if window is None:
                continue
            a, b = window
            count = geo["segment_ph_cnt"][a:b].astype(np.int64)
            begin = geo["ph_index_beg"][a:b].astype(np.int64)
            filled = count > 0
            if not filled.any():
                continue
            strength = coarse[beam + ":strength"]
            beams[beam] = {
                "segments": [value[0] + a, value[0] + b],
                "photons": [int(begin[filled].min()) - 1, int((begin + count)[filled].max()) - 1],
                "night_share": float((geo["solar_elevation"][a:b] < 0).mean()),
                "strength": strength.decode() if isinstance(strength, bytes) else str(strength),
                "segment_values": {
                    **{
                        n: geo[n][a:b].tolist()
                        for n in ("ref_elev", "ref_azimuth", "solar_elevation", "segment_ph_cnt")
                    },
                    "geoid": f[f"{beam}/geophys_corr/geoid"][a:b].tolist(),
                },
            }
    return beams


def read_photons(granule, geometry, beams, buffer_deg=0.0005):
    """Photons of the scanned beams inside the lake polygon, with segment-rate values."""
    import shapely
    from shapely.geometry import shape

    lake = shape(geometry).buffer(buffer_deg)
    fields = ("lon_ph", "lat_ph", "h_ph", "quality_ph")
    variables = []
    for beam, info in beams.items():
        p0, p1 = info["photons"]
        variables += [(f"/{beam}/heights/{n}", [(p0, 1, p1 - 1)]) for n in fields]
        variables.append(
            (f"/{beam}/heights/signal_conf_ph", [(p0, 1, p1 - 1), (INLAND_WATER, 1, INLAND_WATER)])
        )
    result = {}
    with granule.read(variables) as f:
        for beam, info in beams.items():
            data = {n: f[f"{beam}/heights/{n}"][:] for n in fields}
            counts = np.asarray(info["segment_values"]["segment_ph_cnt"], dtype=np.int64)
            segment = np.repeat(np.arange(counts.size), counts)
            if segment.size != data["h_ph"].size:
                raise ValueError(f"Photon/segment mismatch in {beam}")
            inside = shapely.contains_xy(lake, data["lon_ph"], data["lat_ph"])
            if not inside.any():
                continue
            seg = {k: np.asarray(v) for k, v in info["segment_values"].items()}
            result[beam] = {
                "lon": data["lon_ph"][inside],
                "lat": data["lat_ph"][inside],
                "h": data["h_ph"][inside],
                "quality": data["quality_ph"][inside],
                "conf": f[f"{beam}/heights/signal_conf_ph"][:, 0][inside],
                **{
                    k: seg[k][segment][inside]
                    for k in ("ref_elev", "ref_azimuth", "solar_elevation", "geoid")
                },
                "strength": info["strength"],
            }
    return result


# --- commands --------------------------------------------------------------------------------


def lakes(ground_truth_dir):
    for path in sorted(Path(ground_truth_dir).glob("*.ndjson")):
        with path.open() as stream:
            yield path, json.loads(stream.readline())


def choose(scanned, limit):
    """Prefer night crossings, then spread over time; returns granule ids."""
    night = [
        g for g, beams in scanned if beams and max(b["night_share"] for b in beams.values()) > 0.5
    ]
    day = [g for g, beams in scanned if beams and g not in night]
    picks = spread(night, limit)
    return picks + spread(day, limit - len(picks)) if len(picks) < limit else picks


def fetch(ground_truth_dir, cache_dir, scan_limit=40, max_granules=8, workers=4):
    """Scan granules per lake, then download photon subsets (npz) of the chosen ones.

    Logs every granule with requests and bytes read in CACHE/granules.json.
    """
    token = earthdata_token()
    cache_dir = Path(cache_dir)
    cache_dir.mkdir(parents=True, exist_ok=True)
    log_path = cache_dir / "granules.json"
    log = json.loads(log_path.read_text()) if log_path.exists() else {}

    def save():
        log_path.write_text(json.dumps(log, indent=1) + "\n")

    def do_scan(lake_id, geometry, g):
        entry = log.setdefault(lake_id, {}).get(g["id"])
        if entry and "beams" in entry:
            return g, entry
        granule = Granule(g["collection"], g["id"], token)
        try:
            beams = scan(granule, geometry)
            entry = {
                "beams": beams,
                "scan_bytes": granule.bytes_read,
                "collection": g["collection"],
            }
        except Exception as error:  # noqa: BLE001 - one bad granule must not stop the run
            entry = {"error": f"scan: {type(error).__name__}", "scan_bytes": granule.bytes_read}
        return g, entry

    def do_photons(lake_id, geometry, granule_id):
        entry = log[lake_id][granule_id]
        target = cache_dir / lake_id / f"{granule_id}.npz"
        if target.exists():
            return granule_id, entry
        granule = Granule(entry["collection"], granule_id, token)
        try:
            beams = read_photons(granule, geometry, entry["beams"])
        except Exception as error:  # noqa: BLE001
            entry["photon_error"] = type(error).__name__
            return granule_id, entry
        arrays = {f"{b}/{k}": np.asarray(v) for b, d in beams.items() for k, v in d.items()}
        target.parent.mkdir(parents=True, exist_ok=True)
        np.savez_compressed(target, **arrays)
        entry["photon_bytes"] = granule.bytes_read
        entry["photons_in_lake"] = {b: int(d["h"].size) for b, d in beams.items()}
        return granule_id, entry

    with ThreadPoolExecutor(workers) as pool:
        for _, head in lakes(ground_truth_dir):
            lake_id, geometry = head["lake_id"], head["geometry"]
            granules = spread(cmr_granules(geometry), scan_limit)
            scanned = []
            for g, entry in pool.map(
                lambda g, i=lake_id, geo=geometry: do_scan(i, geo, g), granules
            ):
                log[lake_id][g["id"]] = entry
                scanned.append((g["id"], entry.get("beams")))
            save()
            chosen = choose(scanned, max_granules)
            for granule_id, entry in pool.map(
                lambda g, i=lake_id, geo=geometry: do_photons(i, geo, g), chosen
            ):
                log[lake_id][granule_id] = entry
            save()
            read = sum(
                e.get("scan_bytes", 0) + e.get("photon_bytes", 0) for e in log[lake_id].values()
            )
            print(
                lake_id,
                len(granules),
                "scanned,",
                len(chosen),
                "chosen,",
                read,
                "bytes",
                flush=True,
            )
    return log


def granule_date(granule_id):
    stamp = granule_id.split("_")[1]
    return f"{stamp[0:4]}-{stamp[4:6]}-{stamp[6:8]}"


def load_crossings(npz_path):
    with np.load(npz_path) as data:
        beams = sorted({key.split("/")[0] for key in data.files})
        for beam in beams:
            crossing = {k.split("/", 1)[1]: data[k] for k in data.files if k.startswith(beam)}
            crossing["strength"] = str(crossing.get("strength", "")) or None
            crossing["granule"] = Path(npz_path).stem
            yield beam, crossing


def compact_log(log):
    """Granule log without per-segment arrays: ids, beams, strength, night share, bytes."""
    out = {}
    for lake_id, granules in log.items():
        rows = {}
        for granule_id, entry in granules.items():
            rows[granule_id] = {
                "error": entry.get("error") or entry.get("photon_error"),
                "scan_bytes": entry.get("scan_bytes", 0),
                "photon_bytes": entry.get("photon_bytes", 0),
                "photons_in_lake": entry.get("photons_in_lake"),
                "beams": {
                    beam: {"strength": b["strength"], "night_share": round(b["night_share"], 2)}
                    for beam, b in (entry.get("beams") or {}).items()
                },
            }
        out[lake_id] = {
            "granules_scanned": len(rows),
            "granules_downloaded": sum(1 for r in rows.values() if r["photon_bytes"]),
            "bytes_read": sum(r["scan_bytes"] + r["photon_bytes"] for r in rows.values()),
            "granules": rows,
        }
    return out


def derive(ground_truth_dir, cache_dir, output_dir):
    """Derive bed points per lake from cached photons; write NDJSON and validation JSON."""
    output_dir = Path(output_dir)
    report = {"format": "fishtactix.atl03-derived-depths/v1", "params": PARAMS, "lakes": {}}
    for path, head in lakes(ground_truth_dir):
        lake_id = head["lake_id"]
        truth = [json.loads(line) for line in path.read_text().splitlines()[1:]]
        points, crossings = [], []
        for npz in sorted((Path(cache_dir) / lake_id).glob("*.npz")):
            granule = npz.stem
            for beam, crossing in load_crossings(npz):
                found, stats = process_crossing(crossing)
                stats["truth_band"] = truth_band(crossing, truth)
                night = bool(np.median(crossing["solar_elevation"]) < 0)
                geoid = float(np.median(crossing["geoid"]))
                stats.update(
                    {
                        "granule": granule,
                        "beam": beam,
                        "strength": crossing["strength"],
                        "night": night,
                        "geoid_m": round(geoid, 3),
                    }
                )
                crossings.append(stats)
                for p in found:
                    points.append(
                        point(
                            p["lon"],
                            p["lat"],
                            p["depth_m"],
                            granule=granule,
                            beam=beam,
                            beam_strength=crossing["strength"],
                            date=granule_date(granule),
                            night=night,
                            photons=p["photons"],
                            apparent_depth_m=p["apparent_depth_m"],
                            surface_h_m=p["surface_h_m"],
                            surface_ortho_m=round(p["surface_h_m"] - geoid, 3),
                            uncertainty_m=p["uncertainty_m"],
                        )
                    )
        dates = sorted({p["date"] for p in points})
        out_head = header(
            lake_id,
            head["name"],
            head["country"],
            SOURCE,
            LICENCE,
            f"{dates[0]}/{dates[-1]}" if dates else None,
            "depth below the ATL03 water surface at the overpass; refraction-corrected "
            "(Parrish et al. 2019, n_water=1.3367)",
            head["geometry"],
        )
        counts = write_lake(output_dir / f"{lake_id}.ndjson", out_head, points)
        offsets = level_offsets(crossings) if head["country"] == "CH" else None
        report["lakes"][lake_id] = {
            "country": head["country"],
            "truth_source": head["source"],
            "granules": len({c["granule"] for c in crossings}),
            "crossings": len(crossings),
            "crossings_with_bed": sum(1 for c in crossings if c["detected"]),
            "artefact_rejected_windows": sum(c["artefact_rejected"] for c in crossings),
            "bed_photon_evidence": {
                key: sum((c["truth_band"] or {}).get(key, 0) for c in crossings)
                for key in ("at_truth", "control_deeper", "control_shallower")
            },
            "night_crossings": sum(1 for c in crossings if c["night"]),
            "points": counts["points"],
            "points_0_10m": counts["points_0_10m"],
            "validation": validate(points, truth),
            "validation_level_adjusted": validate(points, truth, level_offsets=offsets)
            if offsets
            else None,
            "crossing_stats": crossings,
        }
        v = report["lakes"][lake_id]["validation"]
        print(lake_id, counts["points"], v["overall"], flush=True)
    log_path = Path(cache_dir) / "granules.json"
    if log_path.exists():
        compact = compact_log(json.loads(log_path.read_text()))
        (output_dir / "atl03_granules.json").write_text(json.dumps(compact, indent=1) + "\n")
        report["bytes_read_total"] = sum(v["bytes_read"] for v in compact.values())
    (output_dir / "atl03_report.json").write_text(json.dumps(report, indent=1) + "\n")
    return report


def level_offsets(crossings):
    """Water level anomaly per granule from ATL03's own orthometric surface.

    anomaly = surface (ellipsoidal - geoid) of the overpass minus the median over all
    overpasses of the lake; used to move a long-term-mean truth to the overpass date.
    """
    by_granule = {}
    for c in crossings:
        if "surface_h_m" in c:
            by_granule.setdefault(c["granule"], []).append(c["surface_h_m"] - c["geoid_m"])
    levels = {g: float(np.median(v)) for g, v in by_granule.items()}
    if len(levels) < 3:
        return None
    reference = float(np.median(list(levels.values())))
    return {g: round(v - reference, 3) for g, v in levels.items()}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    f = sub.add_parser("fetch")
    f.add_argument("ground_truth", type=Path)
    f.add_argument("cache", type=Path)
    f.add_argument("--max-granules", type=int, default=16)
    d = sub.add_parser("derive")
    d.add_argument("ground_truth", type=Path)
    d.add_argument("cache", type=Path)
    d.add_argument("output", type=Path)
    args = parser.parse_args(argv)
    if args.command == "fetch":
        fetch(args.ground_truth, args.cache, args.max_granules)
    else:
        derive(args.ground_truth, args.cache, args.output)


if __name__ == "__main__":
    main()
