"""Load a bounded, manually reviewed carp-diary pilot without guessing totals."""

import copy
import hashlib
import json
from pathlib import Path


def load_review(data_root, registry_path=None):
    path = Path(registry_path or Path(__file__).with_name("carp_five_review_20261130.json"))
    registry = json.loads(path.read_text())
    root = Path(data_root)
    for asset in registry["assets"]:
        data = (root / asset["path"]).read_bytes()
        if len(data) != asset["bytes"] or hashlib.sha256(data).hexdigest() != asset["sha256"]:
            raise ValueError("Source asset pin mismatch")
    return copy.deepcopy(registry["facts"])
