from __future__ import annotations

import io
import math
import struct
import threading
import wave
from typing import Optional

_LAST_QUALITY_TLS = threading.local()

try:
    import numpy as np
except Exception:
    np = None

FRAME = 1024
HOP = 1024
FMIN = 50.0
FMAX = 1000.0
MAX_SECONDS = 15.0
MAX_FRAMES = 24000
UNIFORM_SR = 16000


def resample_16k(samples, sr):
    if sr == UNIFORM_SR:
        return samples, sr
    if sr <= 0 or len(samples) == 0:
        return samples, sr
    if np is None:
        step = sr / UNIFORM_SR
        out = []
        for i in range(int(len(samples) / step)):
            pos = i * step
            k = int(pos)
            frac = pos - k
            a = samples[k]
            b = samples[k + 1] if k + 1 < len(samples) else a
            out.append(a + (b - a) * frac)
        return out, UNIFORM_SR
    arr = np.nan_to_num(np.asarray(samples, dtype=np.float64), nan=0.0, posinf=1.0, neginf=-1.0)
    n_out = int(round(len(arr) * UNIFORM_SR / sr))
    if n_out <= 0:
        return [], UNIFORM_SR
    out = None
    try:
        import math as _math

        from scipy.signal import resample_poly as _resample_poly

        g = _math.gcd(UNIFORM_SR, int(sr))
        up = UNIFORM_SR // g
        down = int(sr) // g
        if max(up, down) <= 1000:
            out = _resample_poly(arr, up, down)
    except Exception:
        out = None
    if out is None:
        idx = np.linspace(0.0, max(0, len(arr) - 1), num=n_out)
        lo = np.floor(idx).astype(np.int64)
        hi = np.minimum(lo + 1, len(arr) - 1)
        frac = idx - lo
        out = arr[lo] * (1.0 - frac) + arr[hi] * frac
    if len(out) > n_out:
        out = out[:n_out]
    elif len(out) < n_out:
        tail = np.full(n_out - len(out), out[-1] if len(out) else 0.0, dtype=np.float64)
        out = np.concatenate([out, tail])
    return out.tolist(), UNIFORM_SR


def read_mono_wav(data: bytes, max_seconds: Optional[float] = MAX_SECONDS):
    bio = io.BytesIO(data)
    try:
        w = wave.open(bio, "rb")
    except Exception:
        return _decode_via_librosa(data, max_seconds=max_seconds)
    n = w.getnframes()
    ch = w.getnchannels()
    sr = w.getframerate()
    sw = w.getsampwidth()
    if sr <= 0 or ch <= 0 or sw not in (1, 2, 4) or n < 0:
        w.close()
        raise ValueError("bad wav header")
    frame_bytes = ch * sw
    limit = n
    if max_seconds is not None and max_seconds > 0:
        limit = min(limit, int(sr * max_seconds))
    raw = w.readframes(limit)
    w.close()
    n = min(limit, len(raw) // frame_bytes)
    raw = raw[: n * frame_bytes]
    if np is None:
        if sw == 1:
            vals = struct.unpack("<%dB" % (n * ch), raw)
            samples = [(v - 128) / 128.0 for v in vals]
        elif sw == 2:
            vals = struct.unpack("<%dh" % (n * ch), raw)
            samples = [v / 32768.0 for v in vals]
        else:
            vals = struct.unpack("<%di" % (n * ch), raw)
            samples = [v / 2147483648.0 for v in vals]
        if ch > 1:
            mono = []
            for i in range(n):
                s = 0.0
                for c in range(ch):
                    s += samples[i * ch + c]
                mono.append(s / ch)
            samples = mono
        return samples, sr
    if sw == 1:
        samples = (np.frombuffer(raw, dtype=np.uint8).astype(np.float64) - 128.0) / 128.0
    elif sw == 2:
        samples = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
    else:
        samples = np.frombuffer(raw, dtype="<i4").astype(np.float64) / 2147483648.0
    if ch > 1:
        mono = np.zeros(n, dtype=np.float64)
        for c in range(ch):
            mono += samples[c::ch]
        samples = mono / ch
    return samples, sr


def _decode_via_librosa(data: bytes, max_seconds: Optional[float] = MAX_SECONDS):
    samples = None
    sr = None
    try:
        import soundfile as sf
        bio = io.BytesIO(data)
        data_arr, sr = sf.read(bio, dtype="float32")
        if data_arr.ndim > 1:
            data_arr = data_arr.mean(axis=1)
        samples = data_arr
    except Exception:
        try:
            import librosa
            bio = io.BytesIO(data)
            arr, sr = librosa.load(bio, sr=None, mono=True)
            samples = arr
        except Exception:
            raise ValueError("wav decode failed")

    if np is None:
        raise ValueError("wav decode failed")
    if sr is None or sr <= 0 or samples is None or len(samples) == 0:
        raise ValueError("bad wav header")
    arr = np.nan_to_num(np.asarray(samples, dtype=np.float64), nan=0.0, posinf=1.0, neginf=-1.0)
    if max_seconds is not None and max_seconds > 0:
        limit = int(sr * max_seconds)
        arr = arr[:limit]
    return arr, int(sr)


def estimate_f0_reference(samples, sr, frame=FRAME, hop=HOP, fmin=FMIN):
    if sr <= 0 or frame <= 0 or hop <= 0 or fmin <= 0:
        return [], []
    times = []
    f0s = []
    n = len(samples)
    lmin = max(1, int(sr / FMAX))
    lmax = int(sr / fmin)
    need = 2 * lmax + 1
    if frame < need:
        frame = 1
        while frame < need:
            frame <<= 1
    pos = 0
    while pos + frame <= n:
        seg = samples[pos:pos + frame]
        e = 0.0
        for s in seg:
            e += s * s
        e /= frame
        t = round(pos / sr, 3)
        if e < 0.000001:
            times.append(t)
            f0s.append(0.0)
            pos += hop
            continue
        best = 0.0
        norms = []
        top = min(lmax, frame // 2)
        if np is not None:
            s_arr = np.asarray(seg, dtype=np.float64)
            corr = np.correlate(s_arr, s_arr, mode="full")[len(s_arr) - 1 :]
            lens = np.arange(frame, frame - top, -1, dtype=np.float64)
            raw_norms = corr[:top] / (lens * (e + 1e-9))
            norms = raw_norms[lmin:top].tolist()
            best = max(norms) if norms else 0.0
        else:
            for lag in range(lmin, top):
                v = 0.0
                for i in range(frame - lag):
                    v += seg[i] * seg[i + lag]
                nv = v / ((frame - lag) * (e + 0.000000001))
                norms.append(nv)
                if nv > best:
                    best = nv
        if best < 0.3:
            f = 0.0
        else:
            pick = -1
            for k in range(1, len(norms) - 1):
                if norms[k] >= best * 0.9 and norms[k] >= norms[k - 1] and norms[k] >= norms[k + 1]:
                    pick = k
                    break
            if pick < 0:
                for k, nv in enumerate(norms):
                    if nv == best:
                        pick = k
                        break
            lag = float(lmin + pick)
            if 0 < pick < len(norms) - 1:
                y0 = norms[pick - 1]
                y1 = norms[pick]
                y2 = norms[pick + 1]
                den = y0 - 2 * y1 + y2
                if den < -1e-12:
                    delta = 0.5 * (y0 - y2) / den
                    if -1.0 <= delta <= 1.0:
                        lag = lag + delta
            if lag < 1.0:
                lag = 1.0
            f = round(sr / lag, 1)
        times.append(t)
        f0s.append(f)
        pos += hop
        if len(times) >= MAX_FRAMES:
            break
    return times, f0s


def _octave_smooth(f0s, window=5, passes=2, max_cents=700.0):
    if np is None or len(f0s) == 0:
        return list(f0s) if f0s is not None else []
    arr = np.asarray(f0s, dtype=np.float64)
    voiced = arr > 0
    if int(voiced.sum()) < 5:
        return [round(float(v), 1) for v in arr]
    half = window // 2
    for _ in range(passes):
        stacks = [arr]
        for off in range(1, half + 1):
            if off >= len(arr):
                stacks.append(np.full_like(arr, np.nan))
                stacks.append(np.full_like(arr, np.nan))
            else:
                stacks.append(np.concatenate((arr[off:], np.full(off, np.nan))))
                stacks.append(np.concatenate((np.full(off, np.nan), arr[:-off])))
        M = np.nanmedian(np.stack(stacks), axis=0)
        safe = np.where(M > 0, M, 1.0)
        ratio = np.where(voiced & (M > 0), arr / safe, 1.0)
        cents = 1200 * np.log2(np.where(ratio > 0, ratio, 1.0))
        fix = voiced & (M > 0) & (np.abs(cents) > max_cents)
        folded = np.where(cents > 0, arr * 0.5, arr * 2.0)
        fold_ratio = np.where(voiced & (M > 0), folded / safe, 1.0)
        fold_cents = np.abs(1200 * np.log2(np.where(fold_ratio > 0, fold_ratio, 1.0)))
        replacement = np.where(fold_cents <= 400.0, folded, M)
        arr = np.where(fix, replacement, arr)
    return [round(float(v), 1) for v in arr]


def smooth_series(f0s, window=7):
    if not f0s or window <= 1:
        return list(f0s)
    if np is not None:
        arr = np.asarray(f0s, dtype=np.float64)
        half = window // 2
        stacks = [arr]
        for off in range(1, half + 1):
            padded = np.concatenate((np.full(off, arr[0] if len(arr) else 0.0), arr[:-off])) if off < len(arr) else np.full_like(arr, arr[0] if len(arr) else 0.0)
            stacks.append(padded)
            padded_hi = np.concatenate((arr[off:], np.full(min(off, len(arr)), arr[-1] if len(arr) else 0.0)))
            stacks.append(padded_hi)
        med = np.median(np.stack(stacks), axis=0)
        return [round(float(v), 1) for v in med]
    out = []
    n = len(f0s)
    for i in range(n):
        lo = max(0, i - window // 2)
        hi = min(n, i + window // 2 + 1)
        w = sorted(f0s[lo:hi])
        out.append(w[len(w) // 2])
    return out


def _parabolic_interp(arr, idx):
    n = len(arr)
    if idx <= 0 or idx >= n - 1:
        return float(idx)
    y0 = float(arr[idx - 1])
    y1 = float(arr[idx])
    y2 = float(arr[idx + 1])
    den = y0 - 2.0 * y1 + y2
    if abs(den) < 1e-12:
        return float(idx)
    delta = 0.5 * (y0 - y2) / den
    if abs(delta) <= 1.0:
        return float(idx) + delta
    return float(idx)


def _extract_yin_candidates(cmndf_row, lmin, sr, dip_thr, k_max=3):
    span = len(cmndf_row)
    if span < 3:
        return []
    mids = cmndf_row[1:-1]
    is_min = (mids <= cmndf_row[:-2]) & (mids <= cmndf_row[2:])
    idxs = np.nonzero(is_min)[0] + 1
    if idxs.size == 0:
        best_idx = int(np.argmin(cmndf_row))
        val = float(cmndf_row[best_idx])
        if val > dip_thr:
            return []
        lag = max(1.0, float(lmin) + _parabolic_interp(cmndf_row, best_idx))
        return [(sr / lag, val)]
    good = idxs[cmndf_row[idxs] <= dip_thr]
    if good.size == 0:
        return []
    first_deep = None
    for gi in good:
        if cmndf_row[gi] <= 0.15:
            first_deep = int(gi)
            break
    if first_deep is None:
        min_good = float(np.min(cmndf_row[good]))
        thr_first = min(dip_thr, min_good + 0.05)
        for gi in good:
            if cmndf_row[gi] <= thr_first:
                first_deep = int(gi)
                break
    order = np.argsort(cmndf_row[good])
    picked = []
    if first_deep is not None:
        picked.append(first_deep)
    for pos in order:
        cand = int(good[pos])
        if cand in picked:
            continue
        if any(abs(cand - p) <= 2 for p in picked):
            continue
        picked.append(cand)
        if len(picked) >= k_max:
            break
    out = []
    for p in picked:
        lag = max(1.0, float(lmin) + _parabolic_interp(cmndf_row, p))
        val = float(cmndf_row[p])
        if first_deep is not None and p > first_deep:
            val += 0.18
        out.append((sr / lag, val))
    return out


def _viterbi_track(cand_lists):
    import math as _math

    n = len(cand_lists)
    out = np.zeros(n, dtype=np.float64)
    i = 0
    while i < n:
        if not cand_lists[i]:
            i += 1
            continue
        j = i
        while j < n and cand_lists[j]:
            j += 1
        seg_len = j - i
        if seg_len == 1:
            best = min(cand_lists[i], key=lambda item: item[1])
            out[i] = best[0]
            i = j
            continue
        dp = [[0.0] * len(cand_lists[i + t]) for t in range(seg_len)]
        bt = [[0] * len(cand_lists[i + t]) for t in range(seg_len)]
        for k, (_, cost) in enumerate(cand_lists[i]):
            dp[0][k] = cost
        for t in range(1, seg_len):
            prev_c = cand_lists[i + t - 1]
            cur_c = cand_lists[i + t]
            for ck, (cf, cc) in enumerate(cur_c):
                best_val = 1e18
                best_pk = 0
                for pk, (pf, _) in enumerate(prev_c):
                    dc = abs(1200.0 * _math.log2(cf / pf))
                    trans = 0.0008 * dc if dc <= 600.0 else (0.48 + 0.0004 * (dc - 600.0))
                    val = dp[t - 1][pk] + trans + cc
                    if val < best_val:
                        best_val = val
                        best_pk = pk
                dp[t][ck] = best_val
                bt[t][ck] = best_pk
        last_k = min(range(len(dp[-1])), key=lambda k: dp[-1][k])
        for t in range(seg_len - 1, -1, -1):
            out[i + t] = cand_lists[i + t][last_k][0]
            last_k = bt[t][last_k]
        i = j
    return out


def estimate_f0_with_quality(samples, sr, frame=FRAME, hop=HOP, fmin=FMIN):
    if np is None or sr <= 0 or frame <= 0 or hop <= 0 or fmin <= 0:
        times, f0s = estimate_f0_reference(samples, sr, frame=frame, hop=hop, fmin=fmin)
        voiced = [f for f in f0s if f > 0]
        vr = round(len(voiced) / len(f0s), 4) if f0s else 0.0
        return times, f0s, {
            "clip_ratio": 0.0,
            "rms_db": -60.0,
            "voiced_ratio": vr,
            "mean_clarity": 0.8 if voiced else 0.0,
            "f0_iqr_cents": 0.0,
        }
    import math as _math

    arr = np.nan_to_num(np.asarray(samples, dtype=np.float64), nan=0.0, posinf=1.0, neginf=-1.0)
    n = len(arr)
    clip_ratio = float(np.mean(np.abs(arr) >= 0.995)) if n else 0.0
    rms_all = float(np.sqrt(np.mean(arr * arr))) if n else 0.0
    rms_db = round(20.0 * _math.log10(max(rms_all, 1e-6)), 2)
    lmin = max(1, int(sr / FMAX))
    lmax = int(sr / fmin)
    need = 2 * lmax + 1
    if frame < need:
        frame = 1
        while frame < need:
            frame <<= 1
    if n < frame or lmax <= lmin:
        return [], [], {
            "clip_ratio": round(clip_ratio, 4),
            "rms_db": rms_db,
            "voiced_ratio": 0.0,
            "mean_clarity": 0.0,
            "f0_iqr_cents": 0.0,
        }

    W = max(16, frame - lmax)
    starts = np.arange(0, n - frame + 1, hop, dtype=np.int64)
    if starts.size >= MAX_FRAMES:
        starts = starts[:MAX_FRAMES]
    n_frames = int(starts.size)
    if n_frames == 0:
        return [], [], {
            "clip_ratio": round(clip_ratio, 4),
            "rms_db": rms_db,
            "voiced_ratio": 0.0,
            "mean_clarity": 0.0,
            "f0_iqr_cents": 0.0,
        }
    times = [round(int(p) / sr, 3) for p in starts]

    cs = np.empty(n + 1, dtype=np.float64)
    cs[0] = 0.0
    np.cumsum(arr * arr, out=cs[1:])
    frame_energy = (cs[starts + frame] - cs[starts]) / float(frame)
    e0 = cs[starts + W] - cs[starts]

    fft_size = 1
    while fft_size < frame + W:
        fft_size <<= 1
    lag_range = np.arange(1, lmax + 1, dtype=np.float64)
    lag_offsets = np.arange(lmax + 1, dtype=np.int64)[None, :]
    batch = 32
    sub_list = []
    min_cmndf = np.ones(n_frames, dtype=np.float64)
    active = frame_energy >= 0.000001
    for lo in range(0, n_frames, batch):
        hi = min(lo + batch, n_frames)
        b_starts = starts[lo:hi]
        win_full = np.empty((hi - lo, frame), dtype=np.float64)
        for bi, st in enumerate(b_starts):
            win_full[bi] = arr[st : st + frame]
        spec_full = np.fft.rfft(win_full, fft_size, axis=1)
        spec_head = np.fft.rfft(win_full[:, :W], fft_size, axis=1)
        ac = np.fft.irfft(spec_full * np.conj(spec_head), fft_size, axis=1)[:, : lmax + 1].real
        lag_idx = b_starts[:, None] + lag_offsets
        e_lag = cs[lag_idx + W] - cs[lag_idx]
        diff_pos = np.maximum(0.0, e0[lo:hi, None] + e_lag[:, 1:] - 2.0 * ac[:, 1:])
        run_sum = np.cumsum(diff_pos, axis=1)
        denom = np.where(run_sum > 1e-12, run_sum / lag_range[None, :], 1.0)
        vals = np.where(run_sum > 1e-12, diff_pos / denom, 1.0)
        sub_b = vals[:, lmin - 1 : lmax]
        min_cmndf[lo:hi] = sub_b.min(axis=1)
        sub_list.append((lo, hi, sub_b))
        del win_full, spec_full, spec_head, ac, lag_idx, e_lag, diff_pos, run_sum, denom, vals

    clarity = np.clip(1.0 - min_cmndf, 0.0, 1.0)
    if active.any():
        med_c = float(np.median(clarity[active]))
        thr_c = float(np.clip(med_c * 0.55, 0.48, 0.62))
        dip_thr = 1.0 - thr_c
    else:
        dip_thr = 0.45

    cand_lists = [[] for _ in range(n_frames)]
    voiced_clarities = []
    for lo, hi, sub_b in sub_list:
        for bi in range(hi - lo):
            i = lo + bi
            if not active[i] or min_cmndf[i] > dip_thr:
                continue
            cands = _extract_yin_candidates(sub_b[bi], lmin, sr, dip_thr, k_max=3)
            if not cands:
                continue
            cand_lists[i] = cands
            voiced_clarities.append(float(clarity[i]))
    del sub_list

    f0_arr = _viterbi_track(cand_lists)
    f0s = _octave_smooth(np.round(f0_arr, 1), window=3, passes=1)
    voiced = [v for v in f0s if v > 0]
    vr = round(len(voiced) / n_frames, 4) if n_frames else 0.0
    mean_clarity = round(float(np.mean(voiced_clarities)), 4) if voiced_clarities else 0.0
    if len(voiced) >= 4:
        c_arr = 1200.0 * np.log2(np.asarray(voiced, dtype=np.float64) / 440.0)
        iqr = round(float(np.percentile(c_arr, 75) - np.percentile(c_arr, 25)), 1)
    else:
        iqr = 0.0
    quality = {
        "clip_ratio": round(clip_ratio, 4),
        "rms_db": rms_db,
        "voiced_ratio": vr,
        "mean_clarity": mean_clarity,
        "f0_iqr_cents": iqr,
    }
    _LAST_QUALITY_TLS.value = quality
    return times, f0s, quality


def last_quality():
    return getattr(_LAST_QUALITY_TLS, "value", None)


def estimate_f0(samples, sr, frame=FRAME, hop=HOP, fmin=FMIN):
    times, f0s, _ = estimate_f0_with_quality(samples, sr, frame=frame, hop=hop, fmin=fmin)
    return times, f0s
