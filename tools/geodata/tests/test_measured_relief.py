import hashlib
import json
import tempfile
import unittest
from collections import Counter
from contextlib import contextmanager
from pathlib import Path
from unittest.mock import patch

import numpy as np
from rasterio.io import MemoryFile
from rasterio.transform import from_origin
from rasterio.warp import transform
from tools.geodata.measured_relief import extract, main

CRS = "EPSG:3857"


def geometry(kind, x, y):
    lon, lat = transform(CRS, "EPSG:4326", x, y)
    coords = list(zip(lon, lat, strict=True))
    return {"type": kind, "coordinates": [coords] if kind == "Polygon" else coords}


def transect(name, y):
    return {"id": name, "geometry": geometry("LineString", [0.5, 23.5], [y, y])}


@contextmanager
def raster(values):
    with (
        MemoryFile() as mem,
        mem.open(
            driver="GTiff",
            count=1,
            dtype="float64",
            crs=CRS,
            transform=from_origin(0, 24, 1, 1),
            width=values.shape[1],
            height=values.shape[0],
            nodata=-9999,
        ) as dataset,
    ):
        dataset.write(values.astype(float), 1)
        yield dataset


class MeasuredReliefTest(unittest.TestCase):
    def setUp(self):
        self.water = geometry("Polygon", [2.2, 21.8, 21.8, 2.2, 2.2], [2, 2, 22, 22, 2])
        self.transects = [transect("first", 6.5), transect("second", 16.5)]
        self.values = np.tile(np.abs(np.arange(24) - 12), (24, 1))

    def features(self, dataset, max_gap=20):
        return extract(
            [dataset],
            CRS,
            self.transects,
            spacing_m=1,
            error_bound_m=0.1,
            half_window=1,
            river_water=self.water,
            max_section_gap_m=max_gap,
        )["features"]

    def test_survey_connects_independent_sections_and_uses_lon_lat_export(self):
        with raster(self.values) as dataset:
            features = self.features(dataset)
        self.assertEqual(
            Counter(f["properties"]["kind"] for f in features),
            {
                "slope_break_candidate": 2,
                "channel_profile_candidate": 2,
                "channel_axis_candidate": 1,
            },
        )
        axis = next(f for f in features if f["properties"]["kind"] == "channel_axis_candidate")
        self.assertEqual(axis["properties"]["transect_ids"], ["first", "second"])
        self.assertEqual(axis["geometry"]["type"], "LineString")
        self.assertLess(axis["geometry"]["coordinates"][0][0], 0.001)

    def test_no_data_between_sections_prevents_axis_but_preserves_profile_evidence(self):
        self.values[12, 10:15] = -9999
        with raster(self.values) as dataset:
            kinds = [f["properties"]["kind"] for f in self.features(dataset)]
        self.assertNotIn("channel_axis_candidate", kinds)
        self.assertEqual(kinds.count("channel_profile_candidate"), 2)

    def test_maximum_station_gap_limits_inferred_connectors(self):
        with raster(self.values) as dataset:
            kinds = [f["properties"]["kind"] for f in self.features(dataset, max_gap=5)]
        self.assertNotIn("channel_axis_candidate", kinds)
        self.assertEqual(kinds.count("channel_profile_candidate"), 2)

    def test_sections_must_start_and_end_outside_water(self):
        self.transects[0]["geometry"] = geometry("LineString", [3, 23], [6, 6])
        with raster(self.values) as dataset, self.assertRaisesRegex(ValueError, "begin and end"):
            self.features(dataset)

    def test_cli_pins_the_measurements_and_preserves_the_last_export_on_checksum_failure(self):
        with tempfile.TemporaryDirectory() as tmp, raster(self.values) as dataset:
            root = Path(tmp)
            survey = root / "survey.tif"
            from rasterio.shutil import copy

            copy(dataset, survey, driver="GTiff")
            manifest_path = root / "manifest.json"
            output = root / "result.json"
            manifest = {
                "source": "synthetic bed profile",
                "source_crs": CRS,
                "inputs": [
                    {"path": survey.name, "sha256": hashlib.sha256(survey.read_bytes()).hexdigest()}
                ],
                "spacing_m": 1,
                "half_window": 1,
                "error_bound_m": 0.1,
                "transects": self.transects,
            }
            manifest_path.write_text(json.dumps(manifest))
            with patch("sys.argv", ["measured_relief", str(manifest_path), str(output)]):
                main()
                current = output.read_bytes()
                self.assertEqual(
                    json.loads(current)["schema_version"], "measured-profile-relief/v1"
                )
                main()
                self.assertEqual(output.read_bytes(), current)
                manifest["inputs"][0]["sha256"] = "0" * 64
                manifest_path.write_text(json.dumps(manifest))
                with self.assertRaisesRegex(ValueError, "checksum mismatch"):
                    main()
                self.assertEqual(output.read_bytes(), current)
