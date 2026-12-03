import unittest

from tools.geodata.osm_source_aliases import record


class SourceAliasesTests(unittest.TestCase):
    def test_uses_only_explicit_own_record_language_tags(self):
        self.assertEqual(
            record(
                "w123",
                {"waterway": "river", "name": "Original", "name:ru": "Река", "name:uk": "Річка"},
            ),
            {"source": "osm-rivers", "osm_id": "w123", "names": {"ru": "Река", "uk": "Річка"}},
        )

    def test_does_not_translate_original_or_export_unrelated_objects(self):
        self.assertIsNone(record("w123", {"waterway": "river", "name": "Original"}))
        self.assertIsNone(record("w123", {"highway": "primary", "name:ru": "Улица"}))
        self.assertIsNotNone(
            record("r123", {"natural": "water", "water": "river", "name:de": "Fluss"})
        )
