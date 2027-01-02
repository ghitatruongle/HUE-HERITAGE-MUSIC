from __future__ import annotations

import hashlib
import io
import math
import os
import tempfile
import threading
from pathlib import Path
from typing import Callable, Optional

import numpy as np

from ..audio_dsp.vocal_features import describe, melody
from ..config import settings
from ..database import crud
from ..storage import manager
from . import compare_service, freestyle_scorer, pitch_service

CLASSIC_ENGINE_ID = "classic"
CLASSIC_ENGINE_VERSION = "dsp_v2"
ENGINE_ID = "ghm_vocal_v1_preview"
ENGINE_VERSION = "ghm_vocal_v1_preview_yin_ai73_v1"
SAMPLE_RATE = 16000
SPEED_MIN = 0.5
SPEED_MAX = 1.5

_RETRY_RECORDING_STATUSES = frozenset({"weak", "clipping", "bleed", "reversed"})
_INSUFFICIENT_STATUSES = frozenset({"incomplete", "flat", "anchors", "reference"})

_SLOT_LOCK = threading.Lock()
_INFLIGHT = 0

_REF_LOCKS_GUARD = threading.Lock()
_REF_LOCKS: dict[str, threading.Lock] = {}


class VocalPreviewUnavailableError(Exception):
    pass


class VocalPreviewBusyError(Exception):
    pass


class VocalPreviewInputError(Exception):
    pass


def try_acquire_slot() -> bool:
    global _INFLIGHT
    cap = max(1, int(getattr(settings, "vocal_preview_concurrency", 1)))
    with _SLOT_LOCK:
        if _INFLIGHT >= cap:
            return False
        _INFLIGHT += 1
        return True


def release_slot() -> None:
    global _INFLIGHT
    with _SLOT_LOCK:
        if _INFLIGHT > 0:
            _INFLIGHT -= 1


def reset_runtime_for_tests() -> None:
    global _INFLIGHT
    with _SLOT_LOCK:
        _INFLIGHT = 0
    with _REF_LOCKS_GUARD:
        _REF_LOCKS.clear()


def _ref_lock(digest: str) -> threading.Lock:
    with _REF_LOCKS_GUARD:
        if len(_REF_LOCKS) >= 256 and digest not in _REF_LOCKS:
            for stale in list(_REF_LOCKS)[:128]:
                _REF_LOCKS.pop(stale, None)
        return _REF_LOCKS.setdefault(digest, threading.Lock())


ENABLE_KEY = "vocal_preview_enabled"


def is_enabled(db) -> bool:
    default = "true" if settings.vocal_preview_enabled else "false"
    return crud.get_system_setting(db, ENABLE_KEY, default) == "true"


def review_quarter(reference, take):
    from scipy.special import ndtr

    path = Path(settings.models_dir) / "vocal-yin-73-e14.npz"
    try:
        weights = path.read_bytes()
    except OSError:
        return None
    if hashlib.sha256(weights).hexdigest() != "1195d8419d9bfd4c861b1a0bb2baf3f8d4ec90cf7ab85f070e6b3827c112c221":
        return None
    try:
        features = describe(melody(reference), melody(take))
    except ValueError:
        return None
    with np.load(io.BytesIO(weights), allow_pickle=False) as model:
        x = (features.astype(np.float32) - model["mean"]) / model["std"]
        for layer in (0, 2):
            x = x @ model[f"{layer}.weight"].T + model[f"{layer}.bias"]
            x = x * ndtr(x)
        scores = x @ model["4.weight"].T + model["4.bias"]
    return int(np.argmax(scores))


def engine_ready() -> bool:
    try:
        from librosa.sequence import dtw
        from scipy.ndimage import median_filter
    except (ImportError, OSError):
        return False
    return callable(dtw) and callable(median_filter)


def is_available(db) -> bool:
    return is_enabled(db) and engine_ready()


def extract_pitch(samples: np.ndarray) -> np.ndarray:
    frame = 1024
    signal = np.pad(samples, frame // 2)
    _, frequencies = pitch_service.estimate_f0(signal, SAMPLE_RATE, frame=frame, hop=SAMPLE_RATE // 100)
    return np.asarray(frequencies, dtype=np.float64)


def _cache_dir() -> Path:
    d = manager.analysis_dir() / "yin_cache"
    d.mkdir(parents=True, exist_ok=True)
    return d


def reference_pitch(ref_bytes: bytes, ref_samples: np.ndarray) -> tuple[np.ndarray, str]:
    ref_sha = hashlib.sha256(ref_bytes).hexdigest()
    path = _cache_dir() / f"{ref_sha}-yin-v1.npy"
    if path.is_file():
        return np.load(path, allow_pickle=False), ref_sha
    lock = _ref_lock(ref_sha)
    with lock:
        if path.is_file():
            return np.load(path, allow_pickle=False), ref_sha
        f0 = extract_pitch(ref_samples)
        cache = path.parent
        cache.mkdir(parents=True, exist_ok=True)
        fd, tmp = tempfile.mkstemp(dir=str(cache), suffix=".npy.part")
        try:
            with os.fdopen(fd, "wb") as f:
                np.save(f, f0, allow_pickle=False)
            os.replace(tmp, path)
        except Exception:
            try:
                os.unlink(tmp)
            except OSError:
                pass
            raise
        return f0, ref_sha


def decode_mono_16k(
    data: bytes,
    max_seconds: Optional[float] = None,
) -> tuple[np.ndarray, Optional[float], float, bool]:
    uploaded_seconds = compare_service.wav_duration_seconds(data)
    try:
        samples, sr = pitch_service.read_mono_wav(data, max_seconds=max_seconds)
        samples, sr = pitch_service.resample_16k(samples, sr)
    except Exception as exc:
        raise VocalPreviewInputError("wav decode failed") from exc
    if sr != SAMPLE_RATE or len(samples) == 0:
        raise VocalPreviewInputError("wav decode failed")
    arr = np.ascontiguousarray(np.asarray(samples, dtype=np.float32), dtype=np.float32)
    analyzed_seconds = round(len(arr) / float(SAMPLE_RATE), 2)
    truncated = bool(
        uploaded_seconds is not None
        and analyzed_seconds > 0
        and uploaded_seconds > analyzed_seconds + 0.05
    )
    return arr, uploaded_seconds, analyzed_seconds, truncated


def _retry(status: str) -> dict:
    return {"score": None, "status": status, "anchors": []}


def contour(frequencies) -> Optional[tuple[np.ndarray, np.ndarray]]:
    from scipy.ndimage import median_filter

    hz = np.asarray(frequencies, dtype=float)
    valid = np.flatnonzero((hz >= 55) & (hz <= 1250))
    if len(valid) < 55 or len(valid) < 0.08 * len(hz):
        return None
    pitch = 1200 * np.log2(hz[valid] / 440)
    return valid / 100, median_filter(pitch, size=9, mode="nearest")


def principal_notes(time: np.ndarray, pitch: np.ndarray) -> np.ndarray:
    from scipy.ndimage import median_filter, uniform_filter1d

    spread = np.abs(pitch - median_filter(pitch, 17, mode="nearest"))
    velocity = np.abs(np.gradient(pitch))
    instability = uniform_filter1d(spread + velocity, 13, mode="nearest")
    boundary = np.flatnonzero((np.diff(time) > 0.12) | (np.abs(np.diff(pitch)) > 80)) + 1
    notes = []
    for part in np.split(np.arange(len(pitch)), boundary):
        if len(part) < 12:
            continue
        start = 0
        smooth = median_filter(pitch[part], 11, mode="nearest")
        for end in range(1, len(part) + 1):
            if end < len(part) and abs(smooth[end] - smooth[start]) < 100:
                continue
            segment = part[start:end]
            start = end
            if len(segment) < 12:
                continue
            interior = segment[4:-4]
            cost = instability[interior] + 0.2 * np.abs(interior - np.mean(segment))
            point = int(interior[np.argmin(cost)])
            if instability[point] > 55:
                continue
            if notes and time[point] - time[notes[-1]] < 0.55 and abs(pitch[point] - pitch[notes[-1]]) < 65:
                if instability[point] < instability[notes[-1]]:
                    notes[-1] = point
            else:
                notes.append(point)
    supplementary = []
    for left, right in zip([-1] + notes, notes + [len(time)]):
        if right - left < 72:
            continue
        for window in np.array_split(np.arange(left + 1, right), (right - left) // 60):
            interior = window[12:-12]
            costs = instability[interior] + 0.35 * np.abs(interior - window.mean())
            point = int(interior[np.argmin(costs)])
            if instability[point] < 45 and time[point + 5] - time[point - 5] < 0.16:
                supplementary.append(point)
    return np.asarray(sorted(notes + supplementary), dtype=int)


def warp(reference: tuple[np.ndarray, np.ndarray], take: tuple[np.ndarray, np.ndarray], speed: float) -> np.ndarray:
    import librosa

    rt, rc = reference
    ut, uc = take
    count = max(12, min(420, round((len(rc) + speed * len(uc)) / 6)))
    ri = np.linspace(0, len(rt) - 1, count).round().astype(int)
    ui = np.linspace(0, len(ut) - 1, count).round().astype(int)
    left, right = rc[ri], uc[ui]
    residual = right[None, :] - left[:, None]
    shift = np.median(right - left)
    progress = np.linspace(0, 1, count)
    distance = np.abs(progress[:, None] - progress[None, :])
    expected = rt[ri] - rt[ri[0]]
    recorded = (ut[ui] - ut[ui[0]]) * speed
    temporal = np.abs(expected[:, None] - recorded[None, :]) / max(expected[-1], recorded[-1], 0.1)
    prior = 100 * distance + 35 * temporal
    steps = np.asarray([[1, 1], [1, 2], [2, 1]], dtype=np.int32)
    for _ in range(2):
        cost = np.minimum(np.abs(residual - shift), 220) + prior
        cost[distance > 0.25] = np.inf
        _, path = librosa.sequence.dtw(
            C=cost,
            step_sizes_sigma=steps,
            weights_add=np.array([0.0, 36.0, 36.0]),
        )
        a, b = path[::-1].T
        shift = np.median(right[b] - left[a])
    return np.interp(np.arange(len(rt)), ri[a], ui[b]).round().astype(int)


def compare_pitch(ref_hz, take_hz, speed: float = 1.0) -> dict:
    if not math.isfinite(speed) or not SPEED_MIN <= speed <= SPEED_MAX:
        raise ValueError("Invalid speed")
    reference = contour(ref_hz)
    take = contour(take_hz)
    if reference is None:
        return _retry("reference")
    if take is None:
        return _retry("weak")
    rt, rc = reference
    ut, uc = take
    points = principal_notes(rt, rc)
    if len(points) < 3:
        return _retry("anchors")
    ratio = speed * len(uc) / len(rc)
    if ratio < 0.4 or ratio > 2.6:
        return _retry("incomplete")
    if np.std(rc) > 85 and np.std(uc) < 24:
        return _retry("flat")
    if compare_service._is_reversed_melody(ref_hz, take_hz):
        return _retry("reversed")
    match = warp(reference, take, speed)
    target = match[points]
    ref_values = [float(np.median(rc[max(0, i - 5):i + 6])) for i in points]
    user_values = []
    last = -1
    for i in target:
        if i <= last:
            user_values.append(None)
        else:
            user_values.append(float(np.median(uc[max(0, i - 5):i + 6])))
            last = i
    scored = freestyle_scorer.score_freestyle_anchors(ref_values, user_values)
    if scored["score"] is None:
        return _retry("anchors")
    anchors = []
    for entry in scored["anchors"]:
        i = entry["ref_index"]
        anchors.append(
            {
                "ref": float(rt[points[i]]),
                "take": float(ut[target[i]]),
                "error": round(entry["err_cents"]),
                "verdict": entry["verdict_code"],
            }
        )
    return {
        "score": scored["score"],
        "status": "ok",
        "shift": scored["key_shift_cents"],
        "coverage": scored["C"],
        "anchors": anchors,
    }


def _map_status(status: str) -> tuple[str, list[str], bool]:
    if status == "ok":
        return "ok", [], True
    if status in _RETRY_RECORDING_STATUSES:
        return "retry_recording", [status], False
    if status in _INSUFFICIENT_STATUSES:
        return "insufficient_evidence", [status], False
    return "insufficient_evidence", [status] if status else [], False


def grade_audio(
    ref_vocal_bytes: bytes,
    user_bytes: bytes,
    speed: float = 1.0,
    ref_mix_bytes: Optional[bytes] = None,
    pitch_fn: Optional[Callable[[np.ndarray], np.ndarray]] = None,
) -> dict:
    if not math.isfinite(speed) or not SPEED_MIN <= speed <= SPEED_MAX:
        raise ValueError("Invalid speed")
    max_sec = max(1.0, float(getattr(settings, "vocal_preview_max_seconds", 60.0)))
    ref_sha = hashlib.sha256(ref_vocal_bytes).hexdigest()
    user_samples, uploaded_seconds, analyzed_seconds, truncated = decode_mono_16k(
        user_bytes, max_seconds=max_sec
    )
    ref_vocal_samples, _, _, _ = decode_mono_16k(ref_vocal_bytes, max_seconds=None)
    ref_mix_samples = None
    if ref_mix_bytes:
        try:
            ref_mix_samples, _, _, _ = decode_mono_16k(ref_mix_bytes, max_seconds=None)
        except VocalPreviewInputError:
            ref_mix_samples = None

    lab_out: Optional[dict] = None
    if len(user_samples) < SAMPLE_RATE or float(np.std(user_samples)) < 0.001:
        lab_out = _retry("weak")
    elif float(np.mean(np.abs(user_samples) > 0.999)) > 0.005:
        lab_out = _retry("clipping")
    else:
        signal = compare_service._downsample_bleed_sig(user_samples, SAMPLE_RATE)
        bleed_refs = [ref_vocal_samples]
        if ref_mix_samples is not None:
            bleed_refs.append(ref_mix_samples)
        for ref_arr in bleed_refs:
            ref_sig = compare_service._downsample_bleed_sig(ref_arr, SAMPLE_RATE)
            if compare_service._detect_reference_bleed(ref_sig, signal):
                lab_out = _retry("bleed")
                break

    if lab_out is None:
        if pitch_fn is not None:
            ref_hz = np.asarray(pitch_fn(ref_vocal_samples), dtype=np.float32)
            take_hz = np.asarray(pitch_fn(user_samples), dtype=np.float32)
        else:
            ref_hz, ref_sha = reference_pitch(ref_vocal_bytes, ref_vocal_samples)
            take_hz = extract_pitch(user_samples)
        lab_out = compare_pitch(ref_hz, take_hz, speed=speed)

    status = str(lab_out.get("status") or "anchors")
    quality_status, quality_issues, score_valid = _map_status(status)
    anchors = list(lab_out.get("anchors") or [])
    verdict_counts = {
        "ok": sum(1 for a in anchors if a.get("verdict") == "ok"),
        "minor": sum(1 for a in anchors if a.get("verdict") == "minor"),
        "off": sum(1 for a in anchors if a.get("verdict") == "off"),
        "octave": 0,
        "unclear": 0,
    }
    mean_abs_cents = (
        round(sum(abs(float(a.get("error") or 0.0)) for a in anchors) / len(anchors), 1)
        if anchors
        else 0.0
    )
    score_val = float(lab_out["score"]) if score_valid and lab_out.get("score") is not None else 0.0
    shift_val = (
        round(float(lab_out["shift"]), 1)
        if score_valid and lab_out.get("shift") is not None
        else 0.0
    )
    coverage_val = (
        round(float(lab_out["coverage"]), 4)
        if score_valid and lab_out.get("coverage") is not None
        else None
    )
    return {
        "engine": ENGINE_ID,
        "engine_version": ENGINE_VERSION,
        "metrics": {
            "engine": ENGINE_ID,
            "engine_version": ENGINE_VERSION,
            "scoring_version": ENGINE_VERSION,
            "mode": "freestyle",
            "score": score_val,
            "score_valid": score_valid,
            "ai_status": status,
            "review_quarter": review_quarter(ref_hz, take_hz) if score_valid else None,
            "quality_status": quality_status,
            "quality_issues": quality_issues,
            "key_shift_cents": shift_val,
            "freestyle_score": score_val if score_valid else None,
            "coverage": coverage_val,
            "matched_notes": len(anchors),
            "unmatched_notes": 0,
            "missing_notes": 0,
            "pitch_score": 0.0,
            "time_score": 0.0,
            "rhythm_score": 0.0,
            "stability_score": 0.0,
            "ornament": 0.0,
            "vibrato_rate": 0.0,
            "octave_shift": 0,
            "mean_abs_cents": mean_abs_cents,
            "reference_quality": "poor" if status == "reference" else "good",
            "summary_hint": "",
            "verdict_counts": verdict_counts,
            "summary_codes": [],
            "reference_sha256": ref_sha[:16],
            "speed": round(float(speed), 3),
            "uploaded_seconds": uploaded_seconds,
            "analyzed_seconds": analyzed_seconds,
            "truncated": truncated,
        },
        "anchors": anchors,
        "sample": {"times": [], "f0": []},
        "user_warped": {"times": [], "f0": []},
        "notes": [],
        "words": [],
        "words_alignment": "",
        "user_midi": "",
    }
