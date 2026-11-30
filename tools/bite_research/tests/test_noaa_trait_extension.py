"""Taxonomy-only historical extension regression tests."""

import copy
import hashlib
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.noaa_trait_extension import (
    apply_overlays,
    checked_pins,
    split_extension,
    target_names,
)


def record(key="a", code="noaa_sp_code:8850030302", label="ATLANTIC MACKEREL"):
    return {
        "source_id": "noaa_mrip2022",
        "unit_key": key,
        "target_taxa": ["Clupea harengus"],
        "effort": 3600,
        "local_date": "2022-05-01",
        "outcomes": {"untouched": 2},
        "context": {
            "source_target_codes": [code],
            "source_target_labels": [label],
            "unknown": None,
        },
    }


class ExtensionTests(unittest.TestCase):
    def test_overlap_union_only_and_input_immutable(self):
        original = record()
        before = copy.deepcopy(original)
        additions, overlays = split_extension([original], [original])
        self.assertEqual(additions, [])
        self.assertEqual(original, before)
        apply_overlays([original], overlays)
        self.assertEqual(original["target_taxa"], ["Clupea harengus", "Scomber scombrus"])
        original.pop("target_taxa")
        before.pop("target_taxa")
        original["context"].pop("noaa_trait_extension_review")
        self.assertEqual(original, before)

    def test_new_rows_do_not_mutate_source(self):
        source = record()
        before = copy.deepcopy(source)
        additions, overlays = split_extension([source], [])
        self.assertEqual(source, before)
        self.assertEqual(overlays, [])
        self.assertIn("Scomber scombrus", additions[0]["target_taxa"])

    def test_alias_family_and_bycatch_do_not_create_intent(self):
        self.assertEqual(target_names(record(code="family", label="MULLET FAMILY")), [])
        row = record(code="other", label="OTHER")
        row["outcomes"] = {"Mugil cephalus": 5}
        self.assertEqual(target_names(row), [])
        with self.assertRaisesRegex(ValueError, "code/label"):
            target_names(record(label="MACKEREL GENUS"))

    def test_atomic_late_bad_destination_missing_duplicate_and_existing(self):
        base = [record(), record("b")]
        _, overlays = split_extension(base, base)
        variants = [overlays + [overlays[0]], [overlays[0], {**overlays[1], "unit_key": "missing"}]]
        for values in variants:
            dest = copy.deepcopy(base)
            before = copy.deepcopy(dest)
            with self.assertRaises(ValueError):
                apply_overlays(dest, values)
            self.assertEqual(dest, before)
        dest = copy.deepcopy(base)
        dest[1]["context"]["source_target_labels"] = ["CHANGED"]
        before = copy.deepcopy(dest)
        with self.assertRaises(ValueError):
            apply_overlays(dest, overlays)
        self.assertEqual(dest, before)
        with self.assertRaisesRegex(ValueError, "Duplicate destination"):
            split_extension(base, [base[0], base[0]])
        with self.assertRaisesRegex(ValueError, "Duplicate source"):
            split_extension([base[0], base[0]], [])
        apply_overlays(base, overlays)
        before = copy.deepcopy(base)
        with self.assertRaisesRegex(ValueError, "overwritten"):
            apply_overlays(base, overlays)
        self.assertEqual(base, before)

    def test_custom_data_root_and_sha_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            data = root / "custom"
            data.mkdir()
            (data / "evidence").write_bytes(b"proof")
            review = {
                "pins": [
                    {
                        "path": "research-data/evidence",
                        "sha256": hashlib.sha256(b"proof").hexdigest(),
                    }
                ]
            }
            checked_pins(review, root, data)
            (data / "evidence").write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "SHA changed"):
                checked_pins(review, root, data)
            (data / "evidence").unlink()
            with self.assertRaises(FileNotFoundError):
                checked_pins(review, root, data)

    def test_same_local_key_different_source_year_not_duplicate(self):
        first = record()
        second = record()
        second["source_id"] = "noaa_mrip2023"
        additions, overlays = split_extension([first, second], [first])
        self.assertEqual(len(additions), 1)
        self.assertEqual(additions[0]["source_id"], "noaa_mrip2023")
        self.assertEqual(len(overlays), 1)
