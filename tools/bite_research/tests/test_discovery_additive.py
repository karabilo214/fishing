"""Full additive model: smooth components, tensor interaction, random effects, drop-one tests."""

import json
import unittest
from pathlib import Path

import numpy as np
from tools.bite_research.discovery import evaluation, experiment, synthetic
from tools.bite_research.discovery.additive import AdditiveModel, Component
from tools.bite_research.discovery.datasets import content_hash
from tools.bite_research.discovery.features import FACTOR_CATALOGUE, FEATURES, GROUPS, build_frame
from tools.bite_research.discovery.models import ModelError, poisson_deviance

POLICY = json.loads((Path(__file__).resolve().parents[1] / "discovery" / "policy.json").read_text())
POLICY = {**POLICY, "bootstrap_replicates": 300}
GROUPS_BY_SOURCE = {"synthetic-a": "ga"}
TEMP = Component("f_T", "temperature", "smooth", ("water_temperature",))
ICE = Component("f_ice", "hydrology", "linear", ("ice_thickness",))
NOISE = Component("f_snow", "hydrology", "smooth", ("snow_thickness",))
TENSOR = Component("g_T_ice", "interaction", "interaction", ("water_temperature", "ice_thickness"))
SURFACE = Component("f_T_ice", "temperature", "tensor", ("water_temperature", "ice_thickness"))


def frame(**kwargs):
    defaults = {
        "shape": "optimum",
        "effect": 1.5,
        "ice_effect": 2.0,
        "per_waterbody": 25,
        "base_rate": 1e-3,
    }
    f, _ = build_frame(
        synthetic.sessions(**{**defaults, **kwargs}),
        ["water_temperature", "ice_thickness", "snow_thickness"],
        GROUPS_BY_SOURCE,
    )
    return f


class ComponentTest(unittest.TestCase):
    def test_component_validation(self):
        with self.assertRaises(ValueError):
            Component("x", "weather", "smooth", ("water_temperature",))
        with self.assertRaises(ValueError):
            Component("x", "temperature", "tensor", ("water_temperature",))
        with self.assertRaises(ValueError):
            Component("x", "method", "smooth", ("boat",))
        with self.assertRaises(ValueError):
            Component("x", "temperature", "smooth", ("unknown",))

    def test_catalogue_covers_every_customer_group(self):
        self.assertEqual(set(FACTOR_CATALOGUE), set(GROUPS))
        for group, parameters in FACTOR_CATALOGUE.items():
            for feature in parameters.values():
                if feature in FEATURES:
                    self.assertEqual(FEATURES[feature].family, group)


class AdditiveModelTest(unittest.TestCase):
    def test_recovers_optimum_and_linear_component(self):
        f = frame()
        model = AdditiveModel([TEMP, ICE], ["waterbody"], POLICY).fit(f)
        d = model.describe()
        curve = d["components"]["f_T"]["curve"]
        peak = max(curve, key=lambda p: p["log_rate_effect"])["x"]
        self.assertAlmostEqual(peak, 285, delta=3)
        ice = d["components"]["f_ice"]
        self.assertLess(ice["ci"][0], 2.0)
        self.assertGreater(ice["ci"][1], 2.0)
        self.assertIn("waterbody", d["random_effects"])

    def test_unseen_waterbody_and_angler_use_population_level(self):
        f = frame(lake_sd=0.7, angler_sd=0.5)
        model = AdditiveModel([TEMP], ["waterbody", "angler"], POLICY).fit(f)
        g = f.subset(np.arange(5))
        seen = model.predict(g)
        g.groups["waterbody"] = np.array(["elsewhere"] * 5)
        g.groups["angler"] = np.array(["stranger"] * 5)
        unseen = model.predict(g)
        self.assertTrue(np.all(np.isfinite(unseen)))
        self.assertFalse(np.allclose(seen, unseen))
        self.assertGreater(model.describe()["random_effects"]["waterbody"]["variance"], 0)

    def test_interaction_next_to_main_effects_is_identifiable(self):
        model = AdditiveModel([TEMP, ICE, TENSOR], [], POLICY).fit(frame())
        d = model.describe()["components"]
        self.assertEqual(len(d["g_T_ice"]["surface"]), 49)
        self.assertLess(d["f_ice"]["ci"][0], 2.0)
        self.assertGreater(d["f_ice"]["ci"][1], 2.0)

    def test_full_tensor_surface_captures_both_main_effects(self):
        f = frame()
        surface = AdditiveModel([SURFACE], [], POLICY).fit(f)
        mains = AdditiveModel([TEMP, ICE], [], POLICY).fit(f)
        dev_surface = poisson_deviance(f.y, surface.predict(f))
        dev_mains = poisson_deviance(f.y, mains.predict(f))
        self.assertLess(dev_surface, dev_mains * 1.1)

    def test_more_coefficients_than_rows_is_allowed_when_penalised(self):
        f = frame(per_waterbody=4)
        model = AdditiveModel([TEMP, NOISE, TENSOR], ["waterbody", "angler"], POLICY).fit(f)
        self.assertGreater(len(model.beta), len(f))

    def test_unidentifiable_unpenalised_terms_are_refused(self):
        f = frame().subset(np.arange(4))
        with self.assertRaisesRegex(ModelError, "unpenalised_terms_exceed_rows"):
            AdditiveModel([TEMP, ICE, TENSOR], [], POLICY).fit(f)

    def test_full_model_beats_effort_only_in_sample(self):
        f = frame()
        full = AdditiveModel([TEMP, ICE], [], POLICY).fit(f)
        base = AdditiveModel([], [], POLICY).fit(f)
        self.assertLess(
            poisson_deviance(f.y, full.predict(f)), poisson_deviance(f.y, base.predict(f))
        )


class DropOneTest(unittest.TestCase):
    def test_planted_components_help_and_noise_does_not(self):
        rng = np.random.Generator(np.random.PCG64(3))
        f = frame(per_waterbody=40, ice_effect=3.0)
        result = evaluation.evaluate_full(f, [TEMP, ICE, NOISE], ["waterbody"], POLICY, rng)
        by = {r["candidate"]: r for r in result["components"]}
        for name in ("f_T", "f_ice"):
            wb = by[name]["validation"]["waterbody"]
            self.assertGreater(wb["relative_improvement"], 0.02, name)
            self.assertEqual(by[name]["status"], "supported_single_source", by[name]["gate"])
        self.assertNotEqual(by["f_snow"]["status"], "supported_single_source")
        self.assertEqual(result["model"]["candidate"], "full_model")
        self.assertIn("folds", result["model"]["validation"]["waterbody"])


class RunFullTest(unittest.TestCase):
    def test_missing_feature_is_reported_not_filled(self):
        obs = synthetic.sessions(shape="optimum", effect=1.5, ice_effect=2.0, per_waterbody=25)
        spec = {
            "format": "fishtactix.discovery-experiment/v1",
            "id": "full",
            "families": [],
            "full_models": [
                {
                    "id": "pike-full",
                    "scientific_name": "Esox lucius",
                    "datasets": ["synthetic-a"],
                    "components": [
                        {
                            "name": "f_T",
                            "group": "temperature",
                            "kind": "smooth",
                            "features": ["water_temperature"],
                        },
                        {
                            "name": "f_P_dP",
                            "group": "meteorology",
                            "kind": "tensor",
                            "features": ["surface_pressure", "pressure_change_24h"],
                        },
                    ],
                    "random_effects": ["waterbody", "angler"],
                }
            ],
        }
        manifest = {
            "content_sha256": content_hash(obs),
            "datasets": {"synthetic-a": {"study_group": "ga", "citation": "c", "licence": "CC0"}},
        }
        result = experiment.run(
            spec,
            POLICY,
            None,
            Path(__file__).resolve().parents[3],
            observations=obs,
            manifest=manifest,
        )
        (block,) = result["full_models"]
        self.assertEqual(block["not_estimable"][0]["candidate"], "f_P_dP")
        self.assertEqual(block["not_estimable"][0]["reason"], "feature_not_available_in_datasets")
        self.assertEqual([c["candidate"] for c in block["components"]], ["f_T"])
        self.assertIn("full_model:insufficient_data", result["summary"]["status_counts"])


if __name__ == "__main__":
    unittest.main()
