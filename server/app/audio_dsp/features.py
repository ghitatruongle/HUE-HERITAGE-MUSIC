import math

try:
    import numpy as np
except Exception:
    np = None

from . import fft as dsp_fft


def zero_crossing_rate(samples):
    n = len(samples)
    if n < 2:
        return 0.0
    if np is not None:
        arr = np.asarray(samples)
        return float(np.count_nonzero((arr[:-1] < 0) != (arr[1:] < 0)) / (n - 1))
    c = 0
    for i in range(1, n):
        if (samples[i - 1] < 0) != (samples[i] < 0):
            c += 1
    return c / (n - 1)


def rms(samples):
    if len(samples) == 0:
        return 0.0
    if np is not None:
        arr = np.asarray(samples, dtype=np.float64)
        return float(math.sqrt(float(np.dot(arr, arr)) / len(arr)))
    return math.sqrt(sum(s * s for s in samples) / len(samples))


_HANN_CACHE: dict = {}


def _hann_np(size):
    w = _HANN_CACHE.get(size)
    if w is None:
        w = 0.5 - 0.5 * np.cos(2 * np.pi * np.arange(size) / size)
        _HANN_CACHE[size] = w
    return w


def spectrum(samples, size=2048):
    if np is not None:
        arr = np.asarray(samples[:size], dtype=np.float64)
        seg = np.zeros(size, dtype=np.float64)
        seg[: len(arr)] = arr
        spec = np.fft.rfft(seg * _hann_np(size))
        return [abs(v) for v in spec[: size // 2]]
    seg = list(samples[:size]) + [0.0] * max(0, size - len(samples))
    win = dsp_fft.hann(size)
    spec = dsp_fft.fft([seg[i] * win[i] for i in range(size)])
    return [abs(v) for v in spec[:size // 2]]


def avg_spectrum(samples, size=2048):
    n = len(samples)
    offs = [0, n // 4, n // 2, 3 * n // 4]
    acc = None
    for o in offs:
        mags = spectrum(samples[o:o + size], size)
        if acc is None:
            acc = mags
        else:
            for k in range(len(mags)):
                acc[k] += mags[k]
    return [v / len(offs) for v in acc]


def centroid_rolloff(mags, sr, size=2048, roll=0.85):
    total = sum(mags)
    if total <= 0:
        return 0.0, 0.0
    cent = 0.0
    for k, m in enumerate(mags):
        f = k * sr / size
        cent += f * m
    cent /= total
    run = 0.0
    off = 0.0
    for k, m in enumerate(mags):
        run += m
        if run >= total * roll:
            off = k * sr / size
            break
    return round(cent, 1), round(off, 1)


def harmonicity(samples, sr):
    n = len(samples)
    if n < 512:
        return 0.0
    if np is None:
        e = sum(s * s for s in samples) / n
        if e < 0.0000001:
            return 0.0
        lmin = max(1, int(sr / 1000))
        lmax = min(int(sr / 50), n // 2)
        best = 0.0
        for lag in range(lmin, lmax):
            v = 0.0
            for i in range(n - lag):
                v += samples[i] * samples[i + lag]
            nv = v / ((n - lag) * e)
            if nv > best:
                best = nv
        return round(best, 3)
    arr = np.asarray(samples, dtype=np.float64)
    e = float(np.dot(arr, arr)) / n
    if e < 0.0000001:
        return 0.0
    lmin = max(1, int(sr / 1000))
    lmax = min(int(sr / 50), n // 2)
    if lmin >= lmax:
        return 0.0
    size = 1
    while size < 2 * n:
        size <<= 1
    spec = np.fft.rfft(arr, size)
    ac = np.fft.irfft(spec * np.conj(spec), size)[:n]
    lags = np.arange(lmin, lmax)
    lens = (n - lags).astype(np.float64)
    nv = ac[lags] / (lens * e)
    best = float(nv.max())
    return round(best, 3)


def window_features(samples, sr):
    mags = avg_spectrum(samples)
    cent, off = centroid_rolloff(mags, sr)
    half = len(samples) // 2
    r1 = rms(samples[:half])
    r2 = rms(samples[half:])
    decay = round(r2 / (r1 + 1e-9), 3)
    return {
        "rms": round(rms(samples), 4),
        "zcr": round(zero_crossing_rate(samples), 4),
        "centroid": cent,
        "rolloff": off,
        "decay": decay,
        "harmonic": harmonicity(samples, sr),
    }


def spectral_flatness(mags):
    if not mags:
        return 0.0
    if np is not None:
        arr = np.maximum(np.asarray(mags, dtype=np.float64), 1e-12)
        geo = math.exp(float(np.mean(np.log(arr))))
        arith = float(np.mean(arr))
        return round(geo / arith, 4) if arith > 0 else 0.0
    logs = sum(math.log(max(m, 1e-12)) for m in mags) / len(mags)
    arith = sum(max(m, 1e-12) for m in mags) / len(mags)
    return round(math.exp(logs) / arith, 4) if arith > 0 else 0.0


def spectral_bandwidth(mags, sr, centroid, size=2048):
    total = sum(mags)
    if total <= 0:
        return 0.0
    var = 0.0
    for k, m in enumerate(mags):
        f = k * sr / size
        d = f - centroid
        var += m * d * d
    return round(math.sqrt(var / total), 1)


def crest_factor(samples):
    r = rms(samples)
    if r <= 1e-9 or len(samples) == 0:
        return 0.0
    if np is not None:
        peak = float(np.max(np.abs(np.asarray(samples, dtype=np.float64))))
    else:
        peak = max(abs(s) for s in samples)
    return round(peak / r, 2)


def attack_flux(samples, sr):
    hop = max(1, int(sr * 0.02))
    if len(samples) < hop * 3:
        return 0.0
    if np is not None:
        arr = np.asarray(samples, dtype=np.float64)
        nf = arr.size // hop
        env = np.sqrt(np.mean(arr[: nf * hop].reshape(nf, hop) ** 2, axis=1))
        diff = np.maximum(0.0, np.diff(env))
        mean_env = float(np.mean(env)) + 1e-9
        return round(float(np.max(diff)) / mean_env, 3)
    env = []
    for pos in range(0, len(samples) - hop + 1, hop):
        env.append(rms(samples[pos : pos + hop]))
    diffs = [max(0.0, env[i + 1] - env[i]) for i in range(len(env) - 1)]
    mean_env = (sum(env) / len(env)) + 1e-9
    return round((max(diffs) if diffs else 0.0) / mean_env, 3)


def band_energy_ratios(mags, sr, size=2048):
    if not mags or sr <= 0:
        return {"low": 0.0, "mid": 0.0, "high": 0.0}
    total = sum(m * m for m in mags) + 1e-12
    low = 0.0
    mid = 0.0
    high = 0.0
    for k, m in enumerate(mags):
        f = k * sr / size
        e = m * m
        if f < 400.0:
            low += e
        elif f < 2200.0:
            mid += e
        else:
            high += e
    return {
        "low": round(low / total, 3),
        "mid": round(mid / total, 3),
        "high": round(high / total, 3),
    }


def mfcc_summary(mags, sr, size=2048, n_mels=13):
    if not mags or sr <= 0:
        return [0.0] * n_mels
    def _hz_to_mel(hz):
        return 2595.0 * math.log10(1.0 + hz / 700.0)
    def _mel_to_hz(mel):
        return 700.0 * (10.0 ** (mel / 2595.0) - 1.0)
    m_lo = _hz_to_mel(60.0)
    m_hi = _hz_to_mel(min(sr / 2.0, 8000.0))
    pts = [_mel_to_hz(m_lo + (m_hi - m_lo) * i / (n_mels + 1)) for i in range(n_mels + 2)]
    bins = [min(len(mags) - 1, max(0, int(round(f * size / sr)))) for f in pts]
    mel_e = []
    for i in range(1, n_mels + 1):
        b0, b1, b2 = bins[i - 1], bins[i], bins[i + 1]
        acc = 0.0
        for b in range(b0, max(b0 + 1, b2 + 1)):
            if b <= b1:
                w = (b - b0) / max(1, b1 - b0)
            else:
                w = (b2 - b) / max(1, b2 - b1)
            acc += mags[b] * max(0.0, w)
        mel_e.append(math.log(max(acc, 1e-10)))
    coeffs = []
    for k in range(n_mels):
        val = sum(mel_e[n] * math.cos(math.pi * k * (n + 0.5) / n_mels) for n in range(n_mels))
        coeffs.append(round(val, 3))
    return coeffs


def rich_window_features(samples, sr, size=1024):
    hop = size // 2
    n = len(samples)
    if n < size:
        mags = spectrum(samples, size)
    else:
        acc = [0.0] * (size // 2)
        count = 0
        for pos in range(0, n - size + 1, hop):
            sp = spectrum(samples[pos : pos + size], size)
            for k in range(len(acc)):
                acc[k] += sp[k]
            count += 1
        mags = [v / max(1, count) for v in acc]
    cent, off = centroid_rolloff(mags, sr, size=size)
    bw = spectral_bandwidth(mags, sr, cent, size=size)
    flat = spectral_flatness(mags)
    bands = band_energy_ratios(mags, sr, size=size)
    mfcc = mfcc_summary(mags, sr, size=size)
    half = len(samples) // 2
    r1 = rms(samples[:half])
    r2 = rms(samples[half:])
    return {
        "rms": round(rms(samples), 4),
        "zcr": round(zero_crossing_rate(samples), 4),
        "centroid": cent,
        "rolloff": off,
        "bandwidth": bw,
        "flatness": flat,
        "crest": crest_factor(samples),
        "attack_flux": attack_flux(samples, sr),
        "decay": round(r2 / (r1 + 1e-9), 3),
        "harmonic": harmonicity(samples, sr),
        "bands": bands,
        "mfcc_var": round(sum((c - mfcc[0]) ** 2 for c in mfcc[1:]) / max(1, len(mfcc) - 1), 2),
    }
