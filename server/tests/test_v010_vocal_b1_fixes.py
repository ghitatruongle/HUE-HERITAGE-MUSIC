import io
import wave

import numpy as np

from app.services import compare_service


def _wav_from_array(y, sr=16000):
    pcm = np.clip(y * 32767.0, -32768, 32767).astype("<i2")
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())
    return buf.getvalue()


def _synth_melody(freqs_durs, sr=16000, amp=0.35, vib_hz=0.0, vib_cents=0.0):
    chunks = []
    phase = 0.0
    t_all = 0.0
    for f, d in freqs_durs:
        n = int(round(sr * d))
        t = t_all + np.arange(n, dtype=np.float64) / sr
        if f <= 0:
            chunks.append(np.zeros(n, dtype=np.float32))
        else:
            inst = f * (2.0 ** ((vib_cents * np.sin(2.0 * np.pi * vib_hz * t)) / 1200.0)) if vib_hz > 0 else np.full(n, f)
            dph = 2.0 * np.pi * inst / sr
            ph = phase + np.cumsum(dph)
            phase = float(ph[-1]) if n else phase
            chunks.append((amp * np.sin(ph)).astype(np.float32))
        t_all += d
    return np.concatenate(chunks)


def _broadband_melody(freqs_durs, sr=16000, seed=11):
    rng = np.random.default_rng(seed)
    chunks = []
    phase = 0.0
    for f, d in freqs_durs:
        n = int(round(sr * d))
        t = np.arange(n, dtype=np.float64) / sr
        ph = phase + 2.0 * np.pi * f * t
        phase = float(ph[-1]) if n else phase
        sig = 0.28 * np.sin(ph)
        noise = rng.standard_normal(n) * 0.08
        chunks.append(np.clip(sig + noise, -0.95, 0.95).astype(np.float32))
    return np.concatenate(chunks)


def test_symmetric_v2_self_compare_with_vibrato_scores_high():
    seq = [(220.0, 0.6), (261.63, 0.6), (293.66, 0.6), (329.63, 0.6), (293.66, 0.6)]
    wav = _wav_from_array(_synth_melody(seq, vib_hz=5.5, vib_cents=40.0))
    r_std = compare_service.compare(wav, wav, mode="standard")
    r_fs = compare_service.compare(wav, wav, mode="freestyle")
    assert r_std["metrics"]["quality_status"] == "ok"
    assert r_std["metrics"]["score_valid"] is True
    assert r_std["metrics"]["score"] >= 98.0
    assert r_fs["metrics"]["quality_status"] == "ok"
    assert r_fs["metrics"]["score_valid"] is True
    assert r_fs["metrics"]["score"] >= 98.0


def test_reversed_phrase_rejected_without_leaking_score():
    seq = [(220.0, 0.55), (246.94, 0.55), (277.18, 0.55), (329.63, 0.55), (392.0, 0.55)]
    ref_y = _synth_melody(seq, vib_hz=5.0, vib_cents=20.0)
    rev_y = ref_y[::-1].copy()
    r_fs = compare_service.compare(_wav_from_array(ref_y), _wav_from_array(rev_y), mode="freestyle")
    m = r_fs["metrics"]
    assert m["quality_status"] == "retry_recording"
    assert "reversed_phrase" in m["quality_issues"]
    assert m["score_valid"] is False
    assert m["freestyle_score"] is None
    assert m["score"] == 0.0


def test_one_note_repeated_marks_flat_pitch_and_zeros_freestyle_score():
    seq = [(220.0, 0.55), (246.94, 0.55), (277.18, 0.55), (329.63, 0.55), (277.18, 0.55)]
    ref = _wav_from_array(_synth_melody(seq))
    flat = _wav_from_array(_synth_melody([(220.0, 2.75)]))
    r_fs = compare_service.compare(ref, flat, mode="freestyle")
    m = r_fs["metrics"]
    assert "flat_pitch" in m["quality_issues"]
    assert m["quality_status"] == "insufficient_evidence"
    assert m["score_valid"] is False
    assert m["freestyle_score"] is None
    assert m["score"] == 0.0


def test_too_quiet_flags_retry_recording():
    seq = [(220.0, 0.6), (261.63, 0.6), (293.66, 0.6), (329.63, 0.6)]
    ref = _wav_from_array(_synth_melody(seq, amp=0.35))
    quiet_y = _synth_melody(seq, amp=0.015)
    r = compare_service.compare(ref, _wav_from_array(quiet_y), mode="freestyle")
    m = r["metrics"]
    assert m["quality_status"] == "retry_recording"
    assert "too_quiet" in m["quality_issues"]
    assert m["score_valid"] is False
    assert m["score"] == 0.0


def test_reference_bleed_detected_without_false_positives():
    seq = [(220.0, 0.55), (246.94, 0.55), (277.18, 0.55), (329.63, 0.55), (277.18, 0.55)]
    ref_y = _broadband_melody(seq)
    ref_wav = _wav_from_array(ref_y)
    delay = 800
    hum = 0.04 * np.sin(2.0 * np.pi * 196.0 * np.arange(len(ref_y)) / 16000.0)
    bleed_y = np.concatenate([np.zeros(delay, dtype=np.float32), ref_y[:-delay] * 0.85]) + hum.astype(np.float32)
    r_bleed = compare_service.compare(ref_wav, _wav_from_array(bleed_y), mode="freestyle")
    assert r_bleed["metrics"]["quality_status"] == "retry_recording"
    assert "reference_bleed" in r_bleed["metrics"]["quality_issues"]
    assert r_bleed["metrics"]["score_valid"] is False

    r_self = compare_service.compare(ref_wav, ref_wav, mode="freestyle")
    assert "reference_bleed" not in r_self["metrics"]["quality_issues"]

    shifted = _wav_from_array(_broadband_melody([(f * (2.0 ** (3.5 / 12.0)), d) for f, d in seq], seed=19))
    r_shift = compare_service.compare(ref_wav, shifted, mode="freestyle")
    assert "reference_bleed" not in r_shift["metrics"]["quality_issues"]
    assert r_shift["metrics"]["quality_status"] == "ok"


def test_freestyle_local_octave_jump_not_folded():
    base = [220.0 * (2.0 ** (c / 1200.0)) for c in (0, 200, 400, 700, 400)]
    jump = [220.0 * (2.0 ** (c / 1200.0)) for c in (0, 200, 1600, 700, 400)]
    ref = _wav_from_array(_synth_melody([(f, 0.55) for f in base]))
    usr = _wav_from_array(_synth_melody([(f, 0.55) for f in jump]))
    r = compare_service.compare(ref, usr, mode="freestyle")
    assert r["metrics"]["quality_status"] == "ok"
    assert r["metrics"]["score_valid"] is True
    assert abs(r["metrics"]["score"] - 80.0) <= 0.5
