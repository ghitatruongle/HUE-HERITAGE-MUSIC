import json
from pathlib import Path
import threading
import time

import httpx

from ..config import settings

ENGINE = "ACE-Step 1.5"
POLL_INTERVAL = 3.0
POLL_TIMEOUT = 900.0
AVAILABILITY_TTL = 15.0
LORA_LOAD_TIMEOUT = 120.0
LORA_CTRL_TIMEOUT = 30.0
DEFAULT_INFERENCE_STEPS = 32
DEFAULT_GUIDANCE_SCALE = 4.0
DEFAULT_SAMPLER_MODE = "euler"
DEFAULT_SHIFT = 3.0
DEFAULT_COVER_NOISE_STRENGTH = 0.5
DEFAULT_AUDIO_COVER_STRENGTH = 0.75
INSTRUMENTAL_LYRICS = "[Instrumental]"


class EngineUnavailable(Exception):
    pass


class GenerationCancelled(Exception):
    pass


_avail_lock = threading.Lock()
_avail_cache = {"ts": 0.0, "ok": False, "backend": "python"}

_ORIG_HTTPX_GET = httpx.get
_ORIG_HTTPX_POST = httpx.post
_HTTP_CLIENT_LOCK = threading.Lock()
_HTTP_CLIENT = None

_INIT_LOCK = threading.Lock()
_LORA_SYNC_LOCK = threading.Lock()
_LORA_STATE = {"loaded_path": "", "active": False, "scale": None}


def _get_client():
    global _HTTP_CLIENT
    with _HTTP_CLIENT_LOCK:
        if _HTTP_CLIENT is None or _HTTP_CLIENT.is_closed:
            _HTTP_CLIENT = httpx.Client(
                limits=httpx.Limits(max_connections=16, max_keepalive_connections=8),
                timeout=httpx.Timeout(120.0, connect=5.0),
            )
        return _HTTP_CLIENT


def _http_get(url: str, **kwargs):
    if httpx.get is not _ORIG_HTTPX_GET:
        return httpx.get(url, **kwargs)
    return _get_client().get(url, **kwargs)


def _http_post(url: str, **kwargs):
    if httpx.post is not _ORIG_HTTPX_POST:
        return httpx.post(url, **kwargs)
    return _get_client().post(url, **kwargs)


def reset_lora_state() -> None:
    with _LORA_SYNC_LOCK:
        _LORA_STATE["loaded_path"] = ""
        _LORA_STATE["active"] = False
        _LORA_STATE["scale"] = None


def _ensure_initialized():
    with _INIT_LOCK:
        health = _http_get(_api_url() + "/health", timeout=5.0)
        health.raise_for_status()
        data = health.json().get("data")
        if not isinstance(data, dict) or data.get("models_initialized") is not False:
            return
        reset_lora_state()
        response = _http_post(_api_url() + "/v1/init", timeout=240.0,
                              json={"model": "acestep-v15-base", "init_llm": False})
        response.raise_for_status()
        ready = _http_get(_api_url() + "/health", timeout=5.0).json()
        if not ready.get("data", {}).get("models_initialized"):
            raise EngineUnavailable("model initialization failed")


def _post_lora_endpoint(path: str, payload: dict, timeout: float = LORA_CTRL_TIMEOUT) -> bool:
    r = _http_post(_api_url() + path, json=payload, timeout=timeout)
    if getattr(r, "status_code", 200) in (404, 405):
        return False
    r.raise_for_status()
    return True


def _audio_mime(path: Path) -> str:
    return {
        ".wav": "audio/wav",
        ".mp3": "audio/mpeg",
        ".flac": "audio/flac",
        ".m4a": "audio/mp4",
        ".ogg": "audio/ogg",
    }.get(path.suffix.lower(), "application/octet-stream")


def _remote_lora_status():
    if httpx.post is not _ORIG_HTTPX_POST and httpx.get is _ORIG_HTTPX_GET:
        return None
    try:
        r = _http_get(_api_url() + "/v1/lora/status", timeout=5.0)
        if getattr(r, "status_code", 0) != 200:
            return None
        body = r.json()
        if isinstance(body, dict) and isinstance(body.get("data"), dict):
            return body["data"]
        if isinstance(body, dict) and "lora_loaded" in body:
            return body
    except Exception:
        return None
    return None


def _unload_remote_lora() -> None:
    try:
        _post_lora_endpoint("/v1/lora/toggle", {"use_lora": False}, timeout=LORA_CTRL_TIMEOUT)
    except Exception:
        pass
    try:
        _post_lora_endpoint("/v1/lora/unload", {}, timeout=LORA_LOAD_TIMEOUT)
    except Exception:
        pass
    _LORA_STATE["loaded_path"] = ""
    _LORA_STATE["active"] = False
    _LORA_STATE["scale"] = None


def _load_remote_lora(resolved: str) -> bool:
    r = _http_post(_api_url() + "/v1/lora/load", json={"lora_path": resolved}, timeout=LORA_LOAD_TIMEOUT)
    if getattr(r, "status_code", 200) in (404, 405):
        return False
    if getattr(r, "status_code", 200) == 400 and "already" in (getattr(r, "text", "") or "").lower():
        _unload_remote_lora()
        r = _http_post(_api_url() + "/v1/lora/load", json={"lora_path": resolved}, timeout=LORA_LOAD_TIMEOUT)
        if getattr(r, "status_code", 200) in (404, 405):
            return False
    r.raise_for_status()
    return True


def _sync_remote_lora(lora: str, strength: float) -> str:
    resolved = ""
    if lora:
        from . import lora_adapter
        resolved = lora_adapter.resolve(lora) or ""
    with _LORA_SYNC_LOCK:
        remote = _remote_lora_status()
        remote_loaded = bool(remote.get("lora_loaded")) if isinstance(remote, dict) else None
        if resolved:
            already_same = _LORA_STATE["loaded_path"] == resolved and remote_loaded is not False
            if not already_same:
                if remote_loaded is True or (_LORA_STATE["loaded_path"] and _LORA_STATE["loaded_path"] != resolved):
                    _unload_remote_lora()
                if _load_remote_lora(resolved):
                    _LORA_STATE["loaded_path"] = resolved
            if _post_lora_endpoint("/v1/lora/toggle", {"use_lora": True}):
                _LORA_STATE["active"] = True
            if _post_lora_endpoint("/v1/lora/scale", {"scale": float(strength)}):
                _LORA_STATE["scale"] = float(strength)
        elif _LORA_STATE["loaded_path"] or _LORA_STATE["active"] or remote_loaded is True:
            _unload_remote_lora()
    return resolved


def _cancel_remote(task_id: str, backend: str) -> None:
    if not task_id:
        return
    try:
        if backend == "cpp":
            _http_post(_api_url() + "/cancel", json={"id": task_id}, timeout=3.0)
        else:
            _http_post(_api_url() + "/cancel_task", json={"task_id": task_id}, timeout=3.0)
    except Exception:
        pass


def _api_url() -> str:
    return settings.acestep_api_url.rstrip("/")


def _probe_cpp(url: str) -> bool:
    try:
        r = _http_get(url + "/props", timeout=2.0)
        return r.status_code == 200
    except Exception:
        return False


def _set_detected_backend(backend: str) -> None:
    with _avail_lock:
        _avail_cache["backend"] = backend


def _check_available() -> bool:
    url = _api_url()
    if not url:
        return False
    mode = (getattr(settings, "acestep_backend", "auto") or "auto").strip().lower()
    if mode == "cpp":
        if _probe_cpp(url):
            _set_detected_backend("cpp")
            return True
        try:
            r = _http_get(url + "/health", timeout=2.0)
            if r.status_code == 200:
                _set_detected_backend("cpp")
                return True
        except Exception:
            pass
        return False
    try:
        r = _http_get(url + "/health", timeout=2.0)
        if r.status_code == 200:
            detected = "python"
            if mode == "auto":
                try:
                    body = r.json()
                    if isinstance(body, dict) and (
                        "ace-server" in json.dumps(body).lower() or body.get("backend") == "cpp"
                    ):
                        detected = "cpp"
                except Exception:
                    if "ace-server" in (r.text or "").lower():
                        detected = "cpp"
            _set_detected_backend(detected)
            return True
        if mode == "auto" and r.status_code == 404 and _probe_cpp(url):
            _set_detected_backend("cpp")
            return True
    except Exception:
        if mode == "auto" and _probe_cpp(url):
            _set_detected_backend("cpp")
            return True
    return False


def active_backend() -> str:
    mode = (getattr(settings, "acestep_backend", "auto") or "auto").strip().lower()
    if mode in ("python", "cpp"):
        return mode
    with _avail_lock:
        return str(_avail_cache.get("backend") or "python")


def api_available(force: bool = False) -> bool:
    with _avail_lock:
        if not force and time.time() - _avail_cache["ts"] < AVAILABILITY_TTL:
            return _avail_cache["ok"]
    ok = _check_available()
    with _avail_lock:
        _avail_cache["ts"] = time.time()
        _avail_cache["ok"] = ok
    return ok


def invalidate_availability() -> None:
    with _avail_lock:
        _avail_cache["ts"] = 0.0
        _avail_cache["ok"] = False
        _avail_cache["backend"] = "python"
    reset_lora_state()


def base_dir():
    from ..storage import manager
    return manager.generated_dir()


def weights_found() -> bool:
    return api_available()


def status():
    ok = api_available()
    backend = active_backend()
    return {
        "engine": ENGINE,
        "loaded": ok,
        "weights_found": ok,
        "mode": "remote-cpp-api" if backend == "cpp" else "remote-api",
        "backend": backend,
    }


def models_list():
    url = _api_url()
    if not api_available():
        raise EngineUnavailable("engine offline")
    if active_backend() == "cpp":
        r = _http_get(url + "/props", timeout=10.0)
        r.raise_for_status()
        return r.json()
    r = _http_get(url + "/list_models", timeout=10.0)
    r.raise_for_status()
    return r.json()


def _normalize_generation_args(
    lyrics: str = "",
    instrumental=None,
    vocal_language: str = "vi",
    task_type: str = "text2music",
    src_audio_path: str = "",
    cover_noise_strength: float = DEFAULT_COVER_NOISE_STRENGTH,
    audio_cover_strength: float = DEFAULT_AUDIO_COVER_STRENGTH,
):
    cleaned_lyrics = (lyrics or "").strip()
    if instrumental is True or not cleaned_lyrics or cleaned_lyrics.lower() == INSTRUMENTAL_LYRICS.lower():
        is_inst = True
        final_lyrics = INSTRUMENTAL_LYRICS
    else:
        is_inst = False
        final_lyrics = cleaned_lyrics
    clean_task = (task_type or "text2music").strip() or "text2music"
    clean_src = (src_audio_path or "").strip()
    if clean_task == "cover" and clean_src:
        if cover_noise_strength is None or float(cover_noise_strength) <= 0.0:
            noise = DEFAULT_COVER_NOISE_STRENGTH
        else:
            noise = max(0.05, min(1.0, float(cover_noise_strength)))
        audio_cov = (
            DEFAULT_AUDIO_COVER_STRENGTH
            if audio_cover_strength is None
            else max(0.05, min(1.0, float(audio_cover_strength)))
        )
    else:
        clean_task = "text2music"
        clean_src = ""
        noise = DEFAULT_COVER_NOISE_STRENGTH
        audio_cov = DEFAULT_AUDIO_COVER_STRENGTH
    lang = (vocal_language or "vi").strip() or "vi"
    return {
        "lyrics": final_lyrics,
        "instrumental": is_inst,
        "vocal_language": lang,
        "task_type": clean_task,
        "src_audio_path": clean_src,
        "cover_noise_strength": noise,
        "audio_cover_strength": audio_cov,
    }


def _apply_metas(payload: dict, bpm=None, keyscale: str = "", timesignature: str = "") -> None:
    if bpm not in (None, ""):
        try:
            bpm_val = int(round(float(bpm)))
            if bpm_val > 0:
                payload["bpm"] = bpm_val
        except (TypeError, ValueError):
            pass
    ks = (keyscale or "").strip()
    if ks:
        payload["keyscale"] = ks
    ts = (timesignature or "").strip()
    if ts:
        payload["timesignature"] = ts


def _release(
    prompt: str,
    duration: int,
    seed: int,
    lora: str = "",
    strength: float = 0.8,
    lyrics: str = "",
    instrumental=None,
    vocal_language: str = "vi",
    task_type: str = "text2music",
    src_audio_path: str = "",
    inference_steps: int = DEFAULT_INFERENCE_STEPS,
    guidance_scale: float = DEFAULT_GUIDANCE_SCALE,
    sampler_mode: str = DEFAULT_SAMPLER_MODE,
    shift: float = DEFAULT_SHIFT,
    cover_noise_strength: float = DEFAULT_COVER_NOISE_STRENGTH,
    audio_cover_strength: float = DEFAULT_AUDIO_COVER_STRENGTH,
    bpm=None,
    keyscale: str = "",
    timesignature: str = "",
) -> str:
    norm = _normalize_generation_args(
        lyrics=lyrics,
        instrumental=instrumental,
        vocal_language=vocal_language,
        task_type=task_type,
        src_audio_path=src_audio_path,
        cover_noise_strength=cover_noise_strength,
        audio_cover_strength=audio_cover_strength,
    )
    resolved_lora = _sync_remote_lora(lora, strength)
    payload = {
        "prompt": prompt,
        "lyrics": norm["lyrics"],
        "audio_duration": duration,
        "instrumental": norm["instrumental"],
        "thinking": False,
        "inference_steps": int(inference_steps),
        "guidance_scale": float(guidance_scale),
        "sampler_mode": sampler_mode or DEFAULT_SAMPLER_MODE,
        "shift": float(shift),
    }
    if not norm["instrumental"]:
        payload["vocal_language"] = norm["vocal_language"]
    if seed > 0:
        payload["use_random_seed"] = False
        payload["seed"] = seed
    if resolved_lora:
        payload["lora_path"] = resolved_lora
        payload["lora_weight"] = strength
    _apply_metas(payload, bpm=bpm, keyscale=keyscale, timesignature=timesignature)
    if norm["task_type"] == "cover" and norm["src_audio_path"]:
        payload["task_type"] = "cover"
        payload["cover_noise_strength"] = norm["cover_noise_strength"]
        payload["audio_cover_strength"] = norm["audio_cover_strength"]
        src_file = Path(norm["src_audio_path"])
        if src_file.is_file():
            with src_file.open("rb") as fh:
                r = _http_post(
                    _api_url() + "/release_task",
                    data={"param_obj": json.dumps(payload)},
                    files={"ctx_audio": (src_file.name, fh, _audio_mime(src_file))},
                    timeout=120.0,
                )
        else:
            payload["src_audio_path"] = norm["src_audio_path"]
            r = _http_post(_api_url() + "/release_task", json=payload, timeout=30.0)
    else:
        r = _http_post(_api_url() + "/release_task", json=payload, timeout=30.0)
    r.raise_for_status()
    body = r.json()
    task_id = (body.get("data") or {}).get("task_id")
    if not task_id:
        raise EngineUnavailable("release_task failed: " + json.dumps(body)[:200])
    return task_id


def _build_cpp_payload(
    prompt: str,
    duration: int,
    seed: int,
    lora: str = "",
    strength: float = 0.8,
    lyrics: str = "",
    instrumental=None,
    vocal_language: str = "vi",
    task_type: str = "text2music",
    src_audio_path: str = "",
    inference_steps: int = DEFAULT_INFERENCE_STEPS,
    guidance_scale: float = DEFAULT_GUIDANCE_SCALE,
    sampler_mode: str = DEFAULT_SAMPLER_MODE,
    shift: float = DEFAULT_SHIFT,
    cover_noise_strength: float = DEFAULT_COVER_NOISE_STRENGTH,
    audio_cover_strength: float = DEFAULT_AUDIO_COVER_STRENGTH,
    bpm=None,
    keyscale: str = "",
    timesignature: str = "",
) -> dict:
    norm = _normalize_generation_args(
        lyrics=lyrics,
        instrumental=instrumental,
        vocal_language=vocal_language,
        task_type=task_type,
        src_audio_path=src_audio_path,
        cover_noise_strength=cover_noise_strength,
        audio_cover_strength=audio_cover_strength,
    )
    payload = {
        "caption": prompt,
        "lyrics": norm["lyrics"],
        "duration": int(duration),
        "instrumental": norm["instrumental"],
        "inference_steps": int(inference_steps),
        "guidance_scale": float(guidance_scale),
        "sampler_mode": sampler_mode or DEFAULT_SAMPLER_MODE,
        "shift": float(shift),
    }
    if not norm["instrumental"]:
        payload["vocal_language"] = norm["vocal_language"]
    if seed > 0:
        payload["seed"] = int(seed)
    if lora:
        from . import lora_adapter
        payload["lora_path"] = lora_adapter.resolve(lora) or ""
        payload["lora_scale"] = float(strength)
    _apply_metas(payload, bpm=bpm, keyscale=keyscale, timesignature=timesignature)
    if norm["task_type"] == "cover" and norm["src_audio_path"]:
        payload["task_type"] = "cover"
        payload["src_audio_path"] = norm["src_audio_path"]
        payload["cover_noise_strength"] = norm["cover_noise_strength"]
        payload["audio_cover_strength"] = norm["audio_cover_strength"]
    return payload


def _release_cpp(
    prompt: str,
    duration: int,
    seed: int,
    lora: str = "",
    strength: float = 0.8,
    lyrics: str = "",
    instrumental=None,
    vocal_language: str = "vi",
    task_type: str = "text2music",
    src_audio_path: str = "",
    inference_steps: int = DEFAULT_INFERENCE_STEPS,
    guidance_scale: float = DEFAULT_GUIDANCE_SCALE,
    sampler_mode: str = DEFAULT_SAMPLER_MODE,
    shift: float = DEFAULT_SHIFT,
    cover_noise_strength: float = DEFAULT_COVER_NOISE_STRENGTH,
    audio_cover_strength: float = DEFAULT_AUDIO_COVER_STRENGTH,
    bpm=None,
    keyscale: str = "",
    timesignature: str = "",
) -> str:
    payload = _build_cpp_payload(
        prompt=prompt,
        duration=duration,
        seed=seed,
        lora=lora,
        strength=strength,
        lyrics=lyrics,
        instrumental=instrumental,
        vocal_language=vocal_language,
        task_type=task_type,
        src_audio_path=src_audio_path,
        inference_steps=inference_steps,
        guidance_scale=guidance_scale,
        sampler_mode=sampler_mode,
        shift=shift,
        cover_noise_strength=cover_noise_strength,
        audio_cover_strength=audio_cover_strength,
        bpm=bpm,
        keyscale=keyscale,
        timesignature=timesignature,
    )
    r = _http_post(_api_url() + "/synth", json=payload, timeout=30.0)
    r.raise_for_status()
    body = r.json()
    task_id = body.get("id") or body.get("job_id") or body.get("task_id") or (body.get("data") or {}).get("task_id")
    if not task_id:
        raise EngineUnavailable("synth failed: " + json.dumps(body)[:200])
    return str(task_id)


def _query(task_id: str):
    r = _http_post(
        _api_url() + "/query_result",
        json={"task_id_list": [task_id]},
        timeout=30.0,
    )
    r.raise_for_status()
    data = r.json().get("data") or []
    return data[0] if data else None


def _query_cpp(task_id: str):
    r = _http_get(_api_url() + "/job", params={"id": task_id}, timeout=30.0)
    r.raise_for_status()
    return r.json()


def _download(url_path: str) -> bytes:
    r = _http_get(_api_url() + url_path, timeout=120.0)
    r.raise_for_status()
    return r.content


def _download_cpp(task_id: str) -> bytes:
    r = _http_get(_api_url() + "/job", params={"id": task_id, "result": "1"}, timeout=120.0)
    r.raise_for_status()
    return r.content


def generate(
    prompt,
    duration=60,
    seed=0,
    lora="",
    strength=0.8,
    should_cancel=None,
    lyrics="",
    instrumental=None,
    vocal_language="vi",
    task_type="text2music",
    src_audio_path="",
    inference_steps=DEFAULT_INFERENCE_STEPS,
    guidance_scale=DEFAULT_GUIDANCE_SCALE,
    sampler_mode=DEFAULT_SAMPLER_MODE,
    shift=DEFAULT_SHIFT,
    cover_noise_strength=DEFAULT_COVER_NOISE_STRENGTH,
    audio_cover_strength=DEFAULT_AUDIO_COVER_STRENGTH,
    bpm=None,
    keyscale="",
    timesignature="",
):
    if not api_available():
        raise EngineUnavailable("engine offline (acestep-api not reachable)")
    duration = max(10, min(int(duration), 300))
    if active_backend() == "cpp":
        task_id = _release_cpp(
            prompt,
            duration,
            seed,
            lora=lora,
            strength=strength,
            lyrics=lyrics,
            instrumental=instrumental,
            vocal_language=vocal_language,
            task_type=task_type,
            src_audio_path=src_audio_path,
            inference_steps=inference_steps,
            guidance_scale=guidance_scale,
            sampler_mode=sampler_mode,
            shift=shift,
            cover_noise_strength=cover_noise_strength,
            audio_cover_strength=audio_cover_strength,
            bpm=bpm,
            keyscale=keyscale,
            timesignature=timesignature,
        )
        deadline = time.time() + POLL_TIMEOUT
        while time.time() < deadline:
            if should_cancel is not None and should_cancel():
                _cancel_remote(task_id, "cpp")
                raise GenerationCancelled("cancelled by user")
            time.sleep(POLL_INTERVAL)
            entry = _query_cpp(task_id)
            if not entry:
                continue
            st = str(entry.get("status") or "").strip().lower()
            if st in ("failed", "error", "2"):
                raise EngineUnavailable("generation failed")
            if st in ("done", "completed", "succeeded", "finished", "1") or entry.get("done") is True:
                audio = _download_cpp(task_id)
                return {
                    "remote_task_id": task_id,
                    "audio": audio,
                    "info": entry.get("info", ""),
                    "dit_model": ENGINE,
                    "lm_model": "",
                }
        raise EngineUnavailable("generation timed out")

    if _api_url():
        _ensure_initialized()
        if should_cancel and should_cancel():
            raise GenerationCancelled("cancelled")
    task_id = _release(
        prompt,
        duration,
        seed,
        lora=lora,
        strength=strength,
        lyrics=lyrics,
        instrumental=instrumental,
        vocal_language=vocal_language,
        task_type=task_type,
        src_audio_path=src_audio_path,
        inference_steps=inference_steps,
        guidance_scale=guidance_scale,
        sampler_mode=sampler_mode,
        shift=shift,
        cover_noise_strength=cover_noise_strength,
        audio_cover_strength=audio_cover_strength,
        bpm=bpm,
        keyscale=keyscale,
        timesignature=timesignature,
    )
    deadline = time.time() + POLL_TIMEOUT
    while time.time() < deadline:
        if should_cancel is not None and should_cancel():
            _cancel_remote(task_id, "python")
            raise GenerationCancelled("cancelled by user")
        time.sleep(POLL_INTERVAL)
        entry = _query(task_id)
        if not entry:
            continue
        if entry.get("status") == 2:
            raise EngineUnavailable("generation failed")
        if entry.get("status") == 1:
            raw_res = entry.get("result")
            if isinstance(raw_res, str):
                try:
                    results = json.loads(raw_res or "[]")
                except Exception:
                    results = []
            elif isinstance(raw_res, list):
                results = raw_res
            elif isinstance(raw_res, dict):
                results = [raw_res]
            else:
                results = []
            files = [x.get("file") for x in results if isinstance(x, dict) and x.get("file")]
            if not files:
                raise EngineUnavailable("no audio returned")
            audio = _download(files[0])
            first_info = results[0] if results and isinstance(results[0], dict) else {}
            return {
                "remote_task_id": task_id,
                "audio": audio,
                "info": first_info.get("generation_info", ""),
                "dit_model": first_info.get("dit_model", ENGINE),
                "lm_model": first_info.get("lm_model", ""),
            }
    raise EngineUnavailable("generation timed out")
