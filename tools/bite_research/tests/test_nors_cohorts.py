"""Research cohorts reject incompatible methods, self-comparison and false precision."""

import csv
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.nors_cohorts import (
    compare,
    load_policy,
    prepare_records,
    quantile,
    relative_class,
)

POLICY = Path(__file__).parents[1] / "nors_cohort_policy.json"


def record(lake, value):
    return {
        "waterbody_key": lake,
        "scientific_name": "Perca fluviatilis",
        "region": "South",
        "month": "08",
        "area_source": 20,
        "max_depth_source": 10,
        "value": value,
        "evidence_id": "evidence-" + lake,
    }


class NorsCohortTests(unittest.TestCase):
    def test_self_lake_other_species_region_and_season_are_not_peers(self):
        target = record("target", 10)
        valid = [record(str(i), i + 1) for i in range(20)]
        invalid = [
            target,
            {**record("other-species", 99), "scientific_name": "Esox lucius"},
            {**record("other-region", 99), "region": "North"},
            {**record("other-month", 99), "month": "07"},
        ]
        result = compare(target, valid + invalid, 1.5, load_policy(POLICY))
        self.assertEqual(result["peer_lakes"], 20)
        self.assertNotIn(target["evidence_id"], result["peer_evidence_ids"])
        self.assertEqual(result["relative_catch_class"], 3)

    def test_corrected_metrics_cannot_inflate_uncorrected_peer_group(self):
        target = record("target", 1)
        corrected = [
            {**record(str(i), i + 1), "correction_regime": "source_corrected"} for i in range(20)
        ]
        result = compare(target, corrected, 2, load_policy(POLICY))
        self.assertEqual(result["peer_lakes"], 0)
        self.assertIsNone(result["relative_catch_class"])

    def test_small_samples_and_tied_thresholds_do_not_force_five_levels(self):
        target = record("target", 0)
        small = compare(target, [record(str(i), i) for i in range(19)], 1.5, load_policy(POLICY))
        self.assertIsNone(small["relative_catch_class"])
        tied = compare(target, [record(str(i), 0) for i in range(20)], 1.5, load_policy(POLICY))
        self.assertEqual(tied["cuts"], [0, 0, 0, 0])
        self.assertIsNone(tied["relative_catch_class"])

    def test_duplicate_lake_cannot_inflate_reference_sample(self):
        with self.assertRaisesRegex(ValueError, "unique"):
            compare(
                record("target", 1),
                [record("peer", 1), record("peer", 2)],
                1.5,
                load_policy(POLICY),
            )

    def test_equal_boundary_values_stay_equal_and_classes_are_monotonic(self):
        cuts = [1, 2, 4, 5]
        values = [0, 1, 2, 2, 4, 5, 6]
        self.assertEqual([relative_class(v, cuts) for v in values], [1, 2, 3, 3, 3, 4, 5])
        self.assertEqual(quantile([0, 10], 0.25), 2.5)

    def test_production_scope_cannot_expand_through_policy_edit(self):
        with tempfile.TemporaryDirectory() as directory:
            policy = json.loads(POLICY.read_text())
            policy["species"].append("Esox lucius")
            path = Path(directory) / "policy.json"
            path.write_text(json.dumps(policy))
            with self.assertRaisesRegex(ValueError, "Unreviewed"):
                load_policy(path)

    def test_latest_method_is_never_applied_to_an_older_year(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)

            def write(name, rows):
                with (root / name).open("w", newline="") as stream:
                    writer = csv.DictWriter(stream, fieldnames=list(rows[0]), delimiter=";")
                    writer.writeheader()
                    writer.writerows(rows)

            write(
                "se-nors-sites.csv",
                [
                    {
                        "NationelltÖvervakningsstationsID": "1",
                        "Sjö": "lake",
                        "SenasteFiskeår": "2025",
                        "SenasteMetod": "Stand",
                        "BNätTyp": "Bnord12",
                    }
                ],
            )
            write(
                "se-nors-metadata.csv",
                [
                    {
                        "NationelltÖvervakningsstationsID": "1",
                        "Vatten": "lake",
                        "Typregion": "South",
                        "Area": "20",
                        "Maxz": "10",
                    }
                ],
            )
            base = {
                "art": "Abborre",
                "stationsId": 1,
                "vatten": "lake",
                "npueBo": 10,
                "korrigerat": " ",
            }
            rows = [
                {**base, "datum": "20240801"},
                {**base, "datum": "20250801"},
                {**base, "datum": "20270801"},
            ]
            (root / "se-nors.json").write_text(json.dumps(rows))
            records, report = prepare_records(root, {2: "id"}, load_policy(POLICY))
            self.assertEqual(len(records), 1)
            self.assertEqual(records[0]["observed_date"], "2025-08-01")
            self.assertEqual(report["not_latest_source_survey_year"], 1)
            self.assertEqual(report["outside_reference_period"], 1)
            corrected = [{**base, "datum": "20250801", "korrigerat": "Ja"}]
            (root / "se-nors.json").write_text(json.dumps(corrected))
            policy = load_policy(POLICY)
            excluded, _ = prepare_records(root, {1: "id"}, policy)
            self.assertEqual(excluded, [])
            policy["correction_mode"] = "separate"
            kept, _ = prepare_records(root, {1: "id"}, policy)
            self.assertEqual(kept[0]["correction_regime"], "source_corrected")
            corrected[0]["korrigerat"] = "Unknown"
            (root / "se-nors.json").write_text(json.dumps(corrected))
            rejected, report = prepare_records(root, {1: "id"}, policy)
            self.assertEqual(rejected, [])
            self.assertEqual(report["unknown_correction_code"], 1)
