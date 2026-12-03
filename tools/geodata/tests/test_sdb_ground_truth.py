"""Depth ground truth keeps published depths and never invents values."""

import json
import math
import tempfile
import unittest
from pathlib import Path

from tools.geodata.sdb_ground_truth import (
    bed_to_depth,
    class_range,
    decimation_index,
    gauge_surface,
    german_date,
    header,
    is_shallow,
    largest_face,
    nve_records,
    pick_polygon,
    point,
    raster_depth,
    river_positions,
    to_wgs84,
    union_polygon,
    write_lake,
    zone,
)

SQUARE = {"type": "Polygon", "coordinates": [[[0, 0], [1, 0], [1, 1], [0, 1], [0, 0]]]}
RIGHT = {"type": "Polygon", "coordinates": [[[1, 0], [2, 0], [2, 1], [1, 1], [1, 0]]]}


def nve_feature(objekttype, geometry, depth=3.5):
    return {
        "geometry": geometry,
        "properties": {"objekttype": objekttype, "dybde_m": depth, "vatnlnr": 3},
    }


class RecordTest(unittest.TestCase):
    def test_point_rounds_coordinates_and_keeps_extras(self):
        p = point(8.123456789, 59.987654321, 2, origin="sounding")
        self.assertEqual(
            p,
            {
                "type": "point",
                "lon": 8.1234568,
                "lat": 59.9876543,
                "depth_m": 2.0,
                "origin": "sounding",
            },
        )

    def test_point_rejects_missing_or_invalid_values(self):
        for args in ((0, 0, None), (0, 0, float("nan")), (0, 0, True), (200, 0, 1)):
            with self.subTest(args=args), self.assertRaises(ValueError):
                point(*args)

    def test_zone_validates_class_and_allows_open_class(self):
        self.assertEqual(zone(SQUARE, 11, None)["depth_max_m"], None)
        self.assertEqual(zone(SQUARE, 0, 1)["depth_min_m"], 0.0)
        for low, high in ((3, 3), (4, 3), (-1, 2)):
            with self.subTest(low=low, high=high), self.assertRaises(ValueError):
                zone(SQUARE, low, high)

    def test_header_requires_iso_country_and_polygon(self):
        head = header("x", None, "DE", "s", "l", None, None, SQUARE)
        self.assertEqual(
            list(head),
            [
                "lake_id",
                "name",
                "country",
                "source",
                "licence",
                "survey_date",
                "vertical_reference",
                "geometry",
            ],
        )
        with self.assertRaises(ValueError):
            header("x", None, "DEU", "s", "l", None, None, SQUARE)
        with self.assertRaises(ValueError):
            header("x", None, "DE", "s", "l", None, None, {"type": "Point", "coordinates": [0, 0]})

    def test_shallow_band(self):
        self.assertTrue(is_shallow(point(0, 0, 10)))
        self.assertFalse(is_shallow(point(0, 0, 10.5)))
        self.assertTrue(is_shallow(zone(SQUARE, 9, 10)))
        self.assertFalse(is_shallow(zone(SQUARE, 10, 11)))

    def test_write_lake_counts_and_format(self):
        head = header("lake", "Name", "FI", "s", "l", None, None, SQUARE)
        records = [point(0.5, 0.5, 2), point(0.5, 0.5, 30), zone(SQUARE, 0, 1)]
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "gt" / "lake.ndjson"
            counts = write_lake(path, head, records)
            lines = [json.loads(line) for line in path.read_text().splitlines()]
        self.assertEqual(lines[0]["lake_id"], "lake")
        self.assertEqual([r["type"] for r in lines[1:]], ["point", "point", "zone"])
        self.assertEqual(
            {k: counts[k] for k in ("points", "zones", "points_0_10m", "zones_0_10m")},
            {"points": 2, "zones": 1, "points_0_10m": 1, "zones_0_10m": 1},
        )


class ConversionTest(unittest.TestCase):
    def test_german_dates(self):
        self.assertEqual(german_date("26.06.1998"), "1998-06-26")
        self.assertEqual(german_date("2011"), "2011")
        self.assertIsNone(german_date(None))
        self.assertIsNone(german_date("Sommer 1998"))

    def test_class_labels(self):
        self.assertEqual(class_range("3-4"), (3.0, 4.0))
        self.assertEqual(class_range("0,5 – 1,5"), (0.5, 1.5))
        self.assertEqual(class_range(">11"), (11.0, None))
        # Empty, inverted and absolute-elevation labels are not guessed into depths.
        for label in ("", None, "saar", "4-3", "78,17 – 77,17x"):
            with self.subTest(label=label):
                self.assertIsNone(class_range(label))

    def test_bed_elevation_to_depth(self):
        self.assertAlmostEqual(bed_to_depth(692.87, 723.76), 30.89)
        self.assertIsNone(bed_to_depth(724.0, 723.76))
        self.assertIsNone(bed_to_depth(723.76, 723.76))

    def test_decimation_is_centred_without_averaging(self):
        self.assertEqual(decimation_index(1000, 10)[:3], [5, 15, 25])
        self.assertEqual(len(decimation_index(1000, 10)), 100)

    def test_lv95_to_wgs84(self):
        geometry = to_wgs84({"type": "Point", "coordinates": [2600000, 1200000]}, "EPSG:2056")
        lon, lat = geometry["coordinates"]
        # Old observatory of Bern, the LV95 origin: ~7.4386 E, ~46.9511 N.
        self.assertAlmostEqual(lon, 7.4386, places=3)
        self.assertAlmostEqual(lat, 46.9511, places=3)

    def test_union_and_pick_polygon(self):
        merged = union_polygon([SQUARE, RIGHT])
        self.assertEqual(merged["type"], "Polygon")
        chosen = pick_polygon([(1, SQUARE), (2, RIGHT)], [1.5, 1.6, 0.5], [0.5, 0.5, 0.5])
        self.assertEqual(chosen[0], 2)
        self.assertIsNone(pick_polygon([(1, SQUARE)], [5], [5]))


class NeusiedlTest(unittest.TestCase):
    def test_negative_bed_values_become_depths(self):
        self.assertEqual(raster_depth(-1.74), 1.74)
        self.assertEqual(raster_depth(0.0), 0.0)
        self.assertIsNone(raster_depth(0.2))
        self.assertIsNone(raster_depth(float("nan")))

    def test_open_water_is_the_largest_enclosed_face(self):
        from shapely.geometry import LineString

        big = LineString([(0, 0), (10, 0), (10, 10), (0, 10), (0, 0)])
        pond = LineString([(20, 0), (21, 0), (21, 1), (20, 0)])
        self.assertEqual(largest_face([big, pond]).area, 100)
        with self.assertRaises(ValueError):
            largest_face([LineString([(0, 0), (1, 1)])])

    def test_eov_grid_coordinates_reproject_to_lake_neusiedl(self):
        geometry = to_wgs84({"type": "Point", "coordinates": [479600, 275000]}, "EPSG:23700")
        lon, lat = geometry["coordinates"]
        self.assertTrue(16.6 < lon < 16.9 and 47.6 < lat < 48.0)


class RiverTest(unittest.TestCase):
    def test_gauge_levels_interpolate_and_extrapolate(self):
        levels = gauge_surface([0, 5, 10, 12], [0, 10], [20.0, 17.5])
        self.assertEqual([round(v, 3) for v in levels], [20.0, 18.75, 17.5, 17.0])

    def test_river_km_from_gauge_polyline(self):
        gauges_xy = [(0, 0), (1000, 0), (1000, 2000)]
        km, along, anchors = river_positions(
            [500, 1010, 1000, -50], [5, 1000, 3000, 0], gauges_xy, [10.0, 12.0, 13.0]
        )
        self.assertAlmostEqual(km[0], 11.0)
        self.assertAlmostEqual(km[1], 12.5)
        # Beyond the end gauges there is no chainage (no extrapolated level).
        self.assertTrue(math.isnan(km[2]) and math.isnan(km[3]))


class NveTest(unittest.TestCase):
    def test_points_keep_published_depth(self):
        records = nve_records(nve_feature("Dybdepunkt", {"type": "Point", "coordinates": [8, 59]}))
        self.assertEqual(records, [point(8, 59, 3.5, origin="sounding")])

    def test_contour_vertices_carry_contour_depth(self):
        line = {"type": "MultiLineString", "coordinates": [[[8, 59], [8.1, 59]], [[9, 60, 0]]]}
        records = nve_records(nve_feature("Dybdekote", line, depth=5))
        self.assertEqual([r["depth_m"] for r in records], [5.0, 5.0, 5.0])
        self.assertEqual({r["origin"] for r in records}, {"contour_vertex"})

    def test_shoreline_and_missing_depth_are_skipped(self):
        line = {"type": "LineString", "coordinates": [[8, 59], [8.1, 59]]}
        self.assertEqual(nve_records(nve_feature("Innsjøkant", line, depth=0)), [])
        self.assertEqual(nve_records(nve_feature("Dybdekote", line, depth=None)), [])


if __name__ == "__main__":
    unittest.main()
