"""Backprop-trained neural additive model: correct gradients, held-out discipline, recovery."""

import json
import unittest
from pathlib import Path

import numpy as np
from tools.bite_research.discovery import evaluation, synthetic
from tools.bite_research.discovery.additive import Component
from tools.bite_research.discovery.features import build_frame
from tools.bite_research.discovery.models import ModelError, Term, make, poisson_deviance
from tools.bite_research.discovery.neural import NeuralAdditive, NeuralComponent, _Network

POLICY = json.loads((Path(__file__).resolve().parents[1] / "discovery" / "policy.json").read_text())
POLICY = {
    **POLICY,
    "bootstrap_replicates": 300,
    "neural": {"max_epochs": 800, "patience": 80, "seeds": 2},
}
GROUPS = {"synthetic-a": "ga", "synthetic-b": "gb"}
TEMP = NeuralComponent("temperature", ("water_temperature",))
ICE = NeuralComponent("ice", ("ice_thickness",))


def frame(**kwargs):
    defaults = {"shape": "optimum", "effect": 1.5, "per_waterbody": 30, "base_rate": 1e-3}
    obs = synthetic.sessions(**{**defaults, **kwargs})
    f, _ = build_frame(obs, ["water_temperature", "ice_thickness", "snow_thickness"], GROUPS)
    return f


class GradientTest(unittest.TestCase):
    def test_backprop_matches_finite_differences(self):
        rng = np.random.default_rng(0)
        n, k = 12, 2
        X = rng.normal(size=(n, k, 2))
        E = {"group:waterbody": np.eye(4)[rng.integers(0, 4, n)]}
        y = rng.poisson(2.0, n).astype(float)
        offset = rng.normal(0, 0.1, n)
        net = _Network(k, 5, {"group:waterbody": 4}, np.random.Generator(np.random.PCG64(1)), 0.3)
        net.p["E:group:waterbody"] = rng.normal(0, 0.2, 4)
        decay, emb = 1e-3, 1e-2
        eta, _, cache = net.forward(X, E, offset)
        grads = net.gradients(y, eta, cache, decay, emb)
        for key in ("W1", "b1", "W2", "W3", "b3", "bias", "E:group:waterbody"):
            flat = net.p[key].reshape(-1)
            for idx in range(0, flat.size, max(1, flat.size // 5)):
                old = flat[idx]
                flat[idx] = old + 1e-6
                plus = net.penalised_loss(y, net.forward(X, E, offset)[0], decay, emb)
                flat[idx] = old - 1e-6
                minus = net.penalised_loss(y, net.forward(X, E, offset)[0], decay, emb)
                flat[idx] = old
                numeric = (plus - minus) / 2e-6
                self.assertAlmostEqual(
                    grads[key].reshape(-1)[idx], numeric, delta=1e-5, msg=f"{key}[{idx}]"
                )


class TrainingTest(unittest.TestCase):
    def test_learns_temperature_optimum(self):
        f = frame()
        model = NeuralAdditive([TEMP], POLICY, random_effects=()).fit(f)
        curve = model.describe()["curves"]["temperature"]
        peak = max(curve, key=lambda p: p["log_rate_effect"])["x"]
        self.assertAlmostEqual(peak, 285, delta=3)
        null = NeuralAdditive([], POLICY, random_effects=()).fit(f)
        self.assertLess(
            poisson_deviance(f.y, model.predict(f)), poisson_deviance(f.y, null.predict(f))
        )

    def test_early_stopping_uses_inner_validation(self):
        model = NeuralAdditive([TEMP, ICE], POLICY).fit(frame())
        for run in model.describe()["history"]:
            self.assertLessEqual(run["best_epoch"], run["epochs_run"])
            self.assertLess(run["epochs_run"], POLICY["neural"]["max_epochs"] + 1)

    def test_training_is_deterministic(self):
        a = NeuralAdditive([TEMP], POLICY).fit(frame()).predict(frame())
        b = NeuralAdditive([TEMP], POLICY).fit(frame()).predict(frame())
        np.testing.assert_allclose(a, b)

    def test_exposure_and_unseen_waterbody(self):
        f = frame(lake_sd=0.6)
        model = NeuralAdditive([TEMP], POLICY).fit(f)
        g = f.subset(np.arange(5))
        doubled = f.subset(np.arange(5))
        doubled.offset = doubled.offset + np.log(2)
        np.testing.assert_allclose(model.predict(doubled), 2 * model.predict(g), rtol=1e-9)
        g.groups["waterbody"] = np.array(["elsewhere"] * 5)
        self.assertTrue(np.all(np.isfinite(model.predict(g))))

    def test_unseen_category_is_refused(self):
        f = frame()
        f.values["daily_period"] = np.array(["morning", "evening"] * (len(f) // 2), dtype=object)
        model = NeuralAdditive([NeuralComponent("period", ("daily_period",))], POLICY).fit(f)
        f.values["daily_period"] = np.array(["night"] * len(f), dtype=object)
        with self.assertRaises(ModelError):
            model.predict(f)

    def test_species_share_curves_with_separate_base_levels(self):
        pike = synthetic.sessions(shape="optimum", effect=1.5, per_waterbody=20, base_rate=1e-3)
        perch = synthetic.sessions(
            seed=8,
            shape="optimum",
            effect=1.5,
            per_waterbody=20,
            base_rate=3e-3,
            species="Perca fluviatilis",
        )
        f, _ = build_frame(pike + perch, ["water_temperature"], GROUPS)
        model = NeuralAdditive([TEMP], POLICY, random_effects=()).fit(f)
        self.assertEqual(model.describe()["species_levels"], ["Esox lucius", "Perca fluviatilis"])
        rates = {
            s: model.predict(f.subset(np.flatnonzero(f.groups["species"] == s))).sum()
            / np.exp(f.offset[f.groups["species"] == s]).sum()
            for s in ("Esox lucius", "Perca fluviatilis")
        }
        self.assertGreater(rates["Perca fluviatilis"], rates["Esox lucius"])


class EngineIntegrationTest(unittest.TestCase):
    def test_planted_factor_beats_baseline_on_held_out_waterbodies(self):
        f, _ = build_frame(
            synthetic.sessions(effect=0.2, per_waterbody=25, base_rate=1e-3),
            ["water_temperature"],
            GROUPS,
        )
        r = evaluation.evaluate(
            f,
            "neural_additive",
            [],
            POLICY,
            np.random.Generator(np.random.PCG64(1)),
            factor="water_temperature",
        )
        self.assertGreater(r["validation"]["waterbody"]["relative_improvement"], 0.02)
        self.assertIn(r["status"], ("supported_single_source", "experimental"))
        self.assertNotIn("primary_coefficient", {k for k, v in r.items() if v})

    def test_make_builds_the_network_family(self):
        model = make("neural_additive", [Term("water_temperature", "linear")], POLICY)
        self.assertEqual(model.family, "neural_additive")

    def test_full_model_with_backprop_engine(self):
        f = frame(ice_effect=3.0, per_waterbody=30)
        result = evaluation.evaluate_full(
            f,
            [
                Component("f_T", "temperature", "smooth", ("water_temperature",)),
                Component("f_ice", "hydrology", "linear", ("ice_thickness",)),
            ],
            ["waterbody"],
            POLICY,
            np.random.Generator(np.random.PCG64(2)),
            engine="neural_additive",
        )
        self.assertEqual(result["model"]["family"], "neural_full")
        by = {c["candidate"]: c for c in result["components"]}
        self.assertGreater(by["f_T"]["validation"]["waterbody"]["relative_improvement"], 0.02)


if __name__ == "__main__":
    unittest.main()
