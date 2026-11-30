import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research import noaa_2010_2014_sessions as adapter
from tools.bite_research.tests.test_noaa_unmapped_target_frequency import catch, trip

TARGETS = json.loads(adapter.REVIEW.read_text())["targets"]
ROOT = Path(__file__).resolve().parents[3]


def sample(**changes):
    row = trip(
        "1123420120114001",
        year="2012",
        prim1="8835430201",
        prim1_common="PINFISH",
        prim2="",
        prim2_common="",
        **changes,
    )
    row.pop("imp_rec", None)
    return row


def normalize(t=None, c=None):
    source = t or sample()
    return adapter.normalize_partition([source], [c or catch(source["id_code"])], 2012, 1, TARGETS)[
        0
    ]


class ProtocolTests(unittest.TestCase):
    def test_interviewer_role_and_dock_duration_not_completion_or_exposure(self):
        row = normalize(
            sample(
                compflag="1",
                hrs_dtd="15",
                license="SYNTHETIC_PRIVATE_LICENSE",
                celltype="3",
                add_hrs="1",
            )
        )
        self.assertFalse(row["rate_ready"])
        self.assertEqual(row["effort"], 2.5)
        self.assertEqual(row["context"]["source_dock_to_dock_hours"], 15)
        self.assertEqual(row["context"]["source_interviewer_role_meaning"], "primary")
        self.assertNotIn("SYNTHETIC_PRIVATE_LICENSE", json.dumps(row))
        self.assertFalse(row["context"]["license_values_exported"])

    def test_missing_fishing_hours_never_filled_from_dock_hours(self):
        t = sample(hrs_dtd="10")
        t.pop("hrsf")
        row = normalize(t)
        self.assertFalse(row["rate_ready"])
        self.assertIsNone(row["effort"])
        self.assertEqual(sum(r["source_unadjusted_count"] for r in row["outcomes"].values()), 1)

    def test_absent_imputation_column_original_year_proof_and_unknown_stage(self):
        row = normalize()
        self.assertTrue(row["rate_ready"])
        protocol = row["context"][adapter.PROTOCOL_NS]
        self.assertEqual(protocol["source_trip_imp_status"], "unknown_absent_column")
        self.assertEqual(protocol["source_original_collection_year"], 2012)
        self.assertTrue(protocol["strict_observed_qualified"])
        self.assertEqual(
            protocol["typical_groups_by_taxon"], {"Lagodon rhomboides": "mixed_feeders"}
        )

    def test_conflicting_identity_keeps_nonready_record_without_forced_species(self):
        t = sample()
        t["prim1_common"] = "PORGY GENUS"
        row = normalize(t)
        self.assertFalse(row["rate_ready"])
        self.assertEqual(row["target_taxa"], [])
        self.assertTrue(row["context"][adapter.PROTOCOL_NS]["unreviewed_target_identity_parts"])

    def test_unsupported_partition_fields_retained_unknown_not_zero(self):
        row = normalize(sample(month=""))
        self.assertEqual(row["kind"], "angling_report")
        self.assertFalse(row["rate_ready"])
        self.assertIsNone(row["local_date"])
        self.assertIsNone(row["context"]["individual_unadjusted_total"])
        self.assertEqual(next(iter(row["outcomes"].values()))["source_unadjusted_count"], 1)
        self.assertIsNone(next(iter(row["outcomes"].values()))["count"])

    def test_other_person_catch_form_not_individual_zero(self):
        t = sample(catch="3")
        c = catch(t["id_code"])
        c.update(tot_cat="0", claim_unadj="0", harvest_unadj="0", release_unadj="0")
        row = normalize(t, c)
        self.assertFalse(row["rate_ready"])
        self.assertIsNone(row["context"]["individual_unadjusted_total"])
        self.assertTrue(all(o["count"] is None for o in row["outcomes"].values()))

    def test_source_state_jurisdiction_not_site_host_or_anglerpoint(self):
        row = normalize(sample(st="15"))
        self.assertEqual(row["country"], "US")
        self.assertEqual(row["region"], "Oceania")
        self.assertEqual(
            row["context"]["source_country_role"],
            "intercept_jurisdiction_not_verified_fishing_location",
        )
        unknown = normalize(sample(st="99"))
        self.assertIsNone(unknown["country"])
        self.assertEqual(unknown["region"], "Unresolved")

    def test_bycatch_is_not_intent_and_generic_mullet_not_forced(self):
        t = sample()
        t.update(prim1="8836010000", prim1_common="MULLET FAMILY")
        self.assertEqual(
            adapter.normalize_partition([t], [catch(t["id_code"])], 2012, 1, TARGETS), []
        )

    @unittest.skipUnless(
        (ROOT / "research-data/noaa-2010-2014-pilot-20261130/ps_2010_2014_csv.zip").exists(),
        "Ignored source cache absent",
    )
    def test_changed_original_archive_custom_data_root_before_factory(self):
        review = json.loads(adapter.REVIEW.read_text())
        with tempfile.TemporaryDirectory() as tmp:
            data = Path(tmp)
            for pin in review["pins"]:
                relative = Path(pin["path"])
                if relative.parts[0] == "research-data":
                    destination = data.joinpath(*relative.parts[1:])
                    destination.parent.mkdir(parents=True, exist_ok=True)
                    destination.write_bytes((ROOT / relative).read_bytes())
            (data / adapter.JOB / "ps_2010_2014_csv.zip").write_bytes(b"changed")
            calls = []
            with self.assertRaises(ValueError):
                adapter.load_batch(ROOT, lambda *a, **k: calls.append(a), data_root=data)
            self.assertEqual(calls, [])
