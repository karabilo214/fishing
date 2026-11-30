"""Structured fields give partial evidence without implicit counts or targets."""

import copy
import unittest

from tools.bite_research.fishingsib_preparation import parse_catch, prepare


def row(catch, method="спиннинг", **context):
    return {
        "source_id": "fishingsib2026",
        "unit_key": "123",
        "local_date": None,
        "context": {"source_fields": {"catch": catch, "method": method}, **context},
    }


class StructuredFieldsTests(unittest.TestCase):
    def test_missing_photos_descriptions_and_absence_not_zero(self):
        for text in (None, "", "На фото", "Сойдёт", "Пусто", "Отсутствует", "Не ноль!", 'Не "0"!'):
            with self.subTest(text=text):
                facts = parse_catch(text)
                self.assertNotEqual(facts["status"], "explicit_numeric_zero")
                self.assertNotIn("whole_field_count", facts)
        self.assertEqual(parse_catch("НУЛЬ!!!")["whole_field_count"]["value"], 0)

    def test_taxon_and_mass_do_not_imply_one_fish(self):
        for text in ("Судак", "Щука 5,2", "Окунь 537", "2.820кг.", "59"):
            with self.subTest(text=text):
                facts = parse_catch(text)
                self.assertEqual(facts["counts"], [])
                self.assertNotIn("whole_field_count", facts)

    def test_exact_components_not_whole_count_and_life_stage_form_retained(self):
        facts = parse_catch("22 плотвы,20 уклеек,6 подьязков,4 окуня и бонусный карась.")
        self.assertEqual([v["quantity"]["value"] for v in facts["counts"]], [4, 22, 20, 6])
        self.assertNotIn("whole_field_count", facts)
        juvenile = parse_catch("17 подлещиков")
        self.assertEqual(juvenile["caught_label_forms"][0]["source_form"], "подлещиков")

    def test_taxon_suffix_count_not_duplicated_as_unit_count(self):
        facts = parse_catch("Плотва 39 шт.")
        self.assertEqual(len(facts["counts"]), 1)
        self.assertEqual(facts["counts"][0]["quantity"]["value"], 39)

    def test_ranges_and_mass_bounds_not_averaged(self):
        facts = parse_catch("40-45 уклеек, 6 окуньков")
        self.assertIn(
            {"kind": "range", "min": 40, "max": 45}, [c["quantity"] for c in facts["counts"]]
        )
        facts = parse_catch("17 карасей до 700 гр.")
        self.assertEqual(facts["counts"][0]["quantity"]["value"], 17)
        self.assertEqual(facts["masses"][0]["quantity"]["kind"], "bound")
        self.assertEqual(facts["masses"][0]["scope"], "fish_size_bound_not_bag")
        mass_range = parse_catch("зеркальный карп 8-10кг")["masses"][0]["quantity"]
        self.assertEqual((mass_range["value_kg"], mass_range["max_kg"]), (8, 10))

    def test_approximate_mass_and_pictured_subset_scope(self):
        facts = parse_catch("Около 5 кг.")
        self.assertEqual(facts["masses"][0]["quantity"]["kind"], "approximate")
        facts = parse_catch("На фото 1.2 кг")
        self.assertEqual(facts["masses"][0]["scope"], "pictured_subset_not_verified_whole_catch")

    def test_fate_grammatical_singular_does_not_count(self):
        facts = parse_catch("Отпущен.")
        self.assertEqual(facts["counts"], [])
        self.assertEqual(facts["fates"][0]["scope"], "all_reported_catch")
        self.assertEqual(
            parse_catch("Судак отпущен")["fates"][0]["scope"], "partial_or_taxon_scope_unresolved"
        )

    def test_multi_day_person_components_never_expanded(self):
        source = row("Первый день 46 окуньков и 2 щучки. Второй день 37 окуньков.")
        output, audit = prepare([source])
        self.assertEqual(len(output), 1)
        self.assertIn("multiple_stages_or_days", output[0]["catch_facts"]["ambiguities"])
        self.assertEqual(audit["masks"]["independent_session_quota"], 0)

    def test_method_no_target_and_no_private_fields_exported(self):
        source = row("5 судаков", "спиннинг; донная удочка")
        source["context"]["source_fields"].update(place="PRIVATE_LOCATION", weather="PRIVATE_NAME")
        before = copy.deepcopy(source)
        output, audit = prepare([source])
        self.assertEqual(source, before)
        self.assertEqual(output[0]["methods"], ["bottom_rod", "spinning"])
        self.assertFalse(output[0]["use_masks"]["explicit_target_available"])
        self.assertNotIn("PRIVATE_LOCATION", str(output))
        self.assertNotIn("PRIVATE_NAME", str(output))
        self.assertEqual(audit["masks"]["reported_exact_taxon_count_component"], 1)

    def test_conflicting_snapshot_does_not_discard_every_fact(self):
        output, _ = prepare([row("2 окуня", alternate_fields=[{"catch": "3 окуня"}])])
        self.assertFalse(output[0]["use_masks"]["canonical_source_snapshot_consistent"])
        self.assertTrue(output[0]["use_masks"]["reported_exact_taxon_count_component"])

    def test_mass_total_and_species_components_never_summed(self):
        facts = parse_catch("41 кг, 50 голов")
        self.assertEqual(len(facts["counts"]), 1)
        self.assertEqual(len(facts["masses"]), 1)
        self.assertNotIn("whole_field_count", facts)
        self.assertEqual(facts["counts"][0]["quantity"]["value"], 50)

    def test_empty_input(self):
        rows, audit = prepare([])
        self.assertEqual(rows, [])
        self.assertEqual(audit["reports"], 0)

    def test_approximate_count_and_mass_never_exact_points(self):
        for text in ("±40 карасиков", "Около 20 окуней"):
            facts = parse_catch(text)
            self.assertEqual(facts["counts"][0]["quantity"]["kind"], "approximate")
        for text in (
            "Чуть более 2 кг",
            "Чуть больше 2 кг",
            "4 кг с хвостиком",
            "4 кг. Примерно",
            "± 15 кг суммарно",
        ):
            facts = parse_catch(text)
            self.assertNotEqual(facts["masses"][0]["quantity"]["kind"], "point")

    def test_decimal_mass_is_not_trailing_integer_count(self):
        facts = parse_catch("Окунь 1.25 кг")
        self.assertEqual(facts["counts"], [])
        self.assertEqual(facts["masses"][0]["quantity"]["value_kg"], 1.25)

    def test_explicit_fate_numbers_retain_unknown_units_and_scope(self):
        facts = parse_catch("У меня 40 сорог(25 забрал, 15 отпустил)")
        numbers = [f for f in facts["fates"] if "reported_number" in f]
        self.assertEqual(
            {(f["fate"], f["reported_number"]) for f in numbers},
            {("retained", 25), ("released", 15)},
        )
        self.assertTrue(all(f["quantity_unit"] == "not_explicit" for f in numbers))
        facts = parse_catch("16шт, взял 7шт")
        number = next(f for f in facts["fates"] if "reported_number" in f)
        self.assertEqual(number["quantity_unit"], "fish_count")
