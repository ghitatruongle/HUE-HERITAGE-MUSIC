import io
import json
import secrets
import time
import uuid
import wave
from datetime import datetime, timezone
from pathlib import Path

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.api import about, auth, colab, lessons, music_gen
from app.audio_access import sign_path
from app.config import settings
from app.database import crud
from app.database.models import AboutEntry, HeritageItem, MusicDispatch, OfflineProgress, PracticeSession, SystemSetting, Task, User
from app.database.session import SessionLocal, init_db
from app.main import create_app
from app.services import music_dispatch
from app.storage import manager


def _stereo_wav(seconds=10, level=100):
    stream = io.BytesIO()
    with wave.open(stream, "wb") as wav:
        wav.setparams((2, 2, 44100, 0, "NONE", "NONE"))
        wav.writeframes(level.to_bytes(2, "little") * (44100 * 2 * seconds))
    return stream.getvalue()


@pytest.fixture
def isolated_about(monkeypatch):
    init_db()
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    with SessionLocal() as db:
        db.query(AboutEntry).delete()
        db.query(SystemSetting).filter(SystemSetting.key == "about_entries_seeded").delete()
        db.query(User).delete()
        db.commit()
    client = TestClient(create_app())
    r_adm = client.post("/api/auth/register", json={
        "username": settings.admin_truong_username,
        "email": "adm009@gmail.com",
        "password": "AdminPass#2026x",
        "invite_code": "TESTINVITE",
    })
    assert r_adm.status_code == 200, r_adm.text
    client = TestClient(create_app())
    adm_tok = client.post(
        "/api/auth/login",
        json={"identifier": settings.admin_truong_username, "password": "AdminPass#2026x"},
    ).json()["token"]
    assert client.post(
        "/api/auth/admin-unlock",
        json={"password": "AdminPass#2026x"},
        headers={"Authorization": f"Bearer {adm_tok}"},
    ).status_code == 200
    assert client.post(
        "/api/auth/users",
        json={"username": "worker009", "password": "WorkerPass#2026x", "role": "worker"},
        headers={"Authorization": f"Bearer {adm_tok}"},
    ).status_code == 200
    w_login = client.post("/api/auth/login", json={"identifier": "worker009", "password": "WorkerPass#2026x"})
    w_tok = client.post(
        "/api/auth/change-password",
        json={"old_password": "WorkerPass#2026x", "new_password": "WorkerPass#2026y"},
        headers={"Authorization": f"Bearer {w_login.json()['token']}"},
    ).json()["token"]
    yield client, adm_tok, w_tok
    with SessionLocal() as db:
        db.query(AboutEntry).delete()
        db.query(SystemSetting).filter(SystemSetting.key == "about_entries_seeded").delete()
        db.query(User).delete()
        db.commit()


def test_item04_about_disjoint_merge_and_conflict(isolated_about):
    client, adm_tok, w_tok = isolated_about
    ah = {"Authorization": f"Bearer {adm_tok}"}
    wh = {"Authorization": f"Bearer {w_tok}"}

    cat = client.get("/api/about").json()
    court = next(e for e in cat["traditions"] if e["id"] == "court")
    v0 = court["version"]
    orig_title = court["title_vi"]
    orig_summary = court["summary_vi"]
    assert court["updated_by_username"] == ""

    r1 = client.patch(
        "/api/about/court",
        json={"title_vi": "Cung đình cập nhật", "expected_version": v0, "base_values": {"title_vi": orig_title}},
        headers=ah,
    )
    assert r1.status_code == 200, r1.text
    assert r1.json()["version"] == v0 + 1
    old = client.patch(
        "/api/about/court",
        json={"title_vi": orig_title, "summary_vi": "Cập nhật từ phiên cũ"},
        headers=wh,
    )
    assert old.status_code == 428
    assert old.json()["detail"]["code"] == "about_version_required"
    current = next(e for e in client.get("/api/about").json()["traditions"] if e["id"] == "court")
    assert current["version"] == v0 + 1
    assert current["title_vi"] == "Cung đình cập nhật"
    assert current["summary_vi"] == orig_summary

    r2 = client.patch(
        "/api/about/court",
        json={"summary_vi": "Tóm tắt mới từ CTV", "expected_version": v0, "base_values": {"summary_vi": orig_summary}},
        headers=wh,
    )
    assert r2.status_code == 200, r2.text
    merged = r2.json()
    assert merged["title_vi"] == "Cung đình cập nhật"
    assert merged["summary_vi"] == "Tóm tắt mới từ CTV"
    assert merged["version"] == v0 + 2

    r3 = client.patch(
        "/api/about/court",
        json={"title_vi": "Bản ghi đè cũ", "expected_version": v0, "base_values": {"title_vi": orig_title}},
        headers=wh,
    )
    assert r3.status_code == 409, r3.text
    detail = r3.json()["detail"]
    assert detail["code"] == "about_conflict"
    assert detail["conflicting_fields"] == ["title_vi"]
    assert detail["current"]["title_vi"] == "Cung đình cập nhật"
    assert detail["current"]["version"] == v0 + 2

    r4 = client.patch(
        "/api/about/court",
        json={"title_vi": "Ghi đè chủ động", "expected_version": detail["current"]["version"], "base_values": {"title_vi": "Cung đình cập nhật"}},
        headers=wh,
    )
    assert r4.status_code == 200, r4.text
    assert r4.json()["title_vi"] == "Ghi đè chủ động"

    assert client.patch("/api/about/court", json={"motif": "lotus"}, headers=wh).status_code == 403
    assert client.get("/api/about/history", headers=wh).status_code == 403
    assert client.get("/api/about/history", headers=ah).status_code == 200


@pytest.fixture
def colab_env(monkeypatch):
    init_db()
    monkeypatch.setattr(colab.settings, "auth_required", True)
    with SessionLocal() as db:
        db.query(MusicDispatch).delete()
        db.query(Task).filter(Task.kind.in_(("generate", "cover"))).delete()
        db.query(SystemSetting).filter(SystemSetting.key.in_((colab.SETTING, music_dispatch.AUTOMATIC, music_dispatch.CURSOR))).delete()
        db.commit()
    app = FastAPI()
    app.include_router(colab.router)
    app.include_router(music_gen.router)
    app.dependency_overrides[colab.require_user] = lambda: "review-owner"
    app.dependency_overrides[colab.require_admin_fresh] = lambda: "review-admin"
    with TestClient(app) as client:
        assert client.post("/music/colab/mode?enabled=true").is_success
        yield client
    with SessionLocal() as db:
        db.query(MusicDispatch).delete()
        db.query(Task).filter(Task.kind.in_(("generate", "cover"))).delete()
        db.query(SystemSetting).filter(SystemSetting.key.in_((colab.SETTING, music_dispatch.AUTOMATIC, music_dispatch.CURSOR))).delete()
        db.commit()


def test_item07_missing_wav_cover_fails_and_releases_slot(colab_env):
    client = colab_env
    cover = client.post(
        "/music/colab",
        data={"prompt": "Cover Hue", "duration": 10, "consent": "true"},
        files={"file": ("src.wav", _stereo_wav(10), "audio/wav")},
    )
    assert cover.status_code == 200, cover.text
    cid = cover.json()["id"]
    manager.colab_source(cid).unlink(missing_ok=True)

    for _ in range(4):
        r = client.post("/music/colab", data={"prompt": "Valid gen", "duration": 10, "consent": "true"})
        assert r.status_code == 200
    assert client.post("/music/colab", data={"prompt": "Blocked 6th", "duration": 10, "consent": "true"}).status_code == 429

    now = int(time.time()) // 900 * 900
    with SessionLocal() as db:
        crud.set_system_setting(db, music_dispatch.AUTOMATIC, "1")
        crud.set_system_setting(db, music_dispatch.CURSOR, str(now - 900))
        changed = music_dispatch.close_slots(db, now)
        db.commit()
        failed_row = db.get(Task, cid)
        assert cid in changed
        assert failed_row.status == "error"
        assert "Missing source WAV" in failed_row.error

    freed = client.post("/music/colab", data={"prompt": "Replacement", "duration": 10, "consent": "true"})
    assert freed.status_code == 200


def test_item07_slot_rules_1_5_6_and_empty(colab_env):
    client = colab_env
    quarter = int(time.time()) // 900 * 900
    five_min = quarter + 300

    with SessionLocal() as db:
        crud.set_system_setting(db, music_dispatch.AUTOMATIC, "1")
        crud.set_system_setting(db, music_dispatch.CURSOR, str(quarter - 300))
        assert music_dispatch.close_slots(db, five_min) == []
        db.commit()

    def seed_wait(count, stamp):
        ids = []
        with SessionLocal() as db:
            for i in range(count):
                tid = str(uuid.uuid4())
                db.add(Task(
                    id=tid,
                    user_id="slot-user",
                    kind="generate",
                    status="colab_wait",
                    created_at=datetime.fromtimestamp(stamp - 10, timezone.utc).replace(tzinfo=None),
                    params_json=json.dumps({
                        "prompt": f"Song {i}",
                        "duration": 10,
                        "lyrics": "[Instrumental]",
                        "seed": 1,
                        "lora": "ghm",
                        "strength": 1.0,
                        "colab_consent": True,
                    }),
                ))
                ids.append(tid)
            db.commit()
        return ids

    ids_5 = seed_wait(5, five_min)
    with SessionLocal() as db:
        crud.set_system_setting(db, music_dispatch.CURSOR, str(quarter))
        assert music_dispatch.close_slots(db, five_min) == []
        db.commit()
        assert all(db.get(Task, tid).status == "colab_wait" for tid in ids_5)

    ids_1 = seed_wait(1, five_min)
    with SessionLocal() as db:
        crud.set_system_setting(db, music_dispatch.CURSOR, str(quarter))
        dispatched = music_dispatch.close_slots(db, five_min)
        db.commit()
        assert set(dispatched) == set(ids_5 + ids_1)
        assert all(db.get(Task, tid).status == "colab_ready" for tid in ids_5 + ids_1)


def test_item08_manual_mac_dispatch_unifies_error_and_prevents_double_enqueue(colab_env, monkeypatch):
    client = colab_env
    enqueued = []
    monkeypatch.setattr(colab.lora_adapter, "resolve", lambda name: name)
    monkeypatch.setattr(colab.ace_step_engine, "api_available", lambda: False)
    monkeypatch.setattr(colab.generator_service, "enqueue", enqueued.append)

    job = client.post("/music/colab", data={"prompt": "Nhã nhạc", "duration": 10, "consent": "true"}).json()
    tid = job["id"]
    with SessionLocal() as db:
        row = db.get(Task, tid)
        row.status = "error"
        row.error = "previous failure"
        db.add(MusicDispatch(task_id=tid, slot=1, packet=0, position=0))
        db.commit()

    assert client.post(f"/music/colab/{tid}/retry").status_code == 503
    assert client.post(f"/music/colab/{tid}/mac").status_code == 503
    assert len(enqueued) == 0
    with SessionLocal() as db:
        assert db.get(Task, tid).status == "error"

    monkeypatch.setattr(colab.ace_step_engine, "api_available", lambda: True)
    r_ok = client.post(f"/music/colab/{tid}/retry")
    assert r_ok.status_code == 200, r_ok.text
    assert r_ok.json()["status"] == "queued"
    assert r_ok.json()["dispatched"] is True
    assert len(enqueued) == 1

    assert client.post(f"/music/colab/{tid}/mac").status_code == 409
    assert client.post(f"/music/colab/{tid}/retry").status_code == 409
    assert len(enqueued) == 1


def test_item10_idempotency_after_admin_closes_and_queue_full(colab_env):
    client = colab_env
    key = str(uuid.uuid4())
    payload = {"prompt": "Đàn tranh", "duration": 15, "consent": "true"}
    first = client.post("/music/colab", headers={"Idempotency-Key": key}, data=payload)
    assert first.status_code == 200
    tid = first.json()["id"]

    assert client.post("/music/colab/mode?enabled=false").is_success
    replay_closed = client.post("/music/colab", headers={"Idempotency-Key": key}, data=payload)
    assert replay_closed.status_code == 200, replay_closed.text
    assert replay_closed.json()["id"] == tid

    conflict = client.post("/music/colab", headers={"Idempotency-Key": key}, data={**payload, "duration": 30})
    assert conflict.status_code == 409

    assert client.post("/music/colab/mode?enabled=true").is_success
    for i in range(4):
        assert client.post("/music/colab", data={"prompt": f"Fill {i}", "duration": 10, "consent": "true"}).status_code == 200
    replay_full = client.post("/music/colab", headers={"Idempotency-Key": key}, data=payload)
    assert replay_full.status_code == 200, replay_full.text
    assert replay_full.json()["id"] == tid


def test_item11_practice_progress_saved_flag_and_dedup(monkeypatch):
    init_db()
    uid = f"u-item11-{uuid.uuid4().hex[:6]}"
    lid = f"l-item11-{uuid.uuid4().hex[:6]}"
    take_id = f"take_{uuid.uuid4().hex[:16]}"
    with SessionLocal() as db:
        db.add(User(id=uid, username=uid, email=f"{uid}@gmail.com", role="user"))
        db.add(HeritageItem(id=lid, title="Nam Ai", sha256=secrets.token_hex(32), filename="a.wav"))
        db.commit()

    app = FastAPI()
    app.include_router(lessons.router, prefix="/api")
    app.dependency_overrides[lessons.require_user] = lambda: uid
    monkeypatch.setattr(lessons, "_load_practice_item", lambda *args: HeritageItem(id=lid, title="Nam Ai", sha256="0" * 64, filename="a.wav"))
    monkeypatch.setattr(lessons.lesson_service, "get_lesson", lambda item: {"sections": [{"index": 0, "start": 0, "end": 1, "lyrics": ""}]})
    monkeypatch.setattr(lessons.manager, "lesson_sample_path", lambda sha, sec: Path(__file__))
    monkeypatch.setattr(lessons.compare_service, "compare", lambda *args, **kwargs: {"metrics": {"score": 88.0, "pitch_score": 90.0, "rhythm_score": 85.0, "stability_score": 89.0}, "notes": []})
    monkeypatch.setattr(lessons.compare_service, "_reference_state", lambda *args: {"times": [], "f0": []})
    monkeypatch.setattr(lessons, "_save_practice_session_db", lambda *args: (_ for _ in ()).throw(RuntimeError("db down")))

    with TestClient(app) as client:
        r = client.post(
            f"/api/lessons/{lid}/practice?section=0&take_id={take_id}",
            files={"file": ("take.wav", _stereo_wav(10), "audio/wav")},
        )
        assert r.status_code == 200, r.text
        assert r.json()["take_id"] == take_id
        assert r.json()["progress_saved"] is False

        with SessionLocal() as db:
            db.add(OfflineProgress(
                user_id=uid,
                take_id=take_id,
                lesson_id=lid,
                section=0,
                score=88.0,
                pitch_score=90.0,
                rhythm_score=85.0,
                stability_score=89.0,
                created_at=datetime.now(timezone.utc).replace(tzinfo=None),
            ))
            db.commit()
        with SessionLocal() as db:
            db.add(PracticeSession(
                id=crud.practice_take_id(uid, take_id),
                user_id=uid,
                lesson_id=lid,
                section=0,
                score=88.0,
                pitch_score=90.0,
                rhythm_score=85.0,
                stability_score=89.0,
            ))
            db.commit()
        prog = client.get(f"/api/lessons/my-progress?lesson_id={lid}")
        assert prog.status_code == 200
        assert len(prog.json()["items"]) == 1

    with SessionLocal() as db:
        db.query(PracticeSession).filter_by(user_id=uid).delete()
        db.query(OfflineProgress).filter_by(user_id=uid).delete()
        db.query(HeritageItem).filter_by(id=lid).delete()
        db.query(User).filter_by(id=uid).delete()
        db.commit()


def test_item12_download_attachment_header_with_signature(colab_env, monkeypatch):
    client = colab_env
    tid = f"dl_{uuid.uuid4().hex[:8]}"
    gen_dir = manager.generated_dir()
    gen_dir.mkdir(parents=True, exist_ok=True)
    wav_path = gen_dir / f"{tid}.wav"
    wav_path.write_bytes(_stereo_wav(10))
    signed = sign_path(f"/music/generated/{tid}.wav")["url"]
    with TestClient(client.app) as raw_client:
        res_inline = raw_client.get(signed)
        assert res_inline.status_code == 200
        assert "attachment" not in res_inline.headers.get("content-disposition", "")
        res_dl = raw_client.get(f"{signed}&download=1")
        assert res_dl.status_code == 200
        assert f'attachment; filename="{tid}.wav"' in res_dl.headers.get("content-disposition", "")
    wav_path.unlink(missing_ok=True)


def test_item13_practice_worker_dynamic_hash(tmp_path, monkeypatch):
    web_dir = tmp_path / "web"
    web_dir.mkdir()
    (web_dir / "index.html").write_text("<html>v1</html>", encoding="utf-8")
    (web_dir / "flutter_bootstrap.js").write_text("boot", encoding="utf-8")
    (web_dir / "main.dart.js").write_text("app-build-A", encoding="utf-8")
    (web_dir / "practice_worker.js").write_text("const buildToken = '__HHM_BUILD_ID__'", encoding="utf-8")
    monkeypatch.setattr(settings, "web_dir", str(web_dir), raising=False)
    client = TestClient(create_app())

    r1 = client.get("/practice_worker.js")
    assert r1.status_code == 200
    assert "__HHM_BUILD_ID__" not in r1.text
    assert "no-store" in r1.headers.get("cache-control", "")

    (web_dir / "main.dart.js").write_text("app-build-B-different", encoding="utf-8")
    r2 = client.get("/practice_worker.js")
    assert r2.status_code == 200
    assert r2.text != r1.text


def test_item14_15_colab_prompt_and_creations_pagination_compact_ids(colab_env):
    client = colab_env
    created = []
    for i in range(4):
        r = client.post("/music/colab", data={
            "prompt": f"Điệu Nam Bình số {i}",
            "lyrics": "Lời dài " * 80,
            "duration": 10,
            "consent": "true",
        })
        assert r.status_code == 200
        created.append(r.json())
    assert "hue_heritage" not in created[0]["prompt"].lower()
    assert "Điệu Nam Bình số 0" in created[0]["prompt"]

    page1 = client.get("/music/creations?limit=2&offset=0&compact=true").json()
    page2 = client.get("/music/creations?limit=2&offset=2&compact=true").json()
    assert len(page1) == 2
    assert len(page2) == 2
    assert {x["id"] for x in page1}.isdisjoint({x["id"] for x in page2})
    assert "lyrics" not in page1[0]["params"]
    assert page1[0]["audio_url"] == ""

    target_id = created[1]["id"]
    only = client.get(f"/music/creations?ids={target_id}&compact=true").json()
    assert len(only) == 1
    assert only[0]["id"] == target_id


def test_priority5_online_practice_returns_take_id_and_deduplicates(monkeypatch):
    init_db()
    uid = f"u-p5-{uuid.uuid4().hex[:6]}"
    lid = f"l-p5-{uuid.uuid4().hex[:6]}"
    take_id = f"take_{uuid.uuid4().hex[:16]}"
    with SessionLocal() as db:
        db.add(User(id=uid, username=uid, email=f"{uid}@gmail.com", role="user"))
        db.add(HeritageItem(id=lid, title="Nam Bình", sha256=secrets.token_hex(32), filename="p5.wav"))
        db.commit()

    app = FastAPI()
    app.include_router(lessons.router, prefix="/api")
    app.dependency_overrides[lessons.require_user] = lambda: uid
    monkeypatch.setattr(lessons, "_load_practice_item", lambda *args: HeritageItem(id=lid, title="Nam Bình", sha256="0" * 64, filename="p5.wav"))
    monkeypatch.setattr(lessons.lesson_service, "get_lesson", lambda item: {"sections": [{"index": 0, "start": 0, "end": 1, "lyrics": ""}]})
    monkeypatch.setattr(lessons.manager, "lesson_sample_path", lambda sha, sec: Path(__file__))
    monkeypatch.setattr(lessons.compare_service, "compare", lambda *args, **kwargs: {"metrics": {"score": 91.5, "pitch_score": 92.0, "rhythm_score": 90.0, "stability_score": 92.5}, "notes": []})
    monkeypatch.setattr(lessons.compare_service, "_reference_state", lambda *args: {"times": [], "f0": []})

    with TestClient(app) as client:
        r1 = client.post(
            f"/api/lessons/{lid}/practice?section=0&take_id={take_id}",
            files={"file": ("take.wav", _stereo_wav(10), "audio/wav")},
        )
        assert r1.status_code == 200, r1.text
        assert r1.json()["progress_saved"] is True
        assert r1.json()["take_id"] == take_id

        prog1 = client.get(f"/api/lessons/my-progress?lesson_id={lid}").json()["items"]
        assert len(prog1) == 1
        assert prog1[0]["take_id"] == take_id

        r2 = client.post(
            f"/api/lessons/{lid}/practice?section=0&take_id={take_id}",
            files={"file": ("take.wav", _stereo_wav(10), "audio/wav")},
        )
        assert r2.status_code == 200
        prog2 = client.get(f"/api/lessons/my-progress?lesson_id={lid}").json()["items"]
        assert len(prog2) == 1
        assert prog2[0]["take_id"] == take_id

    with SessionLocal() as db:
        db.query(PracticeSession).filter_by(user_id=uid).delete()
        db.query(OfflineProgress).filter_by(user_id=uid).delete()
        db.query(HeritageItem).filter_by(id=lid).delete()
        db.query(User).filter_by(id=uid).delete()
        db.commit()
