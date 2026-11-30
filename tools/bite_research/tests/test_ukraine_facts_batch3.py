"""Reviewed actors, evidence and partial outcomes remain separate."""

import hashlib
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.corpus_merge import unit
from tools.bite_research.eurasia_new_sessions import posts
from tools.bite_research.ukraine_facts_batch3 import load_batch, prepare_annotation


def fixture(**changes):
    text = "Caught 2 fish. PRIVATE"
    document = (
        '<div class="post"><div class="posttop"><div class="username">PRIVATE</div>'
        '<div class="date">03.04.2017, 18:00</div></div>'
        f'<div class="posttext">{text}</div></div><hr />'
    )
    data = document.encode("cp1251")
    asset = dict(
        path="test.html",
        url="https://example.org/archive",
        bytes=len(data),
        sha256=hashlib.sha256(data).hexdigest(),
        role="forum_archive",
    )
    annotation = dict(
        asset_path="test.html",
        post_ordinal=0,
        source_body_sha256=next(posts(document))["source_body_sha256"],
        review_id="synthetic",
        date_basis="fishing_date_not_explicit",
        catch_scope="author",
        reported_total_count=None,
        evidence_locators=[dict(start=7, end=8, sha256=hashlib.sha256(b"2").hexdigest())],
        **changes,
    )
    return asset, document, annotation


class Batch3Tests(unittest.TestCase):
    def row(self, **changes):
        return prepare_annotation(*fixture(**changes), unit)

    def test_geography_is_from_report_not_forum(self):
        row = self.row(country="CA")
        self.assertEqual(row["region"], "North America")
        self.assertEqual(row["context"]["source_forum_country"], "UA")
        self.assertEqual(self.row()["region"], "Unresolved")

    def test_gifts_are_not_own_catches(self):
        row = self.row(
            received_fish_not_caught_by_party=[dict(source_taxon="burbot", reported_count=8)]
        )
        self.assertEqual(row["outcomes"]["reported_catches"]["entries"], [])
        self.assertEqual(
            row["context"]["received_fish_not_caught_by_party"][0]["reported_count"], 8
        )
        self.assertFalse(row["rate_ready"])
        self.assertNotIn("PRIVATE", str(row))

    def test_partial_zero_and_activation_are_not_whole_zero(self):
        row = self.row(
            partial_stage_count=0,
            partial_stage_scope="first_hour",
            reported_gear_activation_count=0,
        )
        self.assertIsNone(row["outcomes"]["reported_catches"]["reported_total_count"])
        self.assertEqual(row["outcomes"]["reported_partial_stage_count"], 0)

    def test_future_target_layer_and_unresolved_mass_stay_separate(self):
        row = self.row(
            planned_target_labels=["zander"],
            reported_fish_layer_below_ice_m=[2, 2.5],
            unresolved_mass_numbers=[1.3, 0.6],
            reported_rod_count=2,
        )
        self.assertEqual(row["context"]["source_primary_target_labels"], [])
        self.assertNotIn("reported_fishing_depth_m", row["context"])
        self.assertNotIn("reported_party_size", row["context"])
        self.assertNotIn("reported_mass_kg", row["outcomes"])

    def test_evidence_is_mandatory_and_hash_checked(self):
        for evidence in ([], [dict(start=7, end=8, sha256="0" * 64)]):
            a, d, n = fixture()
            n["evidence_locators"] = evidence
            with self.assertRaises(ValueError):
                prepare_annotation(a, d, n, unit)

    def test_frozen_selection_and_previous_overlap_fail(self):
        a, d, n = fixture()
        with tempfile.TemporaryDirectory() as tmp:
            Path(tmp, "test.html").write_bytes(d.encode("cp1251"))
            selected = dict(
                source_asset_sha256=a["sha256"],
                post_ordinal=0,
                source_body_sha256=n["source_body_sha256"],
            )
            cat = dict(assets=[a], reviewed_reports=[n], selection=dict(selected=[selected]))
            base = dict(assets=[a], reviewed_reports=[])
            rows, _, assets = load_batch(
                tmp, unit, catalogue=cat, base=base, previous=dict(reviewed_reports=[])
            )
            self.assertEqual(len(rows), 1)
            self.assertEqual(assets, [])
            with self.assertRaises(ValueError):
                load_batch(tmp, unit, catalogue=cat, base=base, previous=dict(reviewed_reports=[n]))
            selected["source_body_sha256"] = "0" * 64
            with self.assertRaises(ValueError):
                load_batch(tmp, unit, catalogue=cat, base=base, previous=dict(reviewed_reports=[]))


if __name__ == "__main__":
    unittest.main()
