import copy
import csv
import hashlib
import io
import json
import tempfile
import unittest
import zipfile
from pathlib import Path

from tools.bite_research import noaa_2015_2019_mugil_addon as addon
from tools.bite_research.tests.test_noaa_unmapped_target_frequency import catch, trip

BASE_TARGETS = {
    **json.loads(addon.base.REVIEW.read_text())["targets"],
    **json.loads(
        (Path(__file__).resolve().parents[1] / "noaa_2015_2019_carp_channel_addon.json").read_text()
    )["targets"],
}
TARGETS = json.loads(addon.REVIEW.read_text())["targets"]


def combined():
    first = trip(
        "1123420170114001",
        year="2017",
        prim1="8835430201",
        prim1_common="PINFISH",
        prim2="8836010101",
        prim2_common="STRIPED MULLET",
    )
    second = trip(
        "1123420170114002",
        gear="2",
        year="2017",
        prim1="8836010102",
        prim1_common="WHITE MULLET",
        prim2="",
        prim2_common="",
    )
    first.pop("imp_rec")
    second.pop("imp_rec")
    catches = [catch(t["id_code"]) for t in [first, second]]
    for row in catches:
        row.pop("imp_rec")
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w") as archive:
        for year in range(2015, 2020):
            for wave in range(1, 7):
                for kind, rows in [("trip", [first, second]), ("catch", catches)]:
                    out = io.StringIO()
                    writer = csv.DictWriter(out, fieldnames=list(rows[0]))
                    writer.writeheader()
                    if year == 2017 and wave == 1:
                        writer.writerows(rows)
                    archive.writestr(f"{kind}_{year}{wave}.csv", out.getvalue())
    return output.getvalue()


def prepared():
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "source.zip"
        path.write_bytes(combined())
        baseline, _ = addon.base.prepare_archive(path, BASE_TARGETS, "source-sha")
        candidates, audit = addon.prepare(path, BASE_TARGETS, TARGETS, "source-sha")
    return baseline, candidates, audit


class AddonTests(unittest.TestCase):
    def test_one_shared_interview_not_new_and_same_party_not_independent_twice(self):
        baseline, candidates, audit = prepared()
        delta = audit["deltas_against_base"]
        self.assertEqual(delta["base_interviews"], 1)
        self.assertEqual(delta["addon_targeted_interviews"], 2)
        self.assertEqual(delta["shared_base_interviews"], 1)
        self.assertEqual(delta["new_interviews_against_base"], 1)
        self.assertEqual(delta["combined_ready_party_clusters"], 1)
        self.assertEqual(delta["additional_ready_party_clusters_against_base"], 0)
        self.assertEqual(len(baseline), 1)
        self.assertEqual(len(candidates), 2)
        self.assertEqual(sum(r["rate_ready"] for r in candidates), 1)
        self.assertTrue(
            all(
                r["context"][addon.NAMESPACE]["candidate_typical_group"] == "herbivores"
                for r in candidates
            )
        )

    def test_overlay_preserves_all_existing_fields_and_other_target(self):
        baseline, candidates, _ = prepared()
        before = copy.deepcopy(baseline)
        additions, overlays = addon.split(candidates, baseline, TARGETS, "source-sha")
        self.assertEqual(len(additions), 1)
        self.assertEqual(len(overlays), 1)
        self.assertEqual(baseline, before)
        addon.apply_overlays(baseline, overlays)
        self.assertEqual(baseline[0]["target_taxa"], ["Lagodon rhomboides", "Mugil cephalus"])
        for key, value in before[0].items():
            if key not in ["target_taxa", "context"]:
                self.assertEqual(baseline[0][key], value)
        for key, value in before[0]["context"].items():
            self.assertEqual(baseline[0]["context"][key], value)
        self.assertEqual(addon.split([candidates[0]], baseline, TARGETS, "source-sha"), ([], []))

    def test_late_bad_source_duplicate_missing_and_fabricated_taxon_rollback(self):
        baseline, candidates, _ = prepared()
        existing = copy.deepcopy(candidates)
        for r in existing:
            r["target_taxa"] = []
            r["context"].pop(addon.NAMESPACE)
        _, overlays = addon.split(candidates, existing, TARGETS, "source-sha")
        before = copy.deepcopy(existing)
        late = copy.deepcopy(overlays)
        late[1]["source_archive_sha256"] = "changed"
        invented = copy.deepcopy(overlays)
        invented[0]["target_taxa_additions"].append("unreviewed species")
        for wrong in [
            late,
            invented,
            [overlays[0], overlays[0]],
            [{**overlays[0], "unit_key": "missing"}],
        ]:
            with self.assertRaises(ValueError):
                addon.apply_overlays(existing, wrong)
            self.assertEqual(existing, before)

    def test_exact_mugil_not_generic_mullet_or_bycatch(self):
        with self.assertRaises(ValueError):
            addon.mixed.checked_targets(
                {
                    "source_target_codes": ["noaa_sp_code:8836010101"],
                    "source_target_labels": ["MULLET GENUS"],
                },
                TARGETS,
            )
        self.assertEqual(
            addon.mixed.checked_targets(
                {
                    "source_target_codes": ["noaa_sp_code:8836010000"],
                    "source_target_labels": ["MULLET FAMILY"],
                },
                TARGETS,
            ),
            {},
        )

    def test_semantic_profiles_allow_unrelated_parallel_additions_but_not_selected_change(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "repo"
            data = Path(tmp) / "different-cache"
            folder = root / "tools/bite_research"
            folder.mkdir(parents=True)
            data.mkdir()
            profiles = [
                {"scientific_name": t["scientific_name"], "group": "herbivores"}
                for t in TARGETS.values()
            ]
            mappings = [
                {
                    "source_code": code.removeprefix("noaa_sp_code:"),
                    "expected_source_label": t["source_label"],
                }
                for code, t in TARGETS.items()
            ]
            payload = {
                "targets": TARGETS,
                "pins": [],
                "identity_receipts": {},
                "semantic_profile_pins": [
                    {"scientific_name": p["scientific_name"], "entry_sha256": addon.digest(p)}
                    for p in profiles
                ],
                "semantic_mapping_pins": [
                    {"source_code": m["source_code"], "entry_sha256": addon.digest(m)}
                    for m in mappings
                ],
            }
            frozen = json.dumps(payload).encode()
            (data / "selection.json").write_bytes(frozen)
            review = {
                **payload,
                "frozen_selection_path": "research-data/selection.json",
                "frozen_selection_sha256": hashlib.sha256(frozen).hexdigest(),
            }
            (folder / "feeding_profiles.json").write_text(
                json.dumps({"profiles": profiles + [{"scientific_name": "unrelated"}]})
            )
            (folder / "noaa_target_review.json").write_text(json.dumps({"mappings": mappings}))
            addon.verify(root, data, review)
            profiles[0]["group"] = "changed"
            (folder / "feeding_profiles.json").write_text(json.dumps({"profiles": profiles}))
            with self.assertRaises(ValueError):
                addon.verify(root, data, review)
