"""Factory grain/exposure and venue-bound geography remain honest in the UKCP bridge."""

import copy
import hashlib
import json
import unittest

from tools.bite_research.tests.test_uk_carp_cohort import PROFILE, RULES, row
from tools.bite_research.uk_carp_bridge import bridge_rows, venue_country
from tools.bite_research.uk_carp_cohort import canonicalize, rule_scope


def factory(source, key, kind, region, waterbody, **values):
    return {
        "source_id": source,
        "unit_key": key,
        "kind": kind,
        "region": region,
        "waterbody_key": waterbody,
        **values,
    }


def canonical(*rows):
    return canonicalize(list(rows), rule_scope(RULES), PROFILE)[0]


class UKCarpBridgeTests(unittest.TestCase):
    def test_factory_types_and_E1_units_are_not_48h(self):
        records, audit = bridge_rows(
            canonical(row(), row("two", kind="single"), row("three", kind="ambiguous")), factory
        )
        self.assertEqual(
            [r["kind"] for r in records],
            ["competition_team", "angling_session", "competition_entry"],
        )
        self.assertEqual(
            [r["effort_unit"] for r in records],
            ["source_reported_pair_event", "source_reported_individual_event", None],
        )
        self.assertEqual([r["effort"] for r in records], [1, 1, None])
        self.assertFalse(any(r["rate_ready"] for r in records))
        self.assertEqual(audit["quota_added"], 0)
        self.assertTrue(all(r["local_date"] is None for r in records))

    def test_kg_not_fishcounts_and_zero_not_no_bites(self):
        records, _ = bridge_rows(canonical(row(pounds=0, ounces=0)), factory)
        result = records[0]["outcomes"]["eligible_competition_weight"]
        self.assertEqual(result["mass_kg"], 0)
        self.assertIsNone(result["count"])
        self.assertTrue(result["explicit_zero_eligible_score"])
        self.assertIn("not_no_bites", result["zero_semantics"])

    def test_only_reviewed_common_target_scope_gives_typical_mixed_override(self):
        rows = canonical(row(), row("two"))
        rows[1]["target_scope"]["competition_eligibility"]["source_rule"] = "BCAC rule6.22"
        records, _ = bridge_rows(rows, factory)
        self.assertEqual(records[0]["target_group_override"], "mixed_feeders")
        self.assertIsNone(records[1]["target_group_override"])
        self.assertEqual(records[1]["target_taxa"], [])
        self.assertGreater(records[1]["outcomes"]["eligible_competition_weight"]["mass_kg"], 0)

    def test_threshold_and_partial_masks_are_preserved(self):
        records, _ = bridge_rows(
            canonical(row(pounds=1, ounces=0, full=False, direct=False)), factory
        )
        result = records[0]
        self.assertIn(
            "published_weight_conflicts_with_current_minimum_eligibility_threshold", result["flags"]
        )
        self.assertIn("positive_only_partial_roster_not_zero_for_omitted_entries", result["flags"])
        self.assertEqual(result["effort"], 1)
        self.assertEqual(result["context"]["nominal_time_context"]["reported_format_hours"], 48)
        self.assertIn("nominal", result["context"]["nominal_time_context"]["format_evidence"])

    def test_GB_requires_matched_source_venue_not_company_address(self):
        record = canonical(row())[0]
        value = {
            "@type": "SportsEvent",
            "url": record["source_binding"]["source_url"],
            "startDate": "2026-10-23",
            "endDate": "2026-10-25",
            "location": {"name": "Public synthetic lake", "address": {"addressCountry": "GB"}},
        }

        def source(v):
            raw = ('<script type="application/ld+json">' + json.dumps(v) + "</script>").encode()
            record["source_binding"]["source_asset_sha256"] = hashlib.sha256(raw).hexdigest()
            return raw

        proof = venue_country(source(value), record)
        self.assertEqual(proof["country"], "GB")
        records, _ = bridge_rows(
            [record], factory, country_proofs={record["canonical_event_sha256"]: proof}
        )
        self.assertEqual(records[0]["country"], "GB")
        company = {"@type": "Organization", "address": {"addressCountry": "GB"}}
        self.assertIsNone(venue_country(source(company), record))
        other = copy.deepcopy(value)
        other["url"] = "https://example.invalid/another-event"
        self.assertIsNone(venue_country(source(other), record))
        records, _ = bridge_rows([record], factory)
        self.assertIsNone(records[0]["country"])
        self.assertEqual(records[0]["region"], "Unresolved")

    def test_country_source_SHA_and_duplicate_unit_guards(self):
        record = canonical(row())[0]
        with self.assertRaises(ValueError):
            venue_country(b"changed", record)
        with self.assertRaises(ValueError):
            bridge_rows([record, copy.deepcopy(record)], factory)

    def test_context_keeps_event_actor_groups_and_no_pair_member_split(self):
        records, _ = bridge_rows(canonical(row()), factory)
        self.assertEqual(len(records), 1)
        context = records[0]["context"]
        self.assertTrue(context["validation_group_event_hash"])
        self.assertTrue(context["validation_group_typed_reported_actor"])
        self.assertEqual(context["pair_member_to_single_links"], "unknown_not_inferred")


if __name__ == "__main__":
    unittest.main()
