from __future__ import annotations

import hashlib
import json
import os
import re
import tempfile
import threading
import wave
from pathlib import Path
from typing import List, Optional, Tuple

from ..config import settings
from ..database.models import HeritageItem
from ..services import compare_service, pitch_service, vocal_separator
from ..storage import manager

LESSON_MAX_SECONDS = 720.0
SECTION_MIN_SECONDS = 2.0
SECTION_MERGE_SHORT = 4.5
SECTION_TARGET_MAX = 17.0
SECTION_AUTO_SPLIT_MAX = 24.0
SECTION_HARD_MAX = 35.0
MAX_SECTIONS = 28
MAX_MANUAL_SECTIONS = 32
CONTOUR_HOP = 512
CONTOUR_MAX_POINTS = 4000
SILENCE_GAP_SECONDS = 0.7
SECTION_SR = 16000
LINE_GAP_MAX = 0.45
LINE_MIN_SEG = 0.12
CLEAN_LYRICS_VERSION = 4
_TAG_LINE_RE = re.compile(r"^\[[^\]]+\]$")
_PAREN_NOTE_RE = re.compile(r"^\([^()]+\)$")


def clean_lyric_lines(text: str) -> List[str]:
    out = []
    for raw in (text or "").splitlines():
        ln = raw.strip()
        if not ln:
            continue
        if _TAG_LINE_RE.match(ln) or _PAREN_NOTE_RE.match(ln):
            continue
        out.append(ln)
    return out


def lyrics_fingerprint(item: HeritageItem) -> str:
    orn = (getattr(item, "lyrics_with_ornaments", None) or "").strip()
    plain = (getattr(item, "lyrics", None) or "").strip()
    raw = f"{orn}\n---\n{plain}".encode("utf-8")
    return hashlib.sha256(raw).hexdigest()[:16]


def is_instrumental_item(item: HeritageItem) -> bool:
    if bool(getattr(item, "is_instrumental", False)):
        return True
    raw = (getattr(item, "lyrics_with_ornaments", None) or getattr(item, "lyrics", None) or "").strip()
    if raw.lower() == "[instrumental]":
        return True
    cleaned = clean_lyric_lines(raw)
    if cleaned:
        return False
    kind = (getattr(item, "type", None) or "").lower()
    return any(tok in kind for tok in ("nhạc cụ", "nhac cu", "hòa tấu", "hoa tau", "instrumental"))


def _voiced_segments(times, f0, start, end):
    segs = []
    cur = None
    for t, f in zip(times, f0):
        if f > 0 and start - 0.05 <= t <= end + 0.05:
            if cur is None:
                cur = [t, t]
            else:
                cur[1] = t
        elif cur is not None:
            segs.append(cur)
            cur = None
    if cur is not None:
        segs.append(cur)
    merged = []
    for a, b in segs:
        if merged and a - merged[-1][1] < LINE_GAP_MAX:
            merged[-1][1] = b
        else:
            merged.append([a, b])
    return [(s[0], s[1]) for s in merged if s[1] - s[0] >= LINE_MIN_SEG]


def _line_phonetic_weight(line: str) -> float:
    words = [w for w in (line or "").split() if w.strip()]
    return max(1.0, len(words) * 2.5 + len((line or "").strip()) * 0.35)


def _weighted_line_windows(times, f0, a0: float, b0: float, lines: List[str]):
    weights = [_line_phonetic_weight(ln) for ln in lines]
    total_w = sum(weights) or 1.0
    voiced_ts = [t for t, f in zip(times, f0) if f > 0 and a0 - 0.05 <= t <= b0 + 0.05]
    if len(voiced_ts) < len(lines) * 2:
        windows = []
        cur = a0
        span = max(0.01, b0 - a0)
        for i, w in enumerate(weights):
            nxt = b0 if i == len(weights) - 1 else cur + span * (w / total_w)
            windows.append({"start": round(cur, 3), "end": round(nxt, 3)})
            cur = nxt
        return windows
    windows = []
    n_v = len(voiced_ts)
    acc = 0.0
    prev_t = a0
    for i, w in enumerate(weights):
        acc += w
        if i == len(weights) - 1:
            end_t = b0
        else:
            idx = min(n_v - 1, max(0, int(round((acc / total_w) * (n_v - 1)))))
            end_t = max(prev_t + 0.05, min(b0, voiced_ts[idx]))
        windows.append({"start": round(prev_t, 3), "end": round(end_t, 3)})
        prev_t = end_t
    return windows


def section_line_times(times, f0, start, end, lines):
    lines = [ln for ln in (lines or []) if ln and ln.strip()]
    if not lines or end - start < 0.4:
        return []
    n = len(lines)
    segs = _voiced_segments(times, f0, start, end)
    if not segs:
        return []
    if len(segs) < n:
        a0 = segs[0][0]
        b0 = segs[-1][1]
        return _weighted_line_windows(times, f0, a0, b0, lines)
    order = sorted(range(len(segs)), key=lambda k: segs[k][1] - segs[k][0], reverse=True)[:n]
    anchors = sorted(order)
    windows = []
    for i, k in enumerate(anchors):
        a = segs[k][0]
        b = segs[k][1]
        ws = start if i == 0 else (segs[anchors[i - 1]][1] + a) / 2.0
        we = end if i == n - 1 else (b + segs[anchors[i + 1]][0]) / 2.0
        if n > 1:
            ws = max(ws, segs[anchors[0]][0], start)
            we = min(we, segs[anchors[-1]][1], end)
        else:
            ws = max(ws, segs[0][0], start)
            we = min(we, segs[-1][1], end)
        windows.append({"start": round(ws, 3), "end": round(we, 3)})
    return windows


def lessons_dir():
    d = settings.storage_dir / "analysis" / "lessons"
    d.mkdir(parents=True, exist_ok=True)
    return d


def _audio_path(item: HeritageItem):
    if not item.filename or not manager.safe_original_name(item.filename):
        return None
    p = manager.original_dir() / item.filename
    return p if p.exists() else None


def _write_wav16(path, samples, sr):
    samples, sr = pitch_service.resample_16k(samples, sr)
    fd, tmp_name = tempfile.mkstemp(dir=str(path.parent), suffix=".part")
    os.close(fd)
    tmp = Path(tmp_name)
    try:
        with wave.open(str(tmp), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(sr)
            try:
                import numpy as _np

                arr = _np.clip(_np.asarray(samples, dtype=_np.float64), -1.0, 1.0)
                frames = (arr * 32767.0).astype("<i2").tobytes()
            except Exception:
                frames = bytearray()
                for s in samples:
                    v = int(max(-1.0, min(1.0, float(s))) * 32767.0)
                    frames += v.to_bytes(2, "little", signed=True)
                frames = bytes(frames)
            w.writeframes(frames)
        tmp.replace(path)
    except Exception:
        try:
            tmp.unlink()
        except OSError:
            pass
        raise


def _wav_sample_rate(path) -> Optional[int]:
    try:
        with wave.open(str(path), "rb") as w:
            return w.getframerate()
    except Exception:
        return None


def _frame_rms(samples, sr, step_sec: float = 0.02):
    import numpy as np

    arr = np.asarray(samples, dtype=np.float64)
    hop = max(1, int(sr * step_sec))
    n = len(arr) // hop
    if n < 2:
        return np.zeros(0, dtype=np.float64), step_sec
    rms = np.sqrt(np.mean((arr[: n * hop].reshape(n, hop)) ** 2, axis=1))
    return rms, step_sec


def _find_valley_cut(rms, step: float, lo_t: float, hi_t: float, fallback_t: float) -> float:
    if rms is None or len(rms) == 0:
        return round(fallback_t, 2)
    i0 = max(0, int(round(lo_t / step)))
    i1 = min(len(rms) - 1, int(round(hi_t / step)))
    if i1 <= i0:
        return round(fallback_t, 2)
    sub = rms[i0: i1 + 1]
    min_idx = i0 + int(sub.argmin())
    return round(min_idx * step, 2)


def _split_long_span(a: float, b: float, rms, step: float) -> List[Tuple[float, float]]:
    if b - a <= SECTION_AUTO_SPLIT_MAX:
        return [(a, b)]
    out = []
    cur = a
    while b - cur > SECTION_AUTO_SPLIT_MAX:
        ideal = cur + SECTION_TARGET_MAX
        lo_t = max(cur + max(8.0, SECTION_TARGET_MAX * 0.6), ideal - 5.0)
        hi_t = min(b - 4.0, cur + SECTION_AUTO_SPLIT_MAX - 0.5)
        if hi_t > lo_t:
            cut = _find_valley_cut(rms, step, lo_t, hi_t, ideal)
        else:
            cut = round(ideal, 2)
        if cut - cur < SECTION_MIN_SECONDS or b - cut < SECTION_MIN_SECONDS:
            break
        out.append((round(cur, 2), round(cut, 2)))
        cur = cut
    if b - cur <= SECTION_AUTO_SPLIT_MAX:
        out.append((round(cur, 2), round(b, 2)))
    else:
        n_split = int((b - cur) // SECTION_TARGET_MAX) + 1
        step_t = (b - cur) / n_split
        for k in range(n_split):
            out.append((round(cur + k * step_t, 2), round(cur + (k + 1) * step_t, 2)))
    return out


def _split_vocal_spans(vocal_samples, sr: int, total: float) -> List[Tuple[float, float]]:
    import numpy as np

    rms, step = _frame_rms(vocal_samples, sr, step_sec=0.02)
    if rms.size < 2:
        return []
    ref_peak = float(np.percentile(rms, 98))
    if ref_peak <= 0.0:
        return []
    thr = max(ref_peak * 0.11, 0.005)
    active = (rms > thr).tolist()
    segs = []
    cur = None
    for i, on in enumerate(active):
        t0 = i * step
        t1 = (i + 1) * step
        if on:
            if cur is None:
                cur = [t0, t1]
            else:
                cur[1] = t1
        elif cur is not None:
            segs.append(cur)
            cur = None
    if cur is not None:
        segs.append(cur)
    if not segs:
        return []

    merged = []
    for a, b in segs:
        if merged and a - merged[-1][1] < SILENCE_GAP_SECONDS:
            merged[-1][1] = b
        else:
            merged.append([a, b])

    vocal_segs = [(a, b) for a, b in merged if b - a >= 0.55]
    if not vocal_segs:
        vocal_segs = [(merged[0][0], merged[-1][1])]

    out: List[Tuple[float, float]] = []
    for idx, (va, vb) in enumerate(vocal_segs):
        prev_end = vocal_segs[idx - 1][1] if idx > 0 else 0.0
        next_start = vocal_segs[idx + 1][0] if idx + 1 < len(vocal_segs) else total
        if idx == 0:
            a = max(0.0, va - 0.35) if va >= 1.5 else 0.0
        else:
            a = max((prev_end + va) / 2.0, va - 0.35)
        if idx == len(vocal_segs) - 1:
            b = min(total, vb + 0.45) if (total - vb) >= 1.5 else total
        else:
            b = min((vb + next_start) / 2.0, vb + 0.35)
        a = round(max(0.0, a), 2)
        b = round(min(total, b), 2)
        if out and b - a < SECTION_MIN_SECONDS:
            out[-1] = (out[-1][0], b)
        elif b - a >= SECTION_MIN_SECONDS:
            out.append((a, b))

    if total >= 45.0 and len(out) > 2:
        changed = True
        while changed and len(out) > 2:
            changed = False
            for i, (sa, sb) in enumerate(out):
                if sb - sa >= SECTION_MERGE_SHORT:
                    continue
                left_gap = (sa - out[i - 1][1]) if i > 0 else float("inf")
                right_gap = (out[i + 1][0] - sb) if i + 1 < len(out) else float("inf")
                if left_gap <= right_gap and i > 0:
                    out[i - 1] = (out[i - 1][0], sb)
                    out.pop(i)
                    changed = True
                    break
                if i + 1 < len(out):
                    out[i + 1] = (sa, out[i + 1][1])
                    out.pop(i)
                    changed = True
                    break

    final: List[Tuple[float, float]] = []
    for a, b in out:
        final.extend(_split_long_span(a, b, rms, step))
    return [(a, min(b, total)) for a, b in final if min(b, total) - a >= SECTION_MIN_SECONDS]


def _split_sections(samples, sr, vocal_samples=None) -> List[Tuple[float, float]]:
    total = round(len(samples) / sr, 2)
    if vocal_samples is not None:
        vocal_sections = _split_vocal_spans(vocal_samples, sr, total)
        if vocal_sections:
            return vocal_sections[:MAX_SECTIONS]

    rms, step = _frame_rms(samples, sr, step_sec=0.02)
    if rms.size < 2:
        return [(0.0, min(SECTION_HARD_MAX, total))] if total >= 1.0 else []
    peak = float(rms.max())
    if peak <= 0.0:
        return [(0.0, min(SECTION_HARD_MAX, total))] if total >= 1.0 else []
    thr = max(peak * 0.08, 1e-4)
    voiced = (rms > thr).tolist()
    min_gap = max(1, int(SILENCE_GAP_SECONDS / step))
    cuts = [0.0]
    run = 0
    for i, v in enumerate(voiced):
        if not v:
            run += 1
        else:
            if run >= min_gap:
                cuts.append(round((i - run / 2) * step, 2))
            run = 0
    cuts.append(total)
    merged = []
    for i in range(len(cuts) - 1):
        a, b = cuts[i], cuts[i + 1]
        if merged and b - a < SECTION_MIN_SECONDS:
            merged[-1] = (merged[-1][0], b)
        else:
            merged.append((a, b))
    out = []
    for a, b in merged:
        out.extend(_split_long_span(a, b, rms, step))
    out = [(a, min(b, total)) for a, b in out if min(b, total) - a >= SECTION_MIN_SECONDS]
    return out[:MAX_SECTIONS]


def _merge_excess_sections(sections: List[Tuple[float, float]], target_max: int) -> List[Tuple[float, float]]:
    if target_max <= 0 or len(sections) <= target_max:
        return list(sections)
    cur = list(sections)
    while len(cur) > target_max and len(cur) >= 2:
        best_idx = 0
        best_cost = float("inf")
        for i in range(len(cur) - 1):
            cost = (cur[i + 1][1] - cur[i][0]) + max(0.0, cur[i + 1][0] - cur[i][1]) * 2.0
            if cost < best_cost:
                best_cost = cost
                best_idx = i
        cur[best_idx: best_idx + 2] = [(cur[best_idx][0], cur[best_idx + 1][1])]
    return cur


def _section_vocal_weights(
    sections: List[Tuple[float, float]],
    vocal_samples,
    sr: int,
) -> List[float]:
    if vocal_samples is None:
        return [max(0.5, b - a) for a, b in sections]
    import numpy as np

    rms, step = _frame_rms(vocal_samples, sr, step_sec=0.05)
    if rms.size == 0:
        return [max(0.5, b - a) for a, b in sections]
    thr = max(float(np.percentile(rms, 98)) * 0.11, 0.005)
    weights = []
    for a, b in sections:
        lo = max(0, int(round(a / step)))
        hi = min(len(rms), int(round(b / step)))
        if hi <= lo:
            weights.append(max(0.5, b - a))
            continue
        active_sec = float((rms[lo:hi] > thr).sum()) * step
        weights.append(max(0.5, active_sec if active_sec >= 0.4 else (b - a) * 0.5))
    return weights


def _assign_lyrics(
    lines: List[str],
    sections: List[Tuple[float, float]],
    weights: Optional[List[float]] = None,
) -> List[str]:
    if not lines or not sections:
        return ["" for _ in sections]
    w_list = weights if (weights and len(weights) == len(sections)) else [max(0.5, b - a) for a, b in sections]
    n_sec = len(sections)
    n_lines = len(lines)
    if n_lines <= n_sec:
        result = []
        for idx in range(n_sec):
            result.append(lines[idx] if idx < n_lines else "")
        return result
    line_weights = [max(1.0, float(len(ln))) for ln in lines]
    cum_lines = [0.0]
    for lw in line_weights:
        cum_lines.append(cum_lines[-1] + lw)
    total_lw = cum_lines[-1] or 1.0
    total_w = sum(w_list) or 1.0
    result = []
    used = 0
    w_acc = 0.0
    for idx in range(n_sec):
        if idx == n_sec - 1:
            take = lines[used:]
        else:
            w_acc += w_list[idx]
            target_lw = total_lw * (w_acc / total_w)
            min_end = used + 1
            max_end = n_lines - (n_sec - 1 - idx)
            best_end = min_end
            best_diff = abs(cum_lines[min_end] - target_lw)
            for cand in range(min_end, max_end + 1):
                diff = abs(cum_lines[cand] - target_lw)
                if diff < best_diff:
                    best_diff = diff
                    best_end = cand
            take = lines[used:best_end]
            used = best_end
        result.append("\n".join(take))
    return result


def _lesson_cache_path(item: HeritageItem):
    return lessons_dir() / f"{item.sha256 or item.id}.json"


def _downsample_contour(times, f0):
    n = len(times)
    if n <= CONTOUR_MAX_POINTS:
        return [round(t, 2) for t in times], [round(v, 1) for v in f0]
    step = n / CONTOUR_MAX_POINTS
    ot, of = [], []
    k = 0.0
    while int(k) < n and len(ot) < CONTOUR_MAX_POINTS:
        ot.append(round(times[int(k)], 2))
        of.append(round(f0[int(k)], 1))
        k += step
    return ot, of


def _write_lesson_cache(item: HeritageItem, payload: dict) -> None:
    cache_path = _lesson_cache_path(item)
    fd, tmp_name = tempfile.mkstemp(dir=str(cache_path.parent), suffix=".part")
    os.close(fd)
    tmp = Path(tmp_name)
    try:
        tmp.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
        tmp.replace(cache_path)
    except Exception:
        try:
            tmp.unlink()
        except OSError:
            pass
        raise


def _clear_stale_wavs(sec_dir: Path, keep_count: int) -> None:
    if not sec_dir.exists():
        return
    for p in sec_dir.glob("[0-9][0-9].wav"):
        try:
            idx = int(p.stem)
        except ValueError:
            idx = -1
        if idx < 0 or idx >= keep_count:
            try:
                p.unlink()
            except OSError:
                pass
    for p in sec_dir.glob("[0-9][0-9]_vocal.wav"):
        try:
            idx = int(p.stem.split("_")[0])
        except ValueError:
            idx = -1
        if idx < 0 or idx >= keep_count:
            try:
                p.unlink()
            except OSError:
                pass


def build_lesson(item: HeritageItem, force_auto: bool = False) -> dict:
    sha_key = item.sha256 or item.id
    with _lesson_lock(sha_key):
        if not force_auto:
            existing = _try_cached_lesson(item)
            if existing is not None:
                return existing
            cached_file = _lesson_cache_path(item)
            if cached_file.exists():
                try:
                    old_data = json.loads(cached_file.read_text(encoding="utf-8"))
                    if old_data.get("manual_aligned") and old_data.get("sections"):
                        return save_manual_sections(
                            item,
                            [
                                {
                                    "start": s["start"],
                                    "end": s["end"],
                                    "lyrics": s.get("lyrics") or "",
                                }
                                for s in old_data["sections"]
                            ],
                            preserve_contour=old_data.get("contour"),
                        )
                except Exception:
                    pass

        audio = _audio_path(item)
        if audio is None:
            raise ValueError("lesson audio missing")
        data = audio.read_bytes()
        samples, sr = pitch_service.read_mono_wav(data, max_seconds=LESSON_MAX_SECONDS)
        samples, sr = pitch_service.resample_16k(samples, sr)
        total_dur = round(len(samples) / sr, 2)
        vocal_samples = vocal_separator.separate_vocals_16k(
            audio, samples, sr=sr, max_seconds=LESSON_MAX_SECONDS
        )
        alignment_mode = "demucs" if vocal_samples is not None else "auto_dsp"

        lyrics_text = (item.lyrics_with_ornaments or item.lyrics or "").strip()
        lines = clean_lyric_lines(lyrics_text)

        sections = _split_sections(samples, sr, vocal_samples=vocal_samples)
        if not sections:
            raise ValueError("audio too short for lesson")
        if lines:
            sections = _merge_excess_sections(sections, len(lines))

        f0_source = vocal_samples if vocal_samples is not None else samples
        times, f0 = pitch_service.estimate_f0(f0_source, sr, hop=CONTOUR_HOP)
        ct, cf = _downsample_contour(times, f0)

        weights = _section_vocal_weights(sections, vocal_samples, sr)
        lyrics_parts = _assign_lyrics(lines, sections, weights=weights)
        payload_sections = []
        sec_dir = lessons_dir() / sha_key
        sec_dir.mkdir(parents=True, exist_ok=True)
        _clear_stale_wavs(sec_dir, len(sections))
        for idx, (a, b) in enumerate(sections):
            wav_path = sec_dir / f"{idx:02d}.wav"
            vocal_wav_path = sec_dir / f"{idx:02d}_vocal.wav"
            _write_wav16(wav_path, samples[int(a * sr):int(b * sr)], sr)
            if vocal_samples is not None:
                _write_wav16(vocal_wav_path, vocal_samples[int(a * sr):int(b * sr)], sr)
            elif vocal_wav_path.exists():
                try:
                    vocal_wav_path.unlink()
                except OSError:
                    pass
            sec_lines = clean_lyric_lines(lyrics_parts[idx])
            payload_sections.append(
                {
                    "index": idx,
                    "start": a,
                    "end": b,
                    "duration": round(b - a, 2),
                    "lyrics": lyrics_parts[idx],
                    "line_times": section_line_times(times, f0, a, b, sec_lines),
                }
            )
        payload = {
            "id": item.id,
            "title": item.title,
            "contour": {"times": ct, "f0": cf},
            "sections": payload_sections,
            "sample_rate": sr,
            "audio_duration": total_dur,
            "clean_lyrics_v": CLEAN_LYRICS_VERSION,
            "lyrics_hash": lyrics_fingerprint(item),
            "alignment_mode": alignment_mode,
            "pitch_source": "vocal" if vocal_samples is not None else "mix",
            "manual_aligned": False,
        }
        _write_lesson_cache(item, payload)
        compare_service.invalidate_reference(f"lesson:{sha_key}:")
        return payload


def _recut_cached_vocals(directory, previous, requested, sample_count, sr):
    import numpy as np

    if not previous or sr != SECTION_SR:
        return None
    samples = np.zeros(sample_count, dtype=np.float32)
    coverage = np.zeros(sample_count, dtype=bool)
    try:
        for section in previous:
            idx = int(section["index"])
            offset = int(float(section["start"]) * sr)
            with wave.open(str(directory / f"{idx:02d}_vocal.wav"), "rb") as wav:
                if (wav.getframerate(), wav.getnchannels(), wav.getsampwidth()) != (sr, 1, 2):
                    return None
                chunk = np.frombuffer(wav.readframes(wav.getnframes()), dtype="<i2")
            if offset < 0 or offset + len(chunk) > sample_count:
                return None
            samples[offset:offset + len(chunk)] = chunk.astype(np.float32) / 32767.0
            coverage[offset:offset + len(chunk)] = True
    except (OSError, EOFError, wave.Error, ValueError, KeyError, TypeError):
        return None
    if not all(coverage[int(a * sr):int(b * sr)].all() for a, b, _ in requested):
        return None
    return samples


def save_manual_sections(
    item: HeritageItem,
    raw_sections: List[dict],
    preserve_contour: Optional[dict] = None,
    practice_video_id: Optional[str] = None,
) -> dict:
    if not raw_sections:
        raise ValueError("sections required")
    if len(raw_sections) > MAX_MANUAL_SECTIONS:
        raise ValueError("too many sections")
    sha_key = item.sha256 or item.id
    with _lesson_lock(sha_key):
        audio = _audio_path(item)
        if audio is None:
            raise ValueError("lesson audio missing")
        data = audio.read_bytes()
        samples, sr = pitch_service.read_mono_wav(data, max_seconds=LESSON_MAX_SECONDS)
        samples, sr = pitch_service.resample_16k(samples, sr)
        total_dur = round(len(samples) / sr, 2)
        if total_dur < 0.5:
            raise ValueError("audio too short for lesson")

        cleaned_defs = []
        for s in raw_sections:
            try:
                a = float(s.get("start", 0.0))
                b = float(s.get("end", 0.0))
            except (TypeError, ValueError):
                raise ValueError("invalid section bounds")
            a = round(max(0.0, a), 2)
            b = round(min(total_dur, b), 2)
            if b - a < 0.5:
                raise ValueError("section too short")
            raw_lyr = str(s.get("lyrics") or "")
            lyr = "\n".join(clean_lyric_lines(raw_lyr))
            cleaned_defs.append((a, b, lyr))
        cleaned_defs.sort(key=lambda x: (x[0], x[1]))

        old_data = None
        cached_file = _lesson_cache_path(item)
        if cached_file.exists():
            try:
                old_data = json.loads(cached_file.read_text(encoding="utf-8"))
            except Exception:
                old_data = None

        ct, cf = [], []
        if isinstance(preserve_contour, dict) and preserve_contour.get("times") and preserve_contour.get("f0"):
            ct = preserve_contour["times"]
            cf = preserve_contour["f0"]
        elif isinstance(old_data, dict):
            c = old_data.get("contour") or {}
            if c.get("times") and c.get("f0"):
                ct, cf = c["times"], c["f0"]

        sec_dir = lessons_dir() / sha_key
        sec_dir.mkdir(parents=True, exist_ok=True)
        old_sections = old_data.get("sections", []) if isinstance(old_data, dict) else []
        bounds_unchanged = (
            len(old_sections) == len(cleaned_defs)
            and all(
                abs(float(old_sections[idx].get("start", -1.0)) - cleaned_defs[idx][0]) < 0.01
                and abs(float(old_sections[idx].get("end", -1.0)) - cleaned_defs[idx][1]) < 0.01
                for idx in range(len(cleaned_defs))
            )
        )
        all_vocal_wavs_ready = bounds_unchanged and all(
            (sec_dir / f"{idx:02d}_vocal.wav").exists() for idx in range(len(cleaned_defs))
        )
        old_mode = old_data.get("alignment_mode") if isinstance(old_data, dict) else None
        need_vocal_sep = (not all_vocal_wavs_ready) or (not ct or not cf) or (old_mode == "auto_dsp")
        vocal_samples = None
        if need_vocal_sep:
            if old_mode in ("demucs", "manual") and ct and cf:
                vocal_samples = _recut_cached_vocals(sec_dir, old_sections, cleaned_defs, len(samples), sr)
            if vocal_samples is None:
                vocal_samples = vocal_separator.separate_vocals_16k(audio, samples, sr=sr, max_seconds=LESSON_MAX_SECONDS)
        full_times, full_f0 = None, None
        if vocal_samples is not None and (not ct or not cf or old_mode == "auto_dsp" or not preserve_contour):
            full_times, full_f0 = pitch_service.estimate_f0(vocal_samples, sr, hop=CONTOUR_HOP)
            ct, cf = _downsample_contour(full_times, full_f0)
        elif not ct or not cf:
            full_times, full_f0 = pitch_service.estimate_f0(samples, sr, hop=CONTOUR_HOP)
            ct, cf = _downsample_contour(full_times, full_f0)

        _clear_stale_wavs(sec_dir, len(cleaned_defs))

        payload_sections = []
        for idx, (a, b, lyr) in enumerate(cleaned_defs):
            wav_path = sec_dir / f"{idx:02d}.wav"
            vocal_wav_path = sec_dir / f"{idx:02d}_vocal.wav"
            _write_wav16(wav_path, samples[int(a * sr):int(b * sr)], sr)
            if vocal_samples is not None:
                _write_wav16(vocal_wav_path, vocal_samples[int(a * sr):int(b * sr)], sr)
            elif not all_vocal_wavs_ready and vocal_wav_path.exists():
                try:
                    vocal_wav_path.unlink()
                except OSError:
                    pass
            sec_lines = clean_lyric_lines(lyr)
            if full_times is not None and full_f0 is not None:
                lt_times, lt_f0 = full_times, full_f0
            elif vocal_wav_path.exists():
                sec_wav_samples, sec_wav_sr = pitch_service.read_mono_wav(
                    vocal_wav_path.read_bytes(), max_seconds=LESSON_MAX_SECONDS
                )
                sec_wav_samples, sec_wav_sr = pitch_service.resample_16k(sec_wav_samples, sec_wav_sr)
                rel_t, lt_f0 = pitch_service.estimate_f0(sec_wav_samples, sec_wav_sr, hop=CONTOUR_HOP)
                lt_times = [round(a + t, 3) for t in rel_t]
            else:
                sec_slice = samples[int(a * sr):int(b * sr)]
                rel_t, lt_f0 = pitch_service.estimate_f0(sec_slice, sr, hop=CONTOUR_HOP)
                lt_times = [round(a + t, 3) for t in rel_t]
            payload_sections.append(
                {
                    "index": idx,
                    "start": a,
                    "end": b,
                    "duration": round(b - a, 2),
                    "lyrics": lyr,
                    "line_times": section_line_times(lt_times, lt_f0, a, b, sec_lines),
                }
            )

        payload = {
            "id": item.id,
            "title": item.title,
            "contour": {"times": ct, "f0": cf},
            "sections": payload_sections,
            "sample_rate": sr,
            "audio_duration": total_dur,
            "clean_lyrics_v": CLEAN_LYRICS_VERSION,
            "lyrics_hash": lyrics_fingerprint(item),
            "alignment_mode": "manual",
            "pitch_source": (
                (old_data or {}).get("pitch_source", "unknown") if full_times is None
                else "vocal" if vocal_samples is not None else "mix"
            ),
            "manual_aligned": True,
            "practice_video_id": (old_data or {}).get("practice_video_id", "") if practice_video_id is None else practice_video_id,
        }
        _write_lesson_cache(item, payload)
        compare_service.invalidate_reference(f"lesson:{sha_key}:")
        return payload


_LESSON_BUILD_LOCKS: dict = {}
_LESSON_LOCKS_GUARD = threading.Lock()
_LESSON_LOCKS_MAX = 128


def _lesson_lock(sha: str) -> threading.RLock:
    with _LESSON_LOCKS_GUARD:
        if len(_LESSON_BUILD_LOCKS) >= _LESSON_LOCKS_MAX and sha not in _LESSON_BUILD_LOCKS:
            for stale in list(_LESSON_BUILD_LOCKS)[: _LESSON_LOCKS_MAX // 2]:
                _LESSON_BUILD_LOCKS.pop(stale, None)
        return _LESSON_BUILD_LOCKS.setdefault(sha, threading.RLock())


def _try_cached_lesson(item: HeritageItem) -> Optional[dict]:
    cached = _lesson_cache_path(item)
    if cached.exists():
        try:
            data = json.loads(cached.read_text(encoding="utf-8"))
            if data.get("clean_lyrics_v") != CLEAN_LYRICS_VERSION:
                return None
            if not data.get("manual_aligned") and data.get("lyrics_hash") != lyrics_fingerprint(item):
                return None
            sec_dir = lessons_dir() / (item.sha256 or item.id)
            sections = data.get("sections", [])
            if sections and all((sec_dir / f"{s['index']:02d}.wav").exists() for s in sections):
                first = sec_dir / f"{sections[0]['index']:02d}.wav"
                if _wav_sample_rate(first) == SECTION_SR:
                    return data
        except Exception:
            pass
    return None


def get_lesson(item: HeritageItem) -> Optional[dict]:
    data = _try_cached_lesson(item)
    if data is not None:
        return data
    sha = item.sha256 or item.id
    with _lesson_lock(sha):
        data = _try_cached_lesson(item)
        if data is not None:
            return data
        return build_lesson(item)


def lyrics_only_duration(item: HeritageItem) -> Optional[float]:
    path = _audio_path(item)
    if path is None or _lesson_cache_path(item).exists():
        return None
    try:
        with wave.open(str(path), "rb") as audio:
            duration = round(audio.getnframes() / audio.getframerate(), 2)
        return duration if duration < SECTION_MIN_SECONDS else None
    except (wave.Error, EOFError, OSError, ZeroDivisionError):
        try:
            import soundfile as sf

            info = sf.info(str(path))
            duration = round(float(info.duration), 2)
            return duration if duration < SECTION_MIN_SECONDS else None
        except Exception:
            return None


def lesson_summary(item: HeritageItem) -> Optional[dict]:
    if is_instrumental_item(item) or _audio_path(item) is None:
        return None
    cache_ready = _lesson_cache_path(item).exists()
    sec_dir = lessons_dir() / (item.sha256 or item.id)
    count = 0
    if cache_ready and sec_dir.exists():
        try:
            count = len(list(sec_dir.glob("[0-9][0-9].wav")))
        except Exception:
            count = 0
    return {
        "id": item.id,
        "title": item.title,
        "type": item.type,
        "artist": item.artist,
        "mode_system": item.mode_system,
        "bpm": item.bpm,
        "has_ornaments": bool((item.lyrics_with_ornaments or "").strip()),
        "sections": count,
        "lyrics_only": not cache_ready and lyrics_only_duration(item) is not None,
    }


def section_wav(item: HeritageItem, section_index: int) -> Optional[Path]:
    lesson = get_lesson(item)
    for s in lesson.get("sections", []):
        if s["index"] == section_index:
            wav_path = lessons_dir() / (item.sha256 or item.id) / f"{section_index:02d}.wav"
            if wav_path.exists():
                return wav_path
    return None


def section_grading_wav(item: HeritageItem, section_index: int) -> Optional[Path]:
    lesson = get_lesson(item)
    for s in lesson.get("sections", []):
        if s["index"] == section_index:
            sec_dir = lessons_dir() / (item.sha256 or item.id)
            vocal_path = sec_dir / f"{section_index:02d}_vocal.wav"
            if vocal_path.exists() and vocal_path.stat().st_size > 1600:
                return vocal_path
            wav_path = sec_dir / f"{section_index:02d}.wav"
            if wav_path.exists():
                return wav_path
    return None


WORD_VOICED_MIN_RATIO = 0.2
WORDS_ALIGNMENT = "line_voiced_word_proportional"


def _word_windows(a, b, words):
    weights = [max(1, len(w)) for w in words]
    total = sum(weights)
    spans = []
    t = a
    for wgt in weights:
        dur = (b - a) * wgt / total
        spans.append((t, t + dur))
        t += dur
    return spans


_INLINE_SPEAKER_RE = re.compile(r"^(?:\([^()]{1,24}\)|\[[^\[\]]{1,24}\]):?$")


def _strip_speaker_tokens(tokens: list[str]) -> list[str]:
    cleaned = []
    for tok in tokens:
        t = tok.strip()
        if not t or t in ("—", "–", "-", "…"):
            continue
        if _INLINE_SPEAKER_RE.fullmatch(t):
            continue
        cleaned.append(t)
    return cleaned


def word_feedback(section, result, octave_normalize=True):
    import bisect

    from . import compare_service as _cmp

    if not section:
        return []
    lyrics = section.get("lyrics") or ""
    lines = clean_lyric_lines(lyrics)
    line_times = section.get("line_times") or []
    warped = result.get("user_warped_full") or {}
    w_times = warped.get("times") or []
    w_f0 = warped.get("f0") or []
    sample = result.get("sample_full") or result.get("sample") or {}
    s_times = sample.get("times") or []
    s_f0 = sample.get("f0") or []
    if not lines or not line_times or not w_times or not s_times:
        return []
    sec_start = float(section.get("start") or 0.0)
    words_out = []
    for li, line in enumerate(lines):
        if li >= len(line_times):
            break
        lt = line_times[li]
        a = float(lt.get("start", 0.0))
        b = float(lt.get("end", 0.0))
        words = _strip_speaker_tokens(line.split())
        if not words or b <= a:
            continue
        for wi, (rwa, rwb) in enumerate(_word_windows(a - sec_start, b - sec_start, words)):
            wa = rwa + sec_start
            wb = rwb + sec_start
            lo = bisect.bisect_left(w_times, rwa - 1e-6)
            hi = bisect.bisect_right(w_times, rwb + 1e-6)
            frames = [f for f in w_f0[lo:hi] if f > 0]
            total = hi - lo
            ratio = round(len(frames) / total, 2) if total else 0.0
            slo = bisect.bisect_left(s_times, rwa - 1e-6)
            shi = bisect.bisect_right(s_times, rwb + 1e-6)
            ref_frames = [f for f in s_f0[slo:shi] if f > 0]
            octave_diff = False
            if len(frames) >= 3 and total and ratio >= WORD_VOICED_MIN_RATIO and ref_frames:
                u_med = sorted(frames)[len(frames) // 2]
                r_med = sorted(ref_frames)[len(ref_frames) // 2]
                err = round(_cmp.to_cents(u_med) - _cmp.to_cents(r_med), 1)
                if octave_normalize:
                    err, octave_diff = _cmp._fold_octave_cents(err)
                code = _cmp.verdict_code(err)
            else:
                err = None
                code = "unclear"
            words_out.append({
                "line": li,
                "index": wi,
                "text": words[wi],
                "start": round(wa, 3),
                "end": round(wb, 3),
                "voiced_ratio": ratio,
                "err_cents": err,
                "octave_diff": octave_diff,
                "verdict_code": code,
                "verdict": _cmp.VERDICT_TEXT[code],
            })
    return words_out
