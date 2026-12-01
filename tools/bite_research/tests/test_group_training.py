"""Protect response provenance and cluster isolation in the group training bridge."""

import unittest

import numpy as np
from tools.bite_research.discovery.group_training import (
    convert,
    frame_for,
    paired_cluster_interval,
    temporal_split,
)
from tools.bite_research.discovery.neural import NeuralAdditive


class GroupTrainingTest(unittest.TestCase):
    def setUp(self):
        self.profiles = {"Test fish": {"status": "reviewed_typical_profile", "group": "piscivores"}}
        self.row = {
            "rate_ready": True,
            "kind": "angling_session",
            "local_date": "2020-01-01",
            "effort": 2,
            "effort_unit": "respondent_hours_at_intercept",
            "flags": [],
            "context": {"party_cluster_hash": "shared"},
            "source_id": "noaa_mrip2020",
            "unit_key": "interview",
            "target_taxa": ["Test fish"],
            "waterbody_key": "unresolved:x",
            "outcomes": {"code": {"count": 99, "source_unadjusted_count": 3}},
        }

    def test_uses_unadjusted_exact_target_only(self):
        rows, reason = convert(self.row, self.profiles, {"code": "Test fish"})
        self.assertEqual(reason, "eligible")
        self.assertEqual(rows[0]["count"], 3)
        self.assertEqual(rows[0]["group"], "piscivores")
        self.assertEqual(rows[0]["cluster"], "noaa_mrip:shared")

    def test_absent_target_is_not_zero(self):
        self.row["outcomes"] = {"incidental": {"source_unadjusted_count": 3}}
        self.assertEqual(convert(self.row, self.profiles, {})[0], [])
        self.row["context"]["explicit_unspecified_zero_record"] = True
        self.assertEqual(convert(self.row, self.profiles, {})[0], [])
        self.row["context"]["individual_unadjusted_total"] = 0
        self.assertEqual(convert(self.row, self.profiles, {})[0][0]["count"], 0)

    def test_catches_never_create_target(self):
        self.row["target_taxa"] = []
        self.assertEqual(convert(self.row, self.profiles, {"code": "Test fish"})[0], [])

    def test_adjusted_only_count_is_not_used(self):
        del self.row["outcomes"]["code"]["source_unadjusted_count"]
        self.assertEqual(convert(self.row, self.profiles, {"code": "Test fish"})[0], [])

    def test_missing_party_and_bad_exposure_rejected(self):
        self.row["context"] = {}
        self.assertEqual(convert(self.row, self.profiles, {})[1], "party_identity_missing")
        self.row["effort"] = float("nan")
        self.assertEqual(convert(self.row, self.profiles, {})[1], "invalid_effort")

    def test_reviewed_override_without_global_species_profile(self):
        self.row.update(
            source_id="casting_staff_reports",
            target_group_override="herbivores",
            effort_unit="source_reported_outing_window_seconds",
        )
        self.row["outcomes"] = {"reported_outing_quantity": {"count": 7}}
        rows, reason = convert(self.row, {}, {})
        self.assertEqual(reason, "eligible")
        self.assertEqual(rows[0]["count"], 7)
        self.assertEqual(rows[0]["group"], "herbivores")

    def test_mass_event_is_not_poisson_count(self):
        self.row["kind"] = "competition_team"
        self.row["outcomes"] = {"eligible_competition_weight": {"mass_kg": 12}}
        self.assertEqual(convert(self.row, self.profiles, {})[1], "not_count_session")

    def test_cluster_interval_identical_predictions(self):
        y = np.array([0.0, 2.0, 1.0, 4.0])
        prediction = np.array([1.0, 1.0, 1.0, 1.0])
        result = paired_cluster_interval(
            y, prediction, prediction, np.array(["a", "a", "b", "c"]), 17
        )
        self.assertEqual(result["clusters"], 3)
        self.assertEqual(result["relative_gain_ci95"], [0.0, 0.0])

    def test_outer_and_inner_clusters_do_not_overlap(self):
        rows = []
        for i in range(60):
            rows.append(
                {
                    "cluster": str(i // 2),
                    "date": f"2020-01-{i // 2 + 1:02}",
                    "count": i % 3,
                    "effort": 1,
                    "species": "piscivores/Test fish",
                }
            )
        rows[0]["cluster"] = rows[-1]["cluster"]
        train, test, _ = temporal_split(rows)
        self.assertLess(max(rows[i]["date"] for i in train), min(rows[i]["date"] for i in test))
        self.assertFalse({rows[i]["cluster"] for i in train} & {rows[i]["cluster"] for i in test})
        frame = frame_for(rows, "unit")
        model = NeuralAdditive([], {"seed": 1}, random_effects=())
        left, right = model._split(frame)
        self.assertFalse(
            set(frame.groups["waterbody"][left]) & set(frame.groups["waterbody"][right])
        )


if __name__ == "__main__":
    unittest.main()
