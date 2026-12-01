"""Satellite views of waterbodies from Copernicus Sentinel-2 (free, also for commercial use).

For each waterbody frame (from `php artisan waterbodies:export-frames`) a cloud-free summer
view is composed from Sentinel-2 L2A true-colour tiles (Earth Search STAC on AWS open data,
no account): the clearest scenes are reprojected into one Web Mercator frame around the lake,
cloudy pixels (scene classification) are filled from the next scene. The result is a small
WebP and one manifest line with the credit the licence asks for:
"Contains modified Copernicus Sentinel data <year>".

    python3 -m tools.geodata.sentinel_previews frames.ndjson OUT_DIR --workers 8

Already written pictures are skipped, so an interrupted run resumes.
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

STAC_URL = "https://earth-search.aws.element84.com/v1"
COLLECTION = "sentinel-2-l2a"
LICENCE = "Copernicus Sentinel data licence"
LICENCE_URL = "https://sentinels.copernicus.eu/documents/247904/690755/Sentinel_Data_Legal_Notice"
SOURCE = "copernicus-sentinel-2"

WIDTH, HEIGHT = 640, 360
MIN_FRAME_M = 1500.0  # small lakes are shown in their surroundings
# Beyond this a view needs dozens of tiles from different days; such famous lakes get a
# photo (Wikimedia Commons) or the silhouette instead.
MAX_FRAME_M = 80_000.0
PADDING = 0.15
WEB_MERCATOR_R = 6378137.0
# Scene classification: cloud shadow, medium/high cloud, thin cirrus, snow.
BAD_SCL = (3, 8, 9, 10, 11)
MAX_SCENES = 6
SUMMERS = ("2025-06-01/2025-08-31", "2024-06-01/2024-08-31", "2023-06-01/2023-08-31")


def mercator(lon, lat):
    x = math.radians(lon) * WEB_MERCATOR_R
    y = math.log(math.tan(math.pi / 4 + math.radians(lat) / 2)) * WEB_MERCATOR_R
    return x, y


def frame(bbox, width=WIDTH, height=HEIGHT):
    """Web Mercator bounds around a lon/lat bbox with padding, at the picture's aspect ratio.

    The minimum size is in ground metres (Mercator metres scaled by the latitude), so a
    small lake in the north is not shown larger than one in the south.
    """
    min_lon, min_lat, max_lon, max_lat = bbox
    x0, y0 = mercator(min_lon, min_lat)
    x1, y1 = mercator(max_lon, max_lat)
    scale = 1 / math.cos(math.radians((min_lat + max_lat) / 2))
    w = max((x1 - x0) * (1 + 2 * PADDING), MIN_FRAME_M * scale)
    h = max((y1 - y0) * (1 + 2 * PADDING), MIN_FRAME_M * scale)
    aspect = width / height
    if w / h < aspect:
        w = h * aspect
    else:
        h = w / aspect
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    return (cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2)


def lonlat_bounds(bounds):
    """Lon/lat bbox of Web Mercator bounds (for the catalogue search)."""

    def back(x, y):
        lon = math.degrees(x / WEB_MERCATOR_R)
        lat = math.degrees(2 * math.atan(math.exp(y / WEB_MERCATOR_R)) - math.pi / 2)
        return lon, lat

    lon0, lat0 = back(bounds[0], bounds[1])
    lon1, lat1 = back(bounds[2], bounds[3])
    return [lon0, lat0, lon1, lat1]


def bad_fraction(scl, valid):
    """Share of valid pixels that are cloud, shadow or snow."""
    import numpy as np

    total = int(valid.sum())
    if total == 0:
        return 1.0
    return float((np.isin(scl, BAD_SCL) & valid).sum()) / total


def manifest_line(waterbody_id, file, captured_on, years):
    year = max(years) if years else captured_on[:4]
    return {
        "waterbody_id": waterbody_id,
        "kind": "satellite",
        "file": file,
        "width": WIDTH,
        "height": HEIGHT,
        "source": SOURCE,
        "source_ref": None,
        "author": None,
        "licence": LICENCE,
        "licence_url": LICENCE_URL,
        "attribution": f"Contains modified Copernicus Sentinel data {year}",
        "captured_on": captured_on,
    }


def _overview_level(src_res, target_res, levels):
    """Deepest overview still at least as fine as the target resolution (None: full)."""
    chosen = None
    for i, factor in enumerate(levels):
        if src_res * factor <= target_res:
            chosen = i
    return chosen


def _read(href, bounds, crs_dst, transform, shape, resampling):
    import numpy as np
    import rasterio
    from rasterio.warp import reproject

    target_res = (bounds[2] - bounds[0]) / shape[1]
    with rasterio.open(href) as probe:
        levels = probe.overviews(1)
        src_res = probe.res[0]
    level = _overview_level(src_res, target_res, levels)
    options = {} if level is None else {"overview_level": level}
    with rasterio.open(href, **options) as src:
        out = np.zeros((src.count, *shape), dtype=src.dtypes[0])
        reproject(
            source=rasterio.band(src, list(range(1, src.count + 1))),
            destination=out,
            dst_transform=transform,
            dst_crs=crs_dst,
            resampling=resampling,
            src_nodata=src.nodata if src.nodata is not None else 0,
            dst_nodata=0,
        )
    return out


def ground_width(bounds):
    """Width of Web Mercator bounds in ground metres."""
    lat = (lonlat_bounds(bounds)[1] + lonlat_bounds(bounds)[3]) / 2
    return (bounds[2] - bounds[0]) * math.cos(math.radians(lat))


def scene_budget(bounds):
    """How many scenes may be read: a frame spanning many 110 km tiles needs more."""
    lat = (lonlat_bounds(bounds)[1] + lonlat_bounds(bounds)[3]) / 2
    ground = math.cos(math.radians(lat))
    tiles = math.ceil((bounds[2] - bounds[0]) * ground / 100_000) * math.ceil(
        (bounds[3] - bounds[1]) * ground / 100_000
    )
    return max(MAX_SCENES * 2, tiles * 4)


def _candidates(client, search_bbox, budget):
    """Scenes of recent summers, clearest first; scenes of the same pass as the clearest
    one follow it, so a lake across tiles is composed from one day where possible."""
    for summer in SUMMERS:
        items = list(
            client.search(
                collections=[COLLECTION],
                bbox=search_bbox,
                datetime=summer,
                query={"eo:cloud_cover": {"lt": 40}},
                sortby=[{"field": "properties.eo:cloud_cover", "direction": "asc"}],
                max_items=budget * 2,
            ).items()
        )
        if items:
            first_day = items[0].datetime.date()
            items.sort(
                key=lambda it: (it.datetime.date() != first_day, it.properties["eo:cloud_cover"])
            )
            yield from items


def compose(client, bbox):
    """RGB array (3, H, W) and the dates used, or None when no clear view was found.

    Clear pixels (scene classification) are taken first; where no scene was clear, any
    valid pixel is used as a last resort, so a huge lake under scattered clouds still gets
    a picture.
    """
    import numpy as np
    from rasterio.crs import CRS
    from rasterio.enums import Resampling
    from rasterio.transform import from_bounds

    bounds = frame(bbox)
    if ground_width(bounds) > MAX_FRAME_M:
        return None
    crs = CRS.from_epsg(3857)
    transform = from_bounds(*bounds, WIDTH, HEIGHT)
    rgb = np.zeros((3, HEIGHT, WIDTH), dtype=np.uint8)
    fallback = np.zeros((3, HEIGHT, WIDTH), dtype=np.uint8)
    filled = np.zeros((HEIGHT, WIDTH), dtype=bool)
    any_valid = np.zeros((HEIGHT, WIDTH), dtype=bool)
    dates = []
    reads = 0
    budget = scene_budget(bounds)
    for item in _candidates(client, lonlat_bounds(bounds), budget):
        if filled.mean() >= 0.995 or reads >= budget:
            break
        reads += 1
        visual = _read(
            item.assets["visual"].href, bounds, crs, transform, (HEIGHT, WIDTH), Resampling.average
        )
        valid = visual.any(axis=0)
        if not (valid & ~filled).any():
            continue
        scl = _read(
            item.assets["scl"].href, bounds, crs, transform, (HEIGHT, WIDTH), Resampling.nearest
        )[0]
        clear = valid & ~np.isin(scl, BAD_SCL) & (scl != 0)
        new = clear & ~filled
        spare = valid & ~any_valid
        fallback[:, spare] = visual[:, spare]
        any_valid |= valid
        if new.any():
            rgb[:, new] = visual[:, new]
            filled |= new
            date = item.datetime.date().isoformat()
            if date not in dates:
                dates.append(date)
    if not dates:
        return None
    if filled.mean() < 0.97:
        rest = any_valid & ~filled
        rgb[:, rest] = fallback[:, rest]
        if (filled | rest).mean() < 0.99:
            return None
    return rgb, dates


def outline_pixels(outline, bounds, width=WIDTH, height=HEIGHT):
    """Outer rings of a GeoJSON MultiPolygon in picture pixels."""
    rings = []
    if not outline or outline.get("type") != "MultiPolygon":
        return rings
    x0, y0, x1, y1 = bounds
    for polygon in outline["coordinates"]:
        ring = []
        for lon, lat in polygon[0]:
            x, y = mercator(lon, lat)
            ring.append(((x - x0) / (x1 - x0) * width, (y1 - y) / (y1 - y0) * height))
        if len(ring) >= 4:
            rings.append(ring)
    return rings


OUTLINE_COLOUR = (34, 179, 198)  # brand primary (UI kit tokens)


def render(rgb, path, rings=()):
    """Contrast stretch and a light gamma (true-colour tiles and water are dark), the lake's
    outline in the brand colour, WebP."""
    import numpy as np
    from PIL import Image, ImageDraw

    data = rgb.astype(np.float32)
    lo, hi = np.percentile(data, 1), np.percentile(data, 99.5)
    data = np.clip((data - lo) / max(hi - lo, 1), 0, 1) ** 0.8 * 255
    image = Image.fromarray(np.moveaxis(data.astype(np.uint8), 0, -1), "RGB")
    draw = ImageDraw.Draw(image)
    for ring in rings:
        draw.line(ring, fill=OUTLINE_COLOUR, width=2, joint="curve")
    tmp = path.with_suffix(".tmp")
    image.save(tmp, "WEBP", quality=72, method=6)
    tmp.replace(path)


def process(client, item, out_dir):
    waterbody_id = item["id"]
    file = f"{waterbody_id}.webp"
    path = out_dir / file
    result = compose(client, item["bbox"])
    if result is None:
        return None
    rgb, dates = result
    render(rgb, path, outline_pixels(item.get("outline"), frame(item["bbox"])))
    return manifest_line(waterbody_id, file, dates[0], [d[:4] for d in dates])


def main(argv=None):
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("frames", type=Path)
    parser.add_argument("out_dir", type=Path)
    parser.add_argument("--workers", type=int, default=8)
    args = parser.parse_args(argv)

    from pystac_client import Client

    args.out_dir.mkdir(parents=True, exist_ok=True)
    manifest_path = args.out_dir / "manifest.ndjson"
    done = set()
    if manifest_path.exists():
        for line in manifest_path.read_text().splitlines():
            done.add(json.loads(line)["waterbody_id"])
    misses_path = args.out_dir / "missing.txt"
    if misses_path.exists():
        done.update(misses_path.read_text().split())
    todo = [json.loads(line) for line in args.frames.read_text().splitlines() if line.strip()]
    todo = [t for t in todo if t["id"] not in done]
    client = Client.open(STAC_URL)
    written = missing = failed = 0
    with (
        manifest_path.open("a") as manifest,
        misses_path.open("a") as misses,
        ThreadPoolExecutor(args.workers) as pool,
    ):
        futures = {pool.submit(process, client, t, args.out_dir): t for t in todo}
        for future in as_completed(futures):
            item = futures[future]
            try:
                line = future.result()
            except Exception as error:  # network or a broken tile: retried on the next run
                failed += 1
                print(f"failed {item['id']}: {type(error).__name__}: {error}", file=sys.stderr)
                continue
            if line is None:
                missing += 1
                misses.write(item["id"] + "\n")
                misses.flush()
            else:
                written += 1
                manifest.write(json.dumps(line) + "\n")
                manifest.flush()
            if (written + missing + failed) % 100 == 0:
                print(
                    f"{written} written, {missing} without a clear view, {failed} failed",
                    flush=True,
                )
    print(json.dumps({"written": written, "missing": missing, "failed": failed}))


if __name__ == "__main__":
    main()
