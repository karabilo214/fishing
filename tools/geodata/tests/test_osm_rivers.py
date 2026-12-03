"""River surfaces retain their actual extent and missing source values."""

import gzip
import json
import tempfile
import unittest
from pathlib import Path

from shapely.geometry import LineString, Polygon
from tools.geodata.hydrolakes import sha256_file
from tools.geodata.osm_rivers import export, is_river_surface, record


class RiverSurfaceTests(unittest.TestCase):
    def test_only_river_surfaces_are_selected(self):
        self.assertTrue(is_river_surface({"natural": "water", "water": "river"}))
        self.assertTrue(is_river_surface({"waterway": "riverbank"}))
        for tags in [
            {"waterway": "river"},
            {"natural": "water", "water": "lake"},
            {"natural": "water", "water": "reservoir"},
            {"natural": "coastline"},
            {"waterway": "canal"},
        ]:
            self.assertFalse(is_river_surface(tags))

    def test_source_polygon_and_missing_depth_are_preserved(self):
        polygon = Polygon([(27, 64), (27.01, 64), (27.01, 64.01), (27, 64)])
        item = record("r123", {"waterway": "riverbank", "name": "Kajaaninjoki"}, polygon, "FI")
        properties = item["properties"]
        self.assertEqual(properties["kind"], "river")
        self.assertEqual(properties["source_id"], "r123")
        self.assertEqual(properties["name"], "Kajaaninjoki")
        self.assertIsNone(properties["depth_avg_m"])
        self.assertIsNone(properties["volume_m3"])
        self.assertGreater(properties["area_m2"], 0)
        self.assertEqual(item["geometry"]["type"], "Polygon")
        self.assertEqual(item["geometry"]["coordinates"][0], tuple(polygon.exterior.coords))

    def test_no_name_is_invented_and_lines_are_not_buffered(self):
        tags = {"waterway": "riverbank"}
        self.assertIsNone(record("w1", tags, LineString([(27, 64), (28, 65)]), "FI"))
        polygon = Polygon([(27, 64), (27.01, 64), (27.01, 64.01), (27, 64)])
        self.assertIsNone(record("w2", tags, polygon, "FI")["properties"]["name"])

    def test_original_axes_keep_relation_identity_without_invented_area(self):
        xml = """<osm version="0.6">
        <node id="1" lat="64" lon="27"/>
        <node id="2" lat="64" lon="27.01"/>
        <node id="3" lat="64" lon="27.02"/>
        <way id="11"><nd ref="1"/><nd ref="2"/><tag k="waterway" v="river"/></way>
        <way id="12"><nd ref="2"/><nd ref="3"/><tag k="waterway" v="river"/></way>
        <relation id="10"><member type="way" ref="11" role="main_stream"/>
        <member type="way" ref="12" role="main_stream"/>
        <tag k="type" v="waterway"/><tag k="waterway" v="river"/>
        <tag k="name" v="Test river"/></relation></osm>"""
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "source.osm"
            source.write_text(xml)
            output = Path(directory) / "river.ndjson.gz"
            manifest = export(source, output, "FI", sha256_file(source))
            self.assertEqual(manifest["centre_line_sections"], 2)
            self.assertEqual(manifest["surface_sections"], 0)
            with gzip.open(output, "rt") as stream:
                features = [json.loads(line) for line in stream]
            for feature in features:
                self.assertEqual(feature["geometry"]["type"], "LineString")
                self.assertEqual(feature["properties"]["river_group"], "r10")
                self.assertEqual(feature["properties"]["name"], "Test river")
                self.assertIsNone(feature["properties"]["area_m2"])
            self.assertEqual(features[0]["geometry"]["coordinates"], [[27.0, 64.0], [27.01, 64.0]])

    def test_pinned_extract_exports_real_areas_and_manifest(self):
        xml = """<osm version="0.6">
        <node id="1" lat="64" lon="27"/>
        <node id="2" lat="64" lon="27.01"/>
        <node id="3" lat="64.01" lon="27.01"/>
        <node id="4" lat="64.01" lon="27"/>
        <way id="123"><nd ref="1"/><nd ref="2"/><nd ref="3"/><nd ref="4"/><nd ref="1"/>
        <tag k="natural" v="water"/><tag k="water" v="river"/><tag k="name" v="Test river"/>
        </way></osm>"""
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "source.osm"
            source.write_text(xml)
            output = Path(directory) / "river.ndjson.gz"
            with self.assertRaises(ValueError):
                export(source, output, "FI", "0" * 64)
            self.assertFalse(output.exists())
            manifest = export(source, output, "FI", sha256_file(source))
            self.assertEqual(manifest["imported"], 1)
            self.assertEqual(manifest["named"], 1)
            self.assertEqual(manifest["licence"], "ODbL 1.0")
            with gzip.open(output, "rt") as stream:
                feature = json.loads(stream.readline())
            self.assertEqual(feature["properties"]["source_id"], "w123")
            self.assertEqual(feature["geometry"]["type"], "MultiPolygon")


class LocalizedRiverNamesTest(unittest.TestCase):
    def test_direct_source_aliases_keep_record_and_rights(self):
        from shapely.geometry import LineString
        from tools.geodata.osm_rivers import centre_line_record

        item = centre_line_record(
            "w100",
            "Original river",
            LineString([(24, 60), (24.01, 60.01)]),
            "FI",
            names={"ru": "Исходное имя реки"},
        )
        self.assertEqual(item["properties"]["source_id"], "w100")
        self.assertEqual(item["properties"]["names"], {"ru": "Исходное имя реки"})
        self.assertEqual(item["properties"]["name_provenance"]["licence"], "ODbL 1.0")
