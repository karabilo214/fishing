"""Prepare review-only relative-catch cohorts; never update population levels."""

import argparse
import json
import math
import sqlite3
from collections import Counter, defaultdict
from datetime import date
from pathlib import Path

if __package__:
    from .population import SWEDISH, csv_rows, digest, numeric, sample_date
else:
    from population import SWEDISH, csv_rows, digest, numeric, sample_date


def quantile(values, probability):
    ordered = sorted(values)
    position = (len(ordered) - 1) * probability
    lower = math.floor(position)
    fraction = position - lower
    return ordered[lower] + fraction * (ordered[math.ceil(position)] - ordered[lower])


def relative_class(value, cuts):
    if len(cuts) != 4 or not all(a < b for a, b in zip(cuts, cuts[1:], strict=False)):
        return None
    # Equal values receive equal classes. Middle interval includes both its bounds.
    if value < cuts[0]:
        return 1
    if value < cuts[1]:
        return 2
    if value <= cuts[2]:
        return 3
    if value <= cuts[3]:
        return 4
    return 5


def compare(target, candidates, ratio, policy):
    peers = []
    for other in candidates:
        if (
            other["waterbody_key"] == target["waterbody_key"]
            or other["scientific_name"] != target["scientific_name"]
            or other["region"] != target["region"]
            or other["month"] != target["month"]
            or other.get("correction_regime", "unadjusted")
            != target.get("correction_regime", "unadjusted")
        ):
            continue
        if all(
            1 / ratio <= other[key] / target[key] <= ratio
            for key in ("area_source", "max_depth_source")
        ):
            peers.append(other)
    if len({p["waterbody_key"] for p in peers}) != len(peers):
        raise ValueError("Peer lakes must be unique")
    result = {
        "ratio": ratio,
        "peer_lakes": len(peers),
        "peer_evidence_ids": [p["evidence_id"] for p in peers],
        "cuts": None,
        "relative_catch_class": None,
    }
    if len(peers) >= policy["min_peer_lakes"]:
        result["cuts"] = [
            quantile([p["value"] for p in peers], q) for q in policy["percentile_cuts"]
        ]
        result["relative_catch_class"] = relative_class(target["value"], result["cuts"])
    return result


def index_rows(rows, id_key, water_key):
    result = defaultdict(list)
    for row in rows:
        result[(row[id_key].strip(), row[water_key].strip())].append(row)
    return result


def prepare_records(directory, evidence_ids, policy):
    sites = index_rows(
        csv_rows(directory / "se-nors-sites.csv"), "NationelltÖvervakningsstationsID", "Sjö"
    )
    metadata = index_rows(
        csv_rows(directory / "se-nors-metadata.csv"), "NationelltÖvervakningsstationsID", "Vatten"
    )
    report = Counter()
    records = []
    raw = json.loads((directory / "se-nors.json").read_text())
    for index, row in enumerate(raw, 1):
        name = SWEDISH.get(row["art"])
        if name not in policy["species"]:
            continue
        report["source_species_rows"] += 1
        key = (str(row["stationsId"]), row["vatten"])
        if len(sites[key]) != 1 or len(metadata[key]) != 1:
            report["missing_or_ambiguous_metadata"] += 1
            continue
        survey, lake = sites[key][0], metadata[key][0]
        observed = sample_date(row["datum"], "%Y%m%d")
        if not policy["reference_start"] <= observed <= policy["as_of"]:
            report["outside_reference_period"] += 1
            continue
        if observed[:4] != survey["SenasteFiskeår"]:
            report["not_latest_source_survey_year"] += 1
            continue
        if (
            survey["SenasteMetod"] != policy["source_method"]
            or survey["BNätTyp"] != policy["source_net_type"]
        ):
            report["different_or_unknown_method"] += 1
            continue
        correction = (row.get("korrigerat") or "").strip()
        if correction not in ("", "Ja"):
            report["unknown_correction_code"] += 1
            continue
        if correction and policy.get("correction_mode", "exclude") == "exclude":
            report["corrected_metric_requires_review"] += 1
            continue
        try:
            area = numeric(lake["Area"])
            depth = numeric(lake["Maxz"])
            value = numeric(row[policy["metric"]])
            if area is None or depth is None or min(area, depth) <= 0 or value is None:
                raise ValueError("Missing comparison metric")
        except ValueError:
            report["missing_or_invalid_morphology_or_metric"] += 1
            continue
        if lake["Typregion"] in ("", " ", "Ej definierat"):
            report["undefined_source_region"] += 1
            continue
        if index not in evidence_ids:
            raise ValueError("Raw row has no matching population evidence ID")
        records.append(
            {
                "evidence_id": evidence_ids[index],
                "source_row": index,
                "waterbody_key": row["vatten"],
                "scientific_name": name,
                "observed_date": observed,
                "month": observed[5:7],
                "region": lake["Typregion"],
                "area_source": area,
                "max_depth_source": depth,
                "metric": policy["metric"],
                "value": value,
                "source_method": survey["SenasteMetod"],
                "source_net_type": survey["BNätTyp"],
                "correction_regime": "source_corrected" if correction else "unadjusted",
            }
        )
    # Multiple sites/dates per lake are not independent peers; retain none until reconciled.
    grouped = defaultdict(list)
    for record in records:
        grouped[(record["waterbody_key"], record["scientific_name"])].append(record)
    eligible = []
    for group in grouped.values():
        if len(group) == 1:
            eligible.extend(group)
        else:
            report["ambiguous_lake_species_records"] += len(group)
    return eligible, report


def load_policy(path):
    policy = json.loads(path.read_text())
    if policy.get("correction_mode", "exclude") not in ("exclude", "separate"):
        raise ValueError("Correction regimes must be excluded or kept separate")
    if (
        policy["species"] != ["Perca fluviatilis", "Rutilus rutilus"]
        or policy["metric"] != "npueBo"
        or policy["source_method"] != "Stand"
        or policy["source_net_type"] != "Bnord12"
        or policy["same_source_region"] is not True
        or policy["same_calendar_month"] is not True
    ):
        raise ValueError("Unreviewed metric, species or method policy")
    if policy["percentile_cuts"] != [0.1, 0.25, 0.75, 0.9]:
        raise ValueError("Unreviewed classification boundaries")
    if type(policy["min_peer_lakes"]) is not int or policy["min_peer_lakes"] < 20:
        raise ValueError("At least twenty distinct peer lakes required by research guard")
    ratios = policy["similarity_ratios"]
    if len(ratios) != 2 or not 1 < ratios[0] < ratios[1] <= 2:
        raise ValueError("Invalid sensitivity ratios")
    if not date.fromisoformat(policy["reference_start"]) <= date.fromisoformat(policy["as_of"]):
        raise ValueError("Invalid reference period")
    return policy


def run(directory, population_db, policy_path):
    policy = load_policy(policy_path)
    manifest = json.loads((directory / "manifest.json").read_text())
    used = ("se-nors.json", "se-nors-sites.csv", "se-nors-metadata.csv")
    for name in used:
        if digest(directory / name) != manifest["assets"][name]["sha256"]:
            raise ValueError("Source snapshot checksum mismatch")
    with sqlite3.connect(f"file:{population_db.resolve()}?mode=ro", uri=True) as db:
        for name in used[:2]:
            registered = json.loads(
                db.execute("SELECT payload FROM sources WHERE id=?", (name,)).fetchone()[0]
            )
            if registered["sha256"] != manifest["assets"][name]["sha256"]:
                raise ValueError("Population evidence is from another snapshot")
        ids = dict(db.execute("SELECT source_row,id FROM evidence WHERE source_id='se-nors.json'"))
    records, report = prepare_records(directory, ids, policy)
    profiles = []
    for record in records:
        comparisons = [
            compare(record, records, ratio, policy) for ratio in policy["similarity_ratios"]
        ]
        levels = [c["relative_catch_class"] for c in comparisons]
        stable = levels[0] is not None and levels[0] == levels[1]
        profiles.append(
            {
                **record,
                "comparisons": comparisons,
                "sensitivity_agreement": stable,
                "review_candidate_level": levels[0] if stable else None,
                "population_level": None,
                "eligible_for_index": False,
            }
        )
    report["profiles"] = len(profiles)
    report["source_corrected_profiles"] = sum(
        p["correction_regime"] == "source_corrected" for p in profiles
    )
    corrected = [p for p in profiles if p["correction_regime"] == "source_corrected"]
    report["source_corrected_max_peer_lakes"] = max(
        (p["comparisons"][1]["peer_lakes"] for p in corrected), default=0
    )
    report["source_corrected_comparisons_with_class"] = sum(
        p["comparisons"][1]["relative_catch_class"] is not None for p in corrected
    )
    report["broad_comparisons_with_class"] = sum(
        p["comparisons"][1]["relative_catch_class"] is not None for p in profiles
    )
    report["stable_review_candidates"] = sum(p["sensitivity_agreement"] for p in profiles)
    report["population_levels_assigned"] = 0
    return {
        "policy": policy,
        "policy_sha256": digest(policy_path),
        "population_input_sha256": digest(population_db),
        "source_assets": {name: manifest["assets"][name] for name in used},
        "summary": dict(report),
        "profiles": profiles,
    }


def markdown(result):
    summary = result["summary"]
    lines = [
        "# Проверка относительных уровней по NORS",
        "",
        "Исследовательский результат: это классы улова среди обследованных озёр, "
        "где вид записан в источнике. Уровни популяции и баллы индекса не назначены.",
        "",
        f"Дата оценки: {result['policy']['as_of']}. Период: "
        f"{result['policy']['reference_start']}–{result['policy']['as_of']}.",
        f"Подходящих обследований: {summary['profiles']}; расширенных сравнений "
        f"с классом: {summary['broad_comparisons_with_class']}; совпадающих классов "
        f"при двух настройках сходства: {summary['stable_review_candidates']}.",
        f"Профилей с исходным флагом коррекции: {summary['source_corrected_profiles']}; "
        "они сравниваются только внутри своей группы, без смешивания с показателями "
        "без флага. Общая формула коррекции по одному флагу не предполагается.",
        "",
        "Минимум 20 других озёр и отношения размеров 1,5/2 — рабочие параметры "
        "эксперимента, не утверждённая продуктовая методика. Большинство строгих "
        "сравнений не имеют достаточного числа озёр. Совпадение двух классов "
        "само по себе не доказывает достоверность популяционной оценки.",
        "",
        "| Исходный водоём | Вид | Дата обследования | Класс для ревью | "
        "Озёр в строгой/расширенной группе |",
        "| --- | --- | --- | ---: | ---: |",
    ]
    for profile in result["profiles"]:
        if profile["sensitivity_agreement"]:
            counts = "/".join(str(c["peer_lakes"]) for c in profile["comparisons"])
            lake = profile["waterbody_key"].replace("|", "\\|")
            lines.append(
                f"| {lake} | {profile['scientific_name']} | "
                f"{profile['observed_date']} | {profile['review_candidate_level']} | "
                f"{counts} |"
            )
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, default=Path("research-data/population"))
    parser.add_argument(
        "--population-db", type=Path, default=Path("research-data/population.sqlite")
    )
    parser.add_argument(
        "--policy", type=Path, default=Path(__file__).with_name("nors_cohort_policy.json")
    )
    parser.add_argument(
        "--output", type=Path, default=Path("research-data/nors-cohort-review.json")
    )
    parser.add_argument("--report", type=Path, default=Path("research-data/nors-cohort-review.md"))
    args = parser.parse_args()
    result = run(args.directory, args.population_db, args.policy)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    args.report.write_text(markdown(result))
    print(json.dumps(result["summary"], ensure_ascii=False))
