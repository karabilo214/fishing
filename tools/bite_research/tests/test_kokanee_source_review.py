"""Synthetic target identity guards need no private research fixtures."""

import unittest

from tools.bite_research.kokanee_source_review import audit_cached


class KokaneeReviewTest(unittest.TestCase):
    def row(self, key="a", target="Kokanee", count=0):
        return {
            "source_id": "fixture",
            "unit_key": key,
            "rate_ready": True,
            "local_date": "2020-06-01",
            "outcomes": {"source-assemblage:all_reported_fish": {"count": count}},
            "context": {"source_target_species": target, "gear_records": []},
        }

    def test_generic_trout_and_catch_do_not_establish_target(self):
        row = self.row(target="Trout")
        row["outcomes"]["source-label:Kokanee"] = {"count": 5}
        audit = audit_cached([row])
        self.assertEqual(0, audit["explicit_kokanee_target_interviews"])
        self.assertEqual(1, audit["kokanee_catch_detail_interviews_without_explicit_target"])
        for target in ["Salmon", "Sockeye", "Oncorhynchus nerka", "Any species", None]:
            self.assertEqual(
                0, audit_cached([self.row(target=target)])["explicit_kokanee_target_interviews"]
            )

    def test_party_zero_preserved_and_fish_not_multiplied(self):
        row = self.row(count=0)
        row["context"]["source_angler_count"] = 4
        audit = audit_cached([row])
        self.assertEqual(1, audit["unique_explicit_kokanee_party_interview_keys"])
        self.assertEqual(1, audit["targeted_complete_view_whole_party_zero_interviews"])
        self.assertEqual(0, audit["quota_added"])

    def test_unknown_total_not_zero_and_incomplete_retained(self):
        a = self.row(count=None)
        b = self.row("b", count=0)
        b["rate_ready"] = False
        audit = audit_cached([a, b])
        self.assertEqual(2, audit["explicit_kokanee_target_interviews"])
        self.assertEqual(0, audit["targeted_complete_view_whole_party_zero_interviews"])

    def test_method_missing_not_recovered_from_bait(self):
        row = self.row()
        row["context"]["gear_records"] = [{"angling_gear": "Bait"}]
        audit = audit_cached([row])
        self.assertEqual({"not_reported": 1}, audit["selected_method_detail_rows"])
        self.assertEqual({"Bait": 1}, audit["selected_gear_detail_rows"])

    def test_duplicate_interview_fails(self):
        with self.assertRaises(ValueError):
            audit_cached([self.row(), self.row()])


if __name__ == "__main__":
    unittest.main()
