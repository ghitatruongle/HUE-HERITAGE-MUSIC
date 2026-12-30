import io
import secrets
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from PIL import Image

from app import security_log
from app.config import settings
from app.database import crud
from app.database.models import AboutEntry, SystemSetting, User
from app.database.session import SessionLocal
from app.main import create_app


@pytest.fixture(autouse=True)
def _reset_about_and_users():
    db = SessionLocal()
    try:
        db.query(AboutEntry).delete()
        db.query(SystemSetting).filter(SystemSetting.key == "about_entries_seeded").delete()
        db.query(User).delete()
        db.commit()
    finally:
        db.close()
    yield
    db = SessionLocal()
    try:
        db.query(AboutEntry).delete()
        db.query(SystemSetting).filter(SystemSetting.key == "about_entries_seeded").delete()
        db.query(User).delete()
        db.commit()
    finally:
        db.close()


def _register(client, username, password="UserPass#2026"):
    r = client.post(
        "/api/auth/register",
        json={
            "username": username,
            "email": f"{username}@gmail.com",
            "password": password,
            "invite_code": "TESTINVITE",
        },
    )
    assert r.status_code == 200, r.text
    return r.json()


def _login(client, identifier, password="UserPass#2026"):
    r = client.post("/api/auth/login", json={"identifier": identifier, "password": password})
    assert r.status_code == 200, r.text
    return r.json()


def _setup_roles(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    client = TestClient(create_app())
    from _admin_bootstrap import bootstrap_test_admin
    bootstrap_test_admin("AdminPass#2026x")
    user_info = _register(client, "member01", "MemberPass#2026x")
    ghost_info = _register(client, "ghost01", "GhostPass#2026x")
    client = TestClient(create_app())

    admin_tok = _login(client, settings.admin_truong_username, "AdminPass#2026x")["token"]
    assert client.post(
        "/api/auth/admin-unlock",
        json={"password": "AdminPass#2026x"},
        headers={"Authorization": f"Bearer {admin_tok}"},
    ).status_code == 200

    assert client.post(
        "/api/auth/users",
        json={"username": "worker01", "password": "WorkerPass#2026x", "role": "worker"},
        headers={"Authorization": f"Bearer {admin_tok}"},
    ).status_code == 200
    fresh_worker_tok = _login(client, "worker01", "WorkerPass#2026x")["token"]
    assert client.post(
        "/api/about",
        json={"topic": "artisans", "title_vi": "Blocked"},
        headers={"Authorization": f"Bearer {fresh_worker_tok}"},
    ).status_code == 403
    chg = client.post(
        "/api/auth/change-password",
        json={"old_password": "WorkerPass#2026x", "new_password": "WorkerPass#2026y"},
        headers={"Authorization": f"Bearer {fresh_worker_tok}"},
    )
    assert chg.status_code == 200, chg.text
    worker_tok = chg.json()["token"]

    db = SessionLocal()
    try:
        ghost_row = crud.get_user_by_id(db, ghost_info["id"])
        ghost_row.role = "admin"
        db.commit()
    finally:
        db.close()

    return client, admin_tok, worker_tok, fresh_worker_tok, user_info["token"], ghost_info["token"]


def _make_image_bytes(fmt="PNG", size=(64, 64), color=(120, 40, 80)):
    buf = io.BytesIO()
    Image.new("RGB", size, color).save(buf, format=fmt)
    return buf.getvalue()


def test_auto_seed_and_no_resurrect_after_delete(monkeypatch):
    client, admin_tok, worker_tok, _fresh_tok, _user_tok, _ghost_tok = _setup_roles(monkeypatch)
    health = client.get("/health")
    assert health.status_code == 200
    assert health.json().get("about_editable") is True

    r = client.get("/api/about")
    assert r.status_code == 200
    assert "no-cache" in r.headers.get("cache-control", "")
    data = r.json()
    assert len(data["traditions"]) == 6
    assert len(data["instruments"]) == 6
    assert len(data["artisans"]) == 3
    assert data["max_image_bytes"] == 1024 * 1024

    del_res = client.delete("/api/about/thanh-huong", headers={"Authorization": f"Bearer {worker_tok}"})
    assert del_res.status_code == 200, del_res.text

    client2 = TestClient(create_app())
    r2 = client2.get("/api/about")
    assert len(r2.json()["artisans"]) == 2

    worker_history = client2.get("/api/about/history", headers={"Authorization": f"Bearer {worker_tok}"})
    assert worker_history.status_code == 403

    created = client2.post(
        "/api/about",
        json={"topic": "artisans", "title_vi": "Nghệ nhân Mới", "motif": "moon"},
        headers={"Authorization": f"Bearer {worker_tok}"},
    )
    assert created.status_code == 200, created.text

    admin_history = client2.get("/api/about/history", headers={"Authorization": f"Bearer {admin_tok}"})
    assert admin_history.status_code == 200, admin_history.text
    assert "no-store" in admin_history.headers["cache-control"]
    row = admin_history.json()[0]
    assert row["action"] == "about_entry_created"
    assert row["actor"] == "worker01" and row["title"] == "Nghệ nhân Mới"
    assert set(row) == {"time", "action", "actor", "role", "topic", "title"}
    assert all(r["action"].startswith("about_") for r in admin_history.json())
    assert client2.get("/api/about/history").status_code == 401
    assert all(not item["updated_by_username"] for item in client2.get("/api/about").json()["artisans"])


def test_about_permissions_matrix(monkeypatch):
    client, admin_tok, worker_tok, fresh_worker_tok, user_tok, ghost_tok = _setup_roles(monkeypatch)
    for bad_tok in (user_tok, ghost_tok):
        h = {"Authorization": f"Bearer {bad_tok}"}
        assert client.post("/api/about", json={"topic": "artisans", "title_vi": "X"}, headers=h).status_code == 403
        assert client.patch("/api/about/court", json={"title_vi": "Y"}, headers=h).status_code == 403
        assert client.post("/api/about/reorder", json={"topic": "artisans", "ids": []}, headers=h).status_code == 403
        assert client.delete("/api/about/court", headers=h).status_code == 403
        assert client.post(
            "/api/about/court/image",
            files={"file": ("a.png", _make_image_bytes("PNG"), "image/png")},
            headers=h,
        ).status_code == 403
        assert client.delete("/api/about/court/image", headers=h).status_code == 403
        assert client.get("/api/about/history", headers=h).status_code == 403

    assert client.post("/api/about", json={"topic": "artisans", "title_vi": "Anon"}).status_code == 401

    assert client.get("/api/about").status_code == 200
    assert client.get("/api/about?topic=instruments").status_code == 200
    assert client.get("/api/about?topic=unknown").status_code == 400

    wh = {"Authorization": f"Bearer {worker_tok}"}
    created = client.post(
        "/api/about",
        json={
            "topic": "instruments",
            "title_vi": "Kèn bóp",
            "title_en": "Kèn bóp oboe",
            "subtitle_vi": "Nhạc cụ hơi trong Nhã nhạc",
            "highlights_vi": ["Đại nhạc", "Âm sắc vang"],
            "match_terms": ["kèn bóp", "ken bop"],
            "motif": "flute",
            "accent_index": 2,
            "source_url": "https://example.org/ken-bop",
            "source_label_vi": "Tư liệu",
        },
        headers=wh,
    )
    assert created.status_code == 200, created.text
    eid = created.json()["id"]
    assert created.json()["updated_by_username"] == "worker01"

    ah = {"Authorization": f"Bearer {admin_tok}"}
    patched = client.patch(
        f"/api/about/{eid}",
        json={"title_vi": "Kèn bóp Huế", "tag_en": "Court oboe", "expected_version": created.json()["version"]},
        headers=ah,
    )
    assert patched.status_code == 200, patched.text
    assert patched.json()["title_vi"] == "Kèn bóp Huế"
    assert patched.json()["tag_en"] == "Court oboe"
    assert patched.json()["updated_by_username"] == settings.admin_truong_username

    reordered = client.post(
        "/api/about/reorder",
        json={"topic": "instruments", "ids": [eid, "moon"]},
        headers=wh,
    )
    assert reordered.status_code == 200
    assert reordered.json()["instruments"][0]["id"] == eid
    assert reordered.json()["instruments"][0]["index_label"] == "01"
    assert reordered.json()["instruments"][1]["id"] == "moon"


def test_about_image_upload_limit_replace_and_cleanup(monkeypatch):
    client, admin_tok, worker_tok, _fresh_tok, _user_tok, _ghost_tok = _setup_roles(monkeypatch)
    wh = {"Authorization": f"Bearer {worker_tok}"}
    ah = {"Authorization": f"Bearer {admin_tok}"}
    img_dir = Path(settings.storage_dir) / "about_images"

    oversized = b"\x89PNG\r\n\x1a\n" + (b"0" * (1024 * 1024 + 5))
    r_big = client.post(
        "/api/about/minh-man/image",
        files={"file": ("big.png", oversized, "image/png")},
        headers=wh,
    )
    assert r_big.status_code == 413
    assert r_big.json()["detail"] == "image too large (max 1MB)"

    r_fake = client.post(
        "/api/about/minh-man/image",
        files={"file": ("fake.png", b"not-an-image", "image/png")},
        headers=wh,
    )
    assert r_fake.status_code == 400

    png_bytes = _make_image_bytes("PNG", (120, 80), (10, 80, 120))
    r1 = client.post(
        "/api/about/minh-man/image",
        files={"file": ("p1.png", png_bytes, "image/png")},
        headers=wh,
    )
    assert r1.status_code == 200, r1.text
    assert r1.json()["has_image"] is True
    url1 = r1.json()["image_url"]
    assert url1.startswith("/api/about/minh-man/image?v=")
    files_after_1 = list(img_dir.glob("*"))
    assert len(files_after_1) == 1

    get1 = client.get(url1)
    assert get1.status_code == 200
    assert get1.headers["content-type"].startswith("image/png")

    webp_bytes = _make_image_bytes("WEBP", (100, 100), (180, 90, 20))
    r2 = client.post(
        "/api/about/minh-man/image",
        files={"file": ("p2.webp", webp_bytes, "image/webp")},
        headers=ah,
    )
    assert r2.status_code == 200, r2.text
    assert r2.json()["image_rev"] > r1.json()["image_rev"]
    files_after_2 = list(img_dir.glob("*"))
    assert len(files_after_2) == 1
    assert files_after_2[0].name != files_after_1[0].name
    get2 = client.get(r2.json()["image_url"])
    assert get2.status_code == 200
    assert get2.headers["content-type"].startswith("image/webp")

    r_del_img = client.delete("/api/about/minh-man/image", headers=wh)
    assert r_del_img.status_code == 200
    assert r_del_img.json()["has_image"] is False
    assert list(img_dir.glob("*")) == []
    assert client.get("/api/about/minh-man/image").status_code == 404

    jpg_bytes = _make_image_bytes("JPEG", (90, 90), (200, 100, 50))
    assert client.post(
        "/api/about/lu-huu-thi/image",
        files={"file": ("p3.jpg", jpg_bytes, "image/jpeg")},
        headers=wh,
    ).status_code == 200
    assert len(list(img_dir.glob("*"))) == 1
    assert client.delete("/api/about/lu-huu-thi", headers=wh).status_code == 200
    assert list(img_dir.glob("*")) == []


def test_about_validation_xss_and_audit_log(monkeypatch):
    client, _admin_tok, worker_tok, _fresh_tok, _user_tok, _ghost_tok = _setup_roles(monkeypatch)
    wh = {"Authorization": f"Bearer {worker_tok}"}

    assert client.post("/api/about", json={"topic": "bad", "title_vi": "A"}, headers=wh).status_code == 400
    assert client.post("/api/about", json={"topic": "artisans", "title_vi": "   "}, headers=wh).status_code == 400
    assert client.post(
        "/api/about",
        json={"topic": "artisans", "title_vi": "A", "motif": "spaceship"},
        headers=wh,
    ).status_code == 400
    for bad_url in ("javascript:alert(1)", "data:text/html,hi", "file:///etc/passwd"):
        assert client.post(
            "/api/about",
            json={"topic": "artisans", "title_vi": "A", "source_url": bad_url},
            headers=wh,
        ).status_code == 400

    payload = "<script>alert('about')</script>"
    r = client.post(
        "/api/about",
        json={"topic": "artisans", "title_vi": payload, "summary_vi": payload},
        headers=wh,
    )
    assert r.status_code == 200
    assert r.headers["content-type"].startswith("application/json")
    assert "content-security-policy" in {k.lower() for k in r.headers.keys()}
    assert "nosniff" in r.headers.get("x-content-type-options", "").lower()
    assert r.json()["title_vi"] == payload

    events = security_log.read_events(limit=100)["events"]
    names = {e["event"] for e in events}
    assert "about_entry_created" in names
    created_ev = next(e for e in events if e["event"] == "about_entry_created")
    assert created_ev["fields"]["actor"] == "worker01"
    assert created_ev["fields"]["role"] == "worker"

def test_fixed_tradition_catalog(monkeypatch):
    client, admin, worker, *_ = _setup_roles(monkeypatch)
    for token in (admin, worker):
        h = {"Authorization": f"Bearer {token}"}
        assert client.post("/api/about", json={"topic": "traditions", "title_vi": "New"}, headers=h).status_code == 403
        assert client.post("/api/about/reorder", json={"topic": "traditions", "ids": []}, headers=h).status_code == 403
        assert client.delete("/api/about/court", headers=h).status_code == 403
        assert client.delete("/api/about/court/image", headers=h).status_code == 403
        assert client.post("/api/about/court/image", files={"file": ("a.png", _make_image_bytes(), "image/png")}, headers=h).status_code == 403
        assert client.patch("/api/about/court", json={"motif": "moon"}, headers=h).status_code == 403
        version = next(e["version"] for e in client.get("/api/about").json()["traditions"] if e["id"] == "court")
        assert client.patch("/api/about/court", json={"summary_vi": "Đã sửa", "expected_version": version}, headers=h).status_code == 200
    assert len(client.get("/api/about").json()["traditions"]) == 6
