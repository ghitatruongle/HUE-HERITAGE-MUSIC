from __future__ import annotations

import gc
import logging
import math
import threading
import time
from pathlib import Path
from typing import Optional

from ..config import settings

logger = logging.getLogger(__name__)
_MODEL_LOCK = threading.Lock()
_INFERENCE_LOCK = threading.Lock()
_CACHED_MODEL_NAME: Optional[str] = None
_CACHED_MODEL = None
_LAST_USED_TS: float = 0.0

MIN_AUTO_SECONDS = 8.0
MIN_VOCAL_RMS_RATIO = 0.03


def unload_if_idle(max_idle_seconds: Optional[float] = None) -> bool:
    global _CACHED_MODEL_NAME, _CACHED_MODEL, _LAST_USED_TS
    idle_limit = float(
        getattr(settings, "demucs_idle_unload_seconds", 600.0) if max_idle_seconds is None else max_idle_seconds
    )
    if idle_limit <= 0:
        return False
    if not _INFERENCE_LOCK.acquire(blocking=False):
        return False
    try:
        with _MODEL_LOCK:
            if _CACHED_MODEL is None:
                return False
            if _LAST_USED_TS > 0 and time.monotonic() - _LAST_USED_TS < idle_limit:
                return False
            _CACHED_MODEL = None
            _CACHED_MODEL_NAME = None
            _LAST_USED_TS = 0.0
        gc.collect()
        return True
    finally:
        _INFERENCE_LOCK.release()


def _load_model_offline(model_name: str):
    global _CACHED_MODEL_NAME, _CACHED_MODEL, _LAST_USED_TS
    with _MODEL_LOCK:
        if _CACHED_MODEL is not None and _CACHED_MODEL_NAME == model_name:
            _LAST_USED_TS = time.monotonic()
            return _CACHED_MODEL
        try:
            import yaml
            from huggingface_hub import hf_hub_download
            from demucs.apply import BagOfModels
            from demucs.hf import DEFAULT_NAMESPACE, hf_repo_name, load_safetensors_model
        except Exception as exc:
            logger.warning("demucs import unavailable: %s", exc)
            return None
        try:
            namespace = DEFAULT_NAMESPACE
            short = model_name
            if "/" in short:
                namespace, short = short.split("/", 1)
            repo_id = f"{namespace}/{hf_repo_name(short)}"
            cfg_path = hf_hub_download(repo_id, f"{short}.yaml", local_files_only=True)
            with open(cfg_path, "r", encoding="utf-8") as f:
                bag = yaml.safe_load(f) or {}
            models = [
                load_safetensors_model(
                    hf_hub_download(repo_id, f"{sig}.safetensors", local_files_only=True)
                )
                for sig in bag.get("models", [])
            ]
            if not models:
                return None
            model = BagOfModels(models, bag.get("weights"), bag.get("segment"))
            model.eval()
        except Exception as exc:
            logger.warning("demucs offline model load failed (%s): %s", model_name, exc)
            return None
        _CACHED_MODEL_NAME = model_name
        _CACHED_MODEL = model
        _LAST_USED_TS = time.monotonic()
        return model


def _resample_to_length(arr, src_sr: int, target_sr: int, target_len: int):
    import numpy as np

    data = np.asarray(arr, dtype=np.float64)
    if data.size == 0 or target_len <= 0:
        return np.zeros(max(0, target_len), dtype=np.float64)
    if src_sr != target_sr:
        resampled = False
        try:
            from scipy.signal import resample_poly

            g = math.gcd(int(src_sr), int(target_sr))
            up = int(target_sr) // g
            down = int(src_sr) // g
            if max(up, down) <= 1000:
                data = resample_poly(data, up, down)
                resampled = True
        except Exception:
            resampled = False
        if not resampled:
            n_out = max(1, int(round(len(data) * target_sr / max(1, src_sr))))
            idx = np.linspace(0.0, max(0, len(data) - 1), num=n_out)
            data = np.interp(idx, np.arange(len(data)), data)
    if len(data) > target_len:
        return data[:target_len]
    if len(data) < target_len:
        return np.pad(data, (0, target_len - len(data)))
    return data


def separate_vocals_16k(
    audio_path: Optional[Path],
    mix_samples_16k,
    sr: int = 16000,
    max_seconds: Optional[float] = None,
):
    mode = (getattr(settings, "lesson_vocal_isolation", "auto") or "auto").strip().lower()
    if mode in ("off", "false", "0", "none"):
        return None
    target_len = len(mix_samples_16k)
    if target_len <= 0 or sr <= 0:
        return None
    dur = target_len / sr
    if mode == "auto" and dur < MIN_AUTO_SECONDS:
        return None
    model_name = (getattr(settings, "lesson_demucs_model", "htdemucs") or "htdemucs").strip()
    model = _load_model_offline(model_name)
    if model is None:
        return None
    try:
        import librosa
        import numpy as np
        import torch
        from demucs.apply import apply_model
    except Exception:
        return None

    model_sr = int(getattr(model, "samplerate", 44100))
    y = None
    if audio_path is not None and Path(audio_path).exists():
        try:
            y, _ = librosa.load(
                str(audio_path),
                sr=model_sr,
                mono=False,
                duration=max_seconds if (max_seconds and max_seconds > 0) else None,
            )
        except Exception:
            y = None
    if y is None:
        mix_arr = np.asarray(mix_samples_16k, dtype=np.float32)
        if mix_arr.size == 0:
            return None
        mono_hi = librosa.resample(mix_arr, orig_sr=sr, target_sr=model_sr) if sr != model_sr else mix_arr
        y = np.stack([mono_hi, mono_hi])
    elif y.ndim == 1:
        y = np.stack([y, y])
    elif y.ndim == 2 and y.shape[0] == 1:
        y = np.vstack([y, y])
    y = y[:2]
    if y.shape[1] == 0:
        return None

    mix_arr_16 = np.asarray(mix_samples_16k, dtype=np.float64)
    mix_rms = float(np.sqrt(np.mean(mix_arr_16 ** 2))) if mix_arr_16.size else 0.0
    if mix_rms <= 1e-6:
        return None

    device = "mps" if torch.backends.mps.is_available() else ("cuda" if torch.cuda.is_available() else "cpu")
    wav = torch.from_numpy(np.ascontiguousarray(y)).float()
    ref = wav.mean(0)
    mean, std = ref.mean(), ref.std().clamp_min(1e-8)
    with _INFERENCE_LOCK:
        sources = None
        try:
            with torch.no_grad():
                sources = apply_model(
                    model,
                    ((wav - mean) / std)[None],
                    device=device,
                    split=True,
                    overlap=0.25,
                    progress=False,
                )[0]
            sources = sources * std + mean
            vocal_idx = list(model.sources).index("vocals")
            vocals_mono = sources[vocal_idx].mean(0).detach().cpu().numpy()
        except Exception as exc:
            logger.warning("demucs separation failed: %s", exc)
            return None
        finally:
            global _LAST_USED_TS
            _LAST_USED_TS = time.monotonic()
            if sources is not None:
                del sources
            del wav, ref
            if device != "cpu":
                try:
                    model.to("cpu")
                except Exception:
                    pass
            gc.collect()
            if device == "mps":
                try:
                    torch.mps.synchronize()
                    torch.mps.empty_cache()
                except Exception:
                    pass
            elif device == "cuda":
                try:
                    torch.cuda.empty_cache()
                except Exception:
                    pass

    vocal_16k = _resample_to_length(vocals_mono, model_sr, sr, target_len)
    vocal_rms = float(np.sqrt(np.mean(vocal_16k ** 2))) if vocal_16k.size else 0.0
    if vocal_rms < mix_rms * MIN_VOCAL_RMS_RATIO:
        return None
    return vocal_16k
