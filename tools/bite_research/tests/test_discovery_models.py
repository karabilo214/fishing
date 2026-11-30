"""Model families recover known effects, honour exposure and never leak test groups."""

import json
import unittest
from pathlib import Path
from unittest import mock

import numpy as np
from tools.bite_research.discovery import models, splits, synthetic
from tools.bite_research.discovery.features import build_frame
from tools.bite_research.discovery.models import ModelError, Term

POLICY = json.loads((Path(__file__).resolve().parents[1] / "discovery" / "policy.json").read_text())
GROUPS = {"synthetic-a": "ga", "synthetic-b": "gb"}


def frame(feature="water_temperature", **kwargs):
    f, _ = build_frame(synthetic.sessions(**kwargs), [feature], GROUPS)
    return f


class GlmTest(unittest.TestCase):
    def test_poisson_recovers_planted_coefficient_with_interval(self):
        f = frame(effect=0.15, per_waterbody=40)
        m = models.make("glm_poisson", [Term("water_temperature", "linear")], POLICY).fit(f)
        coef = next(c for c in m.coefficients() if c["name"] == "water_temperature")
        self.assertLess(coef["ci_low"], 0.15)
        self.assertGreater(coef["ci_high"], 0.15)

    def test_exposure_scales_predictions(self):
        f = frame()
        for family in ("glm_poisson", "negative_binomial", "gam", "catboost"):
            m = models.make(
                family, [Term("water_temperature", "linear")], POLICY, factor="water_temperature"
            ).fit(f)
            doubled = f.subset(np.arange(len(f)))
            doubled.offset = doubled.offset + np.log(2)
            np.testing.assert_allclose(
                m.predict(doubled), 2 * m.predict(f), rtol=1e-9, err_msg=family
            )

    def test_negative_binomial_survives_failed_hessian_inversion(self):
        # Regression: on x86_64 CI the joint Hessian with alpha at its zero boundary could
        # not be inverted, every standard error became NaN and a valid fit was rejected.
        f = frame(effect=0.2, per_waterbody=30)
        glm = models.make("glm_poisson", [Term("water_temperature", "linear")], POLICY).fit(f)
        nb = models.make("negative_binomial", [Term("water_temperature", "linear")], POLICY)
        with mock.patch("statsmodels.discrete.discrete_model.NegativeBinomial.fit") as fit:
            fit.return_value = mock.Mock(
                params=np.append(glm.params, 1e-9),
                bse=np.full(3, np.nan),
                mle_retvals={"converged": True},
            )
            nb.fit(f)
        self.assertTrue(nb.describe()["dispersion_alpha_at_boundary"])
        np.testing.assert_allclose(nb.params, glm.params, rtol=1e-5)
        self.assertTrue(np.all(np.isfinite(nb.se)))

    def test_negative_binomial_estimates_overdispersion(self):
        f = frame(effect=0.2, per_waterbody=30, lake_sd=0.9)
        nb = models.make("negative_binomial", [Term("water_temperature", "linear")], POLICY)
        nb.fit(f)
        self.assertGreater(nb.alpha, 1e-3)
        self.assertFalse(nb.describe()["dispersion_alpha_at_boundary"])

    def test_no_catches_is_reported(self):
        f = frame()
        f.y = np.zeros_like(f.y)
        with self.assertRaises(ModelError):
            models.make("glm_poisson", [], POLICY).fit(f)

    def test_unseen_category_is_not_guessed(self):
        sessions = synthetic.sessions()
        f, _ = build_frame(sessions, ["water_temperature"], GROUPS)
        f.values["daily_period"] = np.array(["morning", "evening"] * (len(f) // 2), dtype=object)
        m = models.make("glm_poisson", [Term("daily_period", "categorical")], POLICY).fit(f)
        f.values["daily_period"] = np.array(["night"] * len(f), dtype=object)
        with self.assertRaises(ModelError):
            m.predict(f)


class PirlsTest(unittest.TestCase):
    def test_unpenalised_pirls_matches_statsmodels_glm(self):
        f = frame(effect=0.2)
        design = models.Design([Term("water_temperature", "linear")]).fit(f)
        X, _ = design.columns(f)
        fit = models.pirls(X, f.y, f.offset, np.zeros((2, 2)))
        glm = models.make("glm_poisson", [Term("water_temperature", "linear")], POLICY).fit(f)
        np.testing.assert_allclose(fit["beta"], glm.params, rtol=1e-6, atol=1e-8)
        self.assertAlmostEqual(fit["edf"], 2.0, places=6)


class GamTest(unittest.TestCase):
    def test_gam_captures_optimum_that_a_line_misses(self):
        f = frame(shape="optimum", effect=1.5, per_waterbody=40)
        gam = models.make(
            "gam", [Term("water_temperature", "linear")], POLICY, factor="water_temperature"
        ).fit(f)
        line = models.make("glm_poisson", [Term("water_temperature", "linear")], POLICY).fit(f)
        self.assertLess(
            models.poisson_deviance(f.y, gam.predict(f)),
            models.poisson_deviance(f.y, line.predict(f)),
        )
        curve = gam.describe()["curve"]
        peak = max(curve, key=lambda p: p["log_rate_effect"])["x"]
        self.assertAlmostEqual(peak, 285, delta=3)

    def test_out_of_range_values_are_counted(self):
        f = frame()
        gam = models.make(
            "gam", [Term("water_temperature", "linear")], POLICY, factor="water_temperature"
        ).fit(f)
        g = f.subset(np.arange(3))
        g.values["water_temperature"] = np.array([200.0, 285.0, 400.0])
        self.assertEqual(gam.extrapolated_rows(g), 2)

    def test_gamm_predicts_unseen_waterbody_at_population_level(self):
        f = frame(lake_sd=0.8, per_waterbody=20)
        gamm = models.make(
            "gamm", [Term("water_temperature", "linear")], POLICY, factor="water_temperature"
        ).fit(f)
        self.assertEqual(gamm.describe()["random_effect"], "waterbody")
        unseen = f.subset(np.arange(4))
        unseen.groups["waterbody"] = np.array(["elsewhere"] * 4)
        population = gamm.predict(unseen)
        self.assertTrue(np.all(np.isfinite(population)))
        seen = gamm.predict(f.subset(np.arange(4)))
        self.assertFalse(np.allclose(population, seen))


class SymbolicTest(unittest.TestCase):
    def test_selects_log_for_log_process(self):
        f = frame("secchi_depth", shape="log", effect=1.2, per_waterbody=40)
        m = models.make(
            "symbolic", [Term("secchi_depth", "linear")], POLICY, factor="secchi_depth"
        ).fit(f)
        self.assertIn(m.shape, ("log", "linear"))
        self.assertIn("log(rate multiplier)", m.expression())

    def test_recovers_gaussian_temperature_optimum(self):
        # Planted: log K = -1.5 * ((T - 285) / 4)^2  ->  T_opt = 285, sigma = 2.31.
        f = frame(shape="optimum", effect=1.5, per_waterbody=40)
        m = models.make(
            "symbolic", [Term("water_temperature", "linear")], POLICY, factor="water_temperature"
        ).fit(f)
        self.assertEqual(m.shape, "gaussian")
        g = m.describe()["gaussian"]
        self.assertLess(g["optimum_ci"][0], 285)
        self.assertGreater(g["optimum_ci"][1], 285)
        self.assertAlmostEqual(g["sigma"], 2.31, delta=0.4)
        self.assertIn("x_opt", m.expression())

    def test_gaussian_without_interior_optimum_is_rejected(self):
        f = frame(effect=0.2, per_waterbody=40)
        with self.assertRaises(ModelError):
            models.make("glm_poisson", [Term("water_temperature", "gaussian")], POLICY).fit(f)


class SplitTest(unittest.TestCase):
    def test_group_folds_never_share_groups(self):
        f = frame()
        for label, train, test in splits.group_folds(f.groups["waterbody"]):
            self.assertNotIn(label, set(f.groups["waterbody"][train].tolist()))
            self.assertEqual(set(f.groups["waterbody"][test].tolist()), {label})

    def test_time_folds_train_strictly_before_test(self):
        f = frame()
        folds = splits.time_folds(f.order, f.groups["date"])
        self.assertGreaterEqual(len(folds), 2)
        for _, train, test in folds:
            self.assertLess(max(f.order[train]), min(f.order[test]))

    def test_unavailable_scheme_explains_why(self):
        f = frame()
        folds, reason = splits.folds_for(f, "region", POLICY)
        self.assertEqual(folds, [])
        self.assertIn("below_minimum", reason)


if __name__ == "__main__":
    unittest.main()
