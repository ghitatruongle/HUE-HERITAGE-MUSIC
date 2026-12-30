import bisect
import hashlib
import math
import threading

from ..audio_dsp import dtw_aligner
from ..config import settings
from . import pitch_service, amt_service, freestyle_scorer

MAX_POINTS = 300
MAX_COMPARE_SECONDS = max(1.0, float(settings.compare_max_seconds))
REF_SMOOTH_WINDOW = 17
REF_DELTA_CENTS = 100.0
REF_MIN_DUR = 0.12
REF_MERGE_GAP = 0.09
REF_MERGE_CENTS = 120.0
REF_ABSORB_DUR = 0.08
REF_ABSORB_CENTS = 200.0
WEIGHT_PITCH = 0.5
WEIGHT_RHYTHM = 0.3
WEIGHT_STABILITY = 0.2
OK_CENTS = 35.0
MINOR_CENTS = 65.0
OCTAVE_LOW = 1050.0
OCTAVE_HIGH = 1350.0
ONSET_TOLERANCE_MS = 120.0
PITCH_SLOPE_NOTE = 0.75
PITCH_SLOPE_FRAME = 1.5
RHYTHM_SLOPE_MS = 8.0
RHYTHM_NEUTRAL_BASE = 75.0
UNMATCHED_PENALTY = 50.0
SCORE_MISSING_PENALTY = 25.0
MATCH_ERR_LIMIT_CENTS = 700.0
MATCH_OCTAVE_LOW = 1050.0
MATCH_OCTAVE_HIGH = 1350.0
DENSE_MATCH_RATIO = 0.6
STABILITY_SLOPE = 1.0
VIBRATO_MIN_EXTENT_CENTS = 20.0
VIBRATO_MIN_RATE = 2.5
VIBRATO_MAX_RATE = 10.0
VIBRATO_MIN_CROSSINGS = 4

VERDICT_TEXT = {
    "ok": "Chuẩn",
    "minor": "Lệch nhẹ",
    "off": "Lệch",
    "octave": "Sai quãng tám",
    "unclear": "Không rõ",
}

OCTAVE_HINT = "Hát lệch quãng tám so với bản mẫu — hãy hát cùng quãng với mẫu"


class CompareEmptyError(Exception):
    def __init__(self, code, message):
        super().__init__(message)
        self.code = code
        self.message = message

_REF_CACHE: dict = {}
_REF_CACHE_LOCK = threading.Lock()
REF_CACHE_MAX = 32
_REF_KEY_LOCKS: dict = {}
_REF_KEY_LOCKS_GUARD = threading.Lock()
REF_KEY_LOCKS_MAX = 256


def _ref_key_lock(key):
    with _REF_KEY_LOCKS_GUARD:
        if len(_REF_KEY_LOCKS) >= REF_KEY_LOCKS_MAX:
            for stale in list(_REF_KEY_LOCKS)[: REF_KEY_LOCKS_MAX // 2]:
                _REF_KEY_LOCKS.pop(stale, None)
        return _REF_KEY_LOCKS.setdefault(key, threading.Lock())


def invalidate_reference(prefix: str) -> None:
    if not prefix:
        return
    with _REF_CACHE_LOCK:
        for k in [k for k in _REF_CACHE if k.startswith(prefix)]:
            _REF_CACHE.pop(k, None)


def _downsample_bleed_sig(samples, sr):
    if sr <= 0 or samples is None or len(samples) == 0:
        return None
    try:
        import numpy as _np

        arr = _np.asarray(samples, dtype=_np.float32)
        if sr > 8000:
            step = max(1, int(round(sr / 8000.0)))
            arr = arr[::step]
        return arr.copy()
    except Exception:
        return None


def _detect_reference_bleed(ref_sig, user_sig) -> bool:
    if ref_sig is None or user_sig is None:
        return False
    try:
        import numpy as _np

        n = min(len(ref_sig), len(user_sig), 8000 * 16)
        if n < 12000:
            return False
        a = _np.diff(_np.asarray(ref_sig[:n], dtype=_np.float64))
        b = _np.diff(_np.asarray(user_sig[:n], dtype=_np.float64))
        a = a - _np.mean(a)
        b = b - _np.mean(b)
        na = float(_np.linalg.norm(a))
        nb = float(_np.linalg.norm(b))
        if na < 1e-6 or nb < 1e-6:
            return False
        nfft = 1 << int(_np.ceil(_np.log2(2 * len(a))))
        corr = _np.fft.irfft(_np.fft.rfft(b, nfft) * _np.conj(_np.fft.rfft(a, nfft)), nfft)
        max_lag = min(4000, len(a) // 2)
        win = _np.abs(_np.concatenate([corr[:max_lag], corr[-max_lag:]])) / (na * nb)
        if win.size == 0:
            return False
        peak = float(_np.max(win))
        p95 = float(_np.percentile(win, 95))
        return peak >= 0.45 and (peak / max(p95, 0.02)) >= 5.0
    except Exception:
        return False


def _is_reversed_melody(s_f0, u_f0) -> bool:
    rc = [to_cents(v) for v in s_f0 if v > 0]
    uc = [to_cents(v) for v in u_f0 if v > 0]
    if len(rc) < 12 or len(uc) < 12:
        return False
    try:
        import numpy as _np

        ra = _np.asarray(rc, dtype=_np.float64)
        ua = _np.asarray(uc, dtype=_np.float64)
        ra = ra - _np.mean(ra)
        ua = ua - _np.mean(ua)
        if float(_np.std(ra)) < 80.0 or float(_np.std(ua)) < 80.0:
            return False
        grid = _np.linspace(0.0, 1.0, 64)
        r64 = _np.interp(grid, _np.linspace(0.0, 1.0, len(ra)), ra)
        u64 = _np.interp(grid, _np.linspace(0.0, 1.0, len(ua)), ua)
        if float(_np.std(r64)) < 1e-6 or float(_np.std(u64)) < 1e-6:
            return False
        corr_fwd = float(_np.corrcoef(r64, u64)[0, 1])
        corr_rev = float(_np.corrcoef(r64, u64[::-1])[0, 1])
        if not (math.isfinite(corr_fwd) and math.isfinite(corr_rev)):
            return False
        return corr_rev >= 0.65 and (corr_rev - corr_fwd) >= 0.45 and corr_fwd <= 0.25
    except Exception:
        return False


def _reference_state(data, key=None):
    raw_sha = hashlib.sha256(data).hexdigest()
    if key is None:
        key = "sha:" + raw_sha
    with _REF_CACHE_LOCK:
        hit = _REF_CACHE.get(key)
    if hit is not None:
        return hit
    lock = _ref_key_lock(key)
    with lock:
        with _REF_CACHE_LOCK:
            hit = _REF_CACHE.get(key)
        if hit is not None:
            return hit
        samples, sr = pitch_service.read_mono_wav(data, max_seconds=MAX_COMPARE_SECONDS)
        samples, sr = pitch_service.resample_16k(samples, sr)
        times, f0 = pitch_service.estimate_f0(samples, sr, hop=256, fmin=70.0)
        quality = pitch_service.last_quality()
        bleed_sig = _downsample_bleed_sig(samples, sr)
        if not times:
            state = {
                "has_frames": False,
                "valid": False,
                "times": [],
                "f0": [],
                "onset_a": 0.0,
                "quality": quality,
                "raw_sha256": raw_sha,
                "bleed_sig": bleed_sig,
            }
        else:
            a, b = onset_trim(samples, sr)
            keep = [i for i, t in enumerate(times) if a - 0.001 <= t <= b + 0.001] if b > a else []
            state = {
                "has_frames": True,
                "valid": bool(keep),
                "times": [times[i] for i in keep],
                "f0": [f0[i] for i in keep],
                "onset_a": a,
                "quality": quality,
                "raw_sha256": raw_sha,
                "bleed_sig": bleed_sig,
            }
        with _REF_CACHE_LOCK:
            if len(_REF_CACHE) >= REF_CACHE_MAX:
                _REF_CACHE.pop(next(iter(_REF_CACHE)))
            _REF_CACHE[key] = state
        return state


def to_cents(freq):
    if freq <= 0:
        return 0.0
    return 1200 * math.log2(freq / 440.0)


def downsample(times, vals):
    n = len(times)
    if n <= MAX_POINTS:
        return [round(t, 3) for t in times], [round(v, 1) for v in vals]
    step = n / MAX_POINTS
    ot = []
    ov = []
    k = 0
    while int(k) < n and len(ot) < MAX_POINTS:
        ot.append(round(times[int(k)], 3))
        ov.append(round(vals[int(k)], 1))
        k += step
    return ot, ov


def clamp_score(v):
    if v < 0:
        return 0.0
    if v > 100:
        return 100.0
    return round(v, 1)


def verdict_code(err):
    a = abs(err)
    if OCTAVE_LOW <= a <= OCTAVE_HIGH:
        return "octave"
    if a <= OK_CENTS:
        return "ok"
    if a <= MINOR_CENTS:
        return "minor"
    return "off"


def onset_trim(samples, sr):
    if sr <= 0:
        return 0.0, 0.0
    try:
        import numpy as _np

        arr = _np.asarray(samples, dtype=_np.float64)
        if arr.size == 0:
            return 0.0, 0.0
        peak = float(_np.abs(arr).max())
        if peak < 0.005:
            return 0.0, 0.0
        win = max(1, int(sr * 0.02))
        n_win = arr.size // win
        if n_win >= 2:
            framed = arr[: n_win * win].reshape(n_win, win)
            rms = _np.sqrt(_np.mean(framed * framed, axis=1))
            active_rms = rms[rms > 0.002]
            if active_rms.size > 0:
                ref_rms = float(_np.percentile(active_rms, 95))
                rms_thr = max(0.008, ref_rms * 0.12)
                idx = _np.nonzero(rms >= rms_thr)[0]
                if idx.size > 0:
                    pad = 0.03
                    a = max(0.0, int(idx[0]) * win / sr - pad)
                    b = min(arr.size / sr, (int(idx[-1]) + 1) * win / sr + pad)
                    if b > a:
                        return round(a, 3), round(b, 3)
        thr = max(0.02, peak * 0.1)
        idx = _np.nonzero(_np.abs(arr) >= thr)[0]
        if idx.size == 0:
            return 0.0, 0.0
        a = int(idx[0])
        b = int(idx[-1]) + 1
        if a >= b:
            return 0.0, 0.0
        return round(a / sr, 3), round(b / sr, 3)
    except Exception:
        pass
    peak = 0.0
    for s in samples:
        v = abs(s)
        if v > peak:
            peak = v
    if peak < 0.005:
        return 0.0, 0.0
    thr = max(0.02, peak * 0.1)
    n = len(samples)
    a = 0
    while a < n and abs(samples[a]) < thr:
        a += 1
    b = n
    while b > a and abs(samples[b - 1]) < thr:
        b -= 1
    if a >= b:
        return 0.0, 0.0
    return round(a / sr, 3), round(b / sr, 3)


def _octave_shift_multiplier(s_f0, u_f0):
    s_vals = [v for v in s_f0 if v > 0]
    u_vals = [v for v in u_f0 if v > 0]
    if not s_vals or not u_vals:
        return 1.0, 0
    s_cents = sorted(to_cents(v) for v in s_vals)
    u_cents = sorted(to_cents(v) for v in u_vals)
    s_mid = len(s_cents) // 2
    u_mid = len(u_cents) // 2
    med_s = s_cents[s_mid] if len(s_cents) % 2 else 0.5 * (s_cents[s_mid - 1] + s_cents[s_mid])
    med_u = u_cents[u_mid] if len(u_cents) % 2 else 0.5 * (u_cents[u_mid - 1] + u_cents[u_mid])
    best_k = 0
    best_err = abs(med_s - med_u)
    for k in (-2, -1, 0, 1, 2):
        err = abs(med_s - (med_u + k * 1200.0))
        if err < best_err - 1e-6:
            best_err = err
            best_k = k
    return (2.0 ** best_k), best_k


def _fold_octave_cents(raw_err: float):
    k = round(raw_err / 1200.0)
    if k != 0:
        folded = raw_err - k * 1200.0
        if abs(folded) <= (OCTAVE_HIGH - 1200.0):
            return round(folded, 1), True
    return round(raw_err, 1), False


def empty_result():
    return {
        "metrics": {
            "reference_quality": "",
            "mean_abs_cents": 0.0,
            "median_cents": 0.0,
            "mean_offset_ms": 0.0,
            "start_offset_ms": 0.0,
            "octave_shift": 0,
            "pairs": 0,
            "dtw_distance": 0.0,
            "pitch_score": 0.0,
            "time_score": 0.0,
            "rhythm_score": 0.0,
            "stability_score": 0.0,
            "ornament": 0.0,
            "matched_notes": 0,
            "unmatched_notes": 0,
            "missing_notes": 0,
            "vibrato_rate": 0.0,
            "score": 0.0,
            "score_valid": False,
            "freestyle_score": None,
            "quality_status": "retry_recording",
            "quality_issues": ["low_voiced_ratio"],
            "summary_hint": "",
            "verdict_counts": {},
            "summary_codes": [],
        },
        "sample": {"times": [], "f0": []},
        "user_warped": {"times": [], "f0": []},
        "notes": [],
    }


def _moving_median(vals, window=5):
    out = []
    half = window // 2
    for i in range(len(vals)):
        lo = max(0, i - half)
        hi = min(len(vals), i + half + 1)
        w = sorted(vals[lo:hi])
        out.append(w[len(w) // 2])
    return out


def _note_stats(times, f0, note, speed=1.0):
    frames = [f for t, f in zip(times, f0) if note["start"] - 1e-6 <= t <= note["end"] + 1e-6 and f > 0]
    if len(frames) < 4:
        return None
    sp = max(0.4, min(1.5, float(speed)))
    dur = max(1e-3, (note["end"] - note["start"]) / sp)
    med = sorted(frames)[len(frames) // 2]
    if med <= 0:
        return None
    cents = [1200 * math.log2(f / med) for f in frames]
    mean = sum(cents) / len(cents)
    dev = [c - mean for c in cents]
    crossings = sum(1 for i in range(len(dev) - 1) if dev[i] * dev[i + 1] < 0)
    rate = crossings / (2.0 * dur)
    ordered = sorted(abs(d) for d in dev)
    extent = ordered[min(len(ordered) - 1, int(len(ordered) * 0.9))]
    mov = _moving_median(cents)
    mad = sum(abs(c - m) for c, m in zip(cents, mov)) / len(cents)
    vibrato = extent >= VIBRATO_MIN_EXTENT_CENTS and VIBRATO_MIN_RATE <= rate <= VIBRATO_MAX_RATE and crossings >= VIBRATO_MIN_CROSSINGS
    return {"vibrato": vibrato, "rate": round(rate, 2), "extent": round(extent, 1), "mad": round(mad, 1)}


def _hint_for(err, onset_ms, dur_ratio, stats, voiced):
    parts = []
    codes = []
    a = abs(err)
    if a > MINOR_CENTS:
        if err > 0:
            codes.append("pitch_high")
            parts.append(f"Cao hơn {a:.0f} cents — hát trầm xuống")
        else:
            codes.append("pitch_low")
            parts.append(f"Thấp hơn {a:.0f} cents — hát cao lên")
    elif a > OK_CENTS:
        if err > 0:
            codes.append("pitch_slightly_high")
            parts.append(f"Hơi cao {a:.0f} cents")
        else:
            codes.append("pitch_slightly_low")
            parts.append(f"Hơi thấp {a:.0f} cents")
    if onset_ms > ONSET_TOLERANCE_MS:
        codes.append("onset_late")
        parts.append(f"Vào trễ {onset_ms:.0f}ms")
    elif onset_ms < -ONSET_TOLERANCE_MS:
        codes.append("onset_early")
        parts.append(f"Vào sớm {abs(onset_ms):.0f}ms")
    if dur_ratio < 0.6:
        codes.append("hold_longer")
        parts.append("Giữ nốt dài hơn")
    if stats is not None and stats["vibrato"] and a <= MINOR_CENTS:
        codes.append("vibrato_good")
        parts.append("Rền đẹp — giữ chất này")
    if not voiced:
        codes.append("unclear_voice")
        parts.append("Chưa rõ giọng — thu gần mic hơn")
    return "; ".join(parts), codes


def _filter_transition_notes(notes, min_dur=0.15, near_cents=250.0):
    out = []
    for i, nt in enumerate(notes):
        dur = nt["end"] - nt["start"]
        if dur >= min_dur:
            out.append(nt)
            continue
        prev_f = out[-1]["freq"] if out else 0.0
        next_f = notes[i + 1]["freq"] if i + 1 < len(notes) else 0.0
        near_prev = prev_f > 0 and abs(to_cents(nt["freq"]) - to_cents(prev_f)) < near_cents
        near_next = next_f > 0 and abs(to_cents(nt["freq"]) - to_cents(next_f)) < near_cents
        oct_prev = prev_f > 0 and abs(abs(to_cents(nt["freq"]) - to_cents(prev_f)) - 1200.0) < 60.0
        oct_next = next_f > 0 and abs(abs(to_cents(nt["freq"]) - to_cents(next_f)) - 1200.0) < 60.0
        if near_prev or near_next or oct_prev or oct_next:
            continue
        out.append(nt)
    return out


def _flush_delta_note(notes, times, frames, start, end_i, step):
    voiced = [v for v in frames if v > 0]
    if not voiced or end_i <= start:
        return
    dur = times[end_i - 1] + step - times[start]
    if dur < REF_MIN_DUR - 0.001:
        return
    m = amt_service.median(voiced)
    notes.append({
        "midi": amt_service.freq_to_midi(m),
        "freq": round(m, 1),
        "start": round(times[start], 3),
        "end": round(times[end_i - 1] + step, 3),
        "velocity": amt_service.VELOCITY,
    })


def _delta_segment(times, f0):
    notes = []
    step = times[1] - times[0] if len(times) > 1 else 0.0
    start = -1
    frames = []
    anchor_cents = None
    for i, f in enumerate(f0):
        if f <= 0:
            if start >= 0:
                _flush_delta_note(notes, times, frames, start, i, step)
                start = -1
                frames = []
                anchor_cents = None
            continue
        c = 1200 * math.log2(f / 440.0)
        if start < 0:
            start = i
            frames = [f]
            anchor_cents = c
        elif anchor_cents is not None and abs(c - anchor_cents) > REF_DELTA_CENTS:
            _flush_delta_note(notes, times, frames, start, i, step)
            start = i
            frames = [f]
            anchor_cents = c
        else:
            frames.append(f)
            if len(frames) <= 7:
                anchor_cents = 1200 * math.log2(amt_service.median(frames) / 440.0)
    if start >= 0:
        _flush_delta_note(notes, times, frames, start, len(f0), step)
    return notes


def _merge_fragments(notes):
    if len(notes) < 2:
        return notes
    out = []
    for nt in notes:
        if out:
            a = out[-1]
            gap = nt["start"] - a["end"]
            delta = amt_service.cents_diff(nt["freq"], a["freq"])
            dur_a = a["end"] - a["start"]
            dur_b = nt["end"] - nt["start"]
            merge_cents = 80.0 if (dur_a >= 0.35 and dur_b >= 0.35) else REF_MERGE_CENTS
            if gap < REF_MERGE_GAP and delta < merge_cents:
                a["end"] = nt["end"]
                w = max(1e-6, dur_a + dur_b)
                m = (a["freq"] * dur_a + nt["freq"] * dur_b) / w
                a["freq"] = round(m, 1)
                a["midi"] = amt_service.freq_to_midi(m)
                continue
            if dur_b < REF_ABSORB_DUR and gap < REF_MERGE_GAP and delta < REF_ABSORB_CENTS:
                a["end"] = nt["end"]
                continue
            if dur_a < REF_ABSORB_DUR and gap < REF_MERGE_GAP and delta < REF_ABSORB_CENTS:
                out[-1] = {
                    "midi": nt["midi"],
                    "freq": nt["freq"],
                    "start": a["start"],
                    "end": nt["end"],
                    "velocity": nt["velocity"],
                }
                continue
        out.append(nt)
    return out


def _smooth_window_for_step(times) -> int:
    step = float(times[1] - times[0]) if len(times) > 1 else 0.016
    if step <= 0.0:
        step = 0.016
    return max(5, min(19, int(round(0.272 / step)) | 1))


def _smooth_preserve_gaps(times, f0_raw, win):
    sm = pitch_service.smooth_series(f0_raw, win)
    n = len(f0_raw)
    if n == 0:
        return sm
    step = float(times[1] - times[0]) if len(times) > 1 else 0.016
    if step <= 0.0:
        step = 0.016
    min_gap_frames = max(2, int(round(0.048 / step)))
    out = list(sm)
    i = 0
    while i < n:
        if f0_raw[i] <= 0:
            j = i
            while j < n and f0_raw[j] <= 0:
                j += 1
            if (j - i) >= min_gap_frames:
                for k in range(i, j):
                    out[k] = 0.0
            i = j
        else:
            i += 1
    return out


def _reference_notes(times, smooth7, f0_raw):
    if (settings.reference_segmentation or "").strip().lower() != "v2":
        return _filter_transition_notes(amt_service.segment_notes(times, smooth7))
    heavy = _smooth_preserve_gaps(times, f0_raw, _smooth_window_for_step(times))
    notes = _delta_segment(times, heavy)
    return _merge_fragments(notes)


def _match_note_sequences(ref_notes, user_notes, octave_normalize=True):
    n = len(ref_notes)
    m = len(user_notes)
    if n == 0 or m == 0:
        return []
    INF = 1e18
    SKIP_USER = 800.0
    OCTAVE_MATCH_COST = 300.0
    dp = [[INF] * (m + 1) for _ in range(n + 1)]
    take = [[False] * (m + 1) for _ in range(n + 1)]
    skip_user = [[False] * (m + 1) for _ in range(n + 1)]
    for i in range(n + 1):
        dp[i][0] = 0.0
    for j in range(1, m + 1):
        dp[0][j] = dp[0][j - 1] + SKIP_USER
        skip_user[0][j] = True
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            best = dp[i - 1][j]
            if dp[i][j - 1] + SKIP_USER < best:
                best = dp[i][j - 1] + SKIP_USER
                skip_user[i][j] = True
                take[i][j] = False
            raw_err = abs(to_cents(user_notes[j - 1]["freq"]) - to_cents(ref_notes[i - 1]["freq"]))
            if octave_normalize:
                k = round(raw_err / 1200.0)
                if k == 0:
                    ok = raw_err <= MATCH_ERR_LIMIT_CENTS
                    cost = raw_err
                else:
                    ok = abs(k) <= 2 and abs(raw_err - k * 1200.0) <= (MATCH_OCTAVE_HIGH - 1200.0)
                    cost = OCTAVE_MATCH_COST
            else:
                ok = raw_err <= MATCH_ERR_LIMIT_CENTS or MATCH_OCTAVE_LOW <= raw_err <= MATCH_OCTAVE_HIGH
                cost = OCTAVE_MATCH_COST if raw_err >= MATCH_ERR_LIMIT_CENTS else raw_err
            if ok:
                if dp[i - 1][j - 1] + cost < best:
                    best = dp[i - 1][j - 1] + cost
                    take[i][j] = True
                    skip_user[i][j] = False
            dp[i][j] = best
    pairs = []
    i, j = n, m
    while i > 0 or j > 0:
        if i > 0 and j > 0 and take[i][j]:
            pairs.append((i - 1, j - 1))
            i -= 1
            j -= 1
        elif j > 0 and (i == 0 or skip_user[i][j]):
            j -= 1
        else:
            i -= 1
    pairs.reverse()
    return pairs


def _evaluate_quality_gate(ref_quality, user_quality, reversed_phrase=False, bleed_detected=False):
    issues = []
    status = "ok"
    if user_quality:
        if float(user_quality.get("clip_ratio") or 0.0) > 0.025:
            issues.append("clipped")
            status = "retry_recording"
        if "rms_db" in user_quality and float(user_quality.get("rms_db")) < -38.0:
            issues.append("too_quiet")
            status = "retry_recording"
        if float(user_quality.get("voiced_ratio") or 0.0) < 0.15:
            issues.append("low_voiced_ratio")
            status = "retry_recording"
        if float(user_quality.get("mean_clarity") or 0.0) < 0.28:
            issues.append("low_clarity")
            status = "retry_recording"
        ref_iqr = float((ref_quality or {}).get("f0_iqr_cents") or 0.0)
        usr_iqr = float(user_quality.get("f0_iqr_cents") or 0.0)
        usr_clarity = float(user_quality.get("mean_clarity") or 0.0)
        if ref_iqr >= 150.0 and usr_iqr < 25.0:
            if usr_clarity < 0.4:
                issues.append("flat_contour_low_clarity")
                status = "retry_recording"
            else:
                issues.append("flat_pitch")
                if status == "ok":
                    status = "insufficient_evidence"
    if reversed_phrase:
        issues.append("reversed_phrase")
        status = "retry_recording"
    if bleed_detected:
        issues.append("reference_bleed")
        status = "retry_recording"
    return status, issues


def _match_note_sequences_shifted(ref_notes, user_notes, shift_cents=0.0):
    n = len(ref_notes)
    m = len(user_notes)
    if n == 0 or m == 0:
        return []
    INF = 1e18
    SKIP_USER = 800.0
    dp = [[INF] * (m + 1) for _ in range(n + 1)]
    take = [[False] * (m + 1) for _ in range(n + 1)]
    skip_user = [[False] * (m + 1) for _ in range(n + 1)]
    for i in range(n + 1):
        dp[i][0] = 0.0
    for j in range(1, m + 1):
        dp[0][j] = dp[0][j - 1] + SKIP_USER
        skip_user[0][j] = True
    for i in range(1, n + 1):
        rc = to_cents(ref_notes[i - 1]["freq"])
        for j in range(1, m + 1):
            best = dp[i - 1][j]
            if dp[i][j - 1] + SKIP_USER < best:
                best = dp[i][j - 1] + SKIP_USER
                skip_user[i][j] = True
                take[i][j] = False
            uc = to_cents(user_notes[j - 1]["freq"]) - shift_cents
            raw_err = abs(uc - rc)
            if raw_err <= 900.0 and dp[i - 1][j - 1] + raw_err < best:
                best = dp[i - 1][j - 1] + raw_err
                take[i][j] = True
                skip_user[i][j] = False
            dp[i][j] = best
    pairs = []
    i, j = n, m
    while i > 0 or j > 0:
        if i > 0 and j > 0 and take[i][j]:
            pairs.append((i - 1, j - 1))
            i -= 1
            j -= 1
        elif j > 0 and (i == 0 or skip_user[i][j]):
            j -= 1
        else:
            i -= 1
    pairs.reverse()
    return pairs


def compare_contours(
    s_times,
    s_f0,
    u_times,
    u_f0,
    start_off_ms=0.0,
    octave_normalize=True,
    include_warped_full=False,
    speed=1.0,
    mode="standard",
    ref_quality=None,
    user_quality=None,
    bleed_detected=False,
):
    if not s_times or not u_times:
        raise CompareEmptyError("no_voice", "empty pitch contour")
    clean_mode = (mode or "standard").strip().lower()
    is_freestyle = clean_mode == "freestyle"
    s_smooth = pitch_service.smooth_series(s_f0, 7)
    u_smooth = pitch_service.smooth_series(u_f0, 7)
    key_shift_cents = 0.0
    if is_freestyle:
        s_nz = sorted(to_cents(v) for v in s_smooth if v > 0)
        u_nz = sorted(to_cents(v) for v in u_smooth if v > 0)
        if not s_nz or not u_nz:
            return empty_result()
        key_shift_cents = u_nz[len(u_nz) // 2] - s_nz[len(s_nz) // 2]
        mult = 2.0 ** (-key_shift_cents / 1200.0)
        raw_oct = int(round(-key_shift_cents / 1200.0))
        global_oct_cents = -key_shift_cents
    else:
        mult, raw_oct = _octave_shift_multiplier(s_smooth, u_smooth) if octave_normalize else (1.0, 0)
        global_oct_cents = float(raw_oct * 1200.0)
    u_dtw = [round(v * mult, 1) if v > 0 else 0.0 for v in u_smooth] if abs(mult - 1.0) > 1e-6 else u_smooth
    path, dist = dtw_aligner.dtw(s_smooth, u_dtw)
    if not path:
        raise CompareEmptyError("align_failed", "dtw produced no path")
    errs = []
    offs = []
    warp = {}
    for i, j in path:
        a = s_smooth[i]
        b = u_smooth[j]
        warp.setdefault(i, []).append(u_f0[j])
        if a > 0 and b > 0:
            raw_diff = (to_cents(b) - to_cents(a)) + global_oct_cents
            errs.append(abs(raw_diff))
            offs.append(abs(u_times[j] - s_times[i]))
    if not errs:
        return empty_result()
    mean_cents = round(sum(errs) / len(errs), 1)
    med_cents = round(sorted(errs)[len(errs) // 2], 1)
    mean_off = round(sum(offs) / len(offs), 3)

    ref_notes = _reference_notes(s_times, s_smooth, s_f0)
    user_notes = _reference_notes(u_times, u_smooth, u_f0)

    ref_step = (s_times[1] - s_times[0]) if len(s_times) > 1 else 0.016
    ref_voiced_seconds = sum(1 for v in s_f0 if v > 0) * ref_step
    ref_covered = sum(
        max(0.0, min(rn["end"], s_times[-1]) - max(rn["start"], s_times[0])) for rn in ref_notes
    )
    if ref_voiced_seconds > 0.5:
        ref_poor = ref_covered / ref_voiced_seconds < 0.5
    else:
        ref_poor = len(ref_notes) == 0
    reference_quality = "poor" if ref_poor else "good"

    pairs_by_j = {}
    for i, j in path:
        pairs_by_j.setdefault(j, []).append(i)

    used_ref = set()
    matched = 0
    onset_errs = []
    weight_sum = 0.0
    weighted_err = 0.0
    mads = []
    vibrato_rates = []
    vibrato_count = 0
    notes_out = []

    if is_freestyle:
        seq_pairs = _match_note_sequences_shifted(ref_notes, user_notes, shift_cents=key_shift_cents)
    else:
        seq_pairs = _match_note_sequences(ref_notes, user_notes, octave_normalize=octave_normalize)
    ref_of_user = {}
    for r_idx, u_idx in seq_pairs:
        ref_of_user[u_idx] = r_idx
        used_ref.add(r_idx)

    reversed_phrase = _is_reversed_melody(s_smooth, u_smooth)
    quality_status, quality_issues = _evaluate_quality_gate(
        ref_quality,
        user_quality,
        reversed_phrase=reversed_phrase,
        bleed_detected=bleed_detected,
    )
    freestyle_score = None
    if is_freestyle:
        ref_cents_list = [to_cents(rn["freq"]) for rn in ref_notes]
        take_cents_list = [None] * len(ref_notes)
        for r_idx, u_idx in seq_pairs:
            take_cents_list[r_idx] = to_cents(user_notes[u_idx]["freq"])
        fs_res = freestyle_scorer.score_freestyle_anchors(
            ref_cents_list,
            take_cents_list,
            principal_user_count=len(user_notes),
        )
        freestyle_score = fs_res["score"]
        if fs_res["key_shift_cents"] is not None:
            key_shift_cents = float(fs_res["key_shift_cents"])
            global_oct_cents = -key_shift_cents
        if fs_res["quality_status"] != "ok" and quality_status == "ok":
            quality_status = fs_res["quality_status"]
    if quality_status != "ok":
        freestyle_score = None

    for u_idx, nt in enumerate(user_notes):
        r_idx = ref_of_user.get(u_idx, -1)
        lo_j = bisect.bisect_left(u_times, nt["start"] - 1e-6)
        hi_j = bisect.bisect_right(u_times, nt["end"] + 1e-6)
        ref_window = [s_times[i] for j in range(lo_j, hi_j) for i in pairs_by_j.get(j, []) if s_f0[i] > 0]
        if r_idx < 0:
            notes_out.append({
                "midi": nt["midi"],
                "start": nt["start"],
                "end": nt["end"],
                "err_cents": None,
                "octave_diff": False,
                "verdict": VERDICT_TEXT["unclear"],
                "verdict_code": "unclear",
                "hint": "Bản mẫu không rõ nốt ở đoạn này" if ref_poor else "Nốt này không có trong bản mẫu",
                "hint_codes": ["ref_unclear_here"] if ref_poor else ["note_not_in_ref"],
                "onset_err_ms": 0.0,
                "ref_start": 0.0,
                "ref_end": 0.0,
                "vibrato": False,
            })
            continue
        rn = ref_notes[r_idx]
        matched += 1
        err = round((to_cents(nt["freq"]) - to_cents(rn["freq"])) + global_oct_cents, 1)
        octave_diff = bool(not is_freestyle and octave_normalize and raw_oct != 0)
        onset_ms = round((nt["start"] - rn["start"]) * 1000.0, 1)
        rel_onset_ms = round((nt["start"] - (start_off_ms / 1000.0) - rn["start"]) * 1000.0, 1)
        onset_errs.append(abs(rel_onset_ms))
        dur_ratio = (nt["end"] - nt["start"]) / max(1e-3, rn["end"] - rn["start"])
        stats = _note_stats(u_times, u_f0, nt, speed=speed)
        code = verdict_code(err)
        hint, hint_codes = _hint_for(err, onset_ms, dur_ratio, stats, True)
        if octave_diff:
            hint_codes = ["octave_diff"] + hint_codes
            hint = f"{OCTAVE_HINT}; {hint}" if hint else OCTAVE_HINT
        notes_out.append({
            "midi": nt["midi"],
            "start": nt["start"],
            "end": nt["end"],
            "err_cents": err,
            "octave_diff": octave_diff,
            "verdict": VERDICT_TEXT[code],
            "verdict_code": code,
            "hint": hint,
            "hint_codes": hint_codes,
            "onset_err_ms": onset_ms,
            "ref_start": round(min(ref_window), 3) if ref_window else 0.0,
            "ref_end": round(max(ref_window), 3) if ref_window else 0.0,
            "vibrato": bool(stats and stats["vibrato"]),
        })
        w = max(0.05, nt["end"] - nt["start"])
        weighted_err += w * abs(err)
        weight_sum += w
        if stats is not None:
            mads.append(stats["mad"] * (0.4 if stats["vibrato"] else 1.0))
            if stats["vibrato"]:
                vibrato_count += 1
                vibrato_rates.append(stats["rate"])

    n_user = len(user_notes)
    n_ref = len(ref_notes)
    unmatched = sum(1 for n in notes_out if n["verdict_code"] == "unclear")
    missing = 0 if ref_poor else max(0, n_ref - len(used_ref))

    if ref_poor:
        pitch_score = clamp_score(100 - mean_cents * PITCH_SLOPE_FRAME)
        rhythm_score = clamp_score(100 - (abs(start_off_ms) + mean_off * 1000) / 5)
    else:
        if weight_sum > 0:
            pitch_score = clamp_score(100 - (weighted_err / weight_sum) * PITCH_SLOPE_NOTE)
        else:
            pitch_score = clamp_score(100 - mean_cents * PITCH_SLOPE_FRAME)

        denom = max(1, max(n_user, n_ref))
        density = matched / denom
        if onset_errs and density >= DENSE_MATCH_RATIO:
            mean_onset = sum(onset_errs) / len(onset_errs)
            base = 100 - (abs(start_off_ms) + mean_onset) / RHYTHM_SLOPE_MS
        elif onset_errs:
            base = RHYTHM_NEUTRAL_BASE
        else:
            base = 100 - (abs(start_off_ms) + mean_off * 1000) / 5
        rhythm_score = clamp_score(base - UNMATCHED_PENALTY * (unmatched + missing) / denom)

    if mads:
        stability_score = clamp_score(100 - (sum(mads) / len(mads)) * STABILITY_SLOPE)
    else:
        stability_score = 100.0

    ornament = round(100.0 * vibrato_count / n_user, 1) if n_user else 0.0
    vibrato_rate = round(sum(vibrato_rates) / len(vibrato_rates), 2) if vibrato_rates else 0.0
    ornament_bonus = min(5.0, ornament * 0.1)

    if is_freestyle:
        score = clamp_score(freestyle_score) if (quality_status == "ok" and freestyle_score is not None) else 0.0
    elif ref_poor:
        score = clamp_score(pitch_score * WEIGHT_PITCH + rhythm_score * WEIGHT_RHYTHM + stability_score * WEIGHT_STABILITY + ornament_bonus)
    else:
        denom = max(1, max(n_user, n_ref))
        score = clamp_score(
            pitch_score * WEIGHT_PITCH + rhythm_score * WEIGHT_RHYTHM + stability_score * WEIGHT_STABILITY
            - SCORE_MISSING_PENALTY * (unmatched + missing) / denom
            + ornament_bonus
        )

    ok_count = sum(1 for n in notes_out if n["verdict_code"] == "ok")
    off_count = sum(1 for n in notes_out if n["verdict_code"] in ("off", "octave"))
    minor_count = sum(1 for n in notes_out if n["verdict_code"] == "minor")
    unclear_count = sum(1 for n in notes_out if n["verdict_code"] == "unclear")
    verdict_counts = {
        "ok": ok_count,
        "minor": minor_count,
        "off": off_count,
        "octave": sum(1 for n in notes_out if n["verdict_code"] == "octave"),
        "unclear": unclear_count,
    }
    summary_codes = []
    hint_bits = []
    if ref_poor:
        summary_codes.append("ref_poor")
        hint_bits.append("Bản mẫu không rõ từng nốt — chấm cao độ và đều giọng")
    if ok_count:
        summary_codes.append("ok_count")
        hint_bits.append(f"{ok_count} nốt chuẩn")
    if minor_count:
        summary_codes.append("minor_count")
        hint_bits.append(f"{minor_count} nốt lệch nhẹ")
    if off_count:
        summary_codes.append("off_count")
        hint_bits.append(f"{off_count} nốt lệch cao độ")
    if unclear_count:
        summary_codes.append("unclear_count")
        hint_bits.append(f"{unclear_count} nốt chưa khớp được")
    if missing:
        summary_codes.append("missing_count")
        hint_bits.append(f"thiếu {missing} nốt so với mẫu")
    summary_hint = ", ".join(hint_bits) if hint_bits else ""

    warped = []
    for i in range(len(s_times)):
        vs = [v for v in warp.get(i, []) if v > 0]
        warped.append(round(sum(vs) / len(vs), 1) if vs else 0.0)
    st, sf = downsample(s_times, s_f0)
    _, wf = downsample(s_times, warped)

    notes_out.sort(key=lambda n: n["start"])
    result = {
        "metrics": {
            "reference_quality": reference_quality,
            "mean_abs_cents": mean_cents,
            "median_cents": med_cents,
            "mean_offset_ms": round(mean_off * 1000, 1),
            "start_offset_ms": round(start_off_ms, 1),
            "octave_shift": raw_oct,
            "pairs": len(errs),
            "dtw_distance": dist,
            "pitch_score": pitch_score,
            "time_score": rhythm_score,
            "rhythm_score": rhythm_score,
            "stability_score": stability_score,
            "ornament": ornament,
            "matched_notes": matched,
            "unmatched_notes": unmatched,
            "missing_notes": missing,
            "vibrato_rate": vibrato_rate,
            "score": score,
            "summary_hint": summary_hint,
            "verdict_counts": verdict_counts,
            "summary_codes": summary_codes,
            "mode": "freestyle" if is_freestyle else "standard",
            "key_shift_cents": round(key_shift_cents, 1),
            "freestyle_score": freestyle_score,
            "quality_status": quality_status,
            "quality_issues": quality_issues,
            "score_valid": quality_status == "ok",
            "scoring_version": "dsp_v2",
        },
        "sample": {"times": st, "f0": sf},
        "user_warped": {"times": st, "f0": wf},
        "notes": notes_out,
    }
    if include_warped_full:
        result["user_warped_full"] = {"times": [round(t, 3) for t in s_times], "f0": warped}
        result["sample_full"] = {"times": [round(t, 3) for t in s_times], "f0": [round(v, 1) for v in s_f0]}
    return result


def wav_duration_seconds(data):
    import io as _io
    import wave as _wave

    try:
        with _wave.open(_io.BytesIO(data), "rb") as w:
            fr = w.getframerate() or 1
            return round(w.getnframes() / fr, 2)
    except Exception:
        return None


def compare(sample_data, user_data, sample_key=None, include_warped_full=False, speed=1.0, mode="standard"):
    try:
        sp = float(speed)
    except (TypeError, ValueError):
        sp = 1.0
    if not math.isfinite(sp) or sp <= 0.0:
        sp = 1.0
    sp = max(0.4, min(1.5, sp))
    state = _reference_state(sample_data, sample_key)
    user_max_sec = min(90.0, MAX_COMPARE_SECONDS / sp)
    u_samples, u_sr = pitch_service.read_mono_wav(user_data, max_seconds=user_max_sec)
    u_samples, u_sr = pitch_service.resample_16k(u_samples, u_sr)
    u_times, u_f0 = pitch_service.estimate_f0(u_samples, u_sr, hop=256, fmin=70.0)
    u_quality = pitch_service.last_quality()
    if u_sr and len(u_samples) < int(u_sr * 0.05):
        raise CompareEmptyError("too_short", "user audio shorter than 50 ms")
    if not state["has_frames"]:
        raise CompareEmptyError("reference_invalid", "reference audio has no pitch frames")
    if not state["valid"]:
        raise CompareEmptyError("reference_invalid", "reference audio too quiet to trim")
    if not u_times:
        raise CompareEmptyError("no_voice", "no pitch frames detected in user audio")
    uploaded_seconds = wav_duration_seconds(user_data)
    analyzed_seconds = round(len(u_samples) / u_sr, 2) if u_sr else 0.0
    truncated = bool(uploaded_seconds is not None and analyzed_seconds and uploaded_seconds > analyzed_seconds + 0.05)
    u_a, u_b = onset_trim(u_samples, u_sr)
    if u_b <= u_a:
        raise CompareEmptyError("too_quiet", "user audio amplitude too low to analyze")
    u_keep = [i for i, t in enumerate(u_times) if u_a - 0.001 <= t <= u_b + 0.001]
    if not u_keep:
        raise CompareEmptyError("no_voice", "no voiced frames after trim")
    s_times = state["times"]
    s_f0 = state["f0"]
    if abs(sp - 1.0) > 1e-3:
        u_times = [round(u_times[i] * sp, 4) for i in u_keep]
    else:
        u_times = [u_times[i] for i in u_keep]
    u_f0 = [u_f0[i] for i in u_keep]
    start_off = round(u_a * sp - state["onset_a"], 3)
    user_sha = hashlib.sha256(user_data).hexdigest()
    bleed_detected = False
    if user_sha != state.get("raw_sha256"):
        user_bleed_sig = _downsample_bleed_sig(u_samples, u_sr)
        bleed_detected = _detect_reference_bleed(state.get("bleed_sig"), user_bleed_sig)
    result = compare_contours(
        s_times,
        s_f0,
        u_times,
        u_f0,
        start_off_ms=start_off * 1000.0,
        include_warped_full=include_warped_full,
        speed=sp,
        mode=mode,
        ref_quality=state.get("quality"),
        user_quality=u_quality,
        bleed_detected=bleed_detected,
    )
    m = result.get("metrics")
    if m is not None:
        m["uploaded_seconds"] = uploaded_seconds
        m["analyzed_seconds"] = analyzed_seconds
        m["truncated"] = truncated
    return result
