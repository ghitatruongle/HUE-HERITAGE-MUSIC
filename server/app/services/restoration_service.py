import io
import math
import struct
import wave

try:
    import numpy as np
except Exception:
    np = None

from ..audio_dsp import fft as dsp_fft
from . import pitch_service

MAX_SECONDS = 180.0
CLICK_THR = 0.3
GATE_MULT = 2.0
GATE_FLOOR = 0.15
TARGET_PEAK = 0.89
VALID_PRESETS = ("gentle", "balanced", "archival")
PRESET_CONFIG = {
    "gentle": {"floor": 0.35, "alpha": 1.1, "notch50": False, "hp_hz": 30.0},
    "balanced": {"floor": 0.20, "alpha": 1.5, "notch50": False, "hp_hz": 40.0},
    "archival": {"floor": 0.10, "alpha": 2.0, "notch50": True, "hp_hz": 55.0},
}
LABEL = "Phục dựng – bản xử lý"


def remove_dc(samples):
    if np is not None:
        arr = np.asarray(samples, dtype=np.float64)
        mean = float(arr.mean()) if arr.size else 0.0
        return (arr - mean if arr.size else arr), mean
    n = len(samples)
    mean = sum(samples) / n if n else 0.0
    return [s - mean for s in samples], mean


def _highpass(samples, sr, cutoff_hz):
    if cutoff_hz <= 0 or sr <= 0 or len(samples) < 2:
        return samples
    rc = 1.0 / (2.0 * math.pi * cutoff_hz)
    dt = 1.0 / sr
    alpha = rc / (rc + dt)
    if np is not None:
        arr = np.asarray(samples, dtype=np.float64)
        try:
            from scipy.signal import lfilter

            return lfilter([alpha, -alpha], [1.0, -alpha], arr)
        except Exception:
            out = np.empty_like(arr)
            out[0] = arr[0]
            prev_x = arr[0]
            prev_y = arr[0]
            for i in range(1, arr.size):
                cur = arr[i]
                y = alpha * (prev_y + cur - prev_x)
                out[i] = y
                prev_x = cur
                prev_y = y
            return out
    out = [samples[0]]
    prev_x = samples[0]
    prev_y = samples[0]
    for i in range(1, len(samples)):
        cur = samples[i]
        y = alpha * (prev_y + cur - prev_x)
        out.append(y)
        prev_x = cur
        prev_y = y
    return out


def _notch(samples, sr, freq_hz=50.0, q=25.0):
    if freq_hz <= 0 or freq_hz >= sr * 0.45 or len(samples) < 4:
        return samples
    w0 = 2.0 * math.pi * freq_hz / sr
    alpha = math.sin(w0) / (2.0 * q)
    cos_w0 = math.cos(w0)
    a0 = 1.0 + alpha
    b = [1.0 / a0, (-2.0 * cos_w0) / a0, 1.0 / a0]
    a = [1.0, (-2.0 * cos_w0) / a0, (1.0 - alpha) / a0]
    if np is not None:
        arr = np.asarray(samples, dtype=np.float64)
        try:
            from scipy.signal import lfilter

            return lfilter(b, a, arr)
        except Exception:
            pass
    out = list(samples)
    x1 = x2 = y1 = y2 = 0.0
    b0, b1, b2 = b
    _, a1, a2 = a
    for i in range(len(out)):
        x0 = out[i]
        y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        out[i] = y0
        x2, x1 = x1, x0
        y2, y1 = y1, y0
    return out


def remove_clicks(samples):
    if np is not None:
        arr = np.asarray(samples, dtype=np.float64)
        if arr.size < 5:
            return arr.copy(), 0
        out = arr.copy()
        prev = arr[:-2]
        mid = arr[1:-1]
        nxt = arr[2:]
        diff_l = np.abs(mid - prev)
        diff_r = np.abs(mid - nxt)
        diff_lr = np.abs(prev - nxt)
        mad = float(np.median(np.abs(np.diff(arr)))) if arr.size > 1 else 0.0
        thr = min(CLICK_THR, max(0.08, 6.0 * mad))
        iso = (diff_l > thr) & (diff_r > thr) & (diff_lr < thr * 1.5)
        fixed = int(iso.sum())
        if fixed > 0:
            out[1:-1][iso] = 0.5 * (prev[iso] + nxt[iso])
        d = np.abs(np.diff(out))
        spike_mask = d > max(CLICK_THR, 8.0 * mad)
        idx = np.flatnonzero(spike_mask)
        if idx.size > 0:
            k = 0
            while k < idx.size:
                s = int(idx[k])
                e = s + 1
                while k + 1 < idx.size and int(idx[k + 1]) - int(idx[k]) <= 3:
                    k += 1
                    e = int(idx[k]) + 1
                if 1 <= e - s <= 4 and s > 0 and e + 1 < out.size:
                    v0 = out[s - 1]
                    v1 = out[e + 1]
                    if abs(v1 - v0) < max(CLICK_THR, 4.0 * mad):
                        span = e - s + 1
                        for j in range(s, e + 1):
                            frac = (j - (s - 1)) / (span + 1)
                            out[j] = v0 + (v1 - v0) * frac
                            fixed += 1
                k += 1
        return out, fixed
    out = list(samples)
    fixed = 0
    for i in range(1, len(samples) - 1):
        a = samples[i - 1]
        b = samples[i]
        c = samples[i + 1]
        if abs(b - a) > CLICK_THR and abs(b - c) > CLICK_THR and abs(a - c) < CLICK_THR:
            out[i] = (a + c) / 2
            fixed += 1
    return out, fixed


def spectral_gate(frames, floor=GATE_FLOOR, alpha=1.5):
    if np is not None and frames:
        mat = np.asarray(frames, dtype=np.float64)
        n_fft = mat.shape[1] if mat.ndim == 2 else 0
        if n_fft > 0 and (n_fft & (n_fft - 1)) == 0:
            spec = np.fft.fft(mat, axis=1)
            mags = np.abs(spec)
            power = mags * mags
            noise_est = np.percentile(power, 10, axis=0, keepdims=True) * alpha + 1e-12
            snr = np.maximum(power - noise_est, 0.0) / (power + 1e-12)
            gain = np.clip(snr, floor, 1.0)
            if gain.shape[0] > 2:
                sm = gain.copy()
                sm[1:-1] = 0.25 * gain[:-2] + 0.5 * gain[1:-1] + 0.25 * gain[2:]
                gain = np.clip(sm, floor, 1.0)
            gated = spec * gain
            rec = np.fft.ifft(gated, axis=1).real
            return [rec[i] for i in range(rec.shape[0])]
    out = []
    for fr in frames:
        spec = dsp_fft.fft(fr)
        mags = sorted([abs(v) for v in spec])
        med = mags[len(mags) // 2]
        thr = med * GATE_MULT + 0.0000001
        gated = []
        for v in spec:
            mag = abs(v)
            if mag >= thr:
                gated.append(v)
            else:
                g = max(floor, mag / thr)
                gated.append(v * g)
        rec = dsp_fft.ifft(gated)
        out.append([v.real for v in rec])
    return out


def peak_of(samples):
    if np is not None:
        arr = np.asarray(samples, dtype=np.float64)
        return float(np.max(np.abs(arr))) if arr.size else 0.0
    p = 0.0
    for s in samples:
        v = abs(s)
        if v > p:
            p = v
    return p


def normalize(samples):
    peak = peak_of(samples)
    if peak <= 0.000001:
        return samples, 0.0
    if np is not None:
        arr = np.asarray(samples, dtype=np.float64)
        rms_val = float(np.sqrt(np.mean(arr * arr))) if arr.size else 0.0
        target_rms = 0.14
        if rms_val > 1e-6:
            g_rms = target_rms / rms_val
            g = min(g_rms, TARGET_PEAK * 1.4 / peak)
        else:
            g = TARGET_PEAK / peak
        scaled = arr * g
        over = np.max(np.abs(scaled))
        if over > TARGET_PEAK:
            scaled = np.tanh(scaled / TARGET_PEAK) * TARGET_PEAK
        return scaled, peak
    g = TARGET_PEAK / peak
    return [s * g for s in samples], peak


def to_wav_bytes(samples, sr):
    bio = io.BytesIO()
    with wave.open(bio, "wb") as w:
        if np is not None:
            arr = np.asarray(samples, dtype=np.float64)
            if arr.ndim == 2:
                ch, n = arr.shape
                w.setnchannels(ch)
                w.setsampwidth(2)
                w.setframerate(sr)
                interleaved = arr.T.reshape(-1)
                pcm = (np.clip(interleaved, -1.0, 1.0) * 32767.0).astype("<i2")
                w.writeframes(pcm.tobytes())
                return bio.getvalue()
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        if np is not None:
            pcm = (np.clip(np.asarray(samples, dtype=np.float64), -1.0, 1.0) * 32767.0).astype("<i2")
            w.writeframes(pcm.tobytes())
        else:
            clamped = []
            for s in samples:
                if s > 1.0:
                    s = 1.0
                elif s < -1.0:
                    s = -1.0
                clamped.append(int(s * 32767))
            w.writeframes(struct.pack("<%dh" % len(clamped), *clamped))
    return bio.getvalue()


def _read_multichannel(data, max_seconds):
    bio = io.BytesIO(data)
    try:
        with wave.open(bio, "rb") as w:
            n = w.getnframes()
            ch = w.getnchannels()
            sr = w.getframerate()
            sw = w.getsampwidth()
            if sr <= 0 or ch <= 0 or sw not in (1, 2, 4) or n < 0:
                raise ValueError("bad wav header")
            full_dur = n / float(sr)
            limit = min(n, int(sr * max_seconds))
            truncated = n > limit
            raw = w.readframes(limit)
    except wave.Error:
        mono, sr = pitch_service.read_mono_wav(data, max_seconds=max_seconds)
        full_dur = len(mono) / float(sr) if sr > 0 else 0.0
        return [mono], sr, round(full_dur, 2), False
    if np is not None and raw:
        if sw == 1:
            arr = (np.frombuffer(raw, dtype=np.uint8).astype(np.float64) - 128.0) / 128.0
        elif sw == 2:
            arr = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
        else:
            arr = np.frombuffer(raw, dtype="<i4").astype(np.float64) / 2147483648.0
        frames = arr.size // ch
        if frames == 0:
            return [[]], sr, round(full_dur, 2), truncated
        mat = arr[: frames * ch].reshape(frames, ch).T
        if ch > 2:
            mono = mat.mean(axis=0)
            return [mono], sr, round(full_dur, 2), truncated
        return [mat[c] for c in range(ch)], sr, round(full_dur, 2), truncated
    mono, sr = pitch_service.read_mono_wav(data, max_seconds=max_seconds)
    return [mono], sr, round(full_dur, 2), truncated


def _noise_floor_db(frames):
    if not frames:
        return -90.0
    if np is not None:
        mat = np.asarray(frames, dtype=np.float64)
        rms_vals = np.sqrt(np.mean(mat * mat, axis=1))
        quiet = float(np.percentile(rms_vals, 10))
        return round(20.0 * math.log10(max(quiet, 1e-9)), 1)
    vals = []
    for fr in frames:
        if fr:
            vals.append(math.sqrt(sum(v * v for v in fr) / len(fr)))
    vals.sort()
    quiet = vals[max(0, len(vals) // 10)] if vals else 0.0
    return round(20.0 * math.log10(max(quiet, 1e-9)), 1)


def _restore_channel(samples, sr, cfg):
    total = len(samples)
    if total == 0:
        return samples, 0.0, 0, -90.0
    work, dc = remove_dc(samples)
    work = _highpass(work, sr, cfg["hp_hz"])
    if cfg["notch50"]:
        work = _notch(work, sr, freq_hz=50.0, q=25.0)
    work, clicks = remove_clicks(work)
    size = 1024
    hop = 512
    count_frames = 0
    while count_frames * hop + size < total:
        count_frames += 1
    count_frames += 1
    pad_len = count_frames * hop + size - total
    if np is None:
        work = list(work) + [0.0] * pad_len
    else:
        pad = np.zeros(pad_len, dtype=np.float64)
        work = np.concatenate([np.asarray(work, dtype=np.float64), pad])
    frames, win = dsp_fft.stft(work, size, hop)
    noise_db = _noise_floor_db(frames)
    gated = spectral_gate(frames, floor=cfg["floor"], alpha=cfg["alpha"])
    rec = dsp_fft.istft(gated, win, size, hop)[:total]
    return rec, dc, clicks, noise_db


def restore(data, preset="balanced"):
    if preset not in VALID_PRESETS:
        raise ValueError("bad preset")
    cfg = PRESET_CONFIG[preset]
    channels, sr, duration_full, truncated = _read_multichannel(data, MAX_SECONDS)
    if not channels or len(channels[0]) == 0:
        raise ValueError("wav decode failed")
    total = len(channels[0])
    peak_before = round(max(peak_of(ch) for ch in channels), 4)
    restored = []
    dcs = []
    clicks_total = 0
    noises = []
    for ch in channels:
        rec, dc, clicks, noise_db = _restore_channel(ch, sr, cfg)
        restored.append(rec)
        dcs.append(dc)
        clicks_total += clicks
        noises.append(noise_db)
    if np is not None:
        mat = np.vstack([np.asarray(c, dtype=np.float64) for c in restored])
        mat, _ = normalize(mat)
        peak_after = round(peak_of(mat), 4)
        out = to_wav_bytes(mat if len(restored) > 1 else mat[0], sr)
    else:
        mono, _ = normalize(restored[0])
        peak_after = round(peak_of(mono), 4)
        out = to_wav_bytes(mono, sr)
    avg_dc = sum(dcs) / len(dcs) if dcs else 0.0
    avg_noise = sum(noises) / len(noises) if noises else -90.0
    return out, {
        "label": LABEL,
        "sample_rate": sr,
        "duration": round(total / sr, 2),
        "duration_full": duration_full,
        "channels": len(channels),
        "preset": preset,
        "dc_removed": round(avg_dc, 5),
        "clicks_fixed": clicks_total,
        "peak_before": peak_before,
        "peak_after": peak_after,
        "noise_floor_db": round(avg_noise, 1),
        "truncated": truncated,
    }
