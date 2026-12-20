import io
import math
import struct
import wave
import xml.etree.ElementTree as ET

from fastapi.testclient import TestClient

from app.api.auth import make_token_for
from app.main import app
from app.database import crud
from app.database.session import SessionLocal
from app.services import (
    heritage_service,
    instrument_service,
    media_pipeline,
    musicxml_service,
    restoration_service,
)
from app.storage import manager


def _make_wav(sr=16000, seconds=1.2, freq=440.0, channels=1, amp=0.5):
    n = int(sr * seconds)
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(channels)
        w.setsampwidth(2)
        w.setframerate(sr)
        frames = bytearray()
        for i in range(n):
            v = int(max(-1.0, min(1.0, amp * math.sin(2.0 * math.pi * freq * i / sr))) * 32767)
            for _ in range(channels):
                frames.extend(struct.pack("<h", v))
        w.writeframes(bytes(frames))
    return buf.getvalue()


def test_restoration_presets_and_stereo():
    wav = _make_wav(sr=16000, seconds=1.0, channels=2, amp=0.4)
    for preset in ("gentle", "balanced", "archival"):
        out, rep = restoration_service.restore(wav, preset=preset)
        assert out.startswith(b"RIFF")
        with wave.open(io.BytesIO(out), "rb") as w:
            assert w.getnchannels() == 2
        assert rep["preset"] == preset
        assert rep["channels"] == 2
        assert rep["duration_full"] >= 0.9
        assert rep["truncated"] is False


def test_restoration_sidecar_and_filename():
    wav = _make_wav(sr=16000, seconds=0.8)
    rep, dest = media_pipeline.restore_audio(wav, preset="archival")
    assert dest.name.endswith("_archival_restored.wav")
    assert dest.exists()
    sidecar = dest.parent / (dest.name + ".report.json")
    assert sidecar.exists()
    assert rep["preset"] == "archival"


def test_musicxml_ties_composite_tempo_clef_and_backup():
    notes = [
        {"midi": 48, "start": 0.0, "end": 5.0},
        {"midi": 52, "start": 1.0, "end": 2.25},
        {"midi": 55, "start": 1.0, "end": 2.5},
    ]
    xml_text = musicxml_service.build_musicxml(notes, 90.0, "Test")
    root = ET.fromstring(xml_text)
    clef_sign = root.find(".//clef/sign")
    assert clef_sign is not None and clef_sign.text == "F"
    sound = root.find(".//sound")
    assert sound is not None and sound.attrib.get("tempo") == "90"
    assert root.find(".//tie[@type='start']") is not None
    assert root.find(".//tie[@type='stop']") is not None
    assert root.find(".//backup") is not None
    for note in root.findall(".//note"):
        assert note.find("type") is not None


def test_instrument_detection_topk_summary_and_cache():
    wav = _make_wav(sr=22050, seconds=1.5, freq=440.0, amp=0.5)
    res1 = instrument_service.detect(wav)
    res2 = instrument_service.detect(wav)
    assert res1["sample_rate"] == 16000
    assert res1["truncated"] is False
    assert isinstance(res1["summary"], list) and len(res1["summary"]) >= 1
    assert isinstance(res1["segments"][0]["top_k"], list) and len(res1["segments"][0]["top_k"]) >= 1
    assert res1 == res2


def test_heritage_vi_fold_search_category_sort_and_owner_delete():
    client = TestClient(app)
    db = SessionLocal()
    try:
        u1 = crud.create_user(db, "v008_owner_a", "pw_hash", role="user", email="owner_a@example.org")
        u2 = crud.create_user(db, "v008_owner_b", "pw_hash", role="user", email="owner_b@example.org")
        item_a = crud.create_item(
            db,
            title="Hò Mái Nhì Xứ Huế",
            type="Ca Huế",
            sha256="a" * 64,
            filename="",
            size=0,
            owner_user_id=u1.id,
            visibility="public",
            lyrics="Chiều trên sông Hương êm đềm",
        )
        item_seed = crud.create_item(
            db,
            title="Nhã nhạc Đăng đàn cung",
            type="Nhã nhạc cung đình",
            sha256="b" * 64,
            filename="",
            size=0,
            owner_user_id=None,
            visibility="public",
        )
        tok1 = make_token_for(u1)
        tok2 = make_token_for(u2)
        try:
            r_fold = client.get("/api/heritage", params={"q": "ho mai nhi"})
            assert r_fold.status_code == 200
            ids = [x["id"] for x in r_fold.json()["items"]]
            assert item_a.id in ids

            r_lyrics = client.get("/api/heritage", params={"q": "song huong"})
            assert r_lyrics.status_code == 200
            assert item_a.id in [x["id"] for x in r_lyrics.json()["items"]]

            r_wild = client.get("/api/heritage", params={"q": "%_"})
            assert r_wild.status_code == 200
            assert r_wild.json()["total"] == 0

            r_cat = client.get("/api/heritage", params={"category": "nhanhac", "sort": "title"})
            assert r_cat.status_code == 200
            cat_ids = [x["id"] for x in r_cat.json()["items"]]
            assert item_seed.id in cat_ids
            assert item_a.id not in cat_ids

            r_own = client.get(f"/api/heritage/{item_a.id}", headers={"Authorization": f"Bearer {tok1}"})
            assert r_own.status_code == 200
            assert r_own.json()["is_owner"] is True
            assert r_own.json()["can_delete"] is True

            r_idor = client.delete(f"/api/heritage/{item_a.id}", headers={"Authorization": f"Bearer {tok2}"})
            assert r_idor.status_code == 403

            r_seed_del = client.delete(f"/api/heritage/{item_seed.id}", headers={"Authorization": f"Bearer {tok1}"})
            assert r_seed_del.status_code == 403

            r_del = client.delete(f"/api/heritage/{item_a.id}", headers={"Authorization": f"Bearer {tok1}"})
            assert r_del.status_code == 200
            assert r_del.json()["deleted"] == item_a.id
        finally:
            for it in (item_a, item_seed):
                found = crud.get_item(db, it.id)
                if found is not None:
                    heritage_service.delete_heritage_item_and_files(db, found)
            db.delete(u1)
            db.delete(u2)
            db.commit()
    finally:
        db.close()


def test_transcribe_item_endpoint_and_auto_bpm():
    client = TestClient(app)
    db = SessionLocal()
    wav = _make_wav(sr=16000, seconds=1.2, freq=440.0, amp=0.5)
    path, digest, _ = manager.save_original(wav, "v008_tr.wav")
    u = crud.create_user(db, "v008_tr_user", "pw_hash", role="user", email="tr@example.org")
    item = crud.create_item(
        db,
        title="Transcribe Clip",
        type="Độc tấu",
        sha256=digest,
        filename=path.name,
        size=len(wav),
        owner_user_id=u.id,
        visibility="public",
    )
    tok = make_token_for(u)
    try:
        r = client.post(
            f"/api/music/transcribe-item/{item.id}",
            params={"bpm": 60, "engine": "dsp", "auto_bpm": True},
            headers={"Authorization": f"Bearer {tok}"},
        )
        assert r.status_code == 200
        body = r.json()
        assert body["sha"] == digest
        assert body["engine"] == "dsp"
        assert "detected_bpm" in body
        assert body["bpm"] == body["detected_bpm"]
    finally:
        found = crud.get_item(db, item.id)
        if found is not None:
            heritage_service.delete_heritage_item_and_files(db, found)
        db.delete(u)
        db.commit()
        db.close()
