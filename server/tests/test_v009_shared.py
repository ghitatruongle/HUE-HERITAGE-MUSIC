import json
from pathlib import Path

import pytest

from app.services.freestyle_scorer import score_freestyle_anchors


def test_shared_freestyle_cases():
    cases = json.loads((Path(__file__).parents[2] / "app/test/fixtures/freestyle_009.json").read_text())
    assert len(cases) >= 24
    for case in cases:
        result = score_freestyle_anchors(case["ref"], case["take"])
        assert result["score"] == case["score"], case["name"]
        assert result["C"] == pytest.approx(case["coverage"])
    result = score_freestyle_anchors([0, 1, 2, 3], [0, 1, float("nan"), float("inf")])
    assert result["score"] is None
    assert score_freestyle_anchors([0, 1, 2], [0, 1, 2], 0)["C"] == 1
