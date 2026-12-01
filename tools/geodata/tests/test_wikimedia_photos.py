"""Wikimedia photos: only free licences, with the credit their licence asks for."""

import unittest

from tools.geodata import wikimedia_photos as wp


class WikimediaPhotosTest(unittest.TestCase):
    def test_free_licences_are_taken_and_restricted_ones_refused(self):
        for licence in ("CC BY-SA 4.0", "CC BY 2.0", "CC0", "Public domain", "PD-self"):
            self.assertEqual(wp.free_licence({"LicenseShortName": licence}), licence)
        for licence in ("CC BY-NC-SA 2.0", "CC BY-ND 4.0", "GFDL", "Fair use", ""):
            self.assertIsNone(wp.free_licence({"LicenseShortName": licence}), licence)
        self.assertIsNone(
            wp.free_licence({"LicenseShortName": "CC BY 4.0", "Restrictions": "personality"})
        )

    def test_credit_names_the_author_and_needs_one_unless_public_domain(self):
        author, line = wp.credit({"Artist": '<a href="//x">Antti L&auml;</a>'}, "CC BY-SA 3.0")
        self.assertEqual(author, "Antti Lä")
        self.assertEqual(line, "Photo: Antti Lä, CC BY-SA 3.0, via Wikimedia Commons")
        self.assertEqual(wp.credit({}, "CC BY 4.0"), (None, None))
        self.assertEqual(
            wp.credit({}, "CC0")[1], "Photo: unknown author, CC0, via Wikimedia Commons"
        )

    def test_candidate_reads_point_and_file_name(self):
        line = wp.candidate(
            {
                "item": {"value": "http://www.wikidata.org/entity/Q18335903"},
                "label": {"value": "Pitkämö", "xml:lang": "fi"},
                "coord": {"value": "Point(22.403666944 62.575666944)"},
                "image": {
                    "value": "http://commons.wikimedia.org/wiki/Special:FilePath/Lake%20Pitk%C3%A4m%C3%B6_1.jpg"
                },
            }
        )
        self.assertEqual(line["wikidata"], "Q18335903")
        self.assertAlmostEqual(line["latitude"], 62.575666944)
        self.assertAlmostEqual(line["longitude"], 22.403666944)
        self.assertEqual(line["file"], "Lake Pitkämö 1.jpg")
        self.assertIsNone(wp.candidate({"item": {"value": "x/Q1"}, "coord": {"value": "nonsense"}}))

    def test_local_labels_win_over_english(self):
        fi = {"label_lang": "fi"}
        en = {"label_lang": "en"}
        self.assertLess(wp.label_rank(fi), wp.label_rank(en))
        self.assertLess(wp.label_rank(en), wp.label_rank({"label_lang": None}))

    def test_captured_on_takes_the_date_only(self):
        self.assertEqual(wp.captured_on({"DateTimeOriginal": "2012-06-24 18:31:02"}), "2012-06-24")
        self.assertIsNone(wp.captured_on({"DateTimeOriginal": "summer 2012"}))

    def test_crop_keeps_the_card_aspect(self):
        from PIL import Image

        for size in ((4000, 3000), (1000, 2000), (1920, 1080)):
            self.assertEqual(wp.crop_16_9(Image.new("RGB", size)).size, (wp.WIDTH, wp.HEIGHT))


if __name__ == "__main__":
    unittest.main()
