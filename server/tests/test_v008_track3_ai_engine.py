import io
import json
import time
import wave

import httpx
import numpy as np
from fastapi.testclient import TestClient

from app.ai import ace_step_engine, lora_adapter
from app.config import settings
from app.database import crud
from app.database.session import SessionLocal
from app.main import create_app
from app.services import generator_service
from app.storage import manager


class _Resp:
    def __init__(self, status_code=200, data=None, content=b""):
        self.status_code = status_code
        self._data = data or {}
        self.content = content
        self.text = ""

    def raise_for_status(self):
        if self.status_code >= 400:
            raise httpx.HTTPStatusError("err", request=httpx.Request("POST", "http://x"), response=self)

    def json(self):
        return self._data


def _write_wav(path, sr=8000, seconds=2.0):
    t = np.linspace(0, seconds, int(sr * seconds), endpoint=False)
    pcm = (0.15 * np.sin(2 * np.pi * 220.0 * t) * 32767.0).astype("<i2")
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())


def test_lora_adapter_discovers_ghm_v1_epoch_underscore_and_safe_meta(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, "models_dir", tmp_path, raising=False)
    ep_dir = tmp_path / "ghm_v1" / "p1_instrumental" / "epoch_30"
    ep_dir.mkdir(parents=True)
    w = ep_dir / "lokr_weights_ema.safetensors"
    w.write_bytes(b"weights")
    (ep_dir / "model_info.json").write_text(
        json.dumps(
            {
                "display_name": "GHM V1",
                "version": "1.0",
                "local_path": "/secret/path",
                "recommended_strength": 0.85,
            }
        ),
        encoding="utf-8",
    )
    adapters = lora_adapter.list_adapters()
    entry = next(a for a in adapters if a["name"] == "ghm_v1")
    assert entry["ready"] is True
    assert entry["display_name"] == "GHM V1"
    assert "local_path" not in entry
    assert lora_adapter.resolve("ghm_v1") == str(w.resolve())


def test_lora_sync_404_fallback_and_metas(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, "acestep_api_url", "http://127.0.0.1:8001", raising=False)
    monkeypatch.setattr(settings, "models_dir", tmp_path, raising=False)
    export_dir = tmp_path / "ghm_v1_preview" / "hf_export"
    export_dir.mkdir(parents=True)
    (export_dir / "lokr_weights.safetensors").write_bytes(b"ghm")

    calls = []

    def fake_post(url, json=None, timeout=None):
        calls.append((url, json))
        if "/v1/lora/" in url:
            return _Resp(status_code=404)
        return _Resp(200, {"data": {"task_id": "t-404"}})

    monkeypatch.setattr(httpx, "post", fake_post)
    ace_step_engine.reset_lora_state()
    tid = ace_step_engine._release(
        "test",
        30,
        11,
        lora="ghm_v1_preview",
        strength=0.7,
        bpm=72,
        keyscale="D minor",
        timesignature="4/4",
    )
    assert tid == "t-404"
    rel_url, rel_body = calls[-1]
    assert rel_url.endswith("/release_task")
    assert rel_body["bpm"] == 72
    assert rel_body["keyscale"] == "D minor"
    assert rel_body["timesignature"] == "4/4"


def test_generator_neutral_style_ngu_tuyet_wav_and_cover_trim(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, "storage_dir", tmp_path, raising=False)
    monkeypatch.setattr(settings, "acestep_cover_max_src_seconds", 1.0, raising=False)

    assert generator_service._prepend_trigger_tag("Piano solo", {"style_mode": "neutral"}, True) == "Piano solo"
    assert generator_service._prepend_trigger_tag(
        "Ngũ tuyệt",
        {"style_mode": "hue"},
        True,
    ).startswith("hue_heritage_nha_nhac, ")

    src_wav = manager.temp_dir() / "long_src.wav"
    src_wav.parent.mkdir(parents=True, exist_ok=True)
    _write_wav(src_wav, sr=8000, seconds=3.0)
    trimmed_path, cleanup = generator_service._trim_cover_source_if_needed(str(src_wav), "t1")
    try:
        assert cleanup is not None and cleanup.exists()
        with wave.open(trimmed_path, "rb") as wf:
            assert wf.getnframes() / wf.getframerate() <= 1.05
    finally:
        if cleanup is not None:
            cleanup.unlink(missing_ok=True)
        src_wav.unlink(missing_ok=True)

    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(8000)
        wf.writeframes(b"\x00\x00" * 800)
    wav_payload = buf.getvalue()

    db = SessionLocal()
    row = crud.create_task(db, "generate", {}, user_id=None)
    tid = row.id
    with generator_service.TASKS_LOCK:
        generator_service.TASKS[tid] = {"id": tid, "kind": "generate", "status": "queued", "created_at": time.time()}
    monkeypatch.setattr(
        generator_service.ace_step_engine,
        "generate",
        lambda *a, **k: {"audio": wav_payload, "info": "wav-ok"},
    )
    try:
        generator_service._run_generation(tid, tid, "test", 20, 1, "", 0.8, extra={"style_mode": "neutral"})
        assert (manager.generated_dir() / f"{tid}.wav").exists()
        with generator_service.TASKS_LOCK:
            assert generator_service.TASKS[tid]["audio_url"].endswith(f"{tid}.wav")
    finally:
        with generator_service.TASKS_LOCK:
            generator_service.TASKS.pop(tid, None)
        crud.delete_task_row(db, tid)
        db.close()


def test_music_generate_json_body_and_cover_auto_meta(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", False, raising=False)
    captured = []

    def fake_create(kind, prompt, duration, lora, strength, seed, extra=None, user_id=None):
        captured.append((kind, prompt, duration, lora, strength, seed, extra))
        return {"id": "stub-1", "kind": kind, "status": "queued"}

    monkeypatch.setattr(generator_service, "create_task", fake_create)
    client = TestClient(create_app())
    r = client.post(
        "/api/music/generate",
        json={
            "prompt": "Modern ballad",
            "duration": 30,
            "seed": 99,
            "style_mode": "neutral",
            "bpm": 88,
            "keyscale": "C major",
        },
    )
    assert r.status_code == 200
    assert captured[-1][5] == 99
    assert captured[-1][6]["style_mode"] == "neutral"
    assert captured[-1][6]["bpm"] == 88

    db = SessionLocal()
    item = crud.create_item(
        db,
        title="Meta Test",
        type="Nhã nhạc",
        sha256="v008meta" + str(int(time.time() * 1000)),
        filename="none.wav",
        size=0,
        bpm=64.0,
        tonal="G minor",
        is_instrumental=True,
    )
    db.close()
    try:
        rc = client.post(
            "/api/music/cover",
            json={"heritage_id": item.id, "style": "acoustic", "seed": 77},
        )
        assert rc.status_code == 200
        assert captured[-1][5] == 77
        assert captured[-1][6]["bpm"] == 64
        assert captured[-1][6]["keyscale"] == "G minor"
    finally:
        db2 = SessionLocal()
        crud.delete_heritage_item(db2, item.id)
        db2.close()


def test_cancel_queued_fifo_task_marks_cancelled_immediately(monkeypatch):
    db = SessionLocal()
    r1 = crud.create_task(db, "generate", {"prompt": "first"})
    t1 = r1.id
    db.close()
    with generator_service.TASKS_LOCK:
        generator_service.TASKS[t1] = {"id": t1, "kind": "generate", "status": "queued", "created_at": time.time()}
    with generator_service._QUEUE_COND:
        generator_service._FIFO_QUEUE.append((t1, t1, "p", 20, 1, "", 0.8, {}, "generate"))
    try:
        snap = generator_service.cancel_task(t1)
        assert snap["status"] == "cancelled"
        with generator_service._QUEUE_COND:
            assert all(e[0] != t1 for e in generator_service._FIFO_QUEUE)
    finally:
        with generator_service.TASKS_LOCK:
            generator_service.TASKS.pop(t1, None)
        db2 = SessionLocal()
        crud.delete_task_row(db2, t1)
        db2.close()
