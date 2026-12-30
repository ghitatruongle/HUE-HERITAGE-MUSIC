import sqlite3
from unittest.mock import patch

from fastapi.testclient import TestClient

from app.api import auth as auth_api
from app.config import settings
from app.database import crud
from app.database.session import SessionLocal, engine, init_db
from app.main import app
from app.services import email_validator, feature_flags


def test_email_validator_rejects_bad_syntax():
    bad = [
        "",
        "plainaddress",
        "a..b@gmail.com",
        ".lead@gmail.com",
        "trail.@gmail.com",
        "user@-bad.com",
        "user@bad-.com",
        "user@127.0.0.1",
        "user@[127.0.0.1]",
        "user name@gmail.com",
        "user@domain",
        "user@domain.c",
    ]
    for candidate in bad:
        try:
            email_validator.validate_real_email(candidate, strict=True, verify_dns=False)
            assert False, f"expected failure for {candidate}"
        except email_validator.EmailValidationError as exc:
            assert exc.detail == "invalid email address"


def test_email_validator_rejects_reserved_typo_and_disposable():
    for addr in ("u@example.com", "u@test.com", "u@sub.example.org", "u@host.local", "u@box.invalid"):
        try:
            email_validator.validate_real_email(addr, strict=True, verify_dns=False)
            assert False, f"expected reserved rejection for {addr}"
        except email_validator.EmailValidationError as exc:
            assert exc.detail == "reserved email domain is not allowed"

    for addr in ("u@gmial.com", "u@gmal.com", "u@hotmial.com", "u@outlok.com", "u@iclod.com"):
        try:
            email_validator.validate_real_email(addr, strict=True, verify_dns=False)
            assert False, f"expected typo rejection for {addr}"
        except email_validator.EmailValidationError as exc:
            assert exc.detail == "email domain looks mistyped"

    for addr in (
        "u@mailinator.com",
        "u@yopmail.com",
        "u@sub.yopmail.com",
        "u@10minutemail.com",
        "u@tempmail.com",
        "u@guerrillamail.com",
        "u@sharklasers.com",
    ):
        try:
            email_validator.validate_real_email(addr, strict=True, verify_dns=False)
            assert False, f"expected disposable rejection for {addr}"
        except email_validator.EmailValidationError as exc:
            assert exc.detail == "disposable email domain is not allowed"


def test_email_validator_dns_mx_and_cache():
    email_validator.clear_dns_cache()
    calls = []

    def fake_query(domain: str, timeout: float) -> str:
        calls.append(domain)
        if domain == "realmail.org":
            return "ok"
        if domain == "nomxdomain.org":
            return "no_mx"
        return "dns_error"

    with patch.object(email_validator, "_query_mx_records", side_effect=fake_query):
        assert email_validator.validate_real_email("  Alice@RealMail.ORG ", strict=True, verify_dns=True) == "alice@realmail.org"
        assert email_validator.validate_real_email("bob@realmail.org", strict=True, verify_dns=True) == "bob@realmail.org"
        assert calls == ["realmail.org"]

        try:
            email_validator.validate_real_email("u@nomxdomain.org", strict=True, verify_dns=True)
            assert False
        except email_validator.EmailValidationError as exc:
            assert exc.detail == "email domain cannot receive mail"

        try:
            email_validator.validate_real_email("u@timeoutdomain.org", strict=True, verify_dns=True)
            assert False
        except email_validator.EmailValidationError as exc:
            assert exc.detail == "email domain verification failed"


def test_register_endpoint_enforces_real_email(monkeypatch):
    email_validator.clear_dns_cache()
    monkeypatch.setattr(settings, "email_verify_strict", True, raising=False)
    monkeypatch.setattr(settings, "email_verify_dns", True, raising=False)

    def fake_query(domain: str, timeout: float) -> str:
        return "ok" if domain == "validhue.org" else "no_mx"

    client = TestClient(app)
    with patch.object(email_validator, "_query_mx_records", side_effect=fake_query):
        r_disp = client.post(
            "/api/auth/register",
            json={
                "username": "v007_disp_user",
                "email": "v007_disp@yopmail.com",
                "password": "HuePassword2026",
                "invite_code": "TESTINVITE",
            },
        )
        assert r_disp.status_code == 400
        assert r_disp.json()["detail"] == "disposable email domain is not allowed"

        r_nomx = client.post(
            "/api/auth/register",
            json={
                "username": "v007_nomx_user",
                "email": "v007_nomx@fakeunregistered999.org",
                "password": "HuePassword2026",
                "invite_code": "TESTINVITE",
            },
        )
        assert r_nomx.status_code == 400
        assert r_nomx.json()["detail"] == "email domain cannot receive mail"

        r_ok = client.post(
            "/api/auth/register",
            json={
                "username": "v007_real_user",
                "email": "V007.Real@ValidHue.ORG",
                "password": "HuePassword2026",
                "invite_code": "TESTINVITE",
            },
        )
        assert r_ok.status_code == 200
        body = r_ok.json()
        assert body["email"] == "v007.real@validhue.org"
        assert body["token"]


def test_auth_failure_lookup_does_not_leak_empty_entries():
    probe_key = "probe:nonexistent-v007-key"
    auth_api._auth_failures.pop(probe_key, None)
    assert auth_api._attempts_exceeded(probe_key) is False
    assert probe_key not in auth_api._auth_failures

    id_key = "nonexistent-v007-ident"
    auth_api._identifier_failures.pop(id_key, None)
    assert auth_api._identifier_exceeded(id_key) is False
    assert id_key not in auth_api._identifier_failures

    ip_key = "regfail:198.51.100.77"
    auth_api._register_ip_failures.pop(ip_key, None)
    assert auth_api._ip_failures_exceeded(auth_api._register_ip_failures, ip_key, 10) is False
    assert ip_key not in auth_api._register_ip_failures


def test_feature_flags_cache_and_invalidation(monkeypatch):
    monkeypatch.setattr(settings, "feature_flags_cache_ttl", 60.0, raising=False)
    feature_flags.invalidate_cache()
    with SessionLocal() as db:
        first = feature_flags.get_features(db)
        assert "creation_enabled" in first

        with patch.object(crud, "get_system_settings", side_effect=AssertionError("should use cache")):
            second = feature_flags.get_features(db)
            assert second == first

        updated = feature_flags.set_features(db, {"creation_enabled": False})
        assert updated["creation_enabled"] is False
        assert feature_flags.is_feature_enabled(db, "creation_enabled") is False

        feature_flags.set_features(db, {"creation_enabled": True})
        assert feature_flags.is_feature_enabled(db, "creation_enabled") is True


def test_sqlite_performance_indexes_and_v007_health():
    init_db()
    with engine.connect() as conn:
        rows = conn.exec_driver_sql("SELECT name FROM sqlite_master WHERE type='index'").fetchall()
        idx_names = {r[0] for r in rows}
    for expected in (
        "ix_audio_files_item_kind",
        "ix_tasks_user_created",
        "ix_tasks_status_finished",
        "ix_heritage_visibility_created",
        "ix_heritage_owner",
        "ix_crash_reports_created",
        "ix_artifact_owners_user_kind",
        "ix_users_role_active",
    ):
        assert expected in idx_names

    client = TestClient(app)
    r = client.get("/health")
    assert r.status_code == 200
    assert r.json()["version"] == "0.0.10-alpha"
    assert r.json()["stage"] == "0.0.10-alpha"
