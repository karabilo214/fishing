"""Single actor names and live-bait prices do not resolve catch/exposure scope."""

import copy
import hashlib
import json
import unittest
from unittest.mock import patch

from tools.bite_research.kishinami_scope_review import (
    digest,
    load_review,
    staff_count_matches_angler,
    validate,
)
from tools.bite_research.kishinami_targets import fields, window


class ScopeTests(unittest.TestCase):
    def test_single_name_without_count_label_is_insufficient(self):
        self.assertFalse(staff_count_matches_angler({"釣り人": "staff A", "釣果": "140匹"}))

    def test_label_must_match_same_source_angler(self):
        self.assertTrue(
            staff_count_matches_angler({"釣り人": "店 A", "釣果": "【スタッフA】175匹"})
        )
        self.assertFalse(
            staff_count_matches_angler({"釣り人": "店 B", "釣果": "【スタッフA】175匹"})
        )

    def test_multiple_count_labels_not_collapsed(self):
        self.assertFalse(
            staff_count_matches_angler(
                {"釣り人": "店 A B", "釣果": "【スタッフA】10匹【スタッフB】20匹"}
            )
        )

    def test_changed_fields_fail_even_when_transport_hash_passes(self):
        with (
            patch("tools.bite_research.kishinami_scope_review.verify"),
            patch(
                "tools.bite_research.kishinami_scope_review.fields", return_value={"釣果": "wrong"}
            ),
        ):
            with self.assertRaises(ValueError):
                validate(b"cached", {"source_asset": {}, "source_fields_sha256": "0" * 64})

    def test_review_values_are_bound_to_structured_source_fields(self):
        narrative = "これは299匹で終了、今回の竿頭でした。"
        raw = (
            "<div class='co_box_s'>釣行日2025年3月22日(土)07:00～15:15</div>"
            "<div class='co_box_s'>釣り人A</div>"
            "<div class='co_box_s'>釣果【スタッフA】299匹</div>"
            f"<p>{narrative}</p>"
        ).encode()
        source = fields(raw)
        review = {
            "source_asset": {"bytes": len(raw), "sha256": hashlib.sha256(raw).hexdigest()},
            "source_fields_sha256": digest(json.dumps(source, sort_keys=True, ensure_ascii=False)),
            "narrative_sha256": digest(narrative),
            "count_scope": "individual_named_count_matches_angler",
            "source_quantity": 299,
            "date": "2025-03-22",
            "reported_clock": window(source["釣行日"]),
        }
        for field, value in (
            ("source_quantity", 300),
            ("date", "2025-03-23"),
            ("reported_clock", {"seconds": 1}),
        ):
            with self.subTest(field=field):
                changed = copy.deepcopy(review)
                changed[field] = value
                with self.assertRaises(ValueError):
                    validate(raw, changed)

    def test_missing_and_duplicate_selection_fail_before_io(self):
        with self.assertRaises(ValueError):
            load_review("/unused", catalogue={"selection": [], "reviews": [{"report_id": "1"}]})
        with self.assertRaises(ValueError):
            load_review(
                "/unused",
                catalogue={
                    "selection": [{"report_id": "1"}],
                    "reviews": [{"report_id": "1"}, {"report_id": "1"}],
                },
            )


if __name__ == "__main__":
    unittest.main()
