"""ArcGIS snapshot completeness protects against silently missing depth surveys."""

import unittest

from tools.geodata.nve_bathymetry import validate_batch


class NveBatchTest(unittest.TestCase):
    def feature(self, identifier, geometry=None):
        return {
            "properties": {"objectid": identifier},
            "geometry": geometry or {"type": "Point", "coordinates": [10, 60]},
        }

    def test_accepts_unordered_complete_batch(self):
        features = [self.feature(2), self.feature(1)]
        self.assertEqual(validate_batch({"features": features}, [1, 2], "objectid"), features)

    def test_rejects_missing_extra_and_duplicate_objects(self):
        for identifiers in ([1], [1, 3], [1, 1, 2]):
            with self.subTest(identifiers=identifiers), self.assertRaises(ValueError):
                validate_batch(
                    {"features": [self.feature(i) for i in identifiers]}, [1, 2], "objectid"
                )

    def test_rejects_transfer_limit_even_with_expected_ids(self):
        with self.assertRaises(ValueError):
            validate_batch(
                {"features": [self.feature(1)], "exceededTransferLimit": True}, [1], "objectid"
            )

    def test_rejects_missing_geometry(self):
        feature = self.feature(1)
        feature["geometry"] = None
        with self.assertRaises(ValueError):
            validate_batch({"features": [feature]}, [1], "objectid")
