"""Satellite views: framing, outline drawing and the licence credit."""

import unittest

from tools.geodata import sentinel_previews as sp


class SentinelPreviewsTest(unittest.TestCase):
    def test_frame_keeps_the_picture_aspect_and_a_minimum_ground_size(self):
        x0, y0, x1, y1 = sp.frame((25.0, 62.0, 25.001, 62.0005))
        self.assertAlmostEqual((x1 - x0) / (y1 - y0), sp.WIDTH / sp.HEIGHT, places=6)
        # At least 1.5 km of ground across the short side.
        short = sp.ground_width((x0, y0, x0 + (y1 - y0), y1))
        self.assertAlmostEqual(short / sp.MIN_FRAME_M, 1.0, places=2)

    def test_frame_pads_a_large_lake_and_centres_it(self):
        x0, y0, x1, y1 = sp.frame((27.0, 64.0, 28.0, 64.4))
        lx0, ly0 = sp.mercator(27.0, 64.0)
        lx1, ly1 = sp.mercator(28.0, 64.4)
        self.assertTrue(x0 < lx0 and x1 > lx1 and y0 < ly0 and y1 > ly1)
        self.assertAlmostEqual((x0 + x1) / 2, (lx0 + lx1) / 2, places=3)

    def test_lonlat_bounds_round_trips_mercator(self):
        bounds = (*sp.mercator(24.5, 60.1), *sp.mercator(25.5, 60.6))
        for got, want in zip(sp.lonlat_bounds(bounds), [24.5, 60.1, 25.5, 60.6], strict=True):
            self.assertAlmostEqual(got, want, places=9)

    def test_outline_is_drawn_inside_the_picture(self):
        lake = (25.0, 62.0, 25.1, 62.05)
        outline = {
            "type": "MultiPolygon",
            "coordinates": [
                [[[25.0, 62.0], [25.1, 62.0], [25.1, 62.05], [25.0, 62.05], [25.0, 62.0]]]
            ],
        }
        rings = sp.outline_pixels(outline, sp.frame(lake))
        self.assertEqual(len(rings), 1)
        xs = [p[0] for p in rings[0]]
        ys = [p[1] for p in rings[0]]
        self.assertTrue(0 < min(xs) < max(xs) < sp.WIDTH)
        self.assertTrue(0 < min(ys) < max(ys) < sp.HEIGHT)
        self.assertEqual(sp.outline_pixels(None, sp.frame(lake)), [])

    def test_huge_frames_are_left_to_photos(self):
        saimaa = (27.0, 60.9, 30.0, 62.6)
        self.assertGreater(sp.ground_width(sp.frame(saimaa)), sp.MAX_FRAME_M)
        self.assertIsNone(sp.compose(client=None, bbox=saimaa))

    def test_scene_budget_grows_with_the_tiles_a_frame_spans(self):
        small = sp.frame((25.0, 62.0, 25.1, 62.05))
        wide = sp.frame((25.0, 62.0, 26.6, 62.8))
        self.assertEqual(sp.scene_budget(small), sp.MAX_SCENES * 2)
        self.assertGreaterEqual(sp.scene_budget(wide), sp.scene_budget(small))

    def test_bad_fraction_counts_clouds_shadows_and_snow_among_valid_pixels(self):
        import numpy as np

        scl = np.array([[4, 8, 9], [3, 6, 11]])
        valid = np.array([[True, True, True], [True, True, False]])
        self.assertAlmostEqual(sp.bad_fraction(scl, valid), 3 / 5)
        self.assertEqual(sp.bad_fraction(scl, np.zeros_like(valid)), 1.0)

    def test_manifest_line_carries_the_credit_the_licence_asks_for(self):
        line = sp.manifest_line("w1", "w1.webp", "2025-07-17", ["2024", "2025"])
        self.assertEqual(line["attribution"], "Contains modified Copernicus Sentinel data 2025")
        self.assertEqual(line["kind"], "satellite")
        self.assertEqual(line["licence"], sp.LICENCE)
        self.assertEqual((line["width"], line["height"]), (sp.WIDTH, sp.HEIGHT))


if __name__ == "__main__":
    unittest.main()
