import io
import secrets
import wave
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.api import auth as auth_mod
from app.config import settings
from app.database import crud
from app.database.models import AudioFile, HeritageItem, PracticeSession, SystemSetting
from app.database.seed_data_ghm_v1_preview import GHM_V1_PREVIEW_CATALOG
from app.database.seed_heritage import sync_ghm_v1_preview_catalog
from app.database.session import SessionLocal, init_db
from app.main import create_app


def _wav_bytes(seconds=0.5, freq=220.0, sr=16000):
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        for i in range(int(sr * seconds)):
            v = int(8000 * (1 if (i // 30) % 2 == 0 else -1))
            w.writeframes(v.to_bytes(2, "little", signed=True))
    return buf.getvalue()


def _reset_users_and_settings():
    init_db()
    db = SessionLocal()
    try:
        db.query(SystemSetting).delete()
        db.query(PracticeSession).delete()
        db.query(AudioFile).delete()
        db.query(HeritageItem).delete()
        db.query(auth_mod.crud.User).delete()
        db.commit()
    finally:
        db.close()


@pytest.fixture(autouse=True)
def _cleanup_beta3_state():
    yield
    _reset_users_and_settings()


def _setup_roles(client: TestClient):
    from _admin_bootstrap import bootstrap_test_admin
    bootstrap_test_admin("AdminBeta3#2026", email="adm@b3.com")
    client = TestClient(create_app())
    adm = client.post("/api/auth/login", json={"identifier": "ghitatruongle", "password": "AdminBeta3#2026"}).json()
    ah = {"Authorization": f"Bearer {adm['token']}"}
    r_unlock = client.post("/api/auth/admin-unlock", json={"password": "AdminBeta3#2026"}, headers=ah)
    assert r_unlock.status_code == 200

    usr = client.post(
        "/api/auth/register",
        json={"username": "userbeta3", "email": "u@b3.com", "password": "UserBeta3#2026", "invite_code": "TESTINVITE"},
    ).json()
    uh = {"Authorization": f"Bearer {usr['token']}"}

    wrk = client.post(
        "/api/auth/register",
        json={"username": "workerbeta3", "email": "w@b3.com", "password": "WorkerBeta3#2026", "invite_code": "TESTINVITE"},
    ).json()
    wh = {"Authorization": f"Bearer {wrk['token']}"}
    wrk_id = client.get("/api/auth/me", headers=wh).json()["id"]
    r_role = client.patch(f"/api/auth/users/{wrk_id}/role", json={"role": "worker"}, headers=ah)
    assert r_role.status_code == 200
    wrk_login = client.post("/api/auth/login", json={"identifier": "workerbeta3", "password": "WorkerBeta3#2026"}).json()
    wh = {"Authorization": f"Bearer {wrk_login['token']}"}
    return ah, wh, uh, adm["token"], client


def test_beta3_security_headers_allow_youtube_csp_and_scoped_referrer(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", False, raising=False)
    client = TestClient(create_app())

    r_health = client.get("/health")
    assert r_health.status_code == 200
    assert r_health.json()["version"] == "0.0.10-beta"
    assert r_health.headers.get("referrer-policy") == "no-referrer"
    csp = r_health.headers.get("content-security-policy", "")
    assert "https://www.youtube.com" in csp
    assert "https://www.youtube-nocookie.com" in csp
    directives = {d.split()[0]: d.split()[1:] for d in csp.split(";") if d.strip()}
    assert set(directives["media-src"]) == {"'self'", "blob:", "data:"}
    assert "https://i.ytimg.com" in directives["img-src"]
    assert "blob:" in directives["connect-src"]
    assert "data:" not in directives["connect-src"]
    assert "https://i.ytimg.com" in directives["connect-src"]
    assert "https://i3.ytimg.com" in directives["connect-src"]
    assert "https://www.youtube.com/iframe_api" in directives["script-src"]
    assert "https://www.youtube.com/s/player/" in directives["script-src"]
    assert "frame-ancestors 'none'" in csp

    r_api = client.get("/api/system/features")
    assert r_api.status_code == 200
    assert r_api.headers.get("referrer-policy") == "no-referrer"

    r_page = client.get("/non-api-spa-probe")
    assert r_page.headers.get("referrer-policy") == "strict-origin-when-cross-origin"


def test_beta3_youtube_heritage_crud_and_permissions(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    _reset_users_and_settings()
    client = TestClient(create_app())
    ah, wh, uh, _, client = _setup_roles(client)

    for hdr in (uh, wh):
        r = client.post(
            "/api/heritage/youtube",
            json={"title": "Blocked Track", "youtube_url": "https://youtu.be/dQw4w9WgXcQ"},
            headers=hdr,
        )
        assert r.status_code == 403

    bad_url = client.post(
        "/api/heritage/youtube",
        json={"title": "Evil URL", "youtube_url": "https://evil.example/watch?v=dQw4w9WgXcQ"},
        headers=ah,
    )
    assert bad_url.status_code == 400
    assert bad_url.json()["detail"] == "invalid youtube url"

    empty_title = client.post(
        "/api/heritage/youtube",
        json={"title": "   ", "youtube_url": "https://youtu.be/dQw4w9WgXcQ"},
        headers=ah,
    )
    assert empty_title.status_code == 400

    created = client.post(
        "/api/heritage/youtube",
        json={
            "title": "Nam Ai YouTube",
            "youtube_url": "https://youtu.be/dQw4w9WgXcQ?si=test123",
            "type": "Ca Huế",
            "lyrics": "Lời thường",
            "lyrics_with_ornaments": "Lời (ơ hò) luyến láy",
        },
        headers=ah,
    )
    assert created.status_code == 200
    item = created.json()
    assert item["youtube_id"] == "dQw4w9WgXcQ"
    assert item["youtube_url"] == "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
    assert item["has_audio"] is False
    item_id = item["id"]

    r_audio = client.get(f"/api/heritage/{item_id}/audio", headers=ah)
    assert r_audio.status_code == 404
    r_url = client.get(f"/api/heritage/{item_id}/audio-url", headers=ah)
    assert r_url.status_code == 404

    for hdr in (uh, wh):
        assert client.patch(f"/api/heritage/{item_id}", json={"title": "Hacked"}, headers=hdr).status_code == 403

    updated = client.patch(
        f"/api/heritage/{item_id}",
        json={"youtube_url": "https://www.youtube.com/shorts/abcdefghijk", "lyrics": "Lời mới"},
        headers=ah,
    )
    assert updated.status_code == 200
    assert updated.json()["youtube_id"] == "abcdefghijk"
    assert updated.json()["lyrics"] == "Lời mới"

    storage = client.get("/api/admin/storage", headers=ah).json()
    row = next(r for r in storage["items"] if r["id"] == item_id)
    assert row["has_audio"] is False
    assert row["youtube_id"] == "abcdefghijk"


def test_staff_visit_counter(monkeypatch):
    from datetime import date, timedelta
    from app import rate_limit
    from app.services import visits
    from app.database.models import DailyVisits

    monkeypatch.setattr(settings, "auth_required", True)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32))
    _reset_users_and_settings()
    ah, wh, uh, _, client = _setup_roles(TestClient(create_app()))
    day_one = date(2027, 1, 2)
    day_two = date(2027, 1, 3)
    monkeypatch.setattr(visits, "today", lambda: day_one)
    with SessionLocal() as db:
        db.query(DailyVisits).delete()
        db.add_all([DailyVisits(day=day_one - timedelta(days=n), count=n) for n in (6, 7)])
        db.commit()
    try:
        for _ in range(2):
            assert client.post("/api/system/visit").status_code == 204
        for headers in (ah, wh):
            assert client.get("/api/admin/stats", headers=headers).json()["visits"] == {
                "today": 2, "last_7_days": 8, "total": 15,
            }
        monkeypatch.setattr(visits, "today", lambda: day_two)
        assert client.post("/api/system/visit").status_code == 204
        assert client.get("/api/admin/stats", headers=ah).json()["visits"] == {
            "today": 1, "last_7_days": 3, "total": 16,
        }
        assert client.get("/api/admin/stats", headers=uh).status_code == 403
        assert client.get("/api/admin/stats").status_code == 401
        assert "visits" not in client.get("/api/system/features").json()
        rate_limit.reset()
        statuses = [client.post("/api/system/visit").status_code for _ in range(61)]
        assert statuses[:60] == [204] * 60
        assert statuses[60] == 429
        limited = client.post("/api/system/visit")
        assert limited.status_code == 429
        assert limited.json()["detail"] == rate_limit.RATE_LIMIT_DETAIL
        assert "Retry-After" in limited.headers
    finally:
        rate_limit.reset()
        with SessionLocal() as db:
            db.query(DailyVisits).delete()
            db.commit()


def test_admin_holiday_theme(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", True)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32))
    _reset_users_and_settings()
    ah, wh, uh, _, client = _setup_roles(TestClient(create_app()))
    path = "/api/admin/holiday-theme"
    assert client.patch(path, json={"holiday_theme": "new_year"}).status_code == 401
    for headers in (wh, uh):
        assert client.patch(path, headers=headers, json={"holiday_theme": "new_year"}).status_code == 403
    initial = client.get("/api/system/features").json()
    assert initial["holiday_theme"] == "default"
    for theme in ("new_year", "lunar_new_year", "default"):
        data = {"holiday_theme": theme}
        assert client.patch(path, headers=ah, json=data).json() == data
        assert client.patch(path, headers=ah, json={"holiday_theme": "other"}).status_code == 422
        assert client.get("/api/system/features").json() == {**initial, **data}
    assert client.patch(path, headers=ah, json={"holiday_theme": "new_year"}).status_code == 200
    assert client.patch(
        "/api/admin/features",
        headers=ah,
        json={"creation_enabled": False, "transcription_enabled": False, "heritage_audio_public": False},
    ).status_code == 200
    assert client.get("/api/system/features").json()["holiday_theme"] == "new_year"
    assert client.patch(path, headers=ah, json={"holiday_theme": "lunar_new_year"}).status_code == 200
    after = client.get("/api/system/features").json()
    assert after == {
        "holiday_theme": "lunar_new_year",
        "creation_enabled": False,
        "transcription_enabled": False,
        "heritage_audio_public": False,
    }
    auth_mod._admin_unlocks.clear()
    denied = client.patch(path, headers=ah, json={"holiday_theme": "default"})
    assert denied.status_code == 403
    assert denied.json()["detail"] == "admin reauth required"
    assert client.get("/api/system/features").json()["holiday_theme"] == "lunar_new_year"
    assert client.post("/api/auth/admin-unlock", json={"password": "AdminBeta3#2026"}, headers=ah).status_code == 200
    assert client.patch(path, headers=ah, json={"holiday_theme": "default"}).status_code == 200
    assert client.get("/api/system/features").json()["holiday_theme"] == "default"


def test_beta3_feature_maintenance_toggles_and_admin_bypass(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    _reset_users_and_settings()
    client = TestClient(create_app())
    ah, wh, uh, _, client = _setup_roles(client)

    assert client.get("/api/system/features").json() == {
        "holiday_theme": "default",
        "creation_enabled": True,
        "transcription_enabled": True,
        "heritage_audio_public": True,
    }

    for hdr in (uh, wh):
        assert client.patch("/api/admin/features", json={"creation_enabled": False}, headers=hdr).status_code == 403

    toggled = client.patch(
        "/api/admin/features",
        json={"creation_enabled": False, "transcription_enabled": False, "heritage_audio_public": False},
        headers=ah,
    )
    assert toggled.status_code == 200
    assert toggled.json() == {"creation_enabled": False, "transcription_enabled": False, "heritage_audio_public": False}
    assert client.get("/api/system/features").json() == {
        "holiday_theme": "default",
        "creation_enabled": False,
        "transcription_enabled": False,
        "heritage_audio_public": False,
    }

    wav = _wav_bytes()
    for hdr in (uh, wh):
        r1 = client.post("/api/music/generate", params={"prompt": "test"}, headers=hdr)
        assert r1.status_code == 503
        assert r1.json()["detail"] == "feature under maintenance"

        r2 = client.post("/api/music/cover", params={"heritage_id": "x", "style": "y"}, headers=hdr)
        assert r2.status_code == 503

        r3 = client.post("/api/music/sing-original", params={"heritage_id": "x"}, headers=hdr)
        assert r3.status_code == 503

        r4 = client.post("/api/music/sing-new-lyrics", json={"new_lyrics": "a"}, params={"heritage_id": "x"}, headers=hdr)
        assert r4.status_code == 503

        r5 = client.post(
            "/api/music/transcribe",
            files={"file": ("t.wav", wav, "audio/wav")},
            data={"bpm": "60"},
            headers=hdr,
        )
        assert r5.status_code == 503
        assert r5.json()["detail"] == "feature under maintenance"

        r6 = client.post(
            "/api/music/evaluate",
            files={"file": ("t.wav", wav, "audio/wav")},
            data={"truth": "[]", "bpm": "60"},
            headers=hdr,
        )
        assert r6.status_code == 503

    r_adm_bypass = client.post("/api/music/generate", params={"prompt": ""}, headers=ah)
    assert r_adm_bypass.status_code == 400

    re_on = client.patch(
        "/api/admin/features",
        json={"creation_enabled": True, "transcription_enabled": True},
        headers=ah,
    )
    assert re_on.status_code == 200
    assert client.post("/api/music/generate", params={"prompt": ""}, headers=uh).status_code == 400


def test_beta3_guest_blocked_during_maintenance_when_auth_not_required(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", False, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    _reset_users_and_settings()
    client = TestClient(create_app())
    ah, _, _, _, client = _setup_roles(client)

    client.patch("/api/admin/features", json={"creation_enabled": False}, headers=ah)
    r_guest = client.post("/api/music/generate", params={"prompt": "hue"})
    assert r_guest.status_code == 503
    assert r_guest.json()["detail"] == "feature under maintenance"


def test_beta3_seed_catalog_44_ghm_v1_preview_and_safety():
    _reset_users_and_settings()
    assert len(GHM_V1_PREVIEW_CATALOG) == 44
    text_dump = Path("app/database/seed_data_ghm_v1_preview.py").read_text(encoding="utf-8")
    assert "/Users/" not in text_dump
    assert "12ip1VHH" not in text_dump
    assert "1UidP8s" not in text_dump

    db = SessionLocal()
    try:
        created, updated = sync_ghm_v1_preview_catalog(db)
        assert created == 44
        assert updated == 0
        assert all((r.youtube_url or "").startswith("https://www.youtube.com/watch?v=") for r in db.query(HeritageItem).all())

        target = db.query(HeritageItem).filter(HeritageItem.title == "Lý Mười Thương").first()
        assert target is not None
        crud.update_item_metadata(db, target.id, youtube_url="https://www.youtube.com/watch?v=dQw4w9WgXcQ")

        created2, updated2 = sync_ghm_v1_preview_catalog(db)
        assert created2 == 0
        assert updated2 == 44

        db.refresh(target)
        assert target.youtube_url == "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
    finally:
        db.close()


def test_beta3_heritage_audio_hidden_for_copyright_protection(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    _reset_users_and_settings()
    client = TestClient(create_app())
    ah, _, uh, _, client = _setup_roles(client)

    up = client.post(
        "/api/heritage/upload",
        files={"file": ("archive.wav", _wav_bytes(), "audio/wav")},
        data={
            "title": "Bản thu lưu trữ",
            "type": "Ca Huế",
            "lyrics": "Lời bài hát gốc",
            "lyrics_with_ornaments": "Hơ... Lời bài hát gốc",
        },
        headers=uh,
    )
    assert up.status_code == 200
    item_id = up.json()["id"]

    toggled = client.patch("/api/admin/features", json={"heritage_audio_public": False}, headers=ah)
    assert toggled.status_code == 200
    assert toggled.json()["heritage_audio_public"] is False

    listing = client.get("/api/heritage", headers=uh)
    assert listing.status_code == 200
    row = next(x for x in listing.json()["items"] if x["id"] == item_id)
    assert row["has_audio"] is False
    assert row["filename"] == ""
    assert row["size"] == 0
    assert row["lyrics"] == "Lời bài hát gốc"
    assert row["lyrics_with_ornaments"] == "Hơ... Lời bài hát gốc"

    detail = client.get(f"/api/heritage/{item_id}", headers=uh).json()
    assert detail["has_audio"] is False

    assert client.get(f"/api/heritage/{item_id}/audio", headers=uh).status_code == 403
    assert client.get(f"/api/heritage/{item_id}/audio-url", headers=uh).status_code == 403
    assert client.get("/api/music/play-url", params={"path": f"/api/heritage/{item_id}/audio"}, headers=uh).status_code == 403

    storage = client.get("/api/admin/storage", headers=ah).json()
    s_row = next(x for x in storage["items"] if x["id"] == item_id)
    assert s_row["has_audio"] is True
    assert s_row["original_exists"] is True
