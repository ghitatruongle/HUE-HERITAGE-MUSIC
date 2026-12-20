import json
import os
import tempfile
from pathlib import Path

from ..audio_dsp import features
from ..storage import manager
from . import pitch_service

WIN = 1.0
HOP = 0.5
MAX_SECONDS = 60.0
LABEL = "Nhận diện tự động – cần kiểm duyệt"


def _cache_path(digest: str) -> Path:
    d = manager.analysis_dir() / "instruments"
    d.mkdir(parents=True, exist_ok=True)
    return d / f"{digest}.json"


def _soft_scores(fe):
    harm = fe.get("harmonic", 0.0)
    zcr = fe.get("zcr", 0.0)
    cent = fe.get("centroid", 0.0)
    flat = fe.get("flatness", 0.0)
    crest = fe.get("crest", 0.0)
    attack = fe.get("attack_flux", 0.0)
    bands = fe.get("bands") or {"low": 0.33, "mid": 0.33, "high": 0.33}
    scores = {
        "Đàn tranh / dây gảy": (
            0.35 * min(1.0, harm / 0.85)
            + 0.25 * min(1.0, max(0.0, attack / 1.5))
            + 0.20 * max(0.0, 1.0 - abs(cent - 1100.0) / 1400.0)
            + 0.20 * max(0.0, 1.0 - flat * 3.0)
        ),
        "Đàn nhị / kéo dây": (
            0.40 * min(1.0, harm / 0.8)
            + 0.25 * max(0.0, 1.0 - attack / 1.2)
            + 0.20 * bands.get("mid", 0.0)
            + 0.15 * max(0.0, 1.0 - abs(cent - 1400.0) / 1600.0)
        ),
        "Sáo / kèn hơi": (
            0.30 * max(0.0, 1.0 - abs(cent - 1900.0) / 1800.0)
            + 0.25 * max(0.0, 1.0 - zcr / 0.18)
            + 0.25 * max(0.0, 1.0 - attack / 1.0)
            + 0.20 * min(1.0, harm / 0.75)
        ),
        "Giọng hát Ca Huế": (
            0.30 * min(1.0, harm / 0.7)
            + 0.30 * bands.get("mid", 0.0)
            + 0.20 * max(0.0, 1.0 - abs(cent - 950.0) / 1100.0)
            + 0.20 * max(0.0, 1.0 - flat * 4.0)
        ),
        "Trống / bộ gõ trầm": (
            0.35 * bands.get("low", 0.0)
            + 0.30 * min(1.0, crest / 6.0)
            + 0.20 * min(1.0, attack / 1.6)
            + 0.15 * max(0.0, 1.0 - harm / 0.5)
        ),
        "Phách / bộ gõ cao": (
            0.35 * min(1.0, zcr / 0.22)
            + 0.30 * bands.get("high", 0.0)
            + 0.20 * min(1.0, flat / 0.4)
            + 0.15 * max(0.0, 1.0 - harm / 0.4)
        ),
    }
    return scores


def classify(fe):
    if fe["rms"] < 0.005:
        return "Im lặng", 0.9, [{"instrument": "Im lặng", "confidence": 0.9}]
    scores = _soft_scores(fe)
    ranked = sorted(scores.items(), key=lambda kv: kv[1], reverse=True)
    total = sum(max(0.0, v) for _, v in ranked) + 1e-9
    top_k = [
        {"instrument": name, "confidence": round(min(0.95, max(0.05, val / total * 2.2)), 2)}
        for name, val in ranked[:3]
    ]
    best_name, best_score = ranked[0]
    best_conf = round(min(0.92, max(0.35, best_score)), 2)
    top_k[0]["confidence"] = best_conf
    if best_score < 0.28:
        return "Chưa rõ", 0.4, top_k
    return best_name, best_conf, top_k


def detect(data):
    digest = manager.sha256_bytes(data)
    cpath = _cache_path(digest)
    if cpath.exists():
        try:
            cached = json.loads(cpath.read_text(encoding="utf-8"))
            if isinstance(cached, dict) and isinstance(cached.get("segments"), list):
                return cached
        except Exception:
            pass
    samples, sr = pitch_service.read_mono_wav(data, max_seconds=None)
    full_dur = round(len(samples) / sr, 2) if sr > 0 else 0.0
    max_n = int(sr * MAX_SECONDS) if sr > 0 else len(samples)
    truncated = len(samples) > max_n
    if truncated:
        samples = samples[:max_n]
    samples, sr = pitch_service.resample_16k(samples, sr)
    win_n = max(1, int(sr * WIN))
    hop_n = max(1, int(sr * HOP))
    if len(samples) < win_n:
        samples = list(samples) + [0.0] * (win_n - len(samples))
    segs = []
    pos = 0
    while pos + win_n <= len(samples):
        fe = features.rich_window_features(samples[pos : pos + win_n], sr)
        label, conf, top_k = classify(fe)
        segs.append({
            "start": round(pos / sr, 2),
            "end": round((pos + win_n) / sr, 2),
            "instrument": label,
            "confidence": conf,
            "top_k": top_k,
        })
        pos += hop_n
        if len(segs) > 120:
            break
    merged = []
    for s in segs:
        dur = max(0.01, s["end"] - s["start"])
        if merged and merged[-1]["instrument"] == s["instrument"]:
            prev = merged[-1]
            prev_w = prev["_w"]
            total_w = prev_w + dur
            prev["end"] = s["end"]
            prev["confidence"] = round((prev["confidence"] * prev_w + s["confidence"] * dur) / total_w, 2)
            prev["_w"] = total_w
        else:
            merged.append({
                "start": s["start"],
                "end": s["end"],
                "instrument": s["instrument"],
                "confidence": s["confidence"],
                "top_k": s["top_k"],
                "_w": dur,
            })
    by_inst = {}
    for m in merged:
        w = m.pop("_w")
        bucket = by_inst.setdefault(m["instrument"], {"duration": 0.0, "conf_sum": 0.0})
        bucket["duration"] += w
        bucket["conf_sum"] += m["confidence"] * w
    total_dur = sum(v["duration"] for v in by_inst.values()) or 1.0
    summary = sorted(
        [
            {
                "instrument": name,
                "duration": round(v["duration"], 2),
                "share": round(v["duration"] / total_dur, 3),
                "avg_confidence": round(v["conf_sum"] / max(0.01, v["duration"]), 2),
            }
            for name, v in by_inst.items()
        ],
        key=lambda x: x["duration"],
        reverse=True,
    )
    result = {
        "label": LABEL,
        "sample_rate": sr,
        "duration": round(len(samples) / sr, 2),
        "duration_full": full_dur,
        "truncated": truncated,
        "segments": merged,
        "summary": summary,
    }
    try:
        fd, tmp_name = tempfile.mkstemp(dir=str(cpath.parent), suffix=".part")
        tmp = Path(tmp_name)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                json.dump(result, f, ensure_ascii=False)
            os.replace(tmp, cpath)
        except Exception:
            try:
                tmp.unlink()
            except OSError:
                pass
    except Exception:
        pass
    return result
