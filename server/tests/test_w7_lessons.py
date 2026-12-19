import io
import math
import wave

from fastapi.testclient import TestClient

from app.config import settings
from app.main import create_app
from app.storage import manager


def _tone_wav(freqs, sr=16000, tone_len=2.0, gap=1.2):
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


def _upload_lesson(client, title, data, lyrics="Câu mot\nCâu hai"):
    return client.post(
        "/api/heritage/upload",
        files={"file": ("lesson.wav", data, "audio/wav")},
        data={
            "title": title,
            "type": "Ca Hue",
            "lyrics": "Lời một\nLời hai",
            "lyrics_with_ornaments": lyrics,
            "mode_system": "Nam",
            "featured_in_creation": "true",
        },
    )


def test_lesson_flow(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", False, raising=False)
    monkeypatch.setattr(settings, "secret_key", "dev-insecure-secret-key", raising=False)
    client = TestClient(create_app())
    audio = _tone_wav([220.0, 331.5])
    r = _upload_lesson(client, "Bai hoc mau", audio)
    assert r.status_code == 200, r.text
    lesson_id = r.json()["id"]

    lessons = client.get("/api/lessons").json()
    ids = [x["id"] for x in lessons]
    assert lesson_id in ids

    detail = client.get(f"/api/lessons/{lesson_id}")
    assert detail.status_code == 200
    body = detail.json()
    assert len(body["sections"]) >= 2
    assert body["contour"]["f0"]
    assert body["lyrics_plain"] == "Lời một\nLời hai"
    assert body["lyrics_with_ornaments"] == "Câu mot\nCâu hai"
    assert "Câu" in (body["lyrics"] or "") or body["lyrics"] == "Câu mot\nCâu hai"

    lessons = client.get("/api/lessons").json()
    summary = next(x for x in lessons if x["id"] == lesson_id)
    assert summary["sections"] >= 2

    practice = client.post(
        f"/api/lessons/{lesson_id}/practice?section=0",
        files={"file": ("user.wav", _tone_wav([220.0]), "audio/wav")},
    )
    assert practice.status_code == 200, practice.text
    pres = practice.json()
    assert pres["metrics"]["score"] >= 0
    assert len(pres["sample"]["f0"]) == len(pres["user_warped"]["f0"])
    assert pres["section"]["index"] == 0

    missing = client.post(
        f"/api/lessons/{lesson_id}/practice?section=99",
        files={"file": ("user.wav", _tone_wav([220.0]), "audio/wav")},
    )
    assert missing.status_code == 404


def test_lesson_missing_audio_404(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", False, raising=False)
    monkeypatch.setattr(settings, "secret_key", "dev-insecure-secret-key", raising=False)
    client = TestClient(create_app())
    r = client.get("/api/lessons/nope")
    assert r.status_code == 404


def test_short_lesson_is_readable_and_listed_after_practice(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", False, raising=False)
    client = TestClient(create_app())
    short = _upload_lesson(client, "A", _tone_wav([279], tone_len=1, gap=0)).json()["id"]
    ready = _upload_lesson(client, "Z", _tone_wav([300], tone_len=3, gap=0)).json()["id"]
    catalog = client.get("/api/lessons").json()
    rows = [item for item in catalog if item["id"] in (short, ready)]
    assert [item["id"] for item in rows] == [ready, short]
    assert [item["lyrics_only"] for item in rows] == [False, True]
    response = client.get(f"/api/lessons/{short}")
    assert response.status_code == 200
    detail = response.json()
    assert detail["sections"] == []
    assert detail["lyrics_plain"] == "Lời một\nLời hai"
    assert detail["lyrics_with_ornaments"] == "Câu mot\nCâu hai"
    assert detail["audio_duration"] == 1


def test_recut_vocals_requires_full_coverage(tmp_path):
    import numpy as np
    from app.services import lesson_service as service

    source = np.linspace(-0.7, 0.7, 32000)
    for idx in range(2):
        service._write_wav16(tmp_path / f"{idx:02d}_vocal.wav", source[idx*16000:(idx+1)*16000], 16000)
    prev = [{"index": 0, "start": 0}, {"index": 1, "start": 1}]
    requested = [(0.5, 1.5, "Câu")]
    cut = service._recut_cached_vocals(tmp_path, prev, requested, 32000, 16000)
    assert np.allclose(cut, source, atol=0.00004)
    assert service._recut_cached_vocals(tmp_path, prev[:1], requested, 32000, 16000) is None
