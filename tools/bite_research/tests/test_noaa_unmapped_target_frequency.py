import csv
import io
import unittest
import zipfile

from tools.bite_research.noaa_recent_pilot import CORE_FIELDS, PROTOCOL_FIELDS
from tools.bite_research.noaa_unmapped_target_frequency import (
    archive_counts,
    generic_reason,
    observed_provenance,
)


def trip(identifier="1123420250114001", **changes):
    return {
        **dict.fromkeys(CORE_FIELDS | PROTOCOL_FIELDS, ""),
        "id_code": identifier,
        "year": "2025",
        "wave": "1",
        "month": "1",
        "st": "12",
        "hrsf": "2.5",
        "celltype": "1",
        "catch": "1",
        "sep_fish": "8",
        "cntrbtrs": "1",
        "gear": "1",
        "mode_fx": "7",
        "prim1": "8835400101",
        "prim1_common": "PINFISH",
        "prim2": "8835400101",
        "prim2_common": "PINFISH",
        "prt_code": "1123420250114001",
        "imp_rec": "0",
        **changes,
    }


def catch(identifier):
    return {
        "id_code": identifier,
        "sp_code": "OTHER_BYCATCH",
        "common": "NOT TARGET",
        "tot_cat": "1",
        "claim_unadj": "0",
        "harvest_unadj": "1",
        "release_unadj": "0",
        "imp_rec": "0",
    }


def archive(trips):
    result = io.BytesIO()
    with zipfile.ZipFile(result, "w") as z:
        for name, rows in [("trip", trips), ("catch", [catch(t["id_code"]) for t in trips])]:
            out = io.StringIO()
            writer = csv.DictWriter(out, fieldnames=list(rows[0]))
            writer.writeheader()
            writer.writerows(rows)
            z.writestr(name + "_20251.csv", out.getvalue())
    return result.getvalue()


class FrequencyTests(unittest.TestCase):
    def test_generic_and_tilapia_not_promoted_to_species(self):
        for label, code in [
            ("TILAPIA", "8835610499"),
            ("MULLET FAMILY", "8836010000"),
            ("FISH GENUS", "1234567800"),
        ]:
            self.assertIsNotNone(generic_reason({"source_label": label, "source_code": code}))
        self.assertIsNone(generic_reason({"source_label": "PINFISH", "source_code": "8835430201"}))

    def test_repeated_target_declarations_not_two_units_or_bycatch_intent(self):
        rows, audit = archive_counts(archive([trip()]), 2025)
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["source_label"], "PINFISH")
        self.assertEqual(rows[0]["raw_target_interviews"], 1)
        self.assertEqual(audit["interview_units"], 1)

    def test_shared_party_not_multiple_independent_clusters(self):
        rows, _ = archive_counts(archive([trip(), trip("1123420250114002")]), 2025)
        self.assertEqual(rows[0]["raw_target_interviews"], 2)
        self.assertEqual(rows[0]["raw_party_clusters"], 1)
        self.assertEqual(rows[0]["strict_ready_observed_party_clusters"], 1)

    def test_borrowed_year_and_imputed_not_observed_new_year(self):
        self.assertFalse(
            observed_provenance(
                trip("1123420240114001"), {"observed_explicit_zero"}, {"local_date": None}, 2025
            )
        )
        self.assertFalse(
            observed_provenance(
                trip(imp_rec="1"), {"observed_explicit_zero"}, {"local_date": "2025-01-14"}, 2025
            )
        )
        self.assertFalse(
            observed_provenance(trip(), {"imputed"}, {"local_date": "2025-01-14"}, 2025)
        )

    def test_absent_imputation_flag_with_original_year_date_proof(self):
        t = trip()
        t.pop("imp_rec")
        self.assertTrue(
            observed_provenance(t, {"unknown_absent_column"}, {"local_date": "2025-01-14"}, 2025)
        )
        self.assertFalse(
            observed_provenance(t, {"unknown_absent_column"}, {"local_date": None}, 2025)
        )

    def test_missing_trip_catch_pair_rejected(self):
        bad = io.BytesIO()
        with zipfile.ZipFile(bad, "w") as z:
            z.writestr("trip_20251.csv", "id_code,year,wave,month,st,hrsf,prim1,prim2\n")
        with self.assertRaises(ValueError):
            archive_counts(bad.getvalue(), 2025)
