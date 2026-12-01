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
