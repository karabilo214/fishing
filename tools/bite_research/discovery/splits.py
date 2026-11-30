"""Independent validation splits: by waterbody, region, study source and forward in time."""

from __future__ import annotations

import numpy as np

SCHEMES = ("waterbody", "region", "source", "time")


def group_folds(groups: np.ndarray):
    """Leave-one-group-out folds: every test group is absent from its training data."""
    labels = sorted(set(groups.tolist()))
    return [
        (label, np.flatnonzero(groups != label), np.flatnonzero(groups == label))
        for label in labels
    ]


def time_folds(order: np.ndarray, groups: np.ndarray, min_train_fraction=0.25):
    """Forward chaining: test periods are strictly later than every training row.

    The period is the calendar year when at least two years exist, otherwise the date.
    Rows without a date never enter time folds.
    """
    dated = np.array([bool(v) for v in order])
    years = sorted({v[:4] for v in order[dated]})
    keys = np.array([v[:4] if len(years) >= 2 else v for v in order])
    periods = sorted(set(keys[dated].tolist()))
    total = int(dated.sum())
    folds = []
    for period in periods[1:]:
        train = np.flatnonzero(dated & (keys < period))
        test = np.flatnonzero(dated & (keys == period))
        if len(train) < min_train_fraction * total and period != periods[-1]:
            continue
        if len(train) and len(test):
            folds.append((period, train, test))
    return folds


def folds_for(frame, scheme, policy):
    """Return (folds, reason). Reason is None when the scheme is usable."""
    if scheme == "time":
        folds = time_folds(frame.order, frame.groups["date"])
        return (folds, None) if len(folds) >= 2 else ([], "fewer_than_two_forward_folds")
    groups = frame.groups[scheme]
    distinct = len(set(groups.tolist()))
    minimum = policy["min_groups_per_scheme"] if scheme == "waterbody" else 2
    if distinct < minimum:
        return [], f"{distinct}_groups_below_minimum_{minimum}"
    return group_folds(groups), None
