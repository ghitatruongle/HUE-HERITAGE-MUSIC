import importlib.util
import io
import os
import secrets
import sys
import wave
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import pytest
from fastapi.testclient import TestClient

from app.api import admin as admin_api
from app.api import auth as auth_api
from app.api import lessons as lessons_api
from app.config import settings
from app.database import crud
from app.database.models import (
    AudioFile,
    BetaAuditLog,
    HeritageItem,
    InviteCode,
    OfflineProgress,
    PracticeSession,
    RevokedInviteCode,
    User,
)
from app.database.session import SessionLocal
from app.main import create_app
from app.services import compare_service, vocal_preview_service
from _admin_bootstrap import bootstrap_test_admin

REPO_ROOT = Path(__file__).resolve().parents[2]
VOCAL_LAB_DIR = REPO_ROOT / "training" / "scripts" / "vocal_lab"


def _load_vocal_lab_module(name: str, filename: str):
    path = VOCAL_LAB_DIR / filename
    spec = importlib.util.spec_from_file_location(name, str(path))
    mod = importlib.util.module_from_spec(spec)
    old_path = list(sys.path)
    sys.path.insert(0, str(VOCAL_LAB_DIR))
    try:
        spec.loader.exec_module(mod)
    finally:
        sys.path[:] = old_path
    return mod


def _wav_bytes(samples: np.ndarray, sr: int = 16000) -> bytes:
    pcm = np.clip(samples * 32767.0, -32768, 32767).astype("<i2")
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())
    return buf.getvalue()


def _synth_phrase(freqs_durs, sr: int = 16000, amp: float = 0.35) -> np.ndarray:
    chunks = []
    phase = 0.0
    for freq, dur in freqs_durs:
        n = int(round(sr * dur))
        if freq <= 0:
            chunks.append(np.zeros(n, dtype=np.float32))
        else:
            ph = phase + 2.0 * np.pi * freq * np.arange(n, dtype=np.float64) / sr
            phase = float(ph[-1]) if n else phase
            chunks.append((amp * np.sin(ph)).astype(np.float32))
    return np.concatenate(chunks)


def _broadband_phrase(freqs_durs, sr: int = 16000, seed: int = 7) -> np.ndarray:
    rng = np.random.default_rng(seed)
    chunks = []
    phase = 0.0
    for freq, dur in freqs_durs:
        n = int(round(sr * dur))
        ph = phase + 2.0 * np.pi * freq * np.arange(n, dtype=np.float64) / sr
        phase = float(ph[-1]) if n else phase
        sig = 0.25 * np.sin(ph) + rng.standard_normal(n) * 0.08
        chunks.append(np.clip(sig, -0.95, 0.95).astype(np.float32))
    return np.concatenate(chunks)


def _hz_curve(freqs_durs, hop_sec: float = 0.01) -> np.ndarray:
    chunks = []
    for freq, dur in freqs_durs:
        n = int(round(dur / hop_sec))
        chunks.append(np.full(n, float(freq), dtype=np.float32))
    return np.concatenate(chunks)


_PHRASE = [
    (220.0, 0.65),
    (261.63, 0.65),
    (293.66, 0.65),
    (329.63, 0.65),
    (261.63, 0.65),
    (220.0, 0.65),
]
_REF_HZ = _hz_curve(_PHRASE)


@pytest.fixture(autouse=True)
def _clean_state():
    vocal_preview_service.reset_runtime_for_tests()
    db = SessionLocal()
    try:
        db.query(OfflineProgress).delete()
        db.query(PracticeSession).delete()
        db.query(BetaAuditLog).delete()
        db.query(RevokedInviteCode).delete()
        db.query(InviteCode).delete()
        db.query(AudioFile).delete()
        db.query(HeritageItem).delete()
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
    vocal_preview_service.reset_runtime_for_tests()
    db = SessionLocal()
    try:
        db.query(OfflineProgress).delete()
        db.query(PracticeSession).delete()
        db.query(BetaAuditLog).delete()
        db.query(RevokedInviteCode).delete()
        db.query(InviteCode).delete()
        db.query(AudioFile).delete()
        db.query(HeritageItem).delete()
        db.query(User).delete()
        db.commit()
    finally:
        db.close()
    auth_api._admin_unlocks.clear()
    admin_api.invalidate_stats_cache()


def _create_lesson_files(tmp_path: Path, *, with_vocal: bool = True, with_sample: bool = False):
    sha = secrets.token_hex(32)
    lid = f"lesson-{secrets.token_hex(6)}"
    sec_dir = tmp_path / "analysis" / "lessons" / sha
    sec_dir.mkdir(parents=True, exist_ok=True)
    ref_audio = _synth_phrase(_PHRASE)
    mix_bytes = _wav_bytes(ref_audio)
    (sec_dir / "00.wav").write_bytes(mix_bytes)
    if with_vocal:
        (sec_dir / "00_vocal.wav").write_bytes(mix_bytes)
    if with_sample:
        sample_dir = tmp_path / "heritage" / "lesson_samples" / sha
        sample_dir.mkdir(parents=True, exist_ok=True)
        (sample_dir / "00.wav").write_bytes(mix_bytes)
    with SessionLocal() as db:
        db.add(
            HeritageItem(
                id=lid,
                title="Tu Dai Canh Test",
                type="Ca Hue",
                visibility="public",
                sha256=sha,
                filename="test.wav",
            )
        )
        db.commit()
    return lid, sha, mix_bytes


def _configure_preview(tmp_path: Path, monkeypatch, pitch_fn=None):
    monkeypatch.setattr(settings, "storage_dir", tmp_path, raising=False)
    monkeypatch.setattr(settings, "vocal_preview_enabled", True, raising=False)
    monkeypatch.setattr(settings, "vocal_preview_concurrency", 1, raising=False)
    monkeypatch.setattr(
        lessons_api.lesson_service,
        "get_lesson",
        lambda item: {
            "id": item.id,
            "title": item.title,
            "sections": [{"index": 0, "start": 0.0, "end": 3.9, "duration": 3.9, "lyrics": "tinh tang"}],
            "contour": {"times": [], "f0": []},
        },
    )
    if pitch_fn is not None:
        monkeypatch.setattr(vocal_preview_service, "extract_pitch", pitch_fn)
        monkeypatch.setattr(
            vocal_preview_service,
            "reference_pitch",
            lambda ref_bytes, ref_samples: (np.asarray(pitch_fn(ref_samples), dtype=np.float32), "a" * 64),
        )


def _setup_users(monkeypatch):
    monkeypatch.setattr(settings, "auth_required", True, raising=False)
    monkeypatch.setattr(settings, "secret_key", secrets.token_hex(32), raising=False)
    bootstrap_test_admin("AdminPass#2026x")
    client = TestClient(create_app())

    def _login(identifier, password):
        r = client.post("/api/auth/login", json={"identifier": identifier, "password": password})
        assert r.status_code == 200, r.text
        return r.json()["token"], {"Authorization": f"Bearer {r.json()['token']}"}

    _, adm_h = _login(settings.admin_truong_username, "AdminPass#2026x")
    assert client.post("/api/auth/admin-unlock", json={"password": "AdminPass#2026x"}, headers=adm_h).status_code == 200

    rw = client.post(
        "/api/auth/users",
        json={"username": "worker13", "password": "WorkerPass#2026a", "role": "worker"},
        headers=adm_h,
    )
    assert rw.status_code == 200, rw.text
    worker_id = rw.json()["id"]
    w_tmp, _ = _login("worker13", "WorkerPass#2026a")
    w_new = client.post(
        "/api/auth/change-password",
        json={"old_password": "WorkerPass#2026a", "new_password": "WorkerPass#2026b"},
        headers={"Authorization": f"Bearer {w_tmp}"},
    ).json()["token"]
    worker_h = {"Authorization": f"Bearer {w_new}"}

    ru = client.post(
        "/api/auth/register",
        json={"username": "plainuser13", "email": "plainuser13@gmail.com", "password": "UserPass#2026"},
    )
    assert ru.status_code == 200, ru.text
    user_id = ru.json()["id"]
    _, user_h = _login("plainuser13", "UserPass#2026")

    rb = client.post(
        "/api/auth/register",
        json={"username": "betauser13", "email": "betauser13@gmail.com", "password": "UserPass#2026"},
    )
    assert rb.status_code == 200, rb.text
    beta_id = rb.json()["id"]
    assert client.patch(f"/api/auth/users/{beta_id}/beta", json={"is_beta": True}, headers=adm_h).status_code == 200
    _, beta_h = _login("betauser13", "UserPass#2026")

    return client, adm_h, worker_id, worker_h, user_id, user_h, beta_id, beta_h


def test_compare_pitch_matches_vocal_lab_scoring():
    lab_scoring = _load_vocal_lab_module("_hhm_lab_scoring", "scoring.py")
    shifted = _hz_curve([(f * (2.0 ** (3.0 / 12.0)), d) for f, d in _PHRASE])
    for sp in (0.5, 0.75, 1.0, 1.5):
        n_take = max(80, int(round(len(shifted) / sp)))
        idx = np.linspace(0, len(shifted) - 1, n_take).round().astype(int)
        take = shifted[idx]
        got = vocal_preview_service.compare_pitch(_REF_HZ, take, speed=sp)
        exp = lab_scoring.compare(_REF_HZ, take, speed=sp)
        assert got == exp

    flat = np.full(390, 220.0, dtype=np.float32)
    assert vocal_preview_service.compare_pitch(_REF_HZ, flat, 1.0) == lab_scoring.compare(_REF_HZ, flat, 1.0)
    rev = _REF_HZ[::-1].copy()
    assert vocal_preview_service.compare_pitch(_REF_HZ, rev, 1.0) == lab_scoring.compare(_REF_HZ, rev, 1.0)
    weak = np.zeros(200, dtype=np.float32)
    assert vocal_preview_service.compare_pitch(_REF_HZ, weak, 1.0) == lab_scoring.compare(_REF_HZ, weak, 1.0)
    sparse = _hz_curve([(220.0, 0.7)])
    assert vocal_preview_service.compare_pitch(sparse, _REF_HZ, 1.0) == lab_scoring.compare(sparse, _REF_HZ, 1.0)


def test_real_yin_parity_with_lab_if_available(tmp_path, monkeypatch):
    raw_a06 = os.environ.get("HHM_A06_DIR", "").strip()
    a06_dir = Path(raw_a06) if raw_a06 else None
    if a06_dir is None or not (a06_dir / "lessons" / "L04" / "00_vocal.wav").is_file():
        pytest.skip("local A-06 fixtures unavailable")

    import librosa
    import soundfile as sf

    vocal_bytes = (a06_dir / "lessons" / "L04" / "00_vocal.wav").read_bytes()
    mix_bytes = (a06_dir / "lessons" / "L04" / "00.wav").read_bytes()
    vocal_arr, sr = sf.read(io.BytesIO(vocal_bytes), dtype="float32")
    shifted = librosa.effects.pitch_shift(vocal_arr, sr=sr, n_steps=3.0)
    shifted = np.clip(shifted, -0.95, 0.95).astype(np.float32)
    take_bytes = _wav_bytes(shifted, sr=sr)

    monkeypatch.setattr(settings, "storage_dir", tmp_path, raising=False)
    monkeypatch.setattr(settings, "vocal_preview_enabled", True, raising=False)

    lab_take = np.frombuffer(take_bytes[44:], dtype="<i2").astype(np.float32) / 32768.0
    lab_scoring = _load_vocal_lab_module("_hhm_lab_scoring", "scoring.py")
    def measure(signal):
        return np.asarray(vocal_preview_service.pitch_service.estimate_f0(np.pad(signal, 512), sr, hop=160)[1])

    lab_out = lab_scoring.compare(measure(vocal_arr), measure(lab_take), 1.0)
    assert lab_out["status"] == "ok"
    svc_out = vocal_preview_service.grade_audio(vocal_bytes, take_bytes, speed=1.0, ref_mix_bytes=mix_bytes)
    assert svc_out["metrics"]["ai_status"] == lab_out["status"]
    assert svc_out["metrics"]["score_valid"] == (lab_out["status"] == "ok")
    if lab_out["status"] == "ok":
        assert svc_out["metrics"]["score"] == lab_out["score"]
        assert abs(svc_out["metrics"]["key_shift_cents"] - round(float(lab_out["shift"]), 1)) <= 0.1
        assert abs(svc_out["metrics"]["coverage"] - round(float(lab_out["coverage"]), 4)) <= 1e-4
        assert svc_out["anchors"] == lab_out["anchors"]
    assert list((tmp_path / "analysis" / "yin_cache").glob("*-yin-v1.npy"))


def test_grade_audio_quality_gates():
    ref_arr = _broadband_phrase(_PHRASE, seed=1)
    mix_arr = _broadband_phrase([(f * 1.25, d) for f, d in _PHRASE], seed=2)
    ref_bytes = _wav_bytes(ref_arr)
    mix_bytes = _wav_bytes(mix_arr)
    ok_arr = _broadband_phrase([(f * (2.0 ** (2.5 / 12.0)), d) for f, d in _PHRASE], seed=9)
    shifted_hz = _hz_curve([(f * (2.0 ** (2.5 / 12.0)), d) for f, d in _PHRASE])

    def _pair_pitch(ref_seq, user_seq):
        state = {"i": 0}

        def _fn(_samples):
            val = ref_seq if state["i"] == 0 else user_seq
            state["i"] += 1
            return val

        return _fn

    res_ok = vocal_preview_service.grade_audio(
        ref_bytes,
        _wav_bytes(ok_arr),
        speed=1.0,
        ref_mix_bytes=mix_bytes,
        pitch_fn=_pair_pitch(_REF_HZ, shifted_hz),
    )
    assert res_ok["metrics"]["score_valid"] is True
    assert res_ok["metrics"]["ai_status"] == "ok"
    assert res_ok["metrics"]["quality_status"] == "ok"
    assert res_ok["metrics"]["score"] > 90.0
    assert res_ok["metrics"]["coverage"] is not None
    assert len(res_ok["anchors"]) >= 3

    res_short = vocal_preview_service.grade_audio(ref_bytes, _wav_bytes(np.zeros(8000, dtype=np.float32)))
    assert res_short["metrics"]["ai_status"] == "weak"
    assert res_short["metrics"]["score_valid"] is False
    assert res_short["metrics"]["score"] == 0.0

    quiet = _synth_phrase(_PHRASE, amp=0.0005)
    assert vocal_preview_service.grade_audio(ref_bytes, _wav_bytes(quiet))["metrics"]["ai_status"] == "weak"

    clipped = np.clip(_synth_phrase(_PHRASE, amp=2.0), -1.0, 1.0)
    assert vocal_preview_service.grade_audio(ref_bytes, _wav_bytes(clipped))["metrics"]["ai_status"] == "clipping"

    bleed_vocal = np.concatenate([np.zeros(400, dtype=np.float32), ref_arr[:-400] * 0.9])
    assert vocal_preview_service.grade_audio(ref_bytes, _wav_bytes(bleed_vocal))["metrics"]["ai_status"] == "bleed"

    bleed_mix = np.concatenate([np.zeros(400, dtype=np.float32), mix_arr[:-400] * 0.9])
    res_bleed_mix = vocal_preview_service.grade_audio(
        ref_bytes, _wav_bytes(bleed_mix), ref_mix_bytes=mix_bytes
    )
    assert res_bleed_mix["metrics"]["ai_status"] == "bleed"
    assert res_bleed_mix["metrics"]["quality_status"] == "retry_recording"

    res_flat = vocal_preview_service.grade_audio(
        ref_bytes,
        _wav_bytes(ok_arr),
        pitch_fn=_pair_pitch(_REF_HZ, np.full(390, 220.0, dtype=np.float32)),
    )
    assert res_flat["metrics"]["ai_status"] == "flat"
    assert res_flat["metrics"]["quality_status"] == "insufficient_evidence"
    assert res_flat["metrics"]["score_valid"] is False
    assert res_flat["metrics"]["freestyle_score"] is None

    asc_hz = _hz_curve([(220.0, 0.65), (246.94, 0.65), (277.18, 0.65), (329.63, 0.65), (392.0, 0.65)])
    res_rev = vocal_preview_service.grade_audio(
        ref_bytes,
        _wav_bytes(ok_arr),
        pitch_fn=_pair_pitch(asc_hz, asc_hz[::-1].copy()),
    )
    assert res_rev["metrics"]["ai_status"] == "reversed"
    assert res_rev["metrics"]["quality_status"] == "retry_recording"
    assert res_rev["metrics"]["score_valid"] is False

    res_inc = vocal_preview_service.grade_audio(
        ref_bytes,
        _wav_bytes(ok_arr),
        pitch_fn=_pair_pitch(_REF_HZ, _REF_HZ[:100].copy()),
    )
    assert res_inc["metrics"]["ai_status"] == "incomplete"
    assert res_inc["metrics"]["score_valid"] is False

    res_anc = vocal_preview_service.grade_audio(
        ref_bytes,
        _wav_bytes(ok_arr),
        pitch_fn=_pair_pitch(_hz_curve([(220.0, 0.7)]), _REF_HZ),
    )
    assert res_anc["metrics"]["ai_status"] == "anchors"
    assert res_anc["metrics"]["score_valid"] is False

    res_ref = vocal_preview_service.grade_audio(
        ref_bytes,
        _wav_bytes(ok_arr),
        pitch_fn=_pair_pitch(np.zeros(200, dtype=np.float32), _REF_HZ),
    )
    assert res_ref["metrics"]["ai_status"] == "reference"
    assert res_ref["metrics"]["score_valid"] is False


def test_ai_preview_permission_matrix_and_live_revocation(tmp_path, monkeypatch):
    lid, _sha, _mix = _create_lesson_files(tmp_path, with_vocal=True)
    take_bytes = _wav_bytes(_broadband_phrase([(f * 1.12, d) for f, d in _PHRASE], seed=15))
    shifted_hz = _hz_curve([(f * 1.12, d) for f, d in _PHRASE])
    _configure_preview(tmp_path, monkeypatch, pitch_fn=lambda _s: shifted_hz)
    monkeypatch.setattr(
        vocal_preview_service,
        "reference_pitch",
        lambda _b, _s: (_REF_HZ, "b" * 64),
    )
    client, adm_h, worker_id, worker_h, _user_id, user_h, beta_id, beta_h = _setup_users(monkeypatch)

    assert [e["id"] for e in client.get("/api/lessons/engines").json()["engines"]] == ["classic"]
    assert [e["id"] for e in client.get("/api/lessons/engines", headers=user_h).json()["engines"]] == ["classic"]
    assert "ghm_vocal_v1_preview" in [
        e["id"] for e in client.get("/api/lessons/engines", headers=beta_h).json()["engines"]
    ]
    assert "ghm_vocal_v1_preview" in [
        e["id"] for e in client.get("/api/lessons/engines", headers=worker_h).json()["engines"]
    ]
    assert "ghm_vocal_v1_preview" in [
        e["id"] for e in client.get("/api/lessons/engines", headers=adm_h).json()["engines"]
    ]

    r_unauth = client.post(
        f"/api/lessons/{lid}/practice?section=0&engine=ghm_vocal_v1_preview&mode=freestyle",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
    )
    assert r_unauth.status_code == 401

    r_user_ai = client.post(
        f"/api/lessons/{lid}/practice?section=0&engine=ghm_vocal_v1_preview&mode=freestyle",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=user_h,
    )
    assert r_user_ai.status_code == 403

    r_user_classic = client.post(
        f"/api/lessons/{lid}/practice?section=0",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=user_h,
    )
    assert r_user_classic.status_code == 200
    assert r_user_classic.json()["engine"] == "classic"

    for h in (beta_h, worker_h, adm_h):
        r_ok = client.post(
            f"/api/lessons/{lid}/practice?section=0&engine=ghm_vocal_v1_preview&mode=freestyle",
            files={"file": ("take.wav", take_bytes, "audio/wav")},
            headers=h,
        )
        assert r_ok.status_code == 200, r_ok.text
        assert r_ok.json()["engine"] == "ghm_vocal_v1_preview"
        assert r_ok.json()["metrics"]["score_valid"] is True

    assert client.patch(f"/api/auth/users/{beta_id}/beta", json={"is_beta": False}, headers=adm_h).status_code == 200
    r_revoked = client.post(
        f"/api/lessons/{lid}/practice?section=0&engine=ghm_vocal_v1_preview&mode=freestyle",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    )
    assert r_revoked.status_code == 403
    assert [e["id"] for e in client.get("/api/lessons/engines", headers=beta_h).json()["engines"]] == ["classic"]
    r_beta_classic = client.post(
        f"/api/lessons/{lid}/practice?section=0",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    )
    assert r_beta_classic.status_code == 200

    assert client.patch(f"/api/auth/users/{worker_id}/active", json={"active": False}, headers=adm_h).status_code == 200
    r_dis_worker = client.post(
        f"/api/lessons/{lid}/practice?section=0&engine=ghm_vocal_v1_preview&mode=freestyle",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=worker_h,
    )
    assert r_dis_worker.status_code in (401, 403)


def test_take_id_separation_idempotency_and_legacy_compat(tmp_path, monkeypatch):
    lid, _sha, _mix = _create_lesson_files(tmp_path, with_vocal=True)
    take_bytes = _wav_bytes(_broadband_phrase([(f * 1.12, d) for f, d in _PHRASE], seed=21))
    shifted_hz = _hz_curve([(f * 1.12, d) for f, d in _PHRASE])
    _configure_preview(tmp_path, monkeypatch, pitch_fn=lambda _s: shifted_hz)
    monkeypatch.setattr(vocal_preview_service, "reference_pitch", lambda _b, _s: (_REF_HZ, "c" * 64))
    client, _adm_h, _wid, _wh, _uid, _uh, beta_id, beta_h = _setup_users(monkeypatch)
    take_id = f"take_{secrets.token_hex(12)}"

    r_classic = client.post(
        f"/api/lessons/{lid}/practice?section=0&take_id={take_id}&mode=standard&speed=0.4",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    )
    assert r_classic.status_code == 200, r_classic.text
    classic_score = r_classic.json()["metrics"]["score"]

    r_ai = client.post(
        f"/api/lessons/{lid}/practice?section=0&take_id={take_id}&engine=ghm_vocal_v1_preview&mode=freestyle&speed=1.0",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    )
    assert r_ai.status_code == 200, r_ai.text
    assert r_ai.json()["progress_saved"] is True

    r_ai_dup = client.post(
        f"/api/lessons/{lid}/practice?section=0&take_id={take_id}&engine=ghm_vocal_v1_preview&mode=freestyle&speed=1.0",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    )
    assert r_ai_dup.status_code == 200

    with SessionLocal() as db:
        db.add(
            PracticeSession(
                id=f"legacy-{secrets.token_hex(8)}",
                user_id=beta_id,
                lesson_id=lid,
                section=0,
                score=77.5,
                pitch_score=78.0,
                rhythm_score=77.0,
                stability_score=77.5,
                metrics_json="{}",
            )
        )
        db.commit()

    prog = client.get(f"/api/lessons/my-progress?lesson_id={lid}", headers=beta_h).json()["items"]
    assert len(prog) == 3
    by_engine = [p for p in prog if p["take_id"] == take_id]
    assert len(by_engine) == 2
    engines_present = {p["engine"] for p in by_engine}
    assert engines_present == {"classic", "ghm_vocal_v1_preview"}
    classic_row = next(p for p in by_engine if p["engine"] == "classic")
    assert classic_row["score"] == classic_score
    legacy_row = next(p for p in prog if p["score"] == 77.5)
    assert legacy_row["engine"] == "classic"
    assert legacy_row["engine_version"] == "dsp_v2"
    assert legacy_row["score_valid"] is True


def test_ai_validation_missing_ref_busy_and_disabled(tmp_path, monkeypatch):
    lid, _sha, _mix = _create_lesson_files(tmp_path, with_vocal=False)
    take_bytes = _wav_bytes(_broadband_phrase([(f * 1.12, d) for f, d in _PHRASE], seed=33))
    shifted_hz = _hz_curve([(f * 1.12, d) for f, d in _PHRASE])
    _configure_preview(tmp_path, monkeypatch, pitch_fn=lambda _s: shifted_hz)
    monkeypatch.setattr(vocal_preview_service, "reference_pitch", lambda _b, _s: (_REF_HZ, "d" * 64))
    client, _adm_h, _wid, _wh, _uid, _uh, _beta_id, beta_h = _setup_users(monkeypatch)

    assert client.post(
        f"/api/lessons/{lid}/practice?section=0&engine=bogus",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    ).status_code == 400

    assert client.post(
        f"/api/lessons/{lid}/practice?section=0&engine=ghm_vocal_v1_preview&mode=standard",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    ).status_code == 400

    assert client.post(
        f"/api/lessons/{lid}/practice?section=0&engine=ghm_vocal_v1_preview&mode=freestyle&speed=0.4",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    ).status_code == 400

    r_missing = client.post(
        f"/api/lessons/{lid}/practice?section=0&engine=ghm_vocal_v1_preview&mode=freestyle",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    )
    assert r_missing.status_code == 422
    assert r_missing.json()["detail"]["code"] == "ai_reference_missing"

    lid_v, _sha_v, _mix_v = _create_lesson_files(tmp_path, with_vocal=True)
    assert vocal_preview_service.try_acquire_slot() is True
    try:
        r_busy = client.post(
            f"/api/lessons/{lid_v}/practice?section=0&engine=ghm_vocal_v1_preview&mode=freestyle",
            files={"file": ("take.wav", take_bytes, "audio/wav")},
            headers=beta_h,
        )
        assert r_busy.status_code == 429
        r_classic_ok = client.post(
            f"/api/lessons/{lid_v}/practice?section=0",
            files={"file": ("take.wav", take_bytes, "audio/wav")},
            headers=beta_h,
        )
        assert r_classic_ok.status_code == 200
    finally:
        vocal_preview_service.release_slot()

    r_bad_wav = client.post(
        f"/api/lessons/{lid_v}/practice?section=0&engine=ghm_vocal_v1_preview&mode=freestyle",
        files={"file": ("take.wav", _wav_bytes(np.zeros(4000, dtype=np.float32)), "audio/wav")},
        headers=beta_h,
    )
    assert r_bad_wav.status_code == 200
    assert r_bad_wav.json()["metrics"]["score_valid"] is False
    assert r_bad_wav.json()["progress_saved"] is False
    items_v = client.get(f"/api/lessons/my-progress?lesson_id={lid_v}", headers=beta_h).json()["items"]
    assert [e for e in items_v if e["engine"] == "ghm_vocal_v1_preview"] == []

    monkeypatch.setattr(settings, "vocal_preview_enabled", False, raising=False)
    r_disabled = client.post(
        f"/api/lessons/{lid_v}/practice?section=0&engine=ghm_vocal_v1_preview&mode=freestyle",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    )
    assert r_disabled.status_code == 503

    monkeypatch.setattr(settings, "vocal_preview_enabled", True, raising=False)
    monkeypatch.setattr(vocal_preview_service, "engine_ready", lambda: False)
    r_unavailable = client.post(
        f"/api/lessons/{lid_v}/practice?section=0&engine=ghm_vocal_v1_preview&mode=freestyle",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    )
    assert r_unavailable.status_code == 503


def test_offline_progress_coexists_with_ai_row(tmp_path, monkeypatch):
    lid, _sha, _mix = _create_lesson_files(tmp_path, with_vocal=True)
    take_bytes = _wav_bytes(_broadband_phrase([(f * 1.12, d) for f, d in _PHRASE], seed=41))
    shifted_hz = _hz_curve([(f * 1.12, d) for f, d in _PHRASE])
    _configure_preview(tmp_path, monkeypatch, pitch_fn=lambda _s: shifted_hz)
    monkeypatch.setattr(vocal_preview_service, "reference_pitch", lambda _b, _s: (_REF_HZ, "e" * 64))
    client, _adm_h, _wid, _wh, _uid, _uh, _beta_id, beta_h = _setup_users(monkeypatch)
    take_id = f"take_{secrets.token_hex(12)}"

    r_ai = client.post(
        f"/api/lessons/{lid}/practice?section=0&take_id={take_id}&engine=ghm_vocal_v1_preview&mode=freestyle",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    )
    assert r_ai.status_code == 200

    r_off = client.post(
        "/api/lessons/offline-progress",
        json=[
            {
                "take_id": take_id,
                "lesson_id": lid,
                "section": 0,
                "score": 82.0,
                "pitch_score": 80.0,
                "rhythm_score": 83.0,
                "stability_score": 84.0,
                "created_at": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
            }
        ],
        headers=beta_h,
    )
    assert r_off.status_code == 200
    assert take_id in r_off.json()["accepted"]

    items = client.get(f"/api/lessons/my-progress?lesson_id={lid}", headers=beta_h).json()["items"]
    engines = {e["engine"] for e in items if e["take_id"] == take_id}
    assert engines == {"classic", "ghm_vocal_v1_preview"}


def test_admin_vocal_preview_switch(tmp_path, monkeypatch):
    from app.database.models import SystemSetting

    _configure_preview(tmp_path, monkeypatch)
    monkeypatch.setattr(settings, "vocal_preview_enabled", False)
    client, admin, _, worker, _, user, _, beta = _setup_users(monkeypatch)
    url = "/api/admin/vocal-preview"
    key = vocal_preview_service.ENABLE_KEY
    for headers in (worker, beta, user):
        assert client.get(url, headers=headers).status_code == 403
        assert client.patch(url, headers=headers, json={"enabled": True}).status_code == 403
    assert client.get(url, headers=admin).json()["enabled"] is False
    with SessionLocal() as db:
        previous = db.get(SystemSetting, key)
        assert previous is None
    try:
        for enabled in (True, False):
            state = client.patch(url, headers=admin, json={"enabled": enabled})
            assert state.status_code == 200
            assert client.get(url, headers=admin).json() == {"enabled": enabled, "ready": enabled}
            engines = client.get("/api/lessons/engines", headers=beta).json()["engines"]
            assert engines[1]["available"] is enabled
            assert engines[0]["available"] is True
        monkeypatch.setattr(vocal_preview_service, "engine_ready", lambda: False)
        assert client.patch(url, headers=admin, json={"enabled": True}).status_code == 503
        assert client.get(url, headers=admin).json()["enabled"] is False
        auth_api._admin_unlocks.clear()
        assert client.patch(url, headers=admin, json={"enabled": True}).status_code == 403
    finally:
        with SessionLocal() as db:
            db.query(SystemSetting).filter_by(key=key).delete()
            db.commit()


def test_review_quarter_missing_bad_sha_invalid_and_valid_weights(tmp_path, monkeypatch):
    monkeypatch.setattr(settings, "models_dir", tmp_path, raising=False)
    shifted_hz = _hz_curve([(f * (2.0 ** (2.5 / 12.0)), d) for f, d in _PHRASE])
    assert vocal_preview_service.review_quarter(_REF_HZ, shifted_hz) is None

    ref_arr = _broadband_phrase(_PHRASE, seed=1)
    ok_arr = _broadband_phrase([(f * (2.0 ** (2.5 / 12.0)), d) for f, d in _PHRASE], seed=9)
    ref_bytes = _wav_bytes(ref_arr)
    state = {"i": 0}

    def _pair_pitch(_samples):
        val = _REF_HZ if state["i"] == 0 else shifted_hz
        state["i"] += 1
        return val

    res_missing = vocal_preview_service.grade_audio(
        ref_bytes, _wav_bytes(ok_arr), speed=1.0, pitch_fn=_pair_pitch
    )
    assert res_missing["metrics"]["score_valid"] is True
    assert res_missing["metrics"]["review_quarter"] is None

    bad_weights = tmp_path / "vocal-yin-73-e14.npz"
    bad_weights.write_bytes(b"corrupted-weights")
    assert vocal_preview_service.review_quarter(_REF_HZ, shifted_hz) is None

    res_weak = vocal_preview_service.grade_audio(ref_bytes, _wav_bytes(np.zeros(8000, dtype=np.float32)))
    assert res_weak["metrics"]["score_valid"] is False
    assert res_weak["metrics"]["review_quarter"] is None

    clipped = np.clip(_synth_phrase(_PHRASE, amp=2.0), -1.0, 1.0)
    assert vocal_preview_service.grade_audio(ref_bytes, _wav_bytes(clipped))["metrics"]["review_quarter"] is None

    bleed = np.concatenate([np.zeros(400, dtype=np.float32), ref_arr[:-400] * 0.9])
    assert vocal_preview_service.grade_audio(ref_bytes, _wav_bytes(bleed))["metrics"]["review_quarter"] is None

    state_flat = {"i": 0}

    def _flat_pair(_samples):
        val = _REF_HZ if state_flat["i"] == 0 else np.full(390, 220.0, dtype=np.float32)
        state_flat["i"] += 1
        return val

    assert vocal_preview_service.grade_audio(ref_bytes, _wav_bytes(ok_arr), pitch_fn=_flat_pair)["metrics"]["review_quarter"] is None

    asc_hz = _hz_curve([(220.0, 0.65), (246.94, 0.65), (277.18, 0.65), (329.63, 0.65), (392.0, 0.65)])
    state_rev = {"i": 0}

    def _rev_pair(_samples):
        val = asc_hz if state_rev["i"] == 0 else asc_hz[::-1].copy()
        state_rev["i"] += 1
        return val

    assert vocal_preview_service.grade_audio(ref_bytes, _wav_bytes(ok_arr), pitch_fn=_rev_pair)["metrics"]["review_quarter"] is None

    raw_models = os.environ.get("HHM_MODELS_DIR", "").strip()
    if raw_models and (Path(raw_models) / "vocal-yin-73-e14.npz").is_file():
        monkeypatch.setattr(settings, "models_dir", Path(raw_models), raising=False)
        part = vocal_preview_service.review_quarter(_REF_HZ, shifted_hz)
        assert part in (0, 1, 2, 3)
        assert vocal_preview_service.review_quarter(np.zeros(200, dtype=np.float32), _REF_HZ) is None


def test_legacy_yin_v1_history_coexists_with_ai73_v1(tmp_path, monkeypatch):
    lid, _sha, _mix = _create_lesson_files(tmp_path, with_vocal=True)
    take_bytes = _wav_bytes(_broadband_phrase([(f * 1.12, d) for f, d in _PHRASE], seed=52))
    shifted_hz = _hz_curve([(f * 1.12, d) for f, d in _PHRASE])
    _configure_preview(tmp_path, monkeypatch, pitch_fn=lambda _s: shifted_hz)
    monkeypatch.setattr(vocal_preview_service, "reference_pitch", lambda _b, _s: (_REF_HZ, "f" * 64))
    client, _adm_h, _wid, _wh, _uid, _uh, beta_id, beta_h = _setup_users(monkeypatch)
    take_id = f"take_{secrets.token_hex(12)}"

    with SessionLocal() as db:
        crud.create_practice_session(
            db,
            beta_id,
            lid,
            0,
            88.0,
            0.0,
            0.0,
            0.0,
            "vocal",
            metrics={
                "take_id": take_id,
                "engine": "ghm_vocal_v1_preview",
                "engine_version": "ghm_vocal_v1_preview_yin_v1",
                "scoring_version": "ghm_vocal_v1_preview_yin_v1",
                "mode": "freestyle",
                "score_valid": True,
            },
            take_id=take_id,
            engine="ghm_vocal_v1_preview",
            engine_version="ghm_vocal_v1_preview_yin_v1",
            mode="freestyle",
        )

    r_new = client.post(
        f"/api/lessons/{lid}/practice?section=0&take_id={take_id}&engine=ghm_vocal_v1_preview&mode=freestyle",
        files={"file": ("take.wav", take_bytes, "audio/wav")},
        headers=beta_h,
    )
    assert r_new.status_code == 200
    assert r_new.json()["engine_version"] == "ghm_vocal_v1_preview_yin_ai73_v1"

    rows = [
        e for e in client.get(f"/api/lessons/my-progress?lesson_id={lid}", headers=beta_h).json()["items"]
        if e["take_id"] == take_id
    ]
    assert len(rows) == 2
    assert {e["engine"] for e in rows} == {"ghm_vocal_v1_preview"}
    assert {e["engine_version"] for e in rows} == {
        "ghm_vocal_v1_preview_yin_v1",
        "ghm_vocal_v1_preview_yin_ai73_v1",
    }
