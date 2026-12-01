"""Independent lake/time holdouts, absolute errors and missing-factor backprop safety."""

import copy
import io
import json
import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import numpy as np
from tools.bite_research.discovery.neural import _Network
from tools.bite_research.discovery.validation_data import (
    factors,
    load,
    partial_response,
    responses,
    verify_inventory,
    waterbody,
)
from tools.bite_research.discovery.validation_model import (
    Encoder,
    MaskedCountModel,
    group_mean_predict,
)
from tools.bite_research.discovery.validation_report import public_review, render
from tools.bite_research.discovery.validation_run import (
    aggregate,
    inner_split,
    metrics,
    outer_folds,
    paired_absolute_interval,
)


def row(i=0, **extra):
    return {
        "id": str(i),
        "cluster": str(i // 2),
        "source": "test",
        "cohort": "test/hours",
        "group": "piscivores",
        "species": "piscivores/Test fish",
        "date": f"2020-01-{i % 28 + 1:02}",
        "verified_waterbody": f"lake{i % 4}",
        "count": i % 3,
        "effort": 2,
        "features": {"water_temperature": 280.0 + i},
        **extra,
    }


class AbsoluteMetricsTests(unittest.TestCase):
    def test_absolute_error_and_zero_rows(self):
        value = metrics(np.array([0.0, 2.0, 4.0]), np.array([1.0, 1.0, 6.0]))
        self.assertAlmostEqual(value["mae_fish"], 4 / 3)
        self.assertAlmostEqual(value["rmse_fish"], np.sqrt(2))
        self.assertEqual(value["within_one_fish_fraction"], 2 / 3)
        self.assertEqual(value["actual_zero_mean_prediction_fish"], 1)
        self.assertEqual(value["rounded_zero_recall"], 0)

    def test_absent_zero_rows_remain_unknown(self):
        value = metrics([1.0, 2.0], [1.0, 2.0])
        self.assertIsNone(value["rounded_zero_recall"])
        self.assertIsNone(value["actual_zero_mean_prediction_fish"])

    def test_mean_rate_uses_only_training_counts(self):
        train, test = [row(0, count=4), row(1, count=8)], [row(2, effort=1)]
        mu, _ = group_mean_predict(train, test)
        test[0]["count"] = 10000
        repeat, _ = group_mean_predict(train, test)
        np.testing.assert_array_equal(mu, repeat)
        self.assertEqual(mu[0], 3)

    def test_pooled_tests_reject_repeated_responses(self):
        p = {
            "group": "piscivores",
            "response_hash": "same",
            "cluster_hash": "x",
            "waterbody_hash": "l",
            "actual_count": 2,
            "mean_rate_prediction": 1,
            "full_prediction": 2,
        }
        with self.assertRaisesRegex(ValueError, "Repeated response"):
            aggregate([p, p])


class IndependentSplitTests(unittest.TestCase):
    def test_whole_lakes_and_clusters_are_excluded(self):
        rows = [row(i, cluster=f"session{i}") for i in range(40)]
        rows[0]["cluster"] = rows[1]["cluster"]
        folds, reason = outer_folds(rows, "unseen_waterbody")
        self.assertIsNone(reason)
        self.assertEqual(len(folds), 4)
        for _, train, test in folds:
            self.assertFalse(
                {rows[i]["verified_waterbody"] for i in train}
                & {rows[i]["verified_waterbody"] for i in test}
            )
            self.assertFalse(
                {rows[i]["cluster"] for i in train} & {rows[i]["cluster"] for i in test}
            )

    def test_unknown_lakes_never_enter_lake_training_or_test(self):
        rows = [row(i, verified_waterbody=None) for i in range(40)]
        self.assertEqual(outer_folds(rows, "unseen_waterbody")[0], [])

    def test_future_dates_never_reach_training(self):
        rows = [row(i) for i in range(28)]
        folds, _ = outer_folds(rows, "future_time")
        for _, train, test in folds:
            self.assertLess(max(rows[i]["date"] for i in train), min(rows[i]["date"] for i in test))
            self.assertFalse(
                {rows[i]["cluster"] for i in train} & {rows[i]["cluster"] for i in test}
            )

    def test_inner_lakes_also_disjoint(self):
        rows = [row(i, cluster=str(i)) for i in range(28)]
        train, val, scheme = inner_split(rows, "unseen_waterbody")
        self.assertEqual(scheme, "waterbody")
        self.assertFalse(
            {rows[i]["verified_waterbody"] for i in train}
            & {rows[i]["verified_waterbody"] for i in val}
        )


class MissingComponentTests(unittest.TestCase):
    def test_encoder_does_not_fit_test_ranges_or_invent_measurements(self):
        train = [row(i) for i in range(8)]
        encoder = Encoder(train)
        x, mask, _ = encoder.encode([row(10, features={})])
        self.assertEqual(mask.sum(), 0)
        self.assertEqual(x.sum(), 0)
        self.assertEqual(encoder.stats["piscivores/water_temperature"][3], 287)
        self.assertEqual(
            encoder.diagnostics([row(1000)])["rows_outside_numeric_training_domain"], 1
        )

    def test_masked_gradients_match_finite_differences(self):
        rng = np.random.default_rng(77)
        net = _Network(2, 3, {"species": 2}, rng, 0.0)
        x, e, y = (
            rng.normal(size=(6, 2, 2)),
            {"species": np.eye(2)[[0, 1, 0, 1, 0, 1]]},
            np.array([0.0, 1.0, 2.0, 1.0, 0.0, 3.0]),
        )
        mask = np.array([[1.0, 0.0], [0.0, 1.0], [0.0, 0.0], [1.0, 1.0], [1.0, 0.0], [0.0, 1.0]])
        eta, _, cache = net.forward(x, e, np.zeros(6), mask)
        gradients = net.gradients(y, eta, cache, 0.01, 0.02)
        eps = 1e-6
        for key in net.p:
            for index in np.ndindex(net.p[key].shape):
                old = net.p[key][index]
                net.p[key][index] = old + eps
                a = net.penalised_loss(y, net.forward(x, e, np.zeros(6), mask)[0], 0.01, 0.02)
                net.p[key][index] = old - eps
                b = net.penalised_loss(y, net.forward(x, e, np.zeros(6), mask)[0], 0.01, 0.02)
                net.p[key][index] = old
                self.assertAlmostEqual(gradients[key][index], (a - b) / (2 * eps), places=6)

    def test_entirely_missing_component_cannot_change_prediction(self):
        net = _Network(1, 3, {}, np.random.default_rng(1), 0.5)
        net.p["b3"][:] = 100
        eta, _, _ = net.forward(np.zeros((2, 1, 2)), {}, np.zeros(2), np.zeros((2, 1)))
        np.testing.assert_array_equal(eta, [0.5, 0.5])

    def test_reproducible_refit_and_no_outcome_access_in_prediction(self):
        policy = {
            "seed": 7,
            "neural": {
                "hidden": 3,
                "seeds": 2,
                "max_epochs": 8,
                "patience": 3,
                "weight_decay": 0.001,
                "embedding_decay": 0.01,
                "learning_rate": 0.01,
            },
        }
        train, val, test = [row(i) for i in range(10)], [row(i) for i in range(10, 15)], [row(17)]
        first = MaskedCountModel(policy).fit(train, val).refit(train + val)
        second = MaskedCountModel(policy).fit(train, val).refit(train + val)
        np.testing.assert_array_equal(first.predict(test), second.predict(test))
        before = first.predict(test)
        test[0]["count"] = 100000
        np.testing.assert_array_equal(before, first.predict(test))


class ArtifactAndAuditTests(unittest.TestCase):
    def test_readonly_load_matches_inventory(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            pool = root / "pooled-corpus"
            pool.mkdir()
            path = pool / "corpus.sqlite"
            with sqlite3.connect(path) as db:
                db.execute("CREATE TABLE metadata (key TEXT, payload TEXT)")
                db.execute("INSERT INTO metadata VALUES ('inventory', '[]')")
                db.execute("CREATE TABLE units (source_id TEXT, unit_key TEXT, payload TEXT)")
                raw = {
                    "source_id": "test",
                    "unit_key": "1",
                    "kind": "presence",
                    "rate_ready": False,
                    "context": {},
                    "flags": [],
                }
                db.execute("INSERT INTO units VALUES ('test', '1', ?)", (json.dumps(raw),))
            (pool / "audit.json").write_text(json.dumps({"units_by_kind": {"presence": 1}}))
            before = path.read_bytes()
            with patch(
                "tools.bite_research.discovery.validation_data.datasets.load_catalogue",
                return_value=({}, []),
            ):
                cohorts, audit = load(root)
            self.assertEqual(cohorts, {})
            self.assertEqual(audit["scanned_units"], 1)
            self.assertTrue(audit["inventory_counts_agree"])
            self.assertEqual(path.read_bytes(), before)

    def test_inventory_tampering_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            p = Path(folder) / "asset"
            p.write_text("data")
            with self.assertRaisesRegex(ValueError, "SHA differs"):
                verify_inventory(
                    folder, [{"root": ".", "path": "asset", "bytes": 4, "sha256": "wrong"}]
                )

    def test_pair_bootstrap_absolute_error_units(self):
        rows = [
            {
                "cluster_hash": str(i),
                "actual_count": 2,
                "mean_rate_prediction": 4,
                "full_prediction": 3,
            }
            for i in range(3)
        ]
        result = paired_absolute_interval(rows, 100, 7)
        self.assertEqual(result["ci95_fish"], [-1.0, -1.0])

    def test_lake_uncertainty_resamples_lakes_instead_of_species_rows(self):
        rows = [
            {
                "group": "piscivores",
                "response_hash": str(i),
                "cluster_hash": str(i),
                "waterbody_hash": str(i % 2),
                "actual_count": 2,
                "mean_rate_prediction": 4,
                "full_prediction": 3,
            }
            for i in range(10)
        ]
        result = aggregate(rows, 100, 7, "unseen_waterbody")["piscivores"]
        self.assertEqual(result["paired_absolute_error"]["clusters"], 2)
        self.assertEqual(result["paired_absolute_error"]["resampling_unit"], "waterbody")

    def test_unseen_waterbody_has_no_fitted_random_effect(self):
        encoder = Encoder([row(i) for i in range(8)])
        _, _, embeddings = encoder.encode([row(10, verified_waterbody="new_lake")])
        self.assertEqual(embeddings["waterbody_effect"].sum(), 0)

    def test_saved_weights_predict_without_test_outcomes(self):
        policy = {
            "seed": 7,
            "neural": {
                "hidden": 3,
                "seeds": 1,
                "max_epochs": 5,
                "patience": 2,
                "weight_decay": 0.001,
                "embedding_decay": 0.01,
                "learning_rate": 0.01,
            },
        }
        train, val, test = [row(i) for i in range(10)], [row(i) for i in range(10, 15)], [row(18)]
        model = MaskedCountModel(policy).fit(train, val).refit(train + val)
        expected = model.predict(test)
        buffer = io.BytesIO()
        np.savez_compressed(
            buffer,
            **{
                f"seed{i}/{key}": value
                for i, net in enumerate(model.members)
                for key, value in net.p.items()
            },
        )
        buffer.seek(0)
        with np.load(buffer, allow_pickle=False) as archive:
            restored = MaskedCountModel.restore(model.describe(), archive)
        del test[0]["count"]
        np.testing.assert_array_equal(restored.predict(test), expected)


class ReportTests(unittest.TestCase):
    def test_public_review_omits_angler_encoder_labels(self):
        original = {
            "runs": [
                {
                    "folds": [
                        {
                            "model": {
                                "categorical_levels": {"angler_effect": ["private_subject_label"]}
                            }
                        }
                    ]
                }
            ]
        }
        result = public_review(original)
        self.assertNotIn("private_subject_label", json.dumps(result))
        self.assertEqual(
            result["runs"][0]["folds"][0]["model"]["categorical_level_counts"]["angler_effect"], 1
        )
        self.assertIn("categorical_levels", original["runs"][0]["folds"][0]["model"])

    def test_report_escapes_source_labels(self):
        report = {
            "audit": {
                "source_assets": {
                    "verified_inventory_entries": 0,
                    "checksum_mismatches": 0,
                    "repeated_content_inventory_entries": 0,
                },
                "scanned_units": 1,
                "duplicate_source_species_responses": 0,
                "original_source_clock_joins": 0,
                "response_rows_by_group": {},
                "coverage": {
                    "<script>alert(1)</script>": {
                        "response_rows": 0,
                        "verified_waterbodies": 0,
                        "factors": {},
                    }
                },
            },
            "runs": [],
        }
        rendered = render(report, Path("."))
        self.assertNotIn("<script>", rendered)
        self.assertIn("&lt;script&gt;", rendered)


class ProvenanceTests(unittest.TestCase):
    def raw(self):
        return {
            "source_id": "noaa_mrip2024",
            "unit_key": "a",
            "waterbody_key": "US:marine:unresolved:state_fips:12",
            "context": {},
            "local_date": "2024-01-01",
        }

    def test_states_and_place_hashes_are_not_lakes(self):
        raw = self.raw()
        self.assertIsNone(waterbody(raw)[0])
        raw.update(source_id="casting_staff_reports", waterbody_key="JP:source-label:abc")
        self.assertIsNone(waterbody(raw)[0])

    def test_feature_unknown_units_and_under_review_are_rejected(self):
        raw = self.raw()
        raw["context"]["covariates"] = {
            "water_temperature": {
                "value": 12,
                "unit": "C",
                "status": "measured",
                "provenance": "test",
            },
            "daily_period": {
                "value": "morning",
                "unit": None,
                "status": "measured",
                "provenance": "mapping under review",
            },
        }
        values, _, rejected = factors(raw)
        self.assertNotIn("water_temperature", values)
        self.assertNotIn("daily_period", values)
        self.assertEqual(rejected["unknown_feature_or_unit"], 1)
        self.assertEqual(rejected["semantic_mapping_under_review"], 1)

    def test_partial_range_not_turned_into_count(self):
        raw = self.raw()
        raw["source_id"] = "casting_staff_reports"
        raw["context"]["scope_review"] = {
            "individual_closed_reported_interval_review_supported": True,
            "individual_reported_count": [5, 10],
        }
        self.assertIsNone(partial_response(raw))

    def test_perch_is_not_silently_assigned_to_piscivores(self):
        raw = self.raw()
        raw.update(
            source_id="turunen2022-perch-ice",
            rate_ready=True,
            kind="angling_session",
            effort=3600.0,
            effort_unit="seconds",
            flags=[],
            target_taxa=["Perca fluviatilis"],
            outcomes={"Perca fluviatilis": {"count": 2}},
        )
        profiles = {
            "Perca fluviatilis": {"status": "conditional_life_stage", "group": "piscivores"}
        }
        result, _ = responses(copy.deepcopy(raw), profiles, {})
        self.assertEqual(result[0]["group"], "unassigned_diet")


if __name__ == "__main__":
    unittest.main()
