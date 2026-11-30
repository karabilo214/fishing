"""Synthetic observations with a known generating process, for engine self-checks only.

These rows are never written to the observation store or used for a package: they verify
that the engine recovers a planted effect and does not promote pure noise.
"""

from __future__ import annotations

import numpy as np

from .schema import Covariate, Observation


def sessions(
    seed=7,
    waterbodies=8,
    per_waterbody=12,
    effect=0.25,
    shape="linear",
    source="synthetic-a",
    species="Esox lucius",
    base_rate=2e-4,
    lake_sd=0.0,
):
    """Angling sessions with ``log rate = log(base) + effect * f(x)`` and random effort."""
    rng = np.random.default_rng(seed)
    out = []
    for w in range(waterbodies):
        lake_effect = rng.normal(0, lake_sd) if lake_sd else 0.0
        for i in range(per_waterbody):
            x = float(rng.uniform(275, 295))
            noise = float(rng.uniform(0, 1))
            if shape == "linear":
                signal = effect * (x - 285)
            elif shape == "log":
                signal = effect * np.log(x - 270)
            elif shape == "optimum":
                signal = -effect * ((x - 285) / 4) ** 2
            else:
                raise ValueError(shape)
            effort = float(rng.uniform(1800, 7200))
            mu = effort * base_rate * np.exp(signal + lake_effect)
            out.append(
                Observation(
                    source_id=source,
                    source_key=f"{w}:{i}",
                    evidence_kind="angling_session",
                    scientific_name=species,
                    country="FI",
                    waterbody_key=f"{source}:lake-{w}",
                    method="rod_and_line",
                    local_date=f"{2018 + (i % 3)}-06-{1 + (i % 28):02d}",
                    catch_count=int(rng.poisson(mu)),
                    effort=effort,
                    effort_unit="seconds",
                    effort_basis="row_measured",
                    covariates={
                        "water_temperature": Covariate(x, "K", "measured", "synthetic"),
                        "secchi_depth": Covariate(x - 270, "m", "measured", "synthetic"),
                        "snow_thickness": Covariate(noise, "m", "measured", "synthetic noise"),
                    },
                )
            )
    return out
