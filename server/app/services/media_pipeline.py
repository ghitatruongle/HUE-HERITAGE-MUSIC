import json
import logging
import math
import os
import tempfile
from pathlib import Path

try:
    import numpy as np
except Exception:
    np = None

from ..ai import basic_pitch_amt as bp_amt
from ..audio_dsp import post_quantizer
from ..storage import manager
from . import amt_service, midi_service, musicxml_service, pitch_service, restoration_service

VALID_ENGINES = ("basic_pitch", "dsp")


def estimate_bpm(samples, sr):
    if sr <= 0 or len(samples) < sr:
        return 60.0
    if np is not None:
        arr = np.asarray(samples, dtype=np.float64)
        hop = max(1, int(sr * 0.02))
        n_frames = arr.size // hop
        if n_frames < 20:
            return 60.0
        frames = arr[: n_frames * hop].reshape(n_frames, hop)
        env = np.sqrt(np.mean(frames * frames, axis=1))
        onset = np.maximum(0.0, np.diff(env))
        if onset.size < 20 or float(np.max(onset)) < 1e-6:
            return 60.0
        onset = onset - float(np.mean(onset))
        min_lag = max(1, int(round(60.0 / 200.0 / 0.02)))
        max_lag = min(onset.size // 2, int(round(60.0 / 45.0 / 0.02)))
        if min_lag >= max_lag:
            return 60.0
        ac = np.correlate(onset, onset, mode="full")[onset.size - 1 :]
        window = ac[min_lag : max_lag + 1]
        if window.size == 0 or float(np.max(window)) <= 0:
            return 60.0
        best_lag = int(np.argmax(window)) + min_lag
        bpm = 60.0 / (best_lag * 0.02)
        return round(max(45.0, min(200.0, bpm)), 1)
    return 60.0


def detect_bpm_from_bytes(data):
    samples, sr = pitch_service.read_mono_wav(data, max_seconds=120.0)
    return estimate_bpm(samples, sr)


def extract_notes(data, bpm, engine="basic_pitch", quantize=True):
    samples, sr = pitch_service.read_mono_wav(data, max_seconds=300.0)
    used = "dsp"
    engine_error = None
    notes = None
    if engine == "basic_pitch" and bp_amt.available():
        try:
            notes = bp_amt.transcribe(samples, sr)
            used = "basic_pitch"
        except bp_amt.EngineBusy:
            raise
        except Exception as e:
            notes = None
            engine_error = str(e)
    elif engine == "basic_pitch":
        engine_error = "basic_pitch unavailable"
    if notes is None:
        times, f0s = pitch_service.estimate_f0(samples, sr)
        notes = amt_service.segment_notes(times, f0s)
    if quantize:
        notes = post_quantizer.quantize(notes, bpm)
    return notes, used, engine_error


def _atomic_write_bytes(dest: Path, data: bytes) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(dir=str(dest.parent), suffix=".part")
    tmp = Path(tmp_name)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.replace(tmp, dest)
    except Exception:
        try:
            tmp.unlink()
        except OSError:
            pass
        raise


def write_artifacts(data, notes, bpm, source_stem, digest=None):
    if digest is None:
        digest = manager.sha256_bytes(data)
    eff_bpm = float(bpm) if math.isfinite(float(bpm)) and float(bpm) > 0 else 60.0
    stem = f"{digest}_{int(eff_bpm)}"
    mid = manager.midi_dir() / (stem + ".mid")
    _atomic_write_bytes(mid, midi_service.write_midi(notes, eff_bpm))
    xm = manager.xml_dir() / (stem + ".musicxml")
    _atomic_write_bytes(xm, musicxml_service.build_musicxml(notes, eff_bpm, source_stem).encode("utf-8"))
    return digest, stem, mid, xm


def notes_cache_path(digest, bpm, engine=""):
    if not manager.is_sha256(str(digest)):
        raise ValueError("bad digest")
    if engine and engine not in VALID_ENGINES:
        raise ValueError("bad engine")
    tag = f"{bpm:g}"
    if engine:
        tag += f"_{engine}"
    root = manager.midi_dir().resolve()
    path = (root / f"{digest}_{tag}.notes.json").resolve()
    if not path.is_relative_to(root):
        raise ValueError("bad cache path")
    return path


def load_cached_notes(digest, bpm, engine):
    path = notes_cache_path(digest, bpm, engine)
    if not path.exists():
        return None
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return None
    notes = payload.get("notes")
    if not isinstance(notes, list):
        return None
    return notes, str(payload.get("engine") or engine or "cache"), payload.get("engine_error")


def save_cached_notes(digest, bpm, engine, notes, used, engine_error):
    try:
        path = notes_cache_path(digest, bpm, engine)
        payload = json.dumps(
            {"notes": notes, "engine": used, "engine_error": engine_error},
            ensure_ascii=False,
        ).encode("utf-8")
        _atomic_write_bytes(path, payload)
    except Exception:
        logging.getLogger(__name__).warning("transcribe notes cache save failed", exc_info=True)


def restored_filename(digest: str, preset: str = "balanced") -> str:
    if preset == "balanced":
        return f"{digest}_restored.wav"
    return f"{digest}_{preset}_restored.wav"


def restore_audio(data, preset="balanced"):
    if preset not in restoration_service.VALID_PRESETS:
        raise ValueError("bad preset")
    out, report = restoration_service.restore(data, preset=preset)
    digest = manager.sha256_bytes(data)
    name = restored_filename(digest, preset)
    dest = manager.restored_dir() / name
    _atomic_write_bytes(dest, out)
    report["sha"] = digest
    sidecar = manager.restored_dir() / (name + ".report.json")
    try:
        _atomic_write_bytes(sidecar, json.dumps(report, ensure_ascii=False).encode("utf-8"))
    except Exception:
        logging.getLogger(__name__).warning("restore report sidecar write failed", exc_info=True)
    return report, dest
