"""Ground truth for satellite-derived depths (ADR-0062): one NDJSON file per waterbody.

Line 1 is the waterbody header; every following line is a measured point or a depth zone:

    {"lake_id", "name", "country", "source", "licence", "survey_date", "vertical_reference",
     "geometry"}                                      # geometry: water polygon, GeoJSON WGS 84
    {"type": "point", "lon", "lat", "depth_m"}        # optional extra keys keep provenance
    {"type": "zone", "geometry", "depth_min_m", "depth_max_m"}  # depth_max_m null = open class

Rivers carry "waterbody_kind": "river" in the header. Depths stay as published; records
without a depth are skipped and nothing is interpolated. Exceptions, stated in each header:
swissBATHY3D and WSV DGM-W publish bed elevations, so their depth is a published water
level (federal gauge mean) minus the published bed elevation; the Neusiedl raster publishes
negative values below the surface, kept with the sign inverted. Adapters read local research
copies only (no network).

    python3 -m tools.geodata.sdb_ground_truth SELECTION.json OUTPUT_DIRECTORY
"""

from __future__ import annotations

import argparse
import json
import math
import re
import zipfile
from pathlib import Path

from tools.geodata.hydrolakes import sha256_file
from tools.geodata.syke_depths import depth_range, lake_name

SHALLOW_M = 10.0
# Seven decimals of a degree are about 1 cm: far below every source's survey accuracy.
COORD_DECIMALS = 7
NVE_SHORELINE = "Innsjøkant"


# --- record builders ------------------------------------------------------------------------


def _finite(value, what):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        raise ValueError(f"{what} is not a finite number: {value!r}")
    return float(value)


def point(lon, lat, depth_m, **extra):
    """A measured point. Extra keys carry provenance (origin, source confidence...)."""
    lon, lat = _finite(lon, "lon"), _finite(lat, "lat")
    if not (-180 <= lon <= 180 and -90 <= lat <= 90):
        raise ValueError(f"Coordinates out of range: {lon}, {lat}")
    record = {
        "type": "point",
        "lon": round(lon, COORD_DECIMALS),
        "lat": round(lat, COORD_DECIMALS),
        "depth_m": _finite(depth_m, "depth_m"),
    }
    record.update(extra)
    return record


def zone(geometry, depth_min_m, depth_max_m):
    """A depth class polygon; depth_max_m None means an open class such as '>11'."""
    low = _finite(depth_min_m, "depth_min_m")
    high = None if depth_max_m is None else _finite(depth_max_m, "depth_max_m")
    if low < 0 or (high is not None and high <= low):
        raise ValueError(f"Invalid depth class: {depth_min_m!r}-{depth_max_m!r}")
    return {"type": "zone", "geometry": geometry, "depth_min_m": low, "depth_max_m": high}


def header(lake_id, name, country, source, licence, survey_date, vertical_reference, geometry):
    if not re.fullmatch(r"[A-Z]{2}", country or ""):
        raise ValueError(f"Country must be ISO 3166-1 alpha-2: {country!r}")
    if geometry.get("type") not in ("Polygon", "MultiPolygon"):
        raise ValueError("Lake geometry must be a polygon")
    return {
        "lake_id": lake_id,
        "name": name,
        "country": country,
        "source": source,
        "licence": licence,
        "survey_date": survey_date,
        "vertical_reference": vertical_reference,
        "geometry": geometry,
    }


def is_shallow(record):
    """Points at 0-10 m, or zones whose class overlaps 0-10 m."""
    if record["type"] == "point":
        return 0 <= record["depth_m"] <= SHALLOW_M
    return record["depth_min_m"] < SHALLOW_M


def write_lake(path, head, records):
    """Write header + records atomically; return counts for the manifest."""
    counts = {"points": 0, "zones": 0, "points_0_10m": 0, "zones_0_10m": 0}
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    with tmp.open("w", encoding="utf-8") as out:
        out.write(json.dumps(head, ensure_ascii=False, allow_nan=False) + "\n")
        for record in records:
            kind = "points" if record["type"] == "point" else "zones"
            counts[kind] += 1
            if is_shallow(record):
                counts[f"{kind}_0_10m"] += 1
            out.write(
                json.dumps(record, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
                + "\n"
            )
    tmp.replace(path)
    counts["sha256"] = sha256_file(path)
    return counts


# --- geometry helpers -----------------------------------------------------------------------


def _round_coords(coords):
    if isinstance(coords[0], (int, float)):
        return [round(c, COORD_DECIMALS) for c in coords]
    return [_round_coords(c) for c in coords]


def to_wgs84(geometry, src_crs):
    """Reproject a GeoJSON geometry to WGS 84 (lon, lat) and round it."""
    if src_crs != "EPSG:4326":
        from rasterio.warp import transform_geom

        geometry = transform_geom(src_crs, "EPSG:4326", geometry)
    geometry = dict(geometry)
    geometry["coordinates"] = _round_coords(geometry["coordinates"])
    return {"type": geometry["type"], "coordinates": geometry["coordinates"]}


def union_polygon(geometries):
    """Union of source polygons (GeoJSON) as a valid GeoJSON (Multi)Polygon."""
    import shapely
    from shapely.geometry import mapping, shape

    merged = shapely.union_all([shapely.make_valid(shape(g)) for g in geometries])
    polygons = [g for g in getattr(merged, "geoms", [merged]) if g.geom_type == "Polygon"]
    if not polygons:
        raise ValueError("Union has no polygon area")
    merged = polygons[0] if len(polygons) == 1 else shapely.MultiPolygon(polygons)
    return json.loads(json.dumps(mapping(merged)))


def pick_polygon(candidates, lons, lats):
    """The candidate polygon (id, GeoJSON) containing most of the given points, or None."""
    import numpy as np
    import shapely
    from shapely.geometry import shape

    best, best_count = None, 0
    lons, lats = np.asarray(lons), np.asarray(lats)
    for key, geometry in candidates:
        count = int(shapely.contains_xy(shape(geometry), lons, lats).sum())
        if count > best_count:
            best, best_count = (key, geometry), count
    return best


# --- source-specific conversions ------------------------------------------------------------


def german_date(value):
    """'26.06.1998' -> '1998-06-26'; a bare year stays a year; anything else -> None."""
    if value is None:
        return None
    value = str(value).strip()
    match = re.fullmatch(r"(\d{2})\.(\d{2})\.(\d{4})", value)
    if match:
        day, month, year = match.groups()
        return f"{year}-{month}-{day}"
    return value if re.fullmatch(r"\d{4}", value) else None


def class_range(label):
    """Depth class labels '3-4', '0,5-1', '>11' -> (min, max|None); None when not a class."""
    if label is None:
        return None
    text = str(label).strip().replace(",", ".").replace("–", "-").replace(" ", "")
    if match := re.fullmatch(r">(\d+(?:\.\d+)?)", text):
        return float(match.group(1)), None
    if match := re.fullmatch(r"(\d+(?:\.\d+)?)-(\d+(?:\.\d+)?)", text):
        low, high = float(match.group(1)), float(match.group(2))
        if high > low:
            return low, high
    return None


def bed_to_depth(bed_elevation, water_level):
    """Water depth from a bed elevation and a water level in the same datum; None if dry."""
    depth = water_level - bed_elevation
    return depth if depth > 0 else None


def decimation_index(size, step):
    """Pixel indices kept when sampling a 1 m grid every `step` pixels (centred in the step)."""
    return list(range(step // 2, size, step))


def nve_records(feature):
    """NVE depth points as published; contour vertices with the contour's published depth.

    The lake shoreline ('Innsjøkant', depth 0) is the outline, not a sounding: skipped.
    """
    properties, geometry = feature["properties"], feature["geometry"]
    depth = properties.get("dybde_m")
    if depth is None or geometry is None or properties.get("objekttype") == NVE_SHORELINE:
        return []
    if geometry["type"] == "Point":
        lon, lat = geometry["coordinates"][:2]
        return [point(lon, lat, depth, origin="sounding")]
    lines = (
        [geometry["coordinates"]]
        if geometry["type"] == "LineString"
        else geometry["coordinates"]
        if geometry["type"] == "MultiLineString"
        else []
    )
    return [point(x, y, depth, origin="contour_vertex") for line in lines for x, y, *_ in line]


# --- adapters -------------------------------------------------------------------------------


def syke(lake, root):
    """SYKE depth zones (EPSG:3067) of one lake (JarviTunnu) or one river survey (title)."""
    import shapely
    from pyogrio.raw import read

    path = root / lake["shapefile"]
    meta, _, geometries, fields = read(path, columns=["Syvyysvali", "SyvMitta_1", "JarviTunnu"])
    columns = dict(zip(meta["fields"], fields, strict=True))

    records, polygons, titles = [], [], set()
    for i, wkb in enumerate(geometries):
        if lake.get("lake_ref"):
            if columns["JarviTunnu"][i] != lake["lake_ref"]:
                continue
        elif columns["SyvMitta_1"][i] != lake["survey_title"]:
            continue
        depth = depth_range(columns["Syvyysvali"][i])
        if depth is None:  # islands and polygons without a class
            continue
        geometry = to_wgs84(json.loads(shapely.to_geojson(shapely.from_wkb(wkb))), "EPSG:3067")
        polygons.append(geometry)
        titles.add(columns["SyvMitta_1"][i])
        records.append(zone(geometry, *depth))
    if not records:
        raise ValueError(f"No SYKE zones for {lake['lake_id']}")
    name = lake.get("name") or (lake_name(titles.pop()) if len(titles) == 1 else None)
    head = header(
        lake["lake_id"],
        name,
        "FI",
        "SYKE, Järvien ja jokien syvyysaineisto: syvyysalueet (Lähde: SYKE)",
        "CC BY 4.0",
        "2016-09-13 (dataset date; survey years per lake not in the shapefile)",
        "depth below the lake's reference water level (SYKE metadata)",
        union_polygon(polygons),
    )
    head["lake_polygon_source"] = "union of the lake's SYKE depth zones (islands excluded)"
    if not lake.get("lake_ref"):
        head["waterbody_kind"] = "river"
        head["lake_polygon_source"] = "union of the river survey's SYKE depth zones"
    return head, records


def nve(lake, root):
    """NVE points and contour vertices of one lake (vatnlnr); quarantined lakes are refused."""
    directory = root / lake["snapshot"]
    audit = json.loads((root / lake["audit"]).read_text())
    quarantined = {
        row["lake_ref"] for layer in audit["layers"].values() for row in layer["review_records"]
    }
    ref = lake["vatnlnr"]
    if ref in quarantined:
        raise ValueError(f"NVE lake {ref} is quarantined by the audit")
    records, outline, catalogue = [], None, []
    for layer in ("depth_points", "depth_contours"):
        with (directory / f"{layer}.ndjson").open() as stream:
            for line in stream:
                feature = json.loads(line)
                if feature["properties"].get("vatnlnr") == ref:
                    records.extend(nve_records(feature))
    with (directory / "survey_boundaries.ndjson").open() as stream:
        for line in stream:
            feature = json.loads(line)
            if feature["properties"].get("vatnlnr") == ref:
                outline = to_wgs84(feature["geometry"], "EPSG:4326")
    with (directory / "survey_catalogue.ndjson").open() as stream:
        for line in stream:
            properties = json.loads(line)["properties"]
            if properties.get("vatnlnr") == ref:
                catalogue.append(properties)
    if outline is None or not records:
        raise ValueError(f"NVE lake {ref} has no outline or no depths")
    years = sorted({str(c["oppmaltaar"]) for c in catalogue if c.get("oppmaltaar")})
    levels = sorted({c["oppmaltvannstand_m"] for c in catalogue if c.get("oppmaltvannstand_m")})
    level_text = ", ".join(f"{v} m" for v in levels) if levels else "not stated"
    head = header(
        lake["lake_id"],
        catalogue[0]["innsjonavn"] if catalogue else lake.get("name"),
        "NO",
        "NVE Innsjødatabase: dybdepunkter + dybdekoter (Norges vassdrags- og energidirektorat)",
        "NLOD 1.0",
        "/".join(years) or None,
        "published dybde_m below the surveyed water level (catalogue oppmaltvannstand_m: "
        f"{level_text}); absolute datum unconfirmed",
        outline,
    )
    head["lake_polygon_source"] = "NVE survey boundary (InnsjøomkretsDybdemålt)"
    return head, records


def lung_mv(lake, root):
    """LUNG M-V depth areas (1 m classes) and the lake polygon from the WFS export (WGS 84)."""
    lake_feature = json.loads((root / lake["lake_file"]).read_text())["features"][0]
    zones = json.loads((root / lake["zones_file"]).read_text())["features"]
    p = lake_feature["properties"]
    records = []
    for item in zones:
        q = item["properties"]
        if q.get("TIEFE_VON") is None:
            continue
        records.append(
            zone(to_wgs84(item["geometry"], "EPSG:4326"), q["TIEFE_VON"], q.get("TIEFE_BIS"))
        )
    level = p.get("verm_nhn")
    head = header(
        lake["lake_id"],
        p.get("see_gn"),
        "DE",
        "LUNG M-V, Gewässernetz M-V: Standgewässer: Tiefenflächen (sg_tf) and Seen (sg)",
        lake["licence"],
        german_date(p.get("verm_datum")),
        "depth below the water level at survey"
        + (f" ({level} m NHN, LUNG attribute verm_nhn)" if level is not None else ""),
        to_wgs84(lake_feature["geometry"], "EPSG:4326"),
    )
    head["lake_polygon_source"] = "LUNG M-V lake polygon (sg)"
    return head, records


def tlu_ee(lake, root):
    """Tallinn University depth areas; only polygons with an explicit class label are kept."""
    features = json.loads((root / lake["zones_file"]).read_text())["features"]
    records, polygons = [], []
    for item in features:
        geometry = to_wgs84(item["geometry"], "EPSG:4326")
        polygons.append(geometry)
        depth = class_range(item["properties"].get(lake["class_field"]))
        if depth is not None:
            records.append(zone(geometry, *depth))
    head = header(
        lake["lake_id"],
        lake["name"],
        "EE",
        lake["source"],
        "not stated by the publisher; product use confirmed by the customer 2026-12-03",
        lake.get("survey_date"),
        "not stated; class labels kept as published",
        union_polygon(polygons),
    )
    head["lake_polygon_source"] = "union of all published depth polygons"
    return head, records


def _hydrolakes_candidates(root, path, bbox):
    import shapely
    from pyogrio.raw import read

    meta, _, geometries, fields = read(root / path, columns=["Hylak_id"], bbox=bbox)

    ids = dict(zip(meta["fields"], fields, strict=True))["Hylak_id"]
    return [
        (int(i), json.loads(shapely.to_geojson(shapely.from_wkb(g))))
        for i, g in zip(ids, geometries, strict=True)
    ]


def swissbathy3d(lake, root):
    """swissBATHY3D bed elevations (LV95/LN02, 1 m) sampled every `step` m as depth points.

    Depth = BAFU long-term mean lake level - bed elevation; dry cells are skipped. Points are
    kept inside the HydroLAKES polygon buffered by `buffer_m`, because HydroLAKES is a
    generalised outline and must not cut off the nearshore band.
    """
    import numpy as np
    import rasterio
    import shapely
    from rasterio.warp import transform, transform_geom
    from shapely.geometry import shape

    archive = root / lake["archive"]
    if sha256_file(archive) != lake["archive_sha256"]:
        raise ValueError(f"Checksum mismatch: {archive.name}")
    step, level = int(lake.get("step_m", 10)), float(lake["water_level_m"])
    xs, ys, depths = [], [], []
    with zipfile.ZipFile(archive) as bundle:
        names = sorted(n for n in bundle.namelist() if n.endswith(".asc"))
    for name in names:
        with rasterio.open(f"/vsizip/{archive}/{name}") as grid:
            if abs(grid.res[0] - 1) > 1e-9 or abs(grid.res[1] - 1) > 1e-9:
                raise ValueError(f"Unexpected cell size in {name}: {grid.res}")
            data = grid.read(1, masked=True)
            rows = np.array(decimation_index(grid.height, step))
            cols = np.array(decimation_index(grid.width, step))
            sample = data[np.ix_(rows, cols)]
            rr, cc = np.meshgrid(rows, cols, indexing="ij")
            valid = ~np.ma.getmaskarray(sample)
            x, y = rasterio.transform.xy(grid.transform, rr[valid], cc[valid])
            for xi, yi, bed in zip(
                np.atleast_1d(x), np.atleast_1d(y), sample[valid].astype(float), strict=True
            ):
                depth = bed_to_depth(bed, level)
                if depth is not None:
                    xs.append(xi)
                    ys.append(yi)
                    depths.append(depth)
    lons, lats = transform("EPSG:2056", "EPSG:4326", xs, ys)
    deep = [i for i, d in enumerate(depths) if d > 2]
    candidates = _hydrolakes_candidates(
        root, lake["hydrolakes"], (min(lons), min(lats), max(lons), max(lats))
    )
    chosen = pick_polygon(candidates, [lons[i] for i in deep], [lats[i] for i in deep])
    if chosen is None:
        raise ValueError(f"No HydroLAKES polygon for {lake['lake_id']}")
    hylak_id, outline = chosen
    mask = shape(transform_geom("EPSG:4326", "EPSG:2056", outline)).buffer(lake["buffer_m"])
    inside = shapely.contains_xy(mask, np.asarray(xs), np.asarray(ys))
    # Elevations are published to the centimetre; the difference keeps that precision.
    records = [
        point(lons[i], lats[i], round(depths[i], 2)) for i in range(len(depths)) if inside[i]
    ]
    head = header(
        lake["lake_id"],
        lake["name"],
        "CH",
        "swisstopo swissBATHY3D (© swisstopo) + BAFU Hydrodaten mean lake level",
        "swisstopo free geodata terms (commercial use allowed, source mandatory)",
        lake["survey_date"],
        f"derived: BAFU station {lake['bafu_station']} long-term annual mean level "
        f"{level} m a.s.l. ({lake['level_period']}) minus swissBATHY3D bed elevation (LN02); "
        "the level on a given image date differs from the mean",
        to_wgs84(outline, "EPSG:4326"),
    )
    head["lake_polygon_source"] = f"HydroLAKES v1.0 Hylak_id {hylak_id} (CC BY 4.0)"
    head["sampling"] = f"published 1 m cells sampled every {step} m (no averaging)"
    head["input_sha256"] = lake["archive_sha256"]
    return head, records


def raster_depth(value):
    """Published lake-bed value below the water surface (<= 0 m) -> depth (>= 0 m)."""
    if not math.isfinite(value) or value > 0:
        return None
    return -float(value)


def largest_face(lines):
    """Largest polygon enclosed by shoreline lines (the contiguous open water)."""
    import shapely

    faces = shapely.get_parts(shapely.polygonize([shapely.force_2d(g) for g in lines]))
    if len(faces) == 0:
        raise ValueError("Shoreline lines enclose no polygon")
    return max(faces, key=lambda face: face.area)


def dryad_neusiedl(lake, root):
    """Neusiedler See 2009 (Dryad doi:10.5061/dryad.f7m0cfz0x, CC0): sonar-interpolated raster.

    The ArcInfo grid carries no CRS; its Bathy_2009.aux.xml declares Hungarian EOV
    (EPSG:23700). Values are <= 0 m relative to the water surface; every published cell
    (~62 m, coarser than 10 m) becomes one point at its centre, without averaging. The lake
    polygon is the largest face of the 'Shoreline_Without_Reeds' lines: the open water whose
    area (143.4 km2) matches the raster footprint; the reed belt has no depths.
    """
    import numpy as np
    import rasterio
    import shapely
    from pyogrio.raw import read
    from rasterio.warp import transform

    for name, digest in lake["sha256"].items():
        if sha256_file(root / lake["directory"] / name) != digest:
            raise ValueError(f"Checksum mismatch: {name}")
    with rasterio.open(root / lake["raster"]) as grid:
        data = grid.read(1, masked=True)
        rows, cols = np.nonzero(~np.ma.getmaskarray(data))
        xs, ys = rasterio.transform.xy(grid.transform, rows, cols)
        values = data[rows, cols].astype(float)
    lons, lats = transform(lake["raster_crs"], "EPSG:4326", xs, ys)
    records = []
    for lon, lat, value in zip(lons, lats, values, strict=True):
        depth = raster_depth(value)
        if depth is not None:
            records.append(point(lon, lat, round(depth, 3)))
    _, _, geometries, _ = read(root / lake["shoreline"])
    outline = largest_face([shapely.from_wkb(g) for g in geometries])
    head = header(
        lake["lake_id"],
        "Neusiedler See / Fertő",
        "AT",
        "Dryad doi:10.5061/dryad.f7m0cfz0x, Neusiedl_2009_Bathymetry (sonar data by Tamas "
        "Kramer, interpolated raster)",
        "CC0 1.0",
        "2009",
        "depth below the water surface at survey (published values <= 0 m, sign inverted); "
        "reference water level not stated; units metres (value range 0 to -1.74)",
        to_wgs84(json.loads(shapely.to_geojson(outline)), "EPSG:4326"),
    )
    head["lake_polygon_source"] = (
        "largest face of Neusiedl_2009_Shoreline_Without_Reeds (open water, reeds excluded)"
    )
    head["sampling"] = "every published raster cell (~62 m) at its centre, no averaging"
    return head, records


def gauge_surface(positions, gauge_positions, gauge_levels):
    """Water level by linear interpolation between gauges (extrapolated beyond the ends)."""
    import numpy as np

    x = np.asarray(gauge_positions, dtype=float)
    y = np.asarray(gauge_levels, dtype=float)
    order = np.argsort(x)
    x, y = x[order], y[order]
    positions = np.asarray(positions, dtype=float)
    level = np.interp(positions, x, y)
    low, high = positions < x[0], positions > x[-1]
    level[low] = y[0] + (positions[low] - x[0]) * (y[1] - y[0]) / (x[1] - x[0])
    level[high] = y[-1] + (positions[high] - x[-1]) * (y[-1] - y[-2]) / (x[-1] - x[-2])
    return level


def river_positions(xs, ys, gauges_xy, gauges_km):
    """River km of points from their projection onto the polyline through the gauges.

    Distance along the gauge polyline is scaled to the gauges' river km per segment; on a
    meandering river this approximates the true chainage (error documented per reach).
    """
    import numpy as np
    import shapely
    from shapely.geometry import LineString

    line = LineString(gauges_xy)
    anchors = [line.project(shapely.Point(xy)) for xy in gauges_xy]
    along = shapely.line_locate_point(line, shapely.points(list(zip(xs, ys, strict=True))))
    km = np.interp(along, anchors, gauges_km)
    # Projection clamps to the polyline ends; beyond the end gauges there is no chainage.
    km[(along <= anchors[0]) | (along >= anchors[-1])] = np.nan
    return km, along, anchors


def wsv_river(lake, root):
    """WSV DGM-W bed elevations (m NHN) of a free-flowing reach as depth points at mean water.

    Depth = MW water level (PEGELONLINE gauge zero + MW, interpolated along the reach
    between gauges) - bed elevation. The water area is the largest connected region of
    sampled cells below that level (bank and floodplain cells are dry). Cells are sampled
    every `step` pixels without averaging.
    """
    import numpy as np
    import rasterio
    import rasterio.features
    import shapely
    from rasterio.enums import Resampling
    from rasterio.warp import transform
    from shapely.geometry import shape

    archive = root / lake["archive"]
    if sha256_file(archive) != lake["archive_sha256"]:
        raise ValueError(f"Checksum mismatch: {archive.name}")
    crs = lake["crs"]
    gauges = sorted(lake["gauges"], key=lambda g: g["km"])
    gx, gy = transform("EPSG:4326", crs, [g["lon"] for g in gauges], [g["lat"] for g in gauges])
    gauges_xy = list(zip(gx, gy, strict=True))
    km = [g["km"] for g in gauges]
    levels = [g["level_m"] for g in gauges]
    with rasterio.open(f"/vsizip/{archive}/{lake['tif']}") as grid:
        step = int(lake["step"])
        out_shape = (grid.height // step, grid.width // step)
        # Nearest-neighbour decimation: every step-th published cell, no averaging.
        data = grid.read(1, out_shape=out_shape, masked=True, resampling=Resampling.nearest)
        transform_dec = grid.transform * grid.transform.scale(
            grid.width / out_shape[1], grid.height / out_shape[0]
        )
    rows, cols = np.nonzero(~np.ma.getmaskarray(data))
    xs, ys = rasterio.transform.xy(transform_dec, rows, cols)
    xs, ys = np.asarray(xs), np.asarray(ys)
    # Cells projecting beyond the end gauges have no chainage and stay without depth.
    position, _, _ = river_positions(xs, ys, gauges_xy, km)
    inside = ~np.isnan(position)
    surface = np.full(xs.shape, np.nan)
    surface[inside] = gauge_surface(position[inside], km, levels)
    bed = data[rows, cols].astype(float)
    wet = inside & (bed < surface)
    mask = np.zeros(out_shape, dtype=np.uint8)
    mask[rows[wet], cols[wet]] = 1
    shapes = [
        shape(g) for g, v in rasterio.features.shapes(mask, mask=mask == 1, transform=transform_dec)
    ]
    if not shapes:
        raise ValueError(f"No wet cells for {lake['lake_id']}")
    water = max(shapes, key=lambda g: g.area)
    keep = wet & shapely.contains_xy(water.buffer(1.0), xs, ys)
    lons, lats = transform(crs, "EPSG:4326", xs[keep], ys[keep])
    depths = surface[keep] - bed[keep]
    records = [
        point(lo, la, round(float(d), 2)) for lo, la, d in zip(lons, lats, depths, strict=True)
    ]
    outline = json.loads(shapely.to_geojson(water.simplify(step * grid.res[0] / 2)))
    names = ", ".join(f"{g['name']} km {g['km']}: {g['level_m']} m" for g in gauges)
    head = header(
        lake["lake_id"],
        lake["name"],
        "DE",
        "WSV DGM-W (Datenquelle: Wasserstraßen- und Schifffahrtsverwaltung des Bundes, "
        "geändert) + PEGELONLINE MW",
        "GeoNutzV (attribution and modification notice); PEGELONLINE DL-DE Zero 2.0",
        lake.get("survey_date"),
        "derived: MW water level (gauge zero + MW, m NHN; "
        + names
        + ") interpolated along the reach minus DGM-W bed elevation (m NHN); chainage from "
        "the gauge polyline, expected level error up to ~0.3 m",
        to_wgs84(outline, crs),
    )
    head["waterbody_kind"] = "river"
    head["lake_polygon_source"] = "largest connected region of DGM-W cells below the MW level"
    head["sampling"] = f"every {step}th published cell (no averaging)"
    head["input_sha256"] = lake["archive_sha256"]
    return head, records


ADAPTERS = {
    "syke": syke,
    "nve": nve,
    "lung_mv": lung_mv,
    "tlu_ee": tlu_ee,
    "swissbathy3d": swissbathy3d,
    "dryad_neusiedl": dryad_neusiedl,
    "wsv_river": wsv_river,
}

MANIFEST_KEYS = ("lake_id", "country", "region", "source", "licence_status", "clarity_class")


def build(selection_path, output):
    selection = json.loads(selection_path.read_text())
    root = Path(selection["root"])
    if not root.is_absolute():
        root = (selection_path.parent / root).resolve()
    lakes = []
    for lake in selection["lakes"]:
        head, records = ADAPTERS[lake["adapter"]](lake, root)
        counts = write_lake(output / "ground_truth" / f"{lake['lake_id']}.ndjson", head, records)
        lakes.append(
            {
                "lake_id": lake["lake_id"],
                "name": head["name"],
                "country": head["country"],
                "region": lake["region"],
                "waterbody_kind": head.get("waterbody_kind", "lake"),
                "source": head["source"],
                "licence": head["licence"],
                "licence_status": lake["licence_status"],
                "clarity_class": lake.get("clarity_class"),
                "clarity_basis": lake.get("clarity_basis"),
                "survey_date": head["survey_date"],
                **counts,
            }
        )
        print(json.dumps({k: lakes[-1][k] for k in ("lake_id", "points", "zones")}), flush=True)
    manifest = {
        "format": "fishtactix.sdb-ground-truth/v1",
        "selection_sha256": sha256_file(selection_path),
        "shallow_band_m": [0, SHALLOW_M],
        "lakes": lakes,
    }
    (output / "lakes.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    return manifest


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("selection", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args(argv)
    build(args.selection, args.output)


if __name__ == "__main__":
    main()
