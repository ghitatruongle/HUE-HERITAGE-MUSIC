import json
import wave

import httpx

from app.ai import ace_step_engine
from app.config import settings
from app.services import generator_service


class _Resp:
    def __init__(self, status_code=200, payload=None, text=""):
        self.status_code = status_code
        self._payload = payload if payload is not None else {}
        self.text = text or json.dumps(self._payload)

    def json(self):
        return self._payload

    def raise_for_status(self):
        if self.status_code >= 400:
            req = httpx.Request("POST", "http://127.0.0.1:8001/test")
            resp = httpx.Response(self.status_code, request=req, text=self.text)
            raise httpx.HTTPStatusError(f"HTTP {self.status_code}", request=req, response=resp)


def _make_wav(path):
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(44100)
        wf.writeframes(b"\x00\x00\x00\x00" * 100)
    return path.read_bytes()


def test_release_cover_uploads_existing_file_as_multipart_ctx_audio(monkeypatch, tmp_path):
    wav_path = tmp_path / "cover_src.wav"
    raw_wav = _make_wav(wav_path)
    captured = {}

    def fake_post(url, json=None, data=None, files=None, timeout=None):
        captured["url"] = url
        captured["json"] = json
        captured["data"] = data
        if files and "ctx_audio" in files:
            name, fh, mime = files["ctx_audio"]
            captured["file"] = (name, fh.read(), mime)
        return _Resp(200, {"data": {"task_id": "t-mp-1"}})

    monkeypatch.setattr(settings, "acestep_api_url", "http://127.0.0.1:8001", raising=False)
    monkeypatch.setattr(httpx, "post", fake_post)
    ace_step_engine.reset_lora_state()

    tid = ace_step_engine._release(
        "hue_heritage_solo_instrument, Dan Nguyet",
        15,
        42,
        lyrics="",
        instrumental=True,
        task_type="cover",
        src_audio_path=str(wav_path),
        cover_noise_strength=0.0,
        audio_cover_strength=0.75,
    )
    assert tid == "t-mp-1"
    assert captured["url"].endswith("/release_task")
    assert captured["json"] is None
    body = json.loads(captured["data"]["param_obj"])
    assert "src_audio_path" not in body
    assert body["task_type"] == "cover"
    assert body["cover_noise_strength"] >= 0.5
    assert body["audio_cover_strength"] == 0.75
    assert captured["file"] == ("cover_src.wav", raw_wav, "audio/wav")


def test_lora_sync_unloads_before_load_when_remote_already_loaded_after_reset(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, "acestep_api_url", "http://127.0.0.1:8001", raising=False)
    monkeypatch.setattr(settings, "models_dir", tmp_path, raising=False)
    export_dir = tmp_path / "ghm_v1_preview" / "hf_export"
    export_dir.mkdir(parents=True)
    (export_dir / "lokr_weights.safetensors").write_bytes(b"ghm")

    calls = []

    def fake_get(url, timeout=None):
        calls.append(("GET", url, None))
        return _Resp(200, {"data": {"lora_loaded": True, "use_lora": True}})

    def fake_post(url, json=None, timeout=None):
        calls.append(("POST", url, timeout))
        return _Resp(200, {"data": {"message": "ok"}})

    monkeypatch.setattr(httpx, "get", fake_get)
    monkeypatch.setattr(httpx, "post", fake_post)
    ace_step_engine.reset_lora_state()

    resolved = ace_step_engine._sync_remote_lora("ghm_v1_preview", 1.0)
    assert resolved.endswith("lokr_weights.safetensors")
    post_items = [(u.split("8001", 1)[1], t) for m, u, t in calls if m == "POST"]
    post_paths = [p for p, _ in post_items]
    timeouts = dict(post_items)
    assert post_paths.index("/v1/lora/unload") < post_paths.index("/v1/lora/load")
    assert post_paths[-2:] == ["/v1/lora/toggle", "/v1/lora/scale"]
    assert timeouts["/v1/lora/unload"] >= 60.0
    assert timeouts["/v1/lora/load"] >= 60.0


def test_lora_sync_retries_with_unload_on_400_already_in_use(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, "acestep_api_url", "http://127.0.0.1:8001", raising=False)
    monkeypatch.setattr(settings, "models_dir", tmp_path, raising=False)
    export_dir = tmp_path / "ghm_v1_preview" / "hf_export"
    export_dir.mkdir(parents=True)
    (export_dir / "lokr_weights.safetensors").write_bytes(b"ghm")

    load_attempts = {"n": 0}
    post_paths = []

    def fake_get(url, timeout=None):
        return _Resp(404, {"detail": "not found"})

    def fake_post(url, json=None, timeout=None):
        path = url.split("8001", 1)[1]
        post_paths.append(path)
        if path == "/v1/lora/load":
            load_attempts["n"] += 1
            if load_attempts["n"] == 1:
                return _Resp(400, {"detail": "Adapter name already in use"}, text="Adapter name already in use")
        return _Resp(200, {"data": {"message": "ok"}})

    monkeypatch.setattr(httpx, "get", fake_get)
    monkeypatch.setattr(httpx, "post", fake_post)
    ace_step_engine.reset_lora_state()

    resolved = ace_step_engine._sync_remote_lora("ghm_v1_preview", 0.9)
    assert resolved.endswith("lokr_weights.safetensors")
    assert load_attempts["n"] == 2
    assert post_paths[:4] == ["/v1/lora/load", "/v1/lora/toggle", "/v1/lora/unload", "/v1/lora/load"]


def test_lora_sync_unloads_remote_leftover_when_base_model_requested(monkeypatch):
    monkeypatch.setattr(settings, "acestep_api_url", "http://127.0.0.1:8001", raising=False)
    calls = []

    def fake_get(url, timeout=None):
        return _Resp(200, {"data": {"lora_loaded": True, "use_lora": True}})

    def fake_post(url, json=None, timeout=None):
        calls.append((url.split("8001", 1)[1], json))
        return _Resp(200, {"data": {"message": "ok"}})

    monkeypatch.setattr(httpx, "get", fake_get)
    monkeypatch.setattr(httpx, "post", fake_post)
    ace_step_engine.reset_lora_state()

    resolved = ace_step_engine._sync_remote_lora("", 0.8)
    assert resolved == ""
    assert calls == [("/v1/lora/toggle", {"use_lora": False}), ("/v1/lora/unload", {})]


def test_generator_service_does_not_invalidate_on_4xx_but_does_on_5xx():
    def http_err(code):
        req = httpx.Request("POST", "http://127.0.0.1:8001/release_task")
        resp = httpx.Response(code, request=req)
        return httpx.HTTPStatusError(f"HTTP {code}", request=req, response=resp)

    assert generator_service._should_invalidate_engine(http_err(400)) is False
    assert generator_service._should_invalidate_engine(http_err(422)) is False
    assert generator_service._should_invalidate_engine(http_err(500)) is True
    assert generator_service._should_invalidate_engine(ace_step_engine.EngineUnavailable("offline")) is True
    assert generator_service._should_invalidate_engine(RuntimeError("boom")) is True


def test_trim_cover_source_respects_target_duration(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, "storage_dir", tmp_path, raising=False)
    monkeypatch.setattr(settings, "acestep_cover_max_src_seconds", 78.0, raising=False)
    src = tmp_path / "twelve_sec.wav"
    with wave.open(str(src), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(8000)
        wf.writeframes(b"\x00\x00" * 96000)
    trimmed_path, cleanup = generator_service._trim_cover_source_if_needed(str(src), "t-dur", target_duration=10)
    try:
        assert cleanup is not None and cleanup.exists()
        with wave.open(trimmed_path, "rb") as wf:
            dur = wf.getnframes() / wf.getframerate()
        assert 9.9 <= dur <= 10.1
    finally:
        if cleanup is not None:
            cleanup.unlink(missing_ok=True)
