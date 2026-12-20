import io
import json
import secrets
import time
import urllib.parse
import wave

import numpy as np
from fastapi.testclient import TestClient

from app import audio_access, client_ip
from app.api import auth as auth_api
from app.config import settings
from app.database import crud
from app.database.models import User
from app.database.session import SessionLocal
from app.main import create_app
from app.services import generator_service, maintenance
from app.storage import manager


def _register(client, username, email=None):
    em = email or f"{username}@example.com"
    r = client.post(
        "/api/auth/register",
        json={
            "username": username,
            "email": em,
            "password": "StrongPassword!123",
            "invite_code": "TESTINVITE",
        },
    )
    assert r.status_code == 200, r.text
    body = r.json()
    return {"id": body["id"], "token": body["token"]}


def _wav_bytes(sr=16000, seconds=1.0):
    t = np.linspace(0, seconds, int(sr * seconds), endpoint=False)
    pcm = (0.2 * np.sin(2 * np.pi * 220.0 * t) * 32767.0).astype("<i2")
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())
    return buf.getvalue()


def test_client_ip_spoofing_vs_trusted_proxy(monkeypatch):
    monkeypatch.setattr(settings, "trusted_proxy_ips", "", raising=False)
    assert client_ip.extract_client_ip("203.0.113.5", lambda _: "198.51.100.9") == "203.0.113.5"

    monkeypatch.setattr(settings, "trusted_proxy_ips", "127.0.0.1,10.0.0.0/8", raising=False)
    monkeypatch.setattr(settings, "client_ip_header", "CF-Connecting-IP", raising=False)
    assert client_ip.extract_client_ip("203.0.113.5", lambda _: "198.51.100.9") == "203.0.113.5"
    assert client_ip.extract_client_ip(
        "127.0.0.1",
        lambda name: "198.51.100.9" if name == "CF-Connecting-IP" else "",
    ) == "198.51.100.9"
    assert client_ip.extract_client_ip(
        "10.1.2.3",
        lambda name: "198.51.100.42, 10.0.0.1" if name == "X-Forwarded-For" else "",
    ) == "198.51.100.42"


def test_admin_login_ip_cap_before_pbkdf2(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    monkeypatch.setattr(settings, "admin_login_fail_ip_limit", 2, raising=False)
    auth_api._admin_login_ip_failures.clear()
    db = SessionLocal()
    created_admin_id = None
    try:
        existing = db.query(User).filter(User.username == "ghitatruongle").first()
        if existing is None:
            adm = crud.create_user(
                db,
                username="ghitatruongle",
                email="adm_ipcap@example.com",
                password_hash=auth_api.hash_password("RightPass#2026"),
                role="admin",
            )
            created_admin_id = adm.id
        elif existing.role != "admin":
            existing.role = "admin"
            db.commit()
    finally:
        db.close()
    hash_calls = {"n": 0}
    orig_verify = auth_api.verify_password

    def counted_verify(pw, hashed):
        hash_calls["n"] += 1
        return orig_verify(pw, hashed)

    monkeypatch.setattr(auth_api, "verify_password", counted_verify)
    client = TestClient(create_app())
    try:
        r1 = client.post("/api/auth/login", json={"username": "ghitatruongle", "password": "wrong"})
        r2 = client.post("/api/auth/login", json={"username": "ghitatruongle", "password": "wrong"})
        assert r1.status_code == 401
        assert r2.status_code == 429
        before = hash_calls["n"]
        r3 = client.post("/api/auth/login", json={"username": "ghitatruongle", "password": "wrong"})
        assert r3.status_code == 429
        assert hash_calls["n"] == before
    finally:
        auth_api._admin_login_ip_failures.clear()
        if created_admin_id:
            db2 = SessionLocal()
            u = db2.get(User, created_admin_id)
            if u is not None:
                db2.delete(u)
                db2.commit()
            db2.close()


def test_signed_audio_url_includes_gen_scope(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    path = "/api/music/generated/task123.mp3"
    url = generator_service._signed_audio_url(path, user_id="user-abc")
    assert "e=" in url and "s=" in url
    qs = urllib.parse.parse_qs(urllib.parse.urlparse(url).query)
    e = qs["e"][0]
    s = qs["s"][0]
    assert audio_access.verify_path(path, e, s, scope="gen:user-abc") is True
    assert audio_access.verify_path(path, e, s, scope="gen:other") is False


def test_maintenance_protects_saved_generated_and_separates_practice_midi(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, "storage_dir", tmp_path, raising=False)
    monkeypatch.setattr(settings, "generated_retention_days", 1, raising=False)
    gen_dir = manager.generated_dir()
    midi_dir = manager.midi_dir()
    old_ts = time.time() - 15 * 86400

    db = SessionLocal()
    saved_id = None
    unsaved_id = None
    try:
        saved_row = crud.create_task(db, "generate", {"prompt": "keep"})
        saved_id = saved_row.id
        crud.set_task_saved(db, saved_id, True, title="Saved Piece")
        unsaved_row = crud.create_task(db, "generate", {"prompt": "drop"})
        unsaved_id = unsaved_row.id

        saved_file = gen_dir / f"{saved_id}.mp3"
        unsaved_file = gen_dir / f"{unsaved_id}.mp3"
        saved_file.write_bytes(b"ID3saved")
        unsaved_file.write_bytes(b"ID3unsaved")

        practice_mid = midi_dir / "practice_old.mid"
        heritage_mid = midi_dir / "heritage_old.mid"
        practice_mid.write_bytes(b"MThd\x00\x00\x00\x06")
        heritage_mid.write_bytes(b"MThd\x00\x00\x00\x06")

        import os
        for p in (saved_file, unsaved_file, practice_mid, heritage_mid):
            os.utime(p, (old_ts, old_ts))

        maintenance.run_storage_cleanup(db)
        assert saved_file.exists()
        assert not unsaved_file.exists()
        assert not practice_mid.exists()
        assert heritage_mid.exists()
    finally:
        for tid in (saved_id, unsaved_id):
            if tid:
                crud.delete_task_row(db, tid)
        db.close()


def test_saved_creations_crud_and_ownership(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, "storage_dir", tmp_path, raising=False)
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    client = TestClient(create_app())
    u1 = _register(client, f"cr_owner_{int(time.time() * 1000)}")
    u2 = _register(client, f"cr_other_{int(time.time() * 1000)}")
    hdr1 = {"Authorization": f"Bearer {u1['token']}"}
    hdr2 = {"Authorization": f"Bearer {u2['token']}"}

    db = SessionLocal()
    row = crud.create_task(db, "generate", {"prompt": "hue song"}, user_id=u1["id"])
    tid = row.id
    crud.update_task(db, tid, status="done", result={"audio_url": f"/api/music/generated/{tid}.wav"}, finished=True)
    db.close()
    audio_file = manager.generated_dir() / f"{tid}.wav"
    audio_file.write_bytes(_wav_bytes())

    r_list = client.get("/api/music/creations", headers=hdr1)
    assert r_list.status_code == 200
    assert any(x["id"] == tid and x["saved"] is False for x in r_list.json())

    assert client.post(f"/api/music/creations/{tid}/save", headers=hdr2).status_code == 404
    r_save = client.post(f"/api/music/creations/{tid}/save", json={"title": "My Hue Track"}, headers=hdr1)
    assert r_save.status_code == 200
    assert r_save.json()["saved"] is True
    assert r_save.json()["saved_title"] == "My Hue Track"

    r_saved_only = client.get("/api/music/creations?saved_only=true", headers=hdr1)
    assert r_saved_only.status_code == 200
    assert any(x["id"] == tid for x in r_saved_only.json())

    r_unsave = client.delete(f"/api/music/creations/{tid}/save", headers=hdr1)
    assert r_unsave.status_code == 200
    assert r_unsave.json()["saved"] is False

    assert client.delete(f"/api/music/creations/{tid}", headers=hdr2).status_code == 404
    r_del = client.delete(f"/api/music/creations/{tid}", headers=hdr1)
    assert r_del.status_code == 200
    assert r_del.json()["deleted"] is True
    assert not audio_file.exists()


def test_task_endpoint_rejects_unknown_kind_and_enforces_owner(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    client = TestClient(create_app())
    u1 = _register(client, f"tk_owner_{int(time.time() * 1000)}")
    u2 = _register(client, f"tk_other_{int(time.time() * 1000)}")
    hdr1 = {"Authorization": f"Bearer {u1['token']}"}
    hdr2 = {"Authorization": f"Bearer {u2['token']}"}

    db = SessionLocal()
    t = crud.create_task(db, "generate", {"prompt": "x"}, user_id=u1["id"])
    tid = t.id
    db.close()
    try:
        assert client.get(f"/api/task/{tid}", headers=hdr2).status_code == 404
        assert client.get(f"/api/task/{tid}", headers=hdr1).status_code == 200
        bad = client.post(
            "/api/task?kind=not_allowed_kind",
            json={},
            headers=hdr1,
        )
        assert bad.status_code == 400
    finally:
        db2 = SessionLocal()
        crud.delete_task_row(db2, tid)
        db2.close()
