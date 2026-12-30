import concurrent.futures
import json
import secrets
from datetime import datetime, timedelta
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, inspect, text
from sqlalchemy.orm import sessionmaker

from app.api import admin as admin_api
from app.api import auth as auth_api
from app.config import settings
from app.database import crud
from app.database import session as db_session
from app.database.models import BetaAuditLog, InviteCode, RevokedInviteCode, User
from app.database.session import SessionLocal
from app.main import create_app
from _admin_bootstrap import bootstrap_test_admin


@pytest.fixture(autouse=True)
def _clean_db():
    db = SessionLocal()
    try:
        db.query(BetaAuditLog).delete()
        db.query(RevokedInviteCode).delete()
        db.query(InviteCode).delete()
        db.query(User).delete()
        db.commit()
    finally:
        db.close()
    with auth_api._auth_failures_lock:
        auth_api._auth_failures.clear()
        auth_api._identifier_failures.clear()
        auth_api._admin_unlock_failures.clear()
        auth_api._admin_login_ip_failures.clear()
        auth_api._register_ip_failures.clear()
    auth_api._admin_unlocks.clear()
    admin_api.invalidate_stats_cache()
    yield
    db = SessionLocal()
    try:
        db.query(BetaAuditLog).delete()
        db.query(RevokedInviteCode).delete()
        db.query(InviteCode).delete()
        db.query(User).delete()
        db.commit()
    finally:
        db.close()
    auth_api._admin_unlocks.clear()
    admin_api.invalidate_stats_cache()


def _register(client, username, invite_code=None, email=None, password="UserPass#2026"):
    payload = {
        "username": username,
        "email": email or f"{username}@gmail.com",
        "password": password,
    }
    if invite_code is not None:
        payload["invite_code"] = invite_code
    return client.post("/api/auth/register", json=payload)


def _setup_roles(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    client = TestClient(create_app())
    bootstrap_test_admin("AdminPass#2026x")
    client = TestClient(create_app())
    adm_tok = client.post(
        "/api/auth/login",
        json={"identifier": settings.admin_truong_username, "password": "AdminPass#2026x"},
    ).json()["token"]
    adm_h = {"Authorization": f"Bearer {adm_tok}"}
    assert client.post("/api/auth/admin-unlock", json={"password": "AdminPass#2026x"}, headers=adm_h).status_code == 200
    r_w = client.post(
        "/api/auth/users",
        json={"username": "workerbeta1", "password": "WorkerPass#2026a", "role": "worker"},
        headers=adm_h,
    )
    assert r_w.status_code == 200, r_w.text
    w_id = r_w.json()["id"]
    w_tmp = client.post(
        "/api/auth/login",
        json={"identifier": "workerbeta1", "password": "WorkerPass#2026a"},
    ).json()["token"]
    w_tok = client.post(
        "/api/auth/change-password",
        json={"old_password": "WorkerPass#2026a", "new_password": "WorkerPass#2026b"},
        headers={"Authorization": f"Bearer {w_tmp}"},
    ).json()["token"]
    w_h = {"Authorization": f"Bearer {w_tok}"}
    return client, adm_h, w_h, w_id


def test_legacy_db_upgrade_idempotent(tmp_path, monkeypatch):
    db_file = tmp_path / "legacy.db"
    legacy_engine = create_engine(
        "sqlite:///" + db_file.as_posix(),
        connect_args={"check_same_thread": False},
    )
    with legacy_engine.begin() as conn:
        conn.execute(
            text(
                "CREATE TABLE users ("
                "id VARCHAR(36) PRIMARY KEY, "
                "username VARCHAR(128) UNIQUE, "
                "email VARCHAR(256) UNIQUE DEFAULT '', "
                "password_hash VARCHAR(256) DEFAULT '', "
                "role VARCHAR(16) DEFAULT 'user', "
                "active INTEGER DEFAULT 1, "
                "token_epoch INTEGER DEFAULT 0, "
                "must_change_password INTEGER DEFAULT 0, "
                "avatar VARCHAR(256) DEFAULT '', "
                "created_at DATETIME DEFAULT CURRENT_TIMESTAMP)"
            )
        )
        conn.execute(
            text(
                "CREATE TABLE invite_codes ("
                "id VARCHAR(36) PRIMARY KEY, "
                "code VARCHAR(128) UNIQUE, "
                "note VARCHAR(256) DEFAULT '', "
                "max_uses INTEGER DEFAULT 1, "
                "used_count INTEGER DEFAULT 0, "
                "expires_at DATETIME, "
                "used_by VARCHAR(64), "
                "used_at DATETIME, "
                "created_at DATETIME DEFAULT CURRENT_TIMESTAMP)"
            )
        )
        conn.execute(
            text(
                "INSERT INTO users (id, username, email, password_hash, role, active) "
                "VALUES ('u-old', 'oldmember', 'old@gmail.com', 'h', 'user', 1)"
            )
        )
        conn.execute(
            text(
                "INSERT INTO invite_codes (id, code, note, max_uses, used_count) "
                "VALUES ('i-old', 'OLDINV01', 'legacy', 5, 2)"
            )
        )

    legacy_session = sessionmaker(bind=legacy_engine, autoflush=False, autocommit=False)
    monkeypatch.setattr(db_session, "engine", legacy_engine)
    monkeypatch.setattr(db_session, "SessionLocal", legacy_session)

    db_session.init_db()
    with legacy_engine.begin() as conn:
        conn.execute(text("UPDATE users SET is_beta = 1 WHERE id = 'u-old'"))
    db_session.init_db()

    insp = inspect(legacy_engine)
    tables = set(insp.get_table_names())
    assert "revoked_invite_codes" in tables
    assert "beta_audit_logs" in tables
    user_cols = {c["name"] for c in insp.get_columns("users")}
    assert {"is_beta", "beta_source", "beta_invite_id", "beta_updated_at", "beta_updated_by"} <= user_cols
    inv_cols = {c["name"] for c in insp.get_columns("invite_codes")}
    assert {"revoked_at", "revoked_by"} <= inv_cols

    with legacy_engine.connect() as conn:
        u_row = conn.execute(text("SELECT role, is_beta FROM users WHERE id = 'u-old'")).first()
        assert u_row[0] == "user" and u_row[1] == 1
        i_row = conn.execute(text("SELECT used_count, revoked_at FROM invite_codes WHERE id = 'i-old'")).first()
        assert i_row[0] == 2 and i_row[1] is None
    legacy_engine.dispose()


def test_a14_3_revoke_db_file_config_and_prevent_resurrection(monkeypatch, tmp_path):
    monkeypatch.setattr(settings, "invite_codes", "CFG-STOP-01,CFG-KEEP-02", raising=False)
    fake_file = tmp_path / "INVITATION_CODES.json"
    fake_file.write_text(json.dumps({"valid_codes": ["FILE-STOP-01"]}), encoding="utf-8")

    orig_path = auth_api.Path

    def _patched_path(*args, **kwargs):
        p = orig_path(*args, **kwargs)
        if p.name == "auth.py":
            class _Redirect:
                def resolve(self_inner):
                    return tmp_path / "app" / "api" / "auth.py"
            return _Redirect()
        return p

    monkeypatch.setattr(auth_api, "Path", _patched_path)

    client, adm_h, w_h, _ = _setup_roles(monkeypatch)
    future_exp = crud._utc_now() + timedelta(days=7)
    db = SessionLocal()
    try:
        inv = crud.create_invite_code(db, "DB-MULTI-01", note="batch", max_uses=5, expires_at=future_exp)
        inv_id = inv.id
    finally:
        db.close()

    monkeypatch.setattr(crud, "_utc_now", lambda: datetime(2026, 12, 30, 17, 30, 0))
    first_u = _register(client, "beforestop1", invite_code="DB-MULTI-01")
    assert first_u.status_code == 200 and first_u.json()["is_beta"] is True

    stats_before = client.get("/api/admin/stats", params={"refresh": 1}, headers=adm_h).json()
    assert stats_before["invites"]["unused"] == 1

    auth_api._admin_unlocks.clear()
    assert client.post(f"/api/auth/invites/{inv_id}/revoke", headers=adm_h).status_code == 403
    assert client.post(f"/api/auth/invites/{inv_id}/revoke", headers=w_h).status_code == 403
    assert client.post("/api/auth/invites/revoke-code", json={"code": "CFG-STOP-01"}, headers=adm_h).status_code == 403

    assert client.post("/api/auth/admin-unlock", json={"password": "AdminPass#2026x"}, headers=adm_h).status_code == 200
    r_rev = client.post(f"/api/auth/invites/{inv_id}/revoke", headers=adm_h)
    assert r_rev.status_code == 200, r_rev.text
    rev_body = r_rev.json()
    assert rev_body["revoked"] is True and rev_body["active"] is False
    assert rev_body["used_count"] == 1
    assert rev_body["expires_at"] is not None

    stats_after = client.get("/api/admin/stats", headers=adm_h).json()
    assert stats_after["invites"]["unused"] == 0

    blocked = _register(client, "afterstop1", invite_code="DB-MULTI-01")
    assert blocked.status_code == 400 and blocked.json()["detail"] == "invitation code revoked"

    me_first = client.get("/api/auth/me", headers={"Authorization": f"Bearer {first_u.json()['token']}"})
    assert me_first.status_code == 200 and me_first.json()["is_beta"] is True

    assert client.delete(f"/api/auth/invites/{inv_id}", headers=adm_h).status_code == 200
    recreate = client.post("/api/auth/invites", json={"code": "DB-MULTI-01", "max_uses": 5}, headers=adm_h)
    assert recreate.status_code == 409

    listed = client.get("/api/auth/invites", headers=adm_h).json()
    ext_codes = {x["code"]: x for x in listed["external_items"]}
    assert {"FILE-STOP-01", "CFG-STOP-01", "CFG-KEEP-02"} <= set(ext_codes.keys())
    assert ext_codes["FILE-STOP-01"]["source"] == "file"
    assert ext_codes["CFG-STOP-01"]["source"] == "config"

    assert client.post("/api/auth/invites/revoke-code", json={"code": "CFG-STOP-01"}, headers=adm_h).status_code == 200
    assert client.post("/api/auth/invites/revoke-code", json={"code": "FILE-STOP-01"}, headers=adm_h).status_code == 200

    restarted = TestClient(create_app())
    assert _register(restarted, "cfgblocked", invite_code="CFG-STOP-01").status_code == 400
    assert _register(restarted, "fileblocked", invite_code="FILE-STOP-01").status_code == 400
    ok_cfg = _register(restarted, "cfgallowed", invite_code="CFG-KEEP-02")
    assert ok_cfg.status_code == 200 and ok_cfg.json()["is_beta"] is True


def test_a14_3_concurrent_register_and_revoke(monkeypatch):
    client, adm_h, _, _ = _setup_roles(monkeypatch)
    r_inv = client.post("/api/auth/invites", json={"code": "RACE-REV-01", "max_uses": 10}, headers=adm_h)
    inv_id = r_inv.json()["id"]

    def task(i):
        if i == 2:
            return client.post(f"/api/auth/invites/{inv_id}/revoke", headers=adm_h).status_code
        return _register(client, f"raceu{i}", invite_code="RACE-REV-01").status_code

    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as ex:
        results = list(ex.map(task, range(6)))

    assert 200 in results
    assert all(c in (200, 400, 409) for c in results)
    assert _register(client, "raceafter", invite_code="RACE-REV-01").status_code == 400


def test_a14_1_optional_invite_admin_block_and_cutoff(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    monkeypatch.setattr(settings, "beta_invite_cutoff_utc", "2026-12-30T17:00:00Z", raising=False)
    client = TestClient(create_app())

    for bad_name in (
        settings.admin_truong_username,
        settings.admin_truong_username.upper(),
        "ghita.truong_le",
        "ghita-truong-le",
    ):
        r_blk = _register(client, bad_name)
        assert r_blk.status_code == 400, f"{bad_name} -> {r_blk.status_code}"

    r_missing = _register(client, "freeuser1", invite_code=None)
    assert r_missing.status_code == 200 and r_missing.json()["is_beta"] is False
    r_empty = _register(client, "freeuser2", invite_code="")
    assert r_empty.status_code == 200 and r_empty.json()["is_beta"] is False
    r_ws = _register(client, "freeuser3", invite_code="   ")
    assert r_ws.status_code == 200 and r_ws.json()["is_beta"] is False

    db = SessionLocal()
    try:
        inv_pre = crud.create_invite_code(db, "CUT-MULTI-99", max_uses=5)
        inv_exp = crud.create_invite_code(db, "EXP-01", max_uses=5, expires_at=datetime(2026, 12, 30, 16, 0, 0))
        inv_exh = crud.create_invite_code(db, "EXH-01", max_uses=1)
        inv_exh.used_count = 1
        inv_exh.used_by = "earlier"
        db.commit()
    finally:
        db.close()

    monkeypatch.setattr(crud, "_utc_now", lambda: datetime(2026, 12, 30, 16, 59, 59))
    r_before = _register(client, "beforecut", invite_code="CUT-MULTI-99")
    assert r_before.status_code == 200 and r_before.json()["is_beta"] is False

    monkeypatch.setattr(crud, "_utc_now", lambda: datetime(2026, 12, 30, 17, 0, 0))
    r_exact = _register(client, "exactcut", invite_code="CUT-MULTI-99")
    assert r_exact.status_code == 200 and r_exact.json()["is_beta"] is True

    monkeypatch.setattr(crud, "_utc_now", lambda: datetime(2026, 12, 30, 17, 0, 1))
    r_after = _register(client, "aftercut", invite_code="CUT-MULTI-99")
    assert r_after.status_code == 200 and r_after.json()["is_beta"] is True

    dup = _register(client, "dupfail", email="aftercut@gmail.com", invite_code="CUT-MULTI-99")
    assert dup.status_code == 409

    db = SessionLocal()
    try:
        row = crud.get_invite_code(db, "CUT-MULTI-99")
        assert row.used_count == 3
        logs = db.query(BetaAuditLog).all()
        assert len(logs) == 2
        assert all("CUT-MULTI-99" not in json.dumps(
            {"src": l.source, "iid": l.invite_id, "actor": l.actor_username}
        ) for l in logs)
    finally:
        db.close()

    assert _register(client, "badinvu", invite_code="NO-SUCH-CODE").json()["detail"] == "invalid invitation code"
    assert _register(client, "expinvu", invite_code="EXP-01").json()["detail"] == "invitation code expired"
    assert _register(client, "exhinvu", invite_code="EXH-01").json()["detail"] == "invitation code exhausted"


def test_a14_1_last_use_race_grants_exact_beta_count(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    monkeypatch.setattr(settings, "beta_invite_cutoff_utc", "2026-12-30T17:00:00Z", raising=False)
    monkeypatch.setattr(crud, "_utc_now", lambda: datetime(2026, 12, 30, 18, 0, 0))
    client = TestClient(create_app())
    db = SessionLocal()
    try:
        crud.create_invite_code(db, "LAST2-CODE", max_uses=2)
    finally:
        db.close()

    def attempt(i):
        r = _register(client, f"lastu{i}", invite_code="LAST2-CODE")
        return r.status_code, (r.json().get("is_beta") if r.status_code == 200 else None)

    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as ex:
        outs = list(ex.map(attempt, range(6)))

    ok = [x for x in outs if x[0] == 200]
    assert len(ok) == 2
    assert all(x[1] is True for x in ok)
    assert all(x[0] in (200, 400, 409) for x in outs)


def test_a14_2_beta_management_permissions_and_live_effect(monkeypatch):
    client, adm_h, w_h, w_id = _setup_roles(monkeypatch)
    u_reg = _register(client, "betatarget1")
    assert u_reg.status_code == 200
    u_id = u_reg.json()["id"]
    u_h = {"Authorization": f"Bearer {u_reg.json()['token']}"}

    r_other = _register(client, "nonbeta2")
    assert r_other.status_code == 200

    assert client.patch(f"/api/auth/users/{u_id}/beta", json={"is_beta": True}, headers=u_h).status_code == 403
    assert client.patch(f"/api/auth/users/{w_id}/beta", json={"is_beta": True}, headers=w_h).status_code == 400

    adm_id = client.get("/api/auth/me", headers=adm_h).json()["id"]
    assert client.patch(f"/api/auth/users/{adm_id}/beta", json={"is_beta": True}, headers=w_h).status_code == 400

    assert client.patch(f"/api/auth/users/{u_id}/role", json={"role": "worker"}, headers=w_h).status_code == 403
    assert client.patch(f"/api/auth/users/{u_id}/active", json={"active": False}, headers=w_h).status_code == 403
    assert client.post(f"/api/auth/users/{u_id}/reset-password", headers=w_h).status_code == 403
    assert client.delete(f"/api/auth/users/{u_id}", headers=w_h).status_code == 403

    w_list = client.get("/api/auth/users", params={"q": "betatarget"}, headers=w_h).json()
    assert w_list["total"] == 1
    assert w_list["items"][0]["email"] == ""
    assert "must_change_password" not in w_list["items"][0]

    grant = client.patch(f"/api/auth/users/{u_id}/beta", json={"is_beta": True}, headers=w_h)
    assert grant.status_code == 200 and grant.json()["is_beta"] is True
    assert client.get("/api/auth/me", headers=u_h).json()["is_beta"] is True

    grant_again = client.patch(f"/api/auth/users/{u_id}/beta", json={"is_beta": True}, headers=w_h)
    assert grant_again.status_code == 200 and grant_again.json()["is_beta"] is True

    beta_only = client.get("/api/auth/users", params={"beta": "beta"}, headers=adm_h).json()
    assert [x["username"] for x in beta_only["items"]] == ["betatarget1"]
    non_beta = client.get("/api/auth/users", params={"beta": "non_beta"}, headers=adm_h).json()
    assert "betatarget1" not in [x["username"] for x in non_beta["items"]]

    auth_api._admin_unlocks.clear()
    assert client.patch(f"/api/auth/users/{u_id}/beta", json={"is_beta": False}, headers=adm_h).status_code == 403
    assert client.post("/api/auth/admin-unlock", json={"password": "AdminPass#2026x"}, headers=adm_h).status_code == 200
    revoke = client.patch(f"/api/auth/users/{u_id}/beta", json={"is_beta": False}, headers=adm_h)
    assert revoke.status_code == 200 and revoke.json()["is_beta"] is False
    assert client.get("/api/auth/me", headers=u_h).json()["is_beta"] is False

    relogin = client.post("/api/auth/login", json={"identifier": "betatarget1", "password": "UserPass#2026"})
    assert relogin.status_code == 200 and relogin.json()["is_beta"] is False

    audit = client.get("/api/auth/beta-audit", params={"user_id": u_id}, headers=adm_h).json()
    assert audit["total"] == 2

    db = SessionLocal()
    try:
        w = crud.get_user_by_id(db, w_id)
        w.must_change_password = 1
        db.commit()
    finally:
        db.close()
    assert client.patch(f"/api/auth/users/{u_id}/beta", json={"is_beta": True}, headers=w_h).status_code == 403

    db = SessionLocal()
    try:
        w = crud.get_user_by_id(db, w_id)
        w.must_change_password = 0
        w.active = 0
        db.commit()
    finally:
        db.close()
    assert client.patch(f"/api/auth/users/{u_id}/beta", json={"is_beta": True}, headers=w_h).status_code == 403
