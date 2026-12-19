import hashlib
import json
import io
import math
import wave

from fastapi.testclient import TestClient

from app.config import settings
from app.main import create_app
from app.services import feature_flags
from app.database.session import SessionLocal
from app.storage import manager


def _tone_wav(freqs, sr=16000, tone_len=2.0, gap=1.0):
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        for freq in freqs:
            n = int(sr * tone_len)
            for i in range(n):
                env = min(1.0, i / (sr * 0.05), (n - i) / (sr * 0.05))
                v = int(8000 * env * math.sin(2 * math.pi * freq * i / sr))
                w.writeframes(v.to_bytes(2, "little", signed=True))
            for _ in range(int(sr * gap)):
                w.writeframes((0).to_bytes(2, "little", signed=True))
    return buf.getvalue()


def test_lesson_section_audio_url_for_web_and_copyright_gate(monkeypatch, tmp_path):
    from app.api import lessons
    approved = tmp_path / "practice_clips.json"
    monkeypatch.setattr(lessons, "PRACTICE_CLIPS", approved)
    monkeypatch.setattr(settings, "auth_required", False, raising=False)
    monkeypatch.setattr(settings, "secret_key", "test-secret-" + "0" * 40, raising=False)
    client = TestClient(create_app())

    db = SessionLocal()
    try:
        feature_flags.set_features(db, {"heritage_audio_public": True})
    finally:
        db.close()

    up = client.post(
        "/api/heritage/upload",
        files={"file": ("lesson_web.wav", _tone_wav([220.0, 330.0]), "audio/wav")},
        data={
            "title": "Web Lesson Test",
            "type": "Ca Hue",
            "lyrics_with_ornaments": "Cau thu nhat\nCau thu hai",
            "mode_system": "Nam",
            "featured_in_creation": "true",
        },
    )
    assert up.status_code == 200, up.text
    lid = up.json()["id"]

    detail = client.get(f"/api/lessons/{lid}")
    assert detail.status_code == 200
    secs = detail.json()["sections"]
    assert secs and secs[0]["audio_url"].endswith("/sections/0/audio.wav")

    signed = client.get("/api/music/play-url", params={"path": f"/api/lessons/{lid}/sections/0/audio.wav"})
    assert signed.status_code == 200, signed.text

    wav_res = client.get(signed.json()["url"])
    assert wav_res.status_code == 200
    assert wav_res.content[:4] == b"RIFF"

    db = SessionLocal()
    try:
        feature_flags.set_features(db, {"heritage_audio_public": False})
    finally:
        db.close()

    try:
        hidden_detail = client.get(f"/api/lessons/{lid}")
        assert hidden_detail.status_code == 200
        assert hidden_detail.json()["sections"][0]["audio_url"] == ""
        assert client.get(f"/api/lessons/{lid}/sections/0/audio.wav").status_code == 403
        assert client.get(f"/api/lessons/{lid}/sections/0/local-audio.wav").status_code == 403
        assert client.get(f"/api/heritage/{lid}/local-source").status_code == 403

        native_lesson_wav = client.get(
            f"/api/lessons/{lid}/sections/0/local-audio.wav",
            headers={"X-Hue-Client": "native-app"},
        )
        assert native_lesson_wav.status_code == 200
        assert native_lesson_wav.content[:4] == b"RIFF"
        clip_url = f"/api/lessons/{lid}/sections/0/practice.wav"
        assert client.get(clip_url).status_code == 404
        digest = hashlib.sha256(native_lesson_wav.content).hexdigest()
        approved.write_text(json.dumps({lid: {"0": digest}}))
        assert client.get(f"/api/lessons/{lid}").json()["sections"][0]["practice_url"] == clip_url
        with monkeypatch.context() as auth:
            auth.setattr(settings, "auth_required", True)
            clip = client.get(clip_url)
            assert clip.status_code == 200
            assert clip.content == native_lesson_wav.content
            assert "no-store" in clip.headers["cache-control"]
            assert client.get(f"/api/lessons/{lid}/sections/1/practice.wav").status_code == 404
        approved.write_text(json.dumps({lid: {"0": "0" * 64}}))
        assert client.get(clip_url).status_code == 404

        assert "no-store" in native_lesson_wav.headers.get("cache-control", "")

        native_heritage_src = client.get(
            f"/api/heritage/{lid}/local-source",
            headers={"X-Hue-Client": "native-app"},
        )
        assert native_heritage_src.status_code == 200
        assert native_heritage_src.content[:4] == b"RIFF"
        assert "no-store" in native_heritage_src.headers.get("cache-control", "")
    finally:
        db = SessionLocal()
        try:
            feature_flags.set_features(db, {"heritage_audio_public": True})
        finally:
            db.close()


def test_cover_upload_validates_and_schedules_cover_task(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, "auth_required", False, raising=False)
    monkeypatch.setattr(settings, "secret_key", "test-secret-" + "0" * 40, raising=False)
    monkeypatch.setattr(settings, "storage_dir", tmp_path, raising=False)

    from app.services import generator_service

    captured = {}

    def fake_create_task(kind, prompt, duration, lora, strength, seed, extra=None, user_id=None):
        captured["kind"] = kind
        captured["prompt"] = prompt
        captured["extra"] = dict(extra or {})
        return {"id": "cov_up_1", "kind": kind, "status": "running"}

    monkeypatch.setattr(generator_service, "create_task", fake_create_task)
    client = TestClient(create_app())

    bad_ext = client.post(
        "/api/music/cover-upload",
        files={"file": ("bad.exe", b"MZ1234", "application/octet-stream")},
        data={"style": "acoustic"},
    )
    assert bad_ext.status_code == 400

    bad_magic = client.post(
        "/api/music/cover-upload",
        files={"file": ("fake.wav", b"not-a-wav-header-at-all", "audio/wav")},
        data={"style": "acoustic"},
    )
    assert bad_magic.status_code == 400

    ok_wav = _tone_wav([220.0], tone_len=1.0, gap=0.2)
    res = client.post(
        "/api/music/cover-upload",
        files={"file": ("ref.wav", ok_wav, "audio/wav")},
        data={
            "style": "Ca Hue dan tranh",
            "lyrics": "Chieu tren song Huong",
            "vocal": "Nữ",
            "tempo": "Vừa",
            "mood": "Trữ tình",
            "duration": "30",
        },
    )
    assert res.status_code == 200, res.text
    assert res.json()["kind"] == "cover"
    assert captured["kind"] == "cover"
    assert captured["extra"]["lyrics"] == "Chieu tren song Huong"
    src_path = captured["extra"]["uploaded_src_path"]
    assert src_path
    assert (manager.temp_dir() / "nonexistent").parent.exists()


def test_local_source_respects_admin_only_visibility_and_sing_original_uses_cover(monkeypatch, tmp_path):
    import time
    from app.database import crud
    from app.database.models import AudioFile, HeritageItem, User
    from app.database.session import init_db
    from app.services import generator_service

    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", "test-secret-" + "0" * 40, raising=False)
    monkeypatch.setattr(settings, "storage_dir", tmp_path, raising=False)
    init_db()
    client = TestClient(create_app())

    db = SessionLocal()
    try:
        db.query(User).filter(User.username.in_(["ghitatruongle", "plainwlc"])).delete()
        db.commit()
        feature_flags.set_features(db, {"heritage_audio_public": False})
    finally:
        db.close()

    r_adm = client.post(
        "/api/auth/register",
        json={"username": "ghitatruongle", "email": "adm_wlc@t.com", "password": "AdminWlc#2026", "invite_code": "TESTINVITE"},
    )
    assert r_adm.status_code == 200, r_adm.text
    client = TestClient(create_app())
    adm = client.post("/api/auth/login", json={"identifier": "ghitatruongle", "password": "AdminWlc#2026"}).json()
    ah = {"Authorization": f"Bearer {adm['token']}"}
    r_unlock = client.post("/api/auth/admin-unlock", json={"password": "AdminWlc#2026"}, headers=ah)
    assert r_unlock.status_code == 200, r_unlock.text
    r_usr = client.post(
        "/api/auth/register",
        json={"username": "plainwlc", "email": "u_wlc@t.com", "password": "UserWlc#2026", "invite_code": "TESTINVITE"},
    )
    assert r_usr.status_code == 200, r_usr.text
    usr = client.post("/api/auth/login", json={"identifier": "plainwlc", "password": "UserWlc#2026"}).json()
    uh = {"Authorization": f"Bearer {usr['token']}"}

    priv_up = client.post(
        "/api/heritage/upload",
        files={"file": ("priv.wav", _tone_wav([261.63], tone_len=0.8, gap=0.1), "audio/wav")},
        data={"title": "Private Track", "type": "Ca Hue"},
        headers=ah,
    )
    assert priv_up.status_code == 200, priv_up.text
    assert priv_up.json()["visibility"] == "admin_only"
    priv_id = priv_up.json()["id"]

    assert (
        client.get(
            f"/api/heritage/{priv_id}/local-source",
            headers={**uh, "X-Hue-Client": "native-app"},
        ).status_code
        == 404
    )
    assert (
        client.get(
            f"/api/lessons/{priv_id}/sections/0/local-audio.wav",
            headers={**uh, "X-Hue-Client": "native-app"},
        ).status_code
        == 404
    )
    assert (
        client.get(
            f"/api/heritage/{priv_id}/local-source",
            headers={**ah, "X-Hue-Client": "native-app"},
        ).status_code
        == 200
    )

    calls = []
    monkeypatch.setattr(
        generator_service.ace_step_engine,
        "generate",
        lambda *a, **kw: (calls.append((a, kw)), {"audio": b"ID3fake", "info": "ok"})[1],
    )
    db2 = SessionLocal()
    created_tid = None
    try:
        item = crud.get_item(db2, priv_id)
        row = crud.create_task(db2, "sing_original", {}, user_id=None)
        created_tid = row.id
        with generator_service.TASKS_LOCK:
            generator_service.TASKS[row.id] = {
                "id": row.id,
                "kind": "sing_original",
                "status": "queued",
                "created_at": time.time(),
            }
        generator_service._run_generation(
            row.id,
            row.id,
            "Nam Binh",
            30,
            7,
            "",
            0.8,
            extra={"heritage_id": item.id, "genre": "Ca Hue", "lyrics": "Nuoc non ngan dam", "vocal": "Nữ"},
            kind="sing_original",
        )
        _, kwargs_used = calls[-1]
        assert kwargs_used["task_type"] == "cover"
        assert item.filename.endswith(".wav")
        assert kwargs_used["src_audio_path"].endswith(item.filename)
        assert kwargs_used["cover_noise_strength"] == 0.5
        assert kwargs_used["audio_cover_strength"] == 0.75
    finally:
        with generator_service.TASKS_LOCK:
            if created_tid:
                generator_service.TASKS.pop(created_tid, None)
        if created_tid:
            r_row = crud.get_task(db2, created_tid)
            if r_row is not None:
                db2.delete(r_row)
        db2.query(AudioFile).filter(AudioFile.item_id == priv_id).delete()
        db2.query(HeritageItem).filter(HeritageItem.id == priv_id).delete()
        db2.query(User).filter(User.username.in_(["ghitatruongle", "plainwlc"])).delete()
        feature_flags.set_features(db2, {"heritage_audio_public": True})
        db2.commit()
        db2.close()


def test_clean_lyrics_filters_stage_notes_and_vocal_demucs_rebuild_and_manual_edit(monkeypatch, tmp_path):
    from app.api import lessons
    monkeypatch.setattr(lessons, "PRACTICE_CLIPS", tmp_path / "practice_clips.json")
    import numpy as np
    from app.database.models import AudioFile, HeritageItem, User
    from app.database.session import init_db
    from app.services import lesson_service, vocal_separator

    lines = lesson_service.clean_lyric_lines(
        "[Intro]\n(Nhạc dạo mở đầu bằng đàn tranh)\n\n[Đoạn 1]\nMột thương (ơ tang tình) tóc xõa ngang vai,\n(Dạo ngắn đàn tranh)\nHai thương đi đứng vẻ người có duyên."
    )
    assert lines == [
        "Một thương (ơ tang tình) tóc xõa ngang vai,",
        "Hai thương đi đứng vẻ người có duyên.",
    ]

    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", "test-secret-" + "0" * 40, raising=False)
    init_db()
    client = TestClient(create_app())

    db = SessionLocal()
    try:
        db.query(User).filter(User.username.in_(["ghitatruongle", "plainalign"])).delete()
        db.commit()
    finally:
        db.close()

    assert client.post(
        "/api/auth/register",
        json={"username": "ghitatruongle", "email": "adm_align@t.com", "password": "AdminAlign#2026", "invite_code": "TESTINVITE"},
    ).status_code == 200
    client = TestClient(create_app())
    adm = client.post("/api/auth/login", json={"identifier": "ghitatruongle", "password": "AdminAlign#2026"}).json()
    ah = {"Authorization": f"Bearer {adm['token']}"}
    assert client.post("/api/auth/admin-unlock", json={"password": "AdminAlign#2026"}, headers=ah).status_code == 200
    assert client.post(
        "/api/auth/register",
        json={"username": "plainalign", "email": "usr_align@t.com", "password": "UserAlign#2026", "invite_code": "TESTINVITE"},
    ).status_code == 200
    usr = client.post("/api/auth/login", json={"identifier": "plainalign", "password": "UserAlign#2026"}).json()
    uh = {"Authorization": f"Bearer {usr['token']}"}

    mix = _tone_wav([110.0, 220.0, 330.0], sr=16000, tone_len=3.0, gap=1.2)
    up = client.post(
        "/api/heritage/upload",
        files={"file": ("align_test.wav", mix, "audio/wav")},
        data={
            "title": "Align Demucs Test",
            "type": "Ca Huế",
            "lyrics_with_ornaments": "(Nhạc dạo)\nCâu một đầu tiên\nCâu hai tiếp nối",
        },
        headers=ah,
    )
    assert up.status_code == 200, up.text
    lid = up.json()["id"]
    assert client.patch(f"/api/heritage/{lid}", json={"visibility": "public"}, headers=ah).status_code == 200

    try:
        def fake_vocal_16k(audio_path, mix_samples_16k, sr=16000, max_seconds=None):
            n = len(mix_samples_16k)
            t = np.arange(n, dtype=np.float64) / sr
            out = np.zeros(n, dtype=np.float64)
            mask1 = (t >= 4.2) & (t <= 7.2)
            mask2 = (t >= 8.4) & (t <= 11.4)
            out[mask1] = 0.25 * np.sin(2.0 * math.pi * 220.0 * t[mask1])
            out[mask2] = 0.25 * np.sin(2.0 * math.pi * 330.0 * t[mask2])
            return out

        monkeypatch.setattr(vocal_separator, "separate_vocals_16k", fake_vocal_16k)

        detail1 = client.get(f"/api/lessons/{lid}", headers=uh)
        assert detail1.status_code == 200, detail1.text
        body1 = detail1.json()
        assert body1["alignment_mode"] == "demucs"
        assert body1["manual_aligned"] is False
        assert body1["audio_duration"] > 11.0
        secs1 = body1["sections"]
        assert len(secs1) == 2
        assert all(s["lyrics"].strip() for s in secs1)
        assert secs1[0]["start"] >= 3.7

        assert client.patch(
            f"/api/heritage/{lid}",
            json={"lyrics_with_ornaments": "Lời mới câu 1\nLời mới câu 2"},
            headers=ah,
        ).status_code == 200
        detail2 = client.get(f"/api/lessons/{lid}", headers=uh).json()
        assert "Lời mới câu 1" in detail2["sections"][0]["lyrics"]
        assert "Lời mới câu 2" in detail2["sections"][1]["lyrics"]

        assert (
            client.put(
                f"/api/lessons/{lid}/sections",
                json={"sections": [{"start": 1.0, "end": 4.0, "lyrics": "Sai quyền"}]},
                headers=uh,
            ).status_code
            == 403
        )
        assert client.get(f"/api/lessons/{lid}/sections/0/admin-audio.wav", headers=uh).status_code == 403

        man = client.put(
            f"/api/lessons/{lid}/sections",
            json={
                "sections": [
                    {"start": 3.5, "end": 6.5, "lyrics": "Chỉnh câu một"},
                    {"start": 6.8, "end": 9.8, "lyrics": "Chỉnh câu hai"},
                ]
            },
            headers=ah,
        )
        assert man.status_code == 200, man.text
        man_body = man.json()
        assert man_body["manual_aligned"] is True
        assert man_body["alignment_mode"] == "manual"
        assert man_body["sections"][0]["start"] == 3.5
        assert man_body["sections"][0]["end"] == 6.5
        assert man_body["sections"][0]["lyrics"] == "Chỉnh câu một"

        admin_detail = client.get(f"/api/lessons/{lid}", headers=ah).json()
        admin_url = admin_detail["sections"][0]["practice_url"]
        assert admin_url == f"/api/lessons/{lid}/sections/0/admin-audio.wav"
        assert client.get(f"/api/lessons/{lid}", headers=uh).json()["sections"][0]["practice_url"] == ""
        assert client.get(admin_url).status_code == 401
        assert client.patch(f"/api/heritage/{lid}", json={"visibility": "admin_only"}, headers=ah).status_code == 200
        assert client.get(f"/api/lessons/{lid}", headers=uh).status_code == 404
        assert client.get(f"/api/lessons/{lid}").status_code == 404
        private = client.get(f"/api/lessons/{lid}", headers=ah).json()
        assert private["sections"][0]["practice_url"] == admin_url
        assert client.get(admin_url, headers=uh).status_code == 403
        adm_wav = client.get(admin_url, headers=ah)
        clips = {
            str(row["index"]): hashlib.sha256(client.get(row["practice_url"], headers=ah).content).hexdigest()
            for row in private["sections"]
        }
        (tmp_path / "lesson_only_clips.json").write_text(json.dumps({lid: clips}))
        assert lid not in {entry["id"] for entry in client.get("/api/lessons").json()}
        assert lid in {entry["id"] for entry in client.get("/api/lessons?include_practice_clips=true").json()}
        shared = client.get(f"/api/lessons/{lid}").json()
        assert "reference_video_id" not in shared
        assert client.get(shared["sections"][0]["practice_url"]).content == adm_wav.content
        assert client.get(f"/api/heritage/{lid}").status_code == 404
        assert client.get(admin_url, headers=uh).status_code == 403
        assert client.get(f"/api/lessons/{lid}/sections/99/practice.wav").status_code == 404
        result = client.post(
            f"/api/lessons/{lid}/practice?section=0&speed=1.0",
            files={"file": ("u.wav", _tone_wav([220.0]), "audio/wav")},
            headers=uh,
        )
        assert result.status_code == 200
        assert client.patch(f"/api/heritage/{lid}", json={"visibility": "public"}, headers=ah).status_code == 200
        assert adm_wav.status_code == 200
        assert adm_wav.content[:4] == b"RIFF"

        assert client.patch(
            f"/api/heritage/{lid}",
            json={"lyrics_with_ornaments": "Đổi lời sau chỉnh tay"},
            headers=ah,
        ).status_code == 200
        kept = client.get(f"/api/lessons/{lid}", headers=uh).json()
        assert kept["manual_aligned"] is True
        assert kept["sections"][0]["lyrics"] == "Chỉnh câu một"

        rebuilt = client.post(f"/api/lessons/{lid}/rebuild", headers=ah)
        assert rebuilt.status_code == 200, rebuilt.text
        rb_body = rebuilt.json()
        assert rb_body["manual_aligned"] is False
        assert rb_body["alignment_mode"] == "demucs"
        assert "Đổi lời sau chỉnh tay" in rb_body["sections"][0]["lyrics"]

        user_220 = _tone_wav([220.0], sr=16000, tone_len=2.6, gap=0.0)
        prac_vocal = client.post(
            f"/api/lessons/{lid}/practice?section=0&speed=1.0",
            files={"file": ("u.wav", user_220, "audio/wav")},
            headers=uh,
        )
        assert prac_vocal.status_code == 200, prac_vocal.text
        pv_body = prac_vocal.json()
        assert pv_body["reference"] == "vocal"
        assert pv_body["metrics"]["pitch_score"] >= 85.0

        user_slow = _tone_wav([220.0], sr=16000, tone_len=3.5, gap=0.0)
        prac_slow = client.post(
            f"/api/lessons/{lid}/practice?section=0&speed=0.75",
            files={"file": ("u_slow.wav", user_slow, "audio/wav")},
            headers=uh,
        )
        assert prac_slow.status_code == 200, prac_slow.text
        assert prac_slow.json()["metrics"]["pitch_score"] >= 85.0

        from app.services import lesson_service as _ls
        lt = _ls.section_line_times(
            [i * 0.032 for i in range(300)],
            [300.0] * 300,
            0.0,
            9.6,
            ["Ngựa ô", "Cám cảnh dưới hồ bắt lên mà thắng (ơ hò)"],
        )
        assert len(lt) == 2
        assert (lt[1]["end"] - lt[1]["start"]) > (lt[0]["end"] - lt[0]["start"]) * 1.8
    finally:
        db2 = SessionLocal()
        try:
            db2.query(AudioFile).filter(AudioFile.item_id == lid).delete()
            db2.query(HeritageItem).filter(HeritageItem.id == lid).delete()
            db2.query(User).filter(User.username.in_(["ghitatruongle", "plainalign"])).delete()
            db2.commit()
        finally:
            db2.close()


def test_review_hardening_native_headers_play_url_cache_and_vibrato(monkeypatch, tmp_path):
    import os
    import time
    from app.database.models import AudioFile, HeritageItem
    from app.database.session import init_db
    from app.services import compare_service, lesson_service, maintenance

    monkeypatch.setattr(settings, "auth_required", False, raising=False)
    monkeypatch.setattr(settings, "secret_key", "test-secret-" + "0" * 40, raising=False)
    monkeypatch.setattr(settings, "storage_dir", tmp_path, raising=False)
    init_db()
    client = TestClient(create_app())

    up = client.post(
        "/api/heritage/upload",
        files={"file": ("sec_check.wav", _tone_wav([220.0, 261.63]), "audio/wav")},
        data={"title": "Security & Cache Check", "type": "Ca Huế", "lyrics": "Câu một\nCâu hai"},
    )
    assert up.status_code == 200, up.text
    lid = up.json()["id"]

    assert client.get("/api/music/play-url", params={"path": f"/api/lessons/{lid}/sections/0/local-audio.wav"}).status_code == 400
    assert client.get("/api/music/play-url", params={"path": f"/api/lessons/{lid}/sections/0/admin-audio.wav"}).status_code == 400

    db = SessionLocal()
    try:
        feature_flags.set_features(db, {"heritage_audio_public": False})
    finally:
        db.close()

    try:
        tunes = client.get("/api/music/heritage-tunes").json()
        mine = [t for t in tunes if t["id"] == lid]
        if mine:
            assert mine[0]["has_audio"] is False

        assert (
            client.get(
                f"/api/heritage/{lid}/local-source",
                headers={"X-Hue-Client": "native-app", "Origin": "https://example.com"},
            ).status_code
            == 403
        )
        assert (
            client.get(
                f"/api/lessons/{lid}/sections/0/local-audio.wav",
                headers={"X-Hue-Client": "native-app", "Sec-Fetch-Mode": "cors"},
            ).status_code
            == 403
        )

        db2 = SessionLocal()
        try:
            item = db2.query(HeritageItem).filter(HeritageItem.id == lid).first()
            sha_key = item.sha256 or item.id
            sec0 = lesson_service.lessons_dir() / sha_key / "00.wav"
            sec0.parent.mkdir(parents=True, exist_ok=True)
            sec0.write_bytes(b"STALE_AUDIO_BYTES")
            built = lesson_service.build_lesson(item, force_auto=False)
            assert built["sections"]
            assert sec0.read_bytes()[:4] == b"RIFF"

            manual = lesson_service.save_manual_sections(
                item, [{"start": 0.0, "end": 2.0, "lyrics": "Chỉnh tay giữ lâu"}]
            )
            assert manual["manual_aligned"] is True
            old_ts = time.time() - 60 * 86400
            jpath = lesson_service._lesson_cache_path(item)
            os.utime(jpath, (old_ts, old_ts))
            os.utime(sec0, (old_ts, old_ts))
            maintenance.run_storage_cleanup(db2)
            assert jpath.exists()
            assert sec0.exists()
        finally:
            db2.close()

        vibrato_times = [round(i * 0.02, 3) for i in range(60)]
        vibrato_f0 = [220.0 * (2.0 ** ((40.0 * math.sin(2.0 * math.pi * 5.5 * (t * 2.0))) / 1200.0)) for t in vibrato_times]
        stats = compare_service._note_stats(
            vibrato_times,
            vibrato_f0,
            {"start": vibrato_times[0], "end": vibrato_times[-1]},
            speed=0.5,
        )
        assert stats is not None
        assert stats["vibrato"] is True
        assert 4.0 <= stats["rate"] <= 7.5
    finally:
        db3 = SessionLocal()
        try:
            feature_flags.set_features(db3, {"heritage_audio_public": True})
            db3.query(AudioFile).filter(AudioFile.item_id == lid).delete()
            db3.query(HeritageItem).filter(HeritageItem.id == lid).delete()
            db3.commit()
        finally:
            db3.close()
