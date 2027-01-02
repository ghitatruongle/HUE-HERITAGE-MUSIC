from fastapi.testclient import TestClient

from app.config import settings
from app.main import app


def _register(client: TestClient, username: str) -> dict:
    r = client.post("/api/auth/register", json={
        "username": username,
        "email": f"{username}@gmail.com",
        "password": "password123",
        "invite_code": "TESTINVITE",
    })
    assert r.status_code == 200
    return r.json()


def test_me_requires_token():
    client = TestClient(app)
    r = client.get("/api/auth/me")
    assert r.status_code == 401


def test_me_returns_registered_user():
    client = TestClient(app)
    data = _register(client, "token_user_1")
    r = client.get("/api/auth/me", headers={"Authorization": "Bearer " + data["token"]})
    assert r.status_code == 200
    assert r.json()["username"] == "token_user_1"
    assert r.json()["email"] == "token_user_1@gmail.com"


def test_tampered_token_rejected():
    client = TestClient(app)
    data = _register(client, "token_user_2")
    token = data["token"]
    bad = token[:-4] + ("1111" if token[-4:] != "1111" else "2222")
    r = client.get("/api/auth/me", headers={"Authorization": "Bearer " + bad})
    assert r.status_code == 401


def test_expired_token_rejected(monkeypatch):
    monkeypatch.setattr(settings, "token_ttl_hours", -1)
    client = TestClient(app)
    data = _register(client, "token_user_3")
    r = client.get("/api/auth/me", headers={"Authorization": "Bearer " + data["token"]})
    assert r.status_code == 401
    monkeypatch.undo()


def test_native_token_never_expires_and_revokable():
    import time

    client = TestClient(app)
    r = client.post(
        "/api/auth/register",
        json={
            "username": "native_user_1",
            "email": "native_user_1@gmail.com",
            "password": "password123",
            "invite_code": "TESTINVITE",
        },
        headers={"X-Hue-Client": "native-app"},
    )
    assert r.status_code == 200
    tok = r.json()["token"]
    assert int(tok.split(".")[1]) == 0

    r_login = client.post(
        "/api/auth/login",
        json={"identifier": "native_user_1", "password": "password123"},
        headers={"X-Hue-Client": "native-app"},
    )
    assert r_login.status_code == 200
    assert int(r_login.json()["token"].split(".")[1]) == 0

    r_me = client.get(
        "/api/auth/me",
        headers={"Authorization": f"Bearer {tok}", "X-Hue-Client": "native-app"},
    )
    assert r_me.status_code == 200
    assert int(r_me.json()["token"].split(".")[1]) == 0

    r_web = _register(client, "web_upgrade_user_1")
    web_tok = r_web["token"]
    web_ttl_h = (int(web_tok.split(".")[1]) - time.time()) / 3600.0
    assert 47.9 < web_ttl_h < 48.1

    r_upg = client.get(
        "/api/auth/me",
        headers={"Authorization": f"Bearer {web_tok}", "X-Hue-Client": "native-app"},
    )
    assert r_upg.status_code == 200
    assert int(r_upg.json()["token"].split(".")[1]) == 0

    r_spoof_origin = client.post(
        "/api/auth/login",
        json={"identifier": "native_user_1", "password": "password123"},
        headers={"X-Hue-Client": "native-app", "Origin": "https://example.com"},
    )
    assert r_spoof_origin.status_code == 200
    spoof_ttl_h = (int(r_spoof_origin.json()["token"].split(".")[1]) - time.time()) / 3600.0
    assert 47.9 < spoof_ttl_h < 48.1

    r_spoof_fetch = client.get(
        "/api/auth/me",
        headers={
            "Authorization": f"Bearer {tok}",
            "X-Hue-Client": "native-app",
            "Sec-Fetch-Site": "same-origin",
        },
    )
    assert r_spoof_fetch.status_code == 200
    fetch_ttl_h = (int(r_spoof_fetch.json()["token"].split(".")[1]) - time.time()) / 3600.0
    assert 47.9 < fetch_ttl_h < 48.1

    r_rev = client.post("/api/auth/revoke-all", headers={"Authorization": f"Bearer {tok}"})
    assert r_rev.status_code == 200
    r_after = client.get(
        "/api/auth/me",
        headers={"Authorization": f"Bearer {tok}", "X-Hue-Client": "native-app"},
    )
    assert r_after.status_code == 401


def test_native_change_password_keeps_non_expiring_token():
    client = TestClient(app)
    r = client.post(
        "/api/auth/register",
        json={
            "username": "native_pw_1",
            "email": "native_pw_1@gmail.com",
            "password": "password123",
            "invite_code": "TESTINVITE",
        },
        headers={"X-Hue-Client": "native-app"},
    )
    assert r.status_code == 200
    tok = r.json()["token"]
    r_pw = client.post(
        "/api/auth/change-password",
        json={"old_password": "password123", "new_password": "password456"},
        headers={"Authorization": f"Bearer {tok}", "X-Hue-Client": "native-app"},
    )
    assert r_pw.status_code == 200
    new_tok = r_pw.json()["token"]
    assert int(new_tok.split(".")[1]) == 0
    assert client.get("/api/auth/me", headers={"Authorization": f"Bearer {tok}"}).status_code == 401
    assert client.get("/api/auth/me", headers={"Authorization": f"Bearer {new_tok}"}).status_code == 200


def test_browser_spoof_headers_never_mint_native_token():
    import time

    client = TestClient(app)
    r_reg = client.post(
        "/api/auth/register",
        json={
            "username": "spoof_user_1",
            "email": "spoof_user_1@gmail.com",
            "password": "password123",
            "invite_code": "TESTINVITE",
        },
        headers={"X-Hue-Client": "native-app", "Sec-Fetch-Dest": "empty"},
    )
    assert r_reg.status_code == 200
    tok = r_reg.json()["token"]
    assert int(tok.split(".")[1]) > time.time()

    for extra in (
        {"Origin": "https://example.com"},
        {"Sec-Fetch-Site": "same-origin"},
        {"Sec-Fetch-Mode": "cors"},
        {"Sec-Fetch-Dest": "empty"},
        {"Sec-Fetch-User": "?1"},
    ):
        headers = {"X-Hue-Client": "native-app", **extra}
        r_login = client.post(
            "/api/auth/login",
            json={"identifier": "spoof_user_1", "password": "password123"},
            headers=headers,
        )
        assert r_login.status_code == 200
        assert int(r_login.json()["token"].split(".")[1]) > time.time()
        r_me = client.get("/api/auth/me", headers={**headers, "Authorization": f"Bearer {tok}"})
        assert r_me.status_code == 200
        assert int(r_me.json()["token"].split(".")[1]) > time.time()

    r_pw = client.post(
        "/api/auth/change-password",
        json={"old_password": "password123", "new_password": "password456"},
        headers={
            "Authorization": f"Bearer {tok}",
            "X-Hue-Client": "native-app",
            "Sec-Fetch-Dest": "empty",
        },
    )
    assert r_pw.status_code == 200
    assert int(r_pw.json()["token"].split(".")[1]) > time.time()


def test_negative_expires_token_rejected():
    import hashlib
    import hmac
    from fastapi import HTTPException
    from app.api import auth as auth_mod

    payload = "neguser.-10.0"
    sig = hmac.new(settings.secret_key.encode(), payload.encode(), hashlib.sha256).hexdigest()
    try:
        auth_mod.parse_token(f"{payload}.{sig}")
        raise AssertionError("negative expires must fail")
    except HTTPException as exc:
        assert exc.status_code == 401
        assert exc.detail == "token expired"


def test_native_disable_and_admin_reauth_enforced(monkeypatch):
    import time
    from app.api import auth as auth_mod
    from app.database.models import User
    from app.database.session import SessionLocal
    from _admin_bootstrap import bootstrap_test_admin

    monkeypatch.setattr(settings, "admin_unlock_window_seconds", 1)
    with SessionLocal() as db:
        db.query(User).filter(User.username == settings.admin_truong_username).delete()
        db.commit()
    bootstrap_test_admin("AdminNat#2026x", email="adm_nat@example.com")
    auth_mod._admin_unlocks.clear()
    client = TestClient(app)
    try:
        r_adm = client.post(
            "/api/auth/login",
            json={"identifier": settings.admin_truong_username, "password": "AdminNat#2026x"},
            headers={"X-Hue-Client": "native-app"},
        )
        assert r_adm.status_code == 200
        adm_tok = r_adm.json()["token"]
        assert int(adm_tok.split(".")[1]) == 0
        ah = {"Authorization": f"Bearer {adm_tok}"}

        r_usr = client.post(
            "/api/auth/register",
            json={
                "username": "native_dis_1",
                "email": "native_dis_1@gmail.com",
                "password": "password123",
                "invite_code": "TESTINVITE",
            },
            headers={"X-Hue-Client": "native-app"},
        )
        assert r_usr.status_code == 200
        uid = r_usr.json()["id"]
        utok = r_usr.json()["token"]
        assert int(utok.split(".")[1]) == 0

        r_blocked = client.patch(f"/api/auth/users/{uid}/active", json={"active": False}, headers=ah)
        assert r_blocked.status_code == 403
        assert r_blocked.json()["detail"] == "admin reauth required"

        assert client.post("/api/auth/admin-unlock", json={"password": "AdminNat#2026x"}, headers=ah).status_code == 200
        assert client.patch(f"/api/auth/users/{uid}/active", json={"active": False}, headers=ah).status_code == 200
        assert client.get("/api/auth/me", headers={"Authorization": f"Bearer {utok}"}).status_code in (401, 403)
        assert client.post(
            "/api/auth/login",
            json={"identifier": "native_dis_1", "password": "password123"},
            headers={"X-Hue-Client": "native-app"},
        ).status_code == 403

        time.sleep(1.1)
        r_expired_unlock = client.patch(f"/api/auth/users/{uid}/active", json={"active": True}, headers=ah)
        assert r_expired_unlock.status_code == 403
        assert r_expired_unlock.json()["detail"] == "admin reauth required"
    finally:
        auth_mod._admin_unlocks.clear()
        with SessionLocal() as db:
            db.query(User).filter(User.username == settings.admin_truong_username).delete()
            db.commit()
