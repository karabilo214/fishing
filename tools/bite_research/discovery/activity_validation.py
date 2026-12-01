"""Frozen-weight relative activity ranking on the approved observed activity definition."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np
from scipy.stats import rankdata

from .group_training import digest
from .package import activity_index
from .validation_data import CATEGORICAL, GROUPS, load
from .validation_model import MaskedCountModel
from .validation_run import hashed, outer_folds

HERE = Path(__file__).parent
ROOT = HERE.parents[2]
NUISANCE = {
    "boat",
    "bait",
    "noaa_fishing_mode",
    "noaa_gear",
    "lure_size",
    "fluorescent_lure_position",
}


def typical_conditions(train, species, month):
    """ADR-0013 reference values from outer training only, never test outcomes."""
    candidates = [r for r in train if r["species"] == species]
    result, scope = {}, {}
    for feature in sorted({k for r in candidates for k in r["features"]} - NUISANCE):
        overall = [r["features"][feature] for r in candidates if feature in r["features"]]
        monthly = [
            r["features"][feature]
            for r in candidates
            if r["date"][5:7] == month and feature in r["features"]
        ]
        values = monthly or overall
        if not values:
            continue
        if feature in CATEGORICAL:
            counts = Counter(values)
            result[feature] = min(counts, key=lambda value: (-counts[value], str(value)))
        else:
            result[feature] = float(np.median(values))
        scope[feature] = {
            "basis": "outer_training_species_month"
            if monthly
            else "outer_training_species_overall",
            "known_training_values": len(values),
        }
    return result, scope


def activity_scores(model, train, rows):
    """Evaluate environmental/biological deviations, cancelling effort and nuisance effects."""
    references = {}
    actual, typical, metadata = [], [], []
    for row in rows:
        key = (row["species"], row["date"][5:7])
        if key not in references:
            references[key] = typical_conditions(train, *key)
        reference, scope = references[key]
        conditions, ref_conditions, omitted, used = {}, {}, {}, []
        group = row["group"]
        numeric = {feature for g, feature in model.encoder.numeric if g == group}
        categories = {
            k.split("/", 1)[1]: levels
            for k, levels in model.encoder.categories.items()
            if k.startswith(group + "/")
        }
        for feature, value in row["features"].items():
            if feature in NUISANCE:
                conditions[feature] = ref_conditions[feature] = value
                continue
            if feature not in reference:
                omitted[feature] = "no_training_reference"
                continue
            if feature in numeric:
                lo, hi = model.encoder.stats[f"{group}/{feature}"][2:]
                if not lo <= value <= hi or not lo <= reference[feature] <= hi:
                    omitted[feature] = "outside_numeric_training_domain"
                    continue
            elif feature in categories:
                if (
                    value not in categories[feature]
                    or reference[feature] not in categories[feature]
                ):
                    omitted[feature] = "unknown_category"
                    continue
            else:
                omitted[feature] = "component_not_estimable"
                continue
            conditions[feature], ref_conditions[feature] = value, reference[feature]
            used.append(feature)
        # The two coordinates define one cyclic season; never keep half a season.
        if ("season_sin" in used) != ("season_cos" in used):
            for feature in ("season_sin", "season_cos"):
                if feature in used:
                    used.remove(feature)
                conditions.pop(feature, None)
                ref_conditions.pop(feature, None)
                omitted[feature] = "incomplete_cyclic_season_domain"
        common = {k: v for k, v in row.items() if k not in {"count", "features", "effort"}}
        actual.append({**common, "effort": 1.0, "features": conditions})
        typical.append({**common, "effort": 1.0, "features": ref_conditions})
        metadata.append(
            {"used": used, "omitted": omitted, "reference": {f: scope[f] for f in used}}
        )
    xa, ma, ea = model.encoder.encode(actual)
    xt, mt, et = model.encoder.encode(typical)
    members = []
    for network in model.members:
        # Nuisance categories, species, waterbody and angler are identical in both calls.
        # Taking differences cancels these terms instead of confusing skill/stock with activity.
        a = network.forward(xa, ea, np.zeros(len(rows)), ma)[0]
        t = network.forward(xt, et, np.zeros(len(rows)), mt)[0]
        members.append(a - t)
    members = np.array(members)
    result = []
    for i, info in enumerate(metadata):
        if not info["used"]:
            result.append(
                {
                    "activity_index": None,
                    "log_relative_activity": None,
                    "seed_log_relative_activity": [],
                    **info,
                }
            )
            continue
        value = float(members[:, i].mean())
        result.append(
            {
                "activity_index": activity_index(math.exp(value)),
                "log_relative_activity": value,
                "seed_log_relative_activity": members[:, i].tolist(),
                **info,
            }
        )
    return result


def matched_key(row):
    """Do not compare different species, months, known actors or known fishing methods."""
    place = row["verified_waterbody"] or row["waterbody"]
    quality = (
        "verified_waterbody" if row["verified_waterbody"] else "unverified_source_location_marker"
    )
    nuisance = tuple((key, str(row["features"].get(key, "unknown"))) for key in sorted(NUISANCE))
    return (quality, place, row["species"], row["date"][5:7], row.get("angler"), nuisance)


def pair_statistics(rows, score_key="log_relative_activity"):
    """Observed activity rank agreement; tied outcomes do not establish an order."""
    n = len(rows)
    if n < 2:
        return None
    proxy = np.array([r["proxy"] for r in rows], dtype=float)
    score = np.array([r[score_key] for r in rows], dtype=float)
    i, j = np.triu_indices(n, 1)
    independent = np.array(
        [rows[a]["cluster"] != rows[b]["cluster"] for a, b in zip(i, j, strict=True)]
    )
    delta_proxy = proxy[i] - proxy[j]
    proxy_tied = np.isclose(delta_proxy, 0.0, atol=1e-12, rtol=0.0)
    valid = independent & ~proxy_tied
    pairs = int(valid.sum())
    if not pairs:
        return None
    delta_score = score[i][valid] - score[j][valid]
    tied = np.isclose(delta_score, 0.0, atol=1e-12, rtol=0.0)
    concordant = (delta_score * delta_proxy[valid] > 0) & ~tied
    a, b = rankdata(proxy), rankdata(score)
    rho = float(np.corrcoef(a, b)[0, 1]) if np.ptp(a) and np.ptp(b) else None
    return {
        "rows": n,
        "different_response_pairs": pairs,
        "same_cluster_pairs_excluded": int((~independent).sum()),
        "equal_response_pairs_excluded": int((independent & proxy_tied).sum()),
        "concordant_pairs": int(concordant.sum()),
        "score_tied_pairs": int(tied.sum()),
        "rank_agreement": float((concordant.sum() + tied.sum() / 2) / pairs),
        "spearman_rho": rho,
    }


def summarize(records, repeats, seed):
    blocks = defaultdict(list)
    for row in records:
        if row["log_relative_activity"] is not None:
            blocks[row["block"]].append(row)
    summaries = []
    for key, rows in blocks.items():
        statistic = pair_statistics(rows)
        if statistic:
            summaries.append({"block": key, "place": rows[0]["place"], **statistic})
    by_place = defaultdict(list)
    for summary in summaries:
        by_place[summary["place"]].append(summary)
    values = [float(np.mean([s["rank_agreement"] for s in items])) for items in by_place.values()]
    rho = [
        float(np.mean([s["spearman_rho"] for s in items if s["spearman_rho"] is not None]))
        for items in by_place.values()
        if any(s["spearman_rho"] is not None for s in items)
    ]
    interval = None
    if len(values) >= 2:
        rng = np.random.default_rng(seed)
        bootstrap = [
            float(np.mean(np.asarray(values)[rng.integers(0, len(values), size=len(values))]))
            for _ in range(repeats)
        ]
        interval = np.quantile(bootstrap, [0.025, 0.975]).tolist()
    seed_agreement = []
    for member in range(3):
        places = defaultdict(list)
        for rows in blocks.values():
            member_rows = [{**r, "member": r["seed_log_relative_activity"][member]} for r in rows]
            statistic = pair_statistics(member_rows, "member")
            if statistic:
                places[rows[0]["place"]].append(statistic["rank_agreement"])
        seed_agreement.append(
            float(np.mean([np.mean(v) for v in places.values()])) if places else None
        )
    return {
        "test_rows": len(records),
        "rows_with_index": sum(r["activity_index"] is not None for r in records),
        "comparable_rows": sum(s["rows"] for s in summaries),
        "matched_blocks": len(summaries),
        "places_with_comparable_pairs": len(values),
        "different_response_pairs": sum(s["different_response_pairs"] for s in summaries),
        "equal_response_pairs_excluded": sum(s["equal_response_pairs_excluded"] for s in summaries),
        "same_cluster_pairs_excluded": sum(s["same_cluster_pairs_excluded"] for s in summaries),
        "macro_place_rank_agreement": float(np.mean(values)) if values else None,
        "rank_agreement_ci95": interval,
        "macro_place_spearman_rho": float(np.mean(rho)) if rho else None,
        "seed_macro_place_rank_agreement": seed_agreement,
        "neutral_constant_index_rank_agreement": 0.5 if summaries else None,
        "interval_unit": "whole spatial markers; only verified_waterbody scope establishes actual distinct waterbodies",
        "interval_unavailable_reason": "fewer_than_two_spatial_units_with_comparable_pairs"
        if interval is None
        else None,
        "rows_clipped_to_display_limits": sum(r["activity_index"] in (10.0, 85.0) for r in records),
        "reference_fallbacks": dict(
            Counter(v["basis"] for r in records for v in r["reference"].values())
        ),
        "used_factor_counts": dict(Counter(f for r in records for f in r["used"])),
        "omission_reasons": dict(Counter(v for r in records for v in r["omitted"].values())),
    }


def evaluate(frozen, folder, cohorts):
    output = []
    for run in frozen["runs"]:
        rows = cohorts[run["cohort"]]
        folds = {label: (train, test) for label, train, test in outer_folds(rows, run["scheme"])[0]}
        records = []
        for fold in run["folds"]:
            train_idx, test_idx = folds[fold["held_out"]]
            train = [rows[i] for i in train_idx]
            species = {r["species"] for r in train}
            test = [rows[i] for i in test_idx if rows[i]["species"] in species]
            if (
                hashed("\n".join(r["id"] for r in train)) != fold["train_membership_sha256"]
                or hashed("\n".join(r["id"] for r in test)) != fold["test_membership_sha256"]
            ):
                raise ValueError("Frozen fold membership differs")
            path = folder / (fold["fold_id"] + ".npz")
            if digest(path) != fold["weights_sha256"]:
                raise ValueError("Frozen weights changed")
            metadata = json.loads((folder / (fold["fold_id"] + ".model.json")).read_text())
            with np.load(path, allow_pickle=False) as archive:
                model = MaskedCountModel.restore(metadata, archive)
            scores = activity_scores(
                model, train, [{k: v for k, v in r.items() if k != "count"} for r in test]
            )
            for row, score in zip(test, scores, strict=True):
                key = matched_key(row)
                records.append(
                    {
                        "response_hash": hashed(row["id"]),
                        "cluster": hashed(row["cluster"]),
                        "block": hashed(repr(key)),
                        "place": hashed(key[1]),
                        "spatial_scope": key[0],
                        "group": row["group"],
                        "proxy": row["count"] / row["effort"],
                        **score,
                    }
                )
        grouped = []
        for group in sorted({r["group"] for r in records}):
            for scope in ("verified_waterbody", "unverified_source_location_marker"):
                subset = [r for r in records if r["group"] == group and r["spatial_scope"] == scope]
                if subset:
                    grouped.append(
                        {
                            "group": group,
                            "spatial_scope": scope,
                            **summarize(
                                subset,
                                frozen["policy"]["bootstrap_replicates"],
                                frozen["policy"]["seed"],
                            ),
                        }
                    )
        output.append(
            {
                "cohort": run["cohort"],
                "scheme": run["scheme"],
                "groups": grouped,
                "missing_waterbody_reason": run["unusable_reason"],
                "frozen_folds_evaluated": len(run["folds"]),
            }
        )
        yield output[-1], records


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=ROOT / "research-data")
    parser.add_argument(
        "--frozen",
        type=Path,
        default=ROOT
        / "research-data/discovery/independent-validation-20261201-complete/report.json",
    )
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args(argv)
    frozen = json.loads(args.frozen.read_text())
    cohorts, audit = load(args.data)
    if audit["snapshot_sha256"] != frozen["audit"]["snapshot_sha256"]:
        raise ValueError("Training corpus snapshot changed")
    args.output.mkdir(parents=True, exist_ok=False)
    report = {
        "format": "relative-activity-validation/v1",
        "frozen_report_sha256": digest(args.frozen),
        "evaluation_code_sha256": digest(Path(__file__)),
        "audit_snapshot_sha256": audit["snapshot_sha256"],
        "scanned_units": audit["scanned_units"],
        "target": "Relative fish activity index only, ADR-0013; no event likelihood or predicted catch displayed.",
        "reference": "Outer-training species/month medians, categorical mode; fallback to species overall when a monthly factor has no known values. Same nuisance context in actual and reference.",
        "comparison": "Within species, spatial marker, calendar month, known angler and available nuisance categories. Effort-corrected source outcomes define observed activity under the approved operational definition.",
        "interpretation": "Rank agreement 0.5 is the neutral constant index reference; this is an evaluation statistic, not a user-facing event percentage. Rho measures conditional ordering, not index-point accuracy.",
        "weights_retrained": False,
        "confirmed_rules": 0,
        "runs": [],
        "limitations": [
            "Observed activity follows the approved source-outcome definition; ordinal class boundaries are evaluated separately.",
            "Frozen count-trained weights are reevaluated for relative ordering, not trained with a new ranking objective.",
            "Retrospective diagnostic; these held-out records have been inspected previously. No hyperparameters tuned here.",
            "Unknown geography, method, fisher skill and source selection prevent causal or universal activity claims.",
            "A monotone display transform does not create predictive information; missing or out-of-domain factors remain neutral, no active factor means no index.",
            "Intervals resample whole spatial markers, not individual response pairs; one-place results are descriptive only.",
            "Independent study replication and component validation remain required before release.",
        ],
    }
    for run, records in evaluate(frozen, args.frozen.parent, cohorts):
        report["runs"].append(run)
        stem = hashlib.sha256((run["cohort"] + run["scheme"]).encode()).hexdigest()[:20]
        # Local-only indirect outcomes remain separate from the display index.
        (args.output / (stem + ".diagnostic.json")).write_text(
            json.dumps(records, indent=2, allow_nan=False) + "\n"
        )
        (args.output / "report.json").write_text(
            json.dumps(report, indent=2, allow_nan=False) + "\n"
        )
        for group in run["groups"]:
            print(
                run["cohort"],
                run["scheme"],
                group["group"],
                group["spatial_scope"],
                "rows/pairs",
                group["comparable_rows"],
                group["different_response_pairs"],
                "rank",
                group["macro_place_rank_agreement"],
                "rho",
                group["macro_place_spearman_rho"],
                flush=True,
            )
    report["group_coverage"] = {
        group: {
            "new_waterbody_test_rows": sum(
                g["test_rows"]
                for run in report["runs"]
                if run["scheme"] == "unseen_waterbody"
                for g in run["groups"]
                if g["group"] == group and g["spatial_scope"] == "verified_waterbody"
            ),
            "new_waterbodies_with_comparable_pairs": sum(
                g["places_with_comparable_pairs"]
                for run in report["runs"]
                if run["scheme"] == "unseen_waterbody"
                for g in run["groups"]
                if g["group"] == group
            ),
            "validated_for_release": False,
        }
        for group in GROUPS
    }
    (args.output / "report.json").write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
    print(args.output / "report.json", flush=True)


if __name__ == "__main__":
    main()
