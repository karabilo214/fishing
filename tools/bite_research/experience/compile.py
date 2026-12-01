"""Release explicit expert interpretations alongside, never instead of, observations."""

import argparse
import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path

from .collect import digest
from .seeds import OWNER, POLICY, seeds


def compile_package(corpus):
    observations = corpus["observations"]
    source_groups = defaultdict(list)
    family_conditions = defaultdict(set)
    for row in observations:
        key = (row["family"], row["mechanism_group"], row["condition"])
        source_groups[key].append(row)
        family_conditions[key[:2]].add(row["condition"])
    rules = []
    for (family, mechanism, condition), rows in sorted(source_groups.items()):
        usable = [
            r
            for r in rows
            if not set(r["restrictions"])
            & {
                "uncertain_source_language",
                "negation_or_exception_requires_review",
                "life_stage_requires_review",
                "conditional_context_requires_review",
            }
        ]
        if not usable:
            continue
        if mechanism == "daily_activity":
            phases = {"diurnal": ["day"], "nocturnal": ["night"], "crepuscular": ["dawn", "dusk"]}[
                condition
            ]
            conditions = [{"field": "diel_phase", "op": "in", "value": phases}]
            group = "daily_activity"
        elif mechanism == "current":
            conditions = [{"field": "current_class", "op": "eq", "value": condition}]
            group = "flow_habitat"
        else:
            conditions = [{"field": "vegetation", "op": "eq", "value": True}]
            group = "habitat_cover"
        observed = sorted({r["species"] for r in usable})
        environments = sorted({v for r in usable for v in r["environments"]})
        if environments:
            conditions.append(
                {"field": "taxon_environments", "op": "overlaps", "value": environments}
            )
        rules.append(
            {
                "id": "fee:" + digest([family, mechanism, condition])[:24],
                "families": [family],
                "species": [],
                "observed_species": observed,
                "family_transfer_allowed": len(family_conditions[family, mechanism]) == 1
                and len(observed) >= 2,
                "excluded_species": sorted(
                    {
                        r["species"]
                        for r in observations
                        if r["family"] == family
                        and r["mechanism_group"] == mechanism
                        and r["condition"] != condition
                    }
                ),
                "mechanism_group": group,
                "conditions": conditions,
                "initial_weight": 2,
                "confidence": POLICY["reference_interpretation_confidence"],
                "source_ids": sorted({r["source_record"] for r in usable}),
                "observation_ids": [r["id"] for r in usable],
                "independence_groups": sorted({r["independence_group"] for r in usable}),
                "status": "experimental_expert_rule",
                "trainable": True,
                "interpretation": "preferred_activity_window"
                if mechanism == "daily_activity"
                else "habitat_preference_as_local_availability",
                "inferred_effect": True,
                "source_proves_index_weight": False,
            }
        )
    reviews = json.loads(Path(__file__).with_name("evidence_reviews.json").read_text())[
        "observations"
    ]
    owner_rules = seeds()
    rules.extend(owner_rules)
    package = {
        "schema": "fishing-experience-rules/v1",
        "experimental": True,
        "name": "Fishing Experience Engine",
        "policy": {
            "maximum_absolute_adjustment": POLICY["maximum_absolute_adjustment"],
            "family_transfer_membership": POLICY["family_transfer_membership"],
            "modelled_history_membership": POLICY["modelled_history_membership"],
            "confidence_is_calibrated_probability": False,
            "source_rows_are_independent_votes": False,
            "unknown_conditions_match": False,
            "weight_scale": [-10, -5, -2, 0, 2, 5, 10],
            "base_scale_min": 10,
            "base_scale_max": 85,
        },
        "engineering_thresholds": POLICY,
        "sources": [
            {
                "id": "fishbase:26.06:Comments",
                "url": "https://www.fishbase.se",
                "snapshot_url": "https://data.source.coop/cboettig/fishbase/fb/v26.06/parquet/species.parquet",
                "snapshot_sha256": observations[0]["source_snapshot_sha256"],
                "role": "descriptive_behaviour_summary",
                "reuse_authorization": "owner-confirmed:2026-11-29",
                "independent_primary_studies_verified": False,
            },
            {"id": OWNER, "role": "owner_proposed_hypotheses", "scientifically_validated": False},
        ],
        "context_reviews": reviews,
        "species_environments": {r["species"]: r["environments"] for r in observations},
        "taxonomy": {r["species"]: r["family"] for r in observations},
        "counts": {
            **corpus["counts"],
            "owner_hypotheses": len(owner_rules),
            "total_observations_and_hypotheses": len(observations) + len(owner_rules),
            "compiled_rules": len(rules),
            "released_experimental_rules": sum(
                r["status"] == "experimental_expert_rule" for r in rules
            ),
            "rules_by_mechanism": dict(Counter(r["mechanism_group"] for r in rules)),
        },
        "rules": rules,
    }
    # Named owner examples checked against Catalogue of Life 317005 in the
    # existing authorized species catalog, including taxa absent from this corpus.
    package["taxonomy"].update(
        {
            "Tinca tinca": "Tincidae",
            "Cyprinus carpio": "Cyprinidae",
            "Carassius carassius": "Cyprinidae",
            "Carassius gibelio": "Cyprinidae",
            "Esox lucius": "Esocidae",
            "Sander lucioperca": "Percidae",
            "Silurus glanis": "Siluridae",
            "Lota lota": "Lotidae",
            "Abramis brama": "Cyprinidae",
        }
    )
    package["counts"].update(
        {
            "descriptive_observations": len(observations),
            "descriptive_families": len({r["family"] for r in observations}),
            "families": len(
                {r["family"] for r in observations} | {f for r in reviews for f in r["families"]}
            ),
            "reviewed_context_observations": len(reviews),
            "observations": len(observations) + len(reviews),
            "total_observations_and_hypotheses": len(observations)
            + len(reviews)
            + len(owner_rules),
        }
    )
    for rule in rules:
        if rule["id"] == "owner:pike_twilight":
            rule["context_evidence_ids"] = ["kuparinen2010-twilight", "turunen2026-diel"]
            rule["cross_context_evidence"] = "mixed"
        if rule["id"] == "owner:tench_slow_vegetated_water":
            rule["context_evidence_ids"] = ["ifi-tench-vegetation", "ifi-tench-current"]
        if rule["id"] == "owner:tench_dawn":
            rule["context_evidence_ids"] = ["sfca-tench-dawn-dusk"]
    package["counts"].pop("active_rules", None)
    package["counts"]["scientifically_validated_rules"] = 0
    for rule in owner_rules:
        for name in rule["species"]:
            # Owner-scoped hypotheses retain species constraints; family grouping
            # does not turn all cyprinids into carp or all percids into zander.
            if len(rule["families"]) == 1:
                package["taxonomy"].setdefault(name, rule["families"][0])
    package["version"] = (
        "fishing-experience/v1:"
        + hashlib.sha256(
            json.dumps(package, sort_keys=True, ensure_ascii=False, allow_nan=False).encode()
        ).hexdigest()[:16]
    )
    return package


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--observations", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    result = compile_package(json.loads(args.observations.read_text()))
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    print(json.dumps(result["counts"], ensure_ascii=False))
