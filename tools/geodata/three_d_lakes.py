"""3D-LAKES (Huang et al. 2025, Zenodo doi:10.5281/zenodo.13107867, CC BY 4.0) without GEE.

3D-LAKES publishes, per HydroLAKES id, area-elevation (A-E) curves: L1 (ICESat-2 ATL08
heights paired with Landsat surface-water-occurrence contours) and L2 (L1 interpolated and
extrapolated to 5-95 % occurrence). Its "3D bathymetry map" is not on Zenodo: the authors make
it in Google Earth Engine by linking occurrence-to-area with area-to-elevation and painting the
JRC Global Surface Water (GSW) occurrence image (30 m) with the resulting elevations
(Scientific Data 12, 1625, section "Generation of the 3D Bathymetry Maps"). This module
reproduces exactly that step from open files:

* L1/L2 curves: only the needed CSV members, read from the Zenodo zips by HTTP range requests;
* GSW occurrence v1.4 (1984-2021): only the lake window of the public 10-degree GeoTIFF tile.

What the product can and cannot say: occurrence only varies where the shoreline moved, so the
map has elevations only in the band between 5 % and 95 % occurrence. Pixels that were water in
more than 95 % of observations carry no bed information; they are flagged "deeper than" the
95 % level, never filled. Depth is reported below the product's median water level (the
elevation at 50 % occurrence: a pixel wet half the time lies at the level exceeded half the
time); ellipsoidal heights cancel in the difference. Pixels above that level are dry at the
median level and get no depth.

    python3 -m tools.geodata.three_d_lakes GROUND_TRUTH_DIR HYDROLAKES_SHP OUTPUT_DIR
"""

from __future__ import annotations

import argparse
import csv
import io
import json
import math
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path

import numpy as np
from tools.geodata.hydrolakes import sha256_file

RECORD = "https://zenodo.org/api/records/13107867"
FILES = {
    "L1": "L1 A-E product.zip",
    "L2": "L2 A-E product.zip",
    "QA": "QA_fag.csv",
}
GSW_TILE = (
    "https://storage.googleapis.com/global-surface-water/downloads2021/occurrence/"
    "occurrence_{lon}_{lat}v1_4_2021.tif"
)
LEVELS = np.arange(5, 96)  # L2 occurrence range, percent
REFERENCE_SWO = 50
# Flag band of the GeoTIFF.
OUTSIDE, DEPTH, DEPTH_EXTRAPOLATED, DEEPER_THAN, DRY_AT_MEDIAN = 0, 1, 2, 3, 4
NODATA = -9999.0
LICENCE = "CC BY 4.0 (3D-LAKES, Huang et al. 2025); JRC GSW occurrence: Copernicus, free use"


# --- pure functions --------------------------------------------------------------------------


def parse_curve(text):
    """3D-LAKES CSV (Area (m2), Elevation (m)[, Flag]) -> arrays sorted by area."""
    rows = list(csv.reader(io.StringIO(text)))
    head = [h.strip().lower() for h in rows[0]]
    area_i = next(i for i, h in enumerate(head) if h.startswith("area"))
    elev_i = next(i for i, h in enumerate(head) if h.startswith("elevation"))
    flag_i = next((i for i, h in enumerate(head) if h.startswith("flag")), None)
    data = [r for r in rows[1:] if r and r[area_i].strip() and r[elev_i].strip()]
    area = np.array([float(r[area_i]) for r in data])
    elevation = np.array([float(r[elev_i]) for r in data])
    flag = np.array([int(float(r[flag_i])) for r in data]) if flag_i is not None else None
    # L2 repeats rows where the curve is flat at its ends; one point per distinct area keeps
    # the interpolation well defined (elevations of repeated areas are averaged).
    unique, inverse = np.unique(area, return_inverse=True)
    mean_elev = np.bincount(inverse, weights=elevation) / np.bincount(inverse)
    merged_flag = None
    if flag is not None:
        merged_flag = np.array([flag[inverse == i].min() for i in range(unique.size)])
    return {"area_m2": unique, "elevation_m": mean_elev, "flag": merged_flag}


def occurrence_area(occurrence, pixel_area, levels=LEVELS):
    """Area (m2) of pixels with occurrence >= s for each level s (percent)."""
    occ = np.asarray(occurrence, dtype=float)
    area = np.asarray(pixel_area, dtype=float) * np.ones_like(occ)
    valid = np.isfinite(occ) & (occ > 0)
    return np.array([area[valid & (occ >= s)].sum() for s in levels])


def occurrence_elevation(areas, curve):
    """Elevation for each occurrence level by interpolating the A-E curve at A(s).

    Returns (elevations, extrapolated mask): extrapolated where A(s) lies outside the curve's
    area range (np.interp would clamp; the product extrapolates linearly, we do the same and
    flag it).
    """
    a, e = curve["area_m2"], curve["elevation_m"]
    if a.size < 2:
        raise ValueError("A-E curve needs at least two points")
    areas = np.asarray(areas, dtype=float)
    elev = np.interp(areas, a, e)
    low, high = areas < a[0], areas > a[-1]
    elev[low] = e[0] + (areas[low] - a[0]) * (e[1] - e[0]) / (a[1] - a[0])
    elev[high] = e[-1] + (areas[high] - a[-1]) * (e[-1] - e[-2]) / (a[-1] - a[-2])
    return elev, low | high


def depth_map(occurrence, elevation_by_level, extrapolated, levels=LEVELS):
    """Depth below the median level (positive down) and a flag per pixel; nothing invented."""
    occ = np.asarray(occurrence, dtype=float)
    levels = np.asarray(levels)
    reference = float(np.interp(REFERENCE_SWO, levels, elevation_by_level))
    depth = np.full(occ.shape, NODATA, dtype=np.float32)
    flag = np.zeros(occ.shape, dtype=np.uint8)
    water = np.isfinite(occ) & (occ > 0)
    flag[water & (occ < REFERENCE_SWO)] = DRY_AT_MEDIAN
    flag[water & (occ > levels[-1])] = DEEPER_THAN
    band = water & (occ >= REFERENCE_SWO) & (occ <= levels[-1])
    elevation = np.interp(occ[band], levels, elevation_by_level)
    depth[band] = (reference - elevation).astype(np.float32)
    is_extrapolated = np.interp(occ[band], levels, extrapolated.astype(float)) > 0
    flag[band] = np.where(is_extrapolated, DEPTH_EXTRAPOLATED, DEPTH)
    deeper_than = reference - float(elevation_by_level[-1])
    return depth, flag, reference, deeper_than


def gsw_tile(lon, lat):
    """GSW 10-degree tile name for a point: named by its west and north edges."""
    west = int(math.floor(lon / 10.0) * 10)
    north = int(math.floor(lat / 10.0) * 10 + 10)
    lon_name = f"{abs(west)}{'E' if west >= 0 else 'W'}"
    lat_name = f"{abs(north)}{'N' if north >= 0 else 'S'}"
    return GSW_TILE.format(lon=lon_name, lat=lat_name)


def pixel_area_m2(lat, res_deg):
    """Area of a res x res degree cell at latitude (spherical approximation)."""
    return (res_deg * 111_320 * math.cos(math.radians(lat))) * (res_deg * 110_574)


def compare(depth, flag, transform, truth_records, max_truth_m=None):
    """Errors at truth points/zones where the map has a depth; counts of other flags.

    max_truth_m restricts the errors to truth no deeper than the depth range the product can
    express (the 50-95 % occurrence band), i.e. where the map claims to know the bed.
    """
    import shapely
    from rasterio.transform import rowcol
    from shapely.geometry import shape

    result = {"truth_records": 0, "with_depth": 0, "deeper_than": 0, "dry_or_outside": 0}
    errors = []
    pts = [r for r in truth_records if r["type"] == "point"]
    if pts:
        rows, cols = rowcol(transform, [p["lon"] for p in pts], [p["lat"] for p in pts])
        for p, r, c in zip(pts, rows, cols, strict=True):
            result["truth_records"] += 1
            if not (0 <= r < depth.shape[0] and 0 <= c < depth.shape[1]):
                result["dry_or_outside"] += 1
            elif flag[r, c] in (DEPTH, DEPTH_EXTRAPOLATED):
                result["with_depth"] += 1
                if max_truth_m is None or p["depth_m"] <= max_truth_m:
                    errors.append(float(depth[r, c]) - p["depth_m"])
            elif flag[r, c] == DEEPER_THAN:
                result["deeper_than"] += 1
            else:
                result["dry_or_outside"] += 1
    else:
        rr, cc = np.nonzero(np.isin(flag, (DEPTH, DEPTH_EXTRAPOLATED)))
        xs = transform.c + (cc + 0.5) * transform.a
        ys = transform.f + (rr + 0.5) * transform.e
        for z in (r for r in truth_records if r["type"] == "zone"):
            result["truth_records"] += 1
            if max_truth_m is not None and z["depth_min_m"] > max_truth_m:
                continue
            inside = shapely.contains_xy(shape(z["geometry"]), xs, ys)
            for d in depth[rr[inside], cc[inside]]:
                low, high = z["depth_min_m"], z["depth_max_m"]
                d = float(d)
                errors.append(d - low if d < low else (d - high if high and d > high else 0.0))
            result["with_depth"] += int(inside.sum())
    e = np.asarray(errors)
    result["n"] = int(e.size)
    if e.size:
        result.update(
            mae_m=round(float(np.abs(e).mean()), 2),
            bias_m=round(float(e.mean()), 2),
            rmse_m=round(float(np.sqrt((e**2).mean())), 2),
        )
    return result


# --- data access -----------------------------------------------------------------------------


class HttpRange(io.RawIOBase):
    """Read-only file over public HTTP range requests (no credentials), block-cached."""

    def __init__(self, url, block=1 << 20):
        self.url, self.block, self.cache, self.pos, self.bytes_read = url, block, {}, 0, 0
        probe = urllib.request.Request(url, headers={"Range": "bytes=0-0"})  # noqa: S310
        with urllib.request.urlopen(probe, timeout=120) as r:  # noqa: S310 - fixed https URLs
            self.size = int(r.headers["Content-Range"].split("/")[1])

    def readable(self):
        return True

    def seekable(self):
        return True

    def tell(self):
        return self.pos

    def seek(self, offset, whence=0):
        self.pos = {0: 0, 1: self.pos, 2: self.size}[whence] + offset
        return self.pos

    def _block(self, i):
        if i not in self.cache:
            start = i * self.block
            end = min(self.size, start + self.block) - 1
            request = urllib.request.Request(  # noqa: S310 - fixed https URLs
                self.url, headers={"Range": f"bytes={start}-{end}"}
            )
            with urllib.request.urlopen(request, timeout=300) as r:  # noqa: S310
                self.cache[i] = r.read()
            self.bytes_read += len(self.cache[i])
        return self.cache[i]

    def readinto(self, buffer):
        n = max(0, min(len(buffer), self.size - self.pos))
        done = 0
        while done < n:
            i, offset = divmod(self.pos + done, self.block)
            data = self._block(i)[offset : offset + n - done]
            buffer[done : done + len(data)] = data
            done += len(data)
        self.pos += n
        return n


def file_url(name):
    return f"{RECORD}/files/{urllib.parse.quote(name)}/content"


def fetch_curves(hylak_ids, level, output_dir):
    """Extract `{id}_{level}.csv` members from the Zenodo zip; returns paths and bytes read."""
    raw = HttpRange(file_url(FILES[level]))
    wanted = {f"{i}_{level}.csv" for i in hylak_ids}
    out = {}
    with zipfile.ZipFile(io.BufferedReader(raw, buffer_size=raw.block)) as bundle:
        for name in bundle.namelist():
            base = name.rsplit("/", 1)[-1]
            if base in wanted:
                target = Path(output_dir) / level / base
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(bundle.read(name))
                out[int(base.split("_")[0])] = target
    return out, raw.bytes_read


def read_occurrence(geometry, buffer_deg=0.001):
    """GSW occurrence window around the lake (masked to the buffered polygon)."""
    import rasterio
    import rasterio.features
    from rasterio.windows import from_bounds
    from shapely.geometry import mapping, shape

    lake = shape(geometry).buffer(buffer_deg)
    west, south, east, north = lake.bounds
    url = gsw_tile(lake.centroid.x, lake.centroid.y)
    with rasterio.open(f"/vsicurl/{url}") as src:
        window = from_bounds(west, south, east, north, src.transform).round_offsets()
        window = window.round_lengths()
        data = src.read(1, window=window).astype(float)
        transform = src.window_transform(window)
        res = src.res[0]
    data[data == 255] = np.nan
    inside = rasterio.features.geometry_mask([mapping(lake)], data.shape, transform, invert=True)
    data[~inside] = np.nan
    return data, transform, res, url


def write_geotiff(path, depth, flag, transform, tags):
    import rasterio

    path.parent.mkdir(parents=True, exist_ok=True)
    profile = {
        "driver": "GTiff",
        "height": depth.shape[0],
        "width": depth.shape[1],
        "count": 2,
        "dtype": "float32",
        "crs": "EPSG:4326",
        "transform": transform,
        "nodata": NODATA,
        "compress": "deflate",
    }
    with rasterio.open(path, "w", **profile) as dst:
        dst.write(depth.astype(np.float32), 1)
        dst.write(flag.astype(np.float32), 2)
        dst.set_band_description(1, "depth_m below 3D-LAKES median level (positive down)")
        dst.set_band_description(
            2,
            "flag: 0 outside, 1 depth, 2 depth from extrapolated A-E, 3 deeper than "
            "the 95% level (no bed information), 4 dry at the median level",
        )
        dst.update_tags(**tags)


def hylak_ids(ground_truth_dir, hydrolakes_shp):
    """HydroLAKES id containing a representative point of each waterbody polygon."""
    import shapely
    from pyogrio.raw import read
    from shapely.geometry import shape

    result = {}
    for path in sorted(Path(ground_truth_dir).glob("*.ndjson")):
        head = json.loads(path.open().readline())
        pt = shape(head["geometry"]).representative_point()
        meta, _, geoms, fields = read(
            hydrolakes_shp,
            columns=["Hylak_id"],
            bbox=(pt.x - 1e-3, pt.y - 1e-3, pt.x + 1e-3, pt.y + 1e-3),
        )
        hit = None
        for i, wkb in zip(fields[0], geoms, strict=True):
            polygon = shapely.from_wkb(wkb)
            if polygon.contains(pt):
                hit = (int(i), json.loads(shapely.to_geojson(polygon)))
        result[head["lake_id"]] = (path, head, hit)
    return result


def run(ground_truth_dir, hydrolakes_shp, output_dir):
    output_dir = Path(output_dir)
    lakes = hylak_ids(ground_truth_dir, hydrolakes_shp)
    ids = sorted({hit[0] for _, _, hit in lakes.values() if hit})
    curves = {}
    downloads = {}
    for level in ("L1", "L2"):
        searched_path = output_dir / "curves" / level / "searched.json"
        searched = json.loads(searched_path.read_text()) if searched_path.exists() else {}
        if set(ids) <= {int(i) for i in searched.get("ids", [])}:
            found = {
                i: output_dir / "curves" / level / f"{i}_{level}.csv"
                for i in ids
                if (output_dir / "curves" / level / f"{i}_{level}.csv").exists()
            }
            read_bytes = searched.get("bytes_read", 0)
        else:
            found, read_bytes = fetch_curves(ids, level, output_dir / "curves")
            searched_path.parent.mkdir(parents=True, exist_ok=True)
            searched_path.write_text(json.dumps({"ids": ids, "bytes_read": read_bytes}) + "\n")
        curves[level] = found
        downloads[level] = {
            "file": FILES[level],
            "bytes_read": read_bytes,
            "members": {str(k): sha256_file(v) for k, v in sorted(found.items())},
        }
    report = {
        "format": "fishtactix.3d-lakes/v1",
        "source": RECORD,
        "licence": LICENCE,
        "downloads": downloads,
        "waterbodies": {},
    }
    for lake_id, (path, _, hit) in lakes.items():
        entry = {"hylak_id": hit[0] if hit else None}
        report["waterbodies"][lake_id] = entry
        if not hit or hit[0] not in curves["L2"]:
            entry["status"] = "not_in_3d_lakes" if hit else "no_hydrolakes_polygon"
            continue
        l1 = parse_curve(curves["L1"][hit[0]].read_text()) if hit[0] in curves["L1"] else None
        l2 = parse_curve(curves["L2"][hit[0]].read_text())
        occurrence, transform, res, url = read_occurrence(hit[1])
        lat = float(np.nanmean([transform.f + transform.e * occurrence.shape[0] / 2]))
        areas = occurrence_area(occurrence, pixel_area_m2(lat, res))
        elevation, extrapolated = occurrence_elevation(areas, l2)
        if l1 is not None and l1["area_m2"].size:
            extrapolated |= (areas < l1["area_m2"].min()) | (areas > l1["area_m2"].max())
        depth, flag, reference, deeper_than = depth_map(occurrence, elevation, extrapolated)
        tif = output_dir / f"{lake_id}.tif"
        write_geotiff(
            tif,
            depth,
            flag,
            transform,
            {
                "source": "3D-LAKES L2 A-E (Zenodo 13107867) + JRC GSW occurrence v1.4",
                "licence": LICENCE,
                "hylak_id": str(hit[0]),
                "vertical_reference": "depth below the median water level of the product "
                f"(L2 elevation at 50% occurrence = {reference:.2f} m above WGS84 ellipsoid)",
                "deeper_than_m": f"{deeper_than:.2f}",
            },
        )
        curve = {
            "hylak_id": hit[0],
            "elevation_reference": "WGS84 ellipsoid (ITRF2014), from ICESat-2 ATL08",
            "L1": None if l1 is None else {k: l1[k].tolist() for k in ("area_m2", "elevation_m")},
            "L2": {k: l2[k].tolist() for k in ("area_m2", "elevation_m")},
            "occurrence_levels": LEVELS.tolist(),
            "occurrence_area_m2": areas.round(1).tolist(),
            "elevation_by_occurrence_m": elevation.round(3).tolist(),
            "median_level_m": round(reference, 3),
            "deeper_than_m": round(deeper_than, 3),
        }
        (output_dir / f"{lake_id}.curve.json").write_text(json.dumps(curve) + "\n")
        truth = [json.loads(line) for line in path.read_text().splitlines()[1:]]
        counts = {
            name: int((flag == value).sum())
            for name, value in (
                ("depth", DEPTH),
                ("depth_extrapolated", DEPTH_EXTRAPOLATED),
                ("deeper_than", DEEPER_THAN),
                ("dry_at_median", DRY_AT_MEDIAN),
            )
        }
        entry.update(
            status="map",
            gsw_tile=url,
            pixels=counts,
            median_level_m=round(reference, 3),
            map_depth_range_m=round(deeper_than, 3),
            l1_points=0 if l1 is None else int(l1["area_m2"].size),
            comparison=compare(depth, flag, transform, truth),
            comparison_within_range=compare(depth, flag, transform, truth, deeper_than),
            geotiff_sha256=sha256_file(tif),
        )
        print(lake_id, entry["pixels"], entry["map_depth_range_m"], flush=True)
    (output_dir / "3d_lakes_report.json").write_text(json.dumps(report, indent=1) + "\n")
    return report


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ground_truth", type=Path)
    parser.add_argument("hydrolakes", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args(argv)
    run(args.ground_truth, args.hydrolakes, args.output)


if __name__ == "__main__":
    main()
