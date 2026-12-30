import time
import httpx
from fastapi.testclient import TestClient

from app.ai import ace_step_engine, lora_adapter
from app.config import settings
from app.database import crud
from app.database.session import SessionLocal
from app.main import create_app
from app.services import generator_service
from app.storage import manager


class _DummyResp:
    def __init__(self, data):
        self._data = data
        self.status_code = 200
        self.text = ""
        self.content = b"ID3dummy-audio-bytes"

    def raise_for_status(self):
        return None

    def json(self):
        return self._data


def test_v005_health_reports_official_version(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", False, raising=False)
    client = TestClient(create_app())
    r = client.get("/health")
    assert r.status_code == 200
    body = r.json()
    assert body["version"] == "0.0.10-alpha"
    assert body["stage"] == "0.0.10-alpha"


def test_v005_lora_adapter_discovers_ghm_v1_preview_and_blocks_traversal(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, "models_dir", tmp_path, raising=False)
    lora_dir = tmp_path / "lora"
    lora_dir.mkdir()
    (lora_dir / "other").mkdir()
    (lora_dir / "other" / "adapter_model.safetensors").write_bytes(b"other")

    export_dir = tmp_path / "ghm_v1_preview" / "hf_export"
    export_dir.mkdir(parents=True)
    weight = export_dir / "lokr_weights.safetensors"
    weight.write_bytes(b"ghm-weights")

    adapters = lora_adapter.list_adapters()
    by_name = {a["name"]: a["ready"] for a in adapters}
    assert by_name["other"] is True
    assert by_name["ghm_v1_preview"] is True

    resolved = lora_adapter.resolve("ghm_v1_preview")
    assert resolved == str(weight.resolve())

    for bad in ("..", ".", "./", "../ghm_v1_preview", "ghm_v1_preview\0bad", "../../etc/passwd"):
        assert lora_adapter.resolve(bad) is None


def test_v005_ace_step_engine_release_vocal_instrumental_cover_and_cpp(monkeypatch, tmp_path):
    captured = []

    def fake_post(url, json=None, timeout=None):
        captured.append((url, json))
        return _DummyResp({"data": {"task_id": "t-ghm-1"}, "id": "cpp-ghm-1"})

    monkeypatch.setattr(settings, "acestep_api_url", "http://127.0.0.1:8001", raising=False)
    monkeypatch.setattr(settings, "models_dir", tmp_path, raising=False)
    export_dir = tmp_path / "ghm_v1_preview" / "hf_export"
    export_dir.mkdir(parents=True)
    (export_dir / "lokr_weights.safetensors").write_bytes(b"ghm")
    monkeypatch.setattr(httpx, "post", fake_post)
    ace_step_engine.reset_lora_state()

    tid_vocal = ace_step_engine._release(
        "hue_heritage_vocal, authentic Hue dialect singing, Nam Binh",
        60,
        42,
        lora="ghm_v1_preview",
        strength=0.85,
        lyrics="Chiều lên Bến Ngự ơ hò",
        instrumental=False,
        vocal_language="vi",
    )
    assert tid_vocal == "t-ghm-1"
    lora_urls = [u for u, _ in captured]
    assert any(u.endswith("/v1/lora/load") for u in lora_urls)
    assert any(u.endswith("/v1/lora/toggle") for u in lora_urls)
    assert any(u.endswith("/v1/lora/scale") for u in lora_urls)
    url_v, body_v = captured[-1]
    assert url_v.endswith("/release_task")
    assert body_v["instrumental"] is False
    assert body_v["lyrics"] == "Chiều lên Bến Ngự ơ hò"
    assert body_v["vocal_language"] == "vi"
    assert body_v["thinking"] is False
    assert body_v["inference_steps"] == 32
    assert body_v["guidance_scale"] == 4.0
    assert body_v["sampler_mode"] == "euler"
    assert body_v["shift"] == 3.0
    assert body_v["seed"] == 42
    assert body_v["use_random_seed"] is False
    assert body_v["lora_path"].endswith("lokr_weights.safetensors")

    ace_step_engine._release("hue_heritage_solo_instrument, Dan Nguyet", 45, 0, lyrics="", instrumental=None)
    assert any(u.endswith("/v1/lora/unload") for u, _ in captured)
    _, body_inst = captured[-1]
    assert body_inst["instrumental"] is True
    assert body_inst["lyrics"] == "[Instrumental]"

    ace_step_engine._release(
        "hue_heritage_nha_nhac, Luu Thuy Kim Tien",
        60,
        7,
        lyrics="should be cleared",
        instrumental=True,
    )
    _, body_forced_inst = captured[-1]
    assert body_forced_inst["instrumental"] is True
    assert body_forced_inst["lyrics"] == "[Instrumental]"

    ace_step_engine._release(
        "hue_heritage_vocal, cover",
        60,
        9,
        lyrics="Ơ hò mái đẩy",
        instrumental=False,
        task_type="cover",
        src_audio_path="/tmp/source.wav",
        cover_noise_strength=0.0,
        audio_cover_strength=0.75,
    )
    _, body_cover = captured[-1]
    assert body_cover["task_type"] == "cover"
    assert body_cover["src_audio_path"] == "/tmp/source.wav"
    assert body_cover["cover_noise_strength"] >= 0.5
    assert body_cover["audio_cover_strength"] == 0.75

    cpp_payload = ace_step_engine._build_cpp_payload(
        "hue_heritage_vocal, Ca Hue",
        60,
        12,
        lora="ghm_v1_preview",
        strength=0.8,
        lyrics="A í a tình tang",
        instrumental=False,
    )
    assert cpp_payload["caption"] == "hue_heritage_vocal, Ca Hue"
    assert cpp_payload["lyrics"] == "A í a tình tang"
    assert cpp_payload["inference_steps"] == 32
    assert cpp_payload["guidance_scale"] == 4.0
    assert cpp_payload["lora_path"].endswith("lokr_weights.safetensors")
    assert cpp_payload["lora_scale"] == 0.8


def test_v005_generator_service_trigger_tags_lyrics_separation_and_cover_path(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, "storage_dir", tmp_path, raising=False)

    folded = generator_service._fold_extra(
        "original heritage recreation",
        {"lyrics": "Bí mật lời ca", "genre": "Ca Huế", "tempo": "Chậm", "vocal": "Nữ"},
    )
    assert "Bí mật lời ca" not in folded
    assert "genre: Ca Huế" in folded
    assert "tempo: Chậm" in folded

    vocal_prompt = generator_service._prepend_trigger_tag("Nam Bình", {"genre": "Ca Huế"}, instrumental=False)
    assert vocal_prompt.startswith("hue_heritage_vocal, authentic Hue dialect singing, ")
    assert generator_service._prepend_trigger_tag(vocal_prompt, {"genre": "Ca Huế"}, instrumental=False) == vocal_prompt

    nha_nhac_prompt = generator_service._prepend_trigger_tag(
        "Lưu Thủy Kim Tiền",
        {"genre": "Nhã nhạc cung đình Huế"},
        instrumental=True,
    )
    assert nha_nhac_prompt.startswith("hue_heritage_nha_nhac, ")

    solo_prompt = generator_service._prepend_trigger_tag(
        "Độc tấu Đàn Nguyệt",
        {"genre": "Khí nhạc"},
        instrumental=True,
    )
    assert solo_prompt.startswith("hue_heritage_solo_instrument, ")

    orig_file = manager.original_dir() / "cover_sample.wav"
    orig_file.write_bytes(b"RIFF\x24\x00\x00\x00WAVEfmt ")

    db = SessionLocal()
    created_item_id = None
    created_task_ids = []
    calls = []

    def fake_generate(*args, **kwargs):
        calls.append((args, kwargs))
        return {"audio": b"ID3fake-mp3", "info": "ok", "remote_task_id": "r1"}

    monkeypatch.setattr(generator_service.ace_step_engine, "generate", fake_generate)

    try:
        item = crud.create_item(
            db,
            title="Phú Lục Cover Test",
            type="Nhã nhạc",
            sha256="v005covertest" + str(int(time.time() * 1000)),
            filename="cover_sample.wav",
            size=16,
            is_instrumental=True,
        )
        created_item_id = item.id

        t_cover = crud.create_task(db, "cover", {}, user_id=None)
        created_task_ids.append(t_cover.id)
        with generator_service.TASKS_LOCK:
            generator_service.TASKS[t_cover.id] = {
                "id": t_cover.id,
                "kind": "cover",
                "status": "queued",
                "created_at": time.time(),
            }
        generator_service._run_generation(
            t_cover.id,
            t_cover.id,
            "cover heritage",
            45,
            5,
            "",
            0.8,
            extra={"heritage_id": item.id, "genre": "Nhã nhạc", "lyrics": ""},
            kind="cover",
        )
        args_c, kwargs_c = calls[-1]
        assert args_c[0].startswith("hue_heritage_nha_nhac, ")
        assert kwargs_c["instrumental"] is True
        assert kwargs_c["lyrics"] == ""
        assert kwargs_c["task_type"] == "cover"
        assert kwargs_c["src_audio_path"] == str(orig_file.resolve())
        assert kwargs_c["cover_noise_strength"] == 0.5
        assert kwargs_c["audio_cover_strength"] == 0.75

        t_vocal = crud.create_task(db, "sing_original", {}, user_id=None)
        created_task_ids.append(t_vocal.id)
        with generator_service.TASKS_LOCK:
            generator_service.TASKS[t_vocal.id] = {
                "id": t_vocal.id,
                "kind": "sing_original",
                "status": "queued",
                "created_at": time.time(),
            }
        generator_service._run_generation(
            t_vocal.id,
            t_vocal.id,
            "Nam Bình",
            60,
            10,
            "",
            0.8,
            extra={"lyrics": "Ơ hò thương nhớ cố đô", "genre": "Ca Huế", "vocal": "Nữ"},
            kind="sing_original",
        )
        args_v, kwargs_v = calls[-1]
        assert args_v[0].startswith("hue_heritage_vocal, authentic Hue dialect singing, ")
        assert "Ơ hò thương nhớ cố đô" not in args_v[0]
        assert kwargs_v["instrumental"] is False
        assert kwargs_v["lyrics"] == "Ơ hò thương nhớ cố đô"
        assert kwargs_v["task_type"] == "text2music"
    finally:
        with generator_service.TASKS_LOCK:
            for tid in created_task_ids:
                generator_service.TASKS.pop(tid, None)
        for tid in created_task_ids:
            row = crud.get_task(db, tid)
            if row is not None:
                db.delete(row)
        if created_item_id:
            crud.delete_heritage_item(db, created_item_id)
        db.commit()
        db.close()
