"""Display names use the requested script rather than transliteration."""

import unittest

from tools.bite_research.fish_display_names import candidate


class DisplayNameTests(unittest.TestCase):
    def test_cyrillic_entities_are_decoded(self):
        value = candidate(
            {"Language": "Russian", "UnicodeText": "&#1059;&#1075;&#1086;&#1088;&#1100;"}
        )
        self.assertEqual(value[:2], ("ru", "Угорь"))

    def test_transliteration_and_mixed_script_are_not_russian_or_ukrainian(self):
        for language, name in [("Russian", "ugor'"), ("Ukrainian", "bугор")]:
            self.assertIsNone(candidate({"Language": language, "ComName": name}))

    def test_stage_names_and_misspellings_are_not_species_labels(self):
        for extra in [{"Size": "juveniles"}, {"Misspelling": 1}, {"TradeName": 1}]:
            self.assertIsNone(candidate({"Language": "Russian", "ComName": "Угорь", **extra}))

    def test_rank_one_is_preferred_to_a_regional_synonym(self):
        a = candidate({"Language": "Russian", "ComName": "Угорь", "Rank": 1})
        b = candidate({"Language": "Russian", "ComName": "Угорь речной", "Rank": 3})
        self.assertLess(a[2], b[2])

    def test_released_podkamenshchik_uses_general_name_with_source_identity(self):
        import json
        from pathlib import Path

        data = json.loads(Path("mobile/assets/models/fish_names.json").read_text())
        self.assertEqual(data["names"]["Cottus gobio"]["ru"], "Обыкновенный подкаменщик")
        self.assertEqual(data["provenance"]["Cottus gobio"]["ru"]["common_name_id"], 140771)

    def test_known_transliterated_source_label_gets_reviewed_cyrillic_rendering(self):
        value = candidate(
            {"Language": "Russian", "ComName": "Obyknovennaya bystryanka", "autoctr": 53303}
        )
        self.assertEqual(value[:2], ("ru", "Обыкновенная быстрянка"))
