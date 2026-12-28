from __future__ import annotations

import statistics
import math
from typing import Optional

TOLERANCE_CENTS = 35.0
MAX_LOSS_CENTS = 200.0
LOSS_SPAN_CENTS = MAX_LOSS_CENTS - TOLERANCE_CENTS
ERROR_WEIGHT = 0.60
INTERVAL_WEIGHT = 0.40


def anchor_loss(err_cents: float) -> float:
    return min(1.0, max(0.0, (abs(float(err_cents)) - TOLERANCE_CENTS) / LOSS_SPAN_CENTS))


def _verdict_for_cents(err_cents: float) -> str:
    a = abs(err_cents)
    if a <= 35.0:
        return "ok"
    if a <= 65.0:
        return "minor"
    return "off"


def score_freestyle_anchors(
    ref_cents: list[float],
    take_cents: list[Optional[float]],
    principal_user_count: Optional[int] = None,
) -> dict:
    if len(ref_cents) != len(take_cents):
        raise ValueError("ref_cents and take_cents length mismatch")
    matched = [
        (idx, float(r), float(u))
        for idx, (r, u) in enumerate(zip(ref_cents, take_cents))
        if r is not None and u is not None and math.isfinite(r) and math.isfinite(u)
    ]
    adjacent = []
    for pos in range(1, len(matched)):
        i_prev, r_prev, u_prev = matched[pos - 1]
        i_cur, r_cur, u_cur = matched[pos]
        if i_cur == i_prev + 1:
            adjacent.append((i_prev, i_cur, r_prev, u_prev, r_cur, u_cur))

    n_ref = len(ref_cents)
    n_matched = len(matched)
    principal_user = n_matched if principal_user_count is None else max(n_matched, int(principal_user_count))
    denom = n_ref + principal_user
    coverage = (2.0 * n_matched / denom) if denom > 0 else 0.0

    if n_matched < 3 or len(adjacent) == 0:
        return {
            "score": None,
            "quality_status": "insufficient_evidence",
            "key_shift_cents": None,
            "E": None,
            "I": None,
            "C": round(coverage, 6),
            "matched": n_matched,
            "required_ref": n_ref,
            "principal_user": principal_user,
            "anchors": [],
        }

    diffs = [u - r for _, r, u in matched]
    shift = float(statistics.median(diffs))
    e_vals = [anchor_loss(u - r - shift) for _, r, u in matched]
    i_vals = [anchor_loss((u_cur - u_prev) - (r_cur - r_prev)) for _, _, r_prev, u_prev, r_cur, u_cur in adjacent]
    e_mean = sum(e_vals) / len(e_vals)
    i_mean = sum(i_vals) / len(i_vals)
    raw_score = 100.0 * coverage * (1.0 - ERROR_WEIGHT * e_mean - INTERVAL_WEIGHT * i_mean)
    score = round(max(0.0, min(100.0, raw_score)), 2)

    interval_err_by_idx: dict[int, float] = {}
    for _, i_cur, r_prev, u_prev, r_cur, u_cur in adjacent:
        interval_err_by_idx[i_cur] = round((u_cur - u_prev) - (r_cur - r_prev), 2)

    anchors = []
    for idx, r, u in matched:
        err = round(u - r - shift, 2)
        anchors.append(
            {
                "ref_index": idx,
                "err_cents": err,
                "interval_err_cents": interval_err_by_idx.get(idx),
                "verdict_code": _verdict_for_cents(err),
            }
        )

    return {
        "score": score,
        "quality_status": "ok",
        "key_shift_cents": round(shift, 2),
        "E": round(e_mean, 6),
        "I": round(i_mean, 6),
        "C": round(coverage, 6),
        "matched": n_matched,
        "required_ref": n_ref,
        "principal_user": principal_user,
        "anchors": anchors,
    }
