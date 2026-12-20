import io
import json
import wave
from pathlib import Path

import numpy as np
import pytest

from app.services import compare_service, freestyle_scorer, lesson_service, scale_service


def _tone_wav(freqs_and_durs, sr=16000, amp=0.35, click_start=False):
    chunks = []
    if click_start:
        click = np.zeros(int(sr * 0.4), dtype=np.float32)
        click[80:95] = 0.9
        chunks.append(click)
    phase = 0.0
    for freq, dur in freqs_and_durs:
        n = int(round(sr * dur))
        t = np.arange(n, dtype=np.float32) / sr
        if freq <= 0:
            chunks.append(np.zeros(n, dtype=np.float32))
        else:
            phases = phase + 2.0 * np.pi * freq * t
            phase = float(phases[-1]) if len(phases) else phase
            chunks.append((amp * np.sin(phases)).astype(np.float32))
    y = np.concatenate(chunks)
    pcm = np.clip(y * 32767.0, -32768, 32767).astype("<i2")
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())
    return buf.getvalue()


def test_freestyle_scorer_matches_kiem_thu_json():
    path = Path(__file__).resolve().parents[2] / "docs" / "GHM_Vocal_V1_Preview" / "kiem_thu.json"
    if not path.exists():
        pytest.skip("kiem_thu.json not present")
    data = json.loads(path.read_text(encoding="utf-8"))
    ref = data["reference_cents"]
    for case in data["cases"]:
        res = freestyle_scorer.score_freestyle_anchors(ref, case["take"])
        assert res["score"] == case["expected_score"], case["id"]


def test_compare_service_preserves_local_octave_jump_and_handles_global_octave_lock():
    seq_ref = [(220.0, 0.55), (261.63, 0.55), (293.66, 0.55), (329.63, 0.55), (293.66, 0.55)]
    seq_local_oct = [(220.0, 0.55), (261.63, 0.55), (587.33, 0.55), (329.63, 0.55), (293.66, 0.55)]
    seq_global_oct = [(440.0, 0.55), (523.25, 0.55), (587.33, 0.55), (659.25, 0.55), (587.33, 0.55)]

    ref_wav = _tone_wav(seq_ref)
    res_local = compare_service.compare(ref_wav, _tone_wav(seq_local_oct), mode="standard")
    assert any(n.get("verdict_code") == "octave" for n in res_local["notes"])

    res_global = compare_service.compare(ref_wav, _tone_wav(seq_global_oct), mode="freestyle")
    assert res_global["metrics"]["mode"] == "freestyle"
    assert res_global["metrics"]["score"] >= 85.0
    assert abs(res_global["metrics"]["key_shift_cents"] - 1200.0) <= 60.0


def test_compare_service_click_resilient_onset_trim_and_quality_gates():
    seq = [(220.0, 0.5), (261.63, 0.5), (293.66, 0.5), (329.63, 0.5)]
    ref_wav = _tone_wav(seq)
    clicked_user = _tone_wav(seq, click_start=True)
    res_clean = compare_service.compare(ref_wav, _tone_wav(seq))
    res_click = compare_service.compare(ref_wav, clicked_user)
    assert res_click["metrics"]["score"] >= res_clean["metrics"]["score"] - 15.0

    quiet = _tone_wav([(220.0, 0.8), (261.63, 0.8)], amp=0.002)
    with pytest.raises(compare_service.CompareEmptyError) as exc_info:
        compare_service.compare(ref_wav, quiet)
    assert exc_info.value.code == "too_quiet"

    clipped = _tone_wav(seq, amp=1.5)
    res_clip = compare_service.compare(ref_wav, clipped)
    assert res_clip["metrics"]["quality_status"] == "retry_recording"
    assert "clipped" in res_clip["metrics"]["quality_issues"]


def test_scale_service_octave_normalize_and_speaker_token_strip():
    ref = scale_service.get_scale("bac")
    freqs = scale_service.transposed_frequencies(ref, 0)
    full_seq = freqs + list(reversed(freqs[:-1]))
    events = []
    for f in full_seq:
        events.append((f * 0.5, scale_service.NOTE_SECONDS))
        events.append((0.0, scale_service.GAP_SECONDS))
    user_oct_down = _tone_wav(events)
    res = scale_service.practice_scale("bac", user_oct_down, transpose=0, octave_normalize=True)
    assert res["octave_shift"] == 1
    assert res["score"] >= 70.0

    cleaned = lesson_service._strip_speaker_tokens(["(Nữ):", "Chiều", "[Nam]", "lên", "Bến", "Ngự"])
    assert cleaned == ["Chiều", "lên", "Bến", "Ngự"]
