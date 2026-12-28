import hashlib
import io
import json
import os
import random
import secrets
import time
import uuid
import struct
import wave
import zipfile
from datetime import datetime, timezone

import numpy as np
from fastapi import APIRouter, Depends, File, Form, HTTPException, Response, UploadFile
from fastapi import Header, Query
from sqlalchemy import update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..ai import ace_step_engine, lora_adapter
from ..config import settings
from ..database import crud
from ..database.models import MusicDispatch, MusicSession, SystemSetting, Task
from ..database.session import get_db
from ..services import feature_flags, generator_service, music_dispatch as dispatch
from ..storage import manager
from .auth import require_admin_fresh, require_user

router = APIRouter(prefix="/music/colab", tags=["music_gen"])
ACTIVE = dispatch.PENDING
MANUAL = ("colab_wait", "colab_sent", "colab_ready", "colab_mac")
SETTING = "colab_accepting"
MAX_OUTPUT = 121 * 44100 * 4 + 44


def _user(user_id=Depends(require_user)):
    if not user_id:
        raise HTTPException(401, "Sign in required")
    return user_id


def _accepting(db):
    return settings.auth_required and crud.get_system_setting(db, SETTING) == "1"


def _pending(db):
    return db.query(Task).filter(Task.status.in_(ACTIVE))


def _queue_info(db):
    enabled = dispatch.automatic(db)
    return dict(automatic=enabled, **(dispatch.schedule(int(time.time())) if enabled else {}))


_TRIGGER_PREFIXES = (
    "hue_heritage_vocal, authentic Hue dialect singing",
    "hue_heritage_vocal",
    "hue_heritage_nha_nhac",
    "hue_heritage_solo_instrument",
)


def _clean_prompt(raw: str) -> str:
    text = (raw or "").strip()
    changed = True
    while changed and text:
        changed = False
        lower = text.lower()
        for prefix in _TRIGGER_PREFIXES:
            if lower.startswith(prefix.lower()):
                text = text[len(prefix):].lstrip(" ,:;-")
                changed = True
                break
    return text[:160].strip()


def _summary(row):
    params = json.loads(row.params_json)
    return dict(
        id=row.id,
        kind=row.kind,
        status=row.status,
        mac_only=params.get("mac_only", False),
        duration=params["duration"],
        prompt=_clean_prompt(str(params.get("prompt") or "")),
        error=row.error or "",
        created_at=str(row.created_at),
    )


@router.get("")
def mine(db: Session = Depends(get_db), user=Depends(_user)):
    rows = _pending(db).filter(Task.user_id == user).order_by(Task.created_at).all()
    recent = db.query(Task).filter(
        Task.user_id == user, Task.kind.in_(("generate", "cover")), ~Task.status.in_(ACTIVE),
        Task.params_json.contains('"colab_consent":')
    ).order_by(Task.created_at.desc()).limit(10).all()
    results = []
    for row in recent:
        task = crud.task_to_dict(row)
        result = task["result"]
        task["audio_url"] = generator_service._signed_audio_url(result.get("audio_url", ""), user)
        task["info"] = result.get("info", "")
        results.append(task)
    return dict(accepting=_accepting(db), tasks=[_summary(row) for row in rows], recent=results, **_queue_info(db))


@router.get("/admin")
def dashboard(db: Session = Depends(get_db), admin=Depends(require_admin_fresh)):
    rows = _pending(db).order_by(Task.created_at).limit(100).all()
    now = int(time.time())
    session = dispatch.latest(db)
    info = dict(state=dispatch.state(session, now))
    if session:
        seconds = min(session.closed or now, session.expires, session.heartbeat + dispatch.LEASE) - session.started
        info.update(last_signal=dispatch.clock(session.heartbeat), expires=dispatch.clock(session.expires),
                    completed=session.completed, seconds=seconds, rate=session.rate,
                    estimated_cu=round(seconds * session.rate / 3600, 3))
    packets = db.query(MusicDispatch.slot, MusicDispatch.packet).join(Task).filter(
        Task.status.in_((*ACTIVE, "queued", "running"))).distinct().count()
    local = dispatch.ordered(db).filter(Task.status.in_(("queued", "running", "error"))).limit(20).all()
    return dict(accepting=_accepting(db), tasks=[_summary(row) for row in rows + [r for r, _ in local]],
                packets=packets, session=info, **_queue_info(db))


@router.post("/mode")
def mode(enabled: bool, db: Session = Depends(get_db), admin=Depends(require_admin_fresh)):
    if enabled and not settings.auth_required:
        raise HTTPException(409, "Authentication required")
    crud.set_system_setting(db, SETTING, "1" if enabled else "0")
    return dict(accepting=_accepting(db))


def _wav(data, duration, output=False):
    try:
        with wave.open(io.BytesIO(data)) as stream:
            frames = stream.getnframes()
            rate = stream.getframerate()
            if stream.getnchannels() != 2 or rate != 44100 or stream.getsampwidth() != 2:
                raise ValueError
            if not 10 * rate <= frames <= (121 if output else 78) * rate:
                raise ValueError
            if abs(frames / rate - duration) > (1 if output else 0.5):
                raise ValueError
            pcm = stream.readframes(frames)
            if len(pcm) != 4 * frames:
                raise ValueError
            samples = np.frombuffer(pcm, dtype="<i2")
            if not samples.any() or (output and (samples.max() >= 32767 or samples.min() <= -32768)):
                raise ValueError
    except (wave.Error, EOFError, ValueError, OverflowError, struct.error):
        raise HTTPException(422, "Invalid WAV or duration") from None
    clean = io.BytesIO()
    with wave.open(clean, "wb") as target:
        target.setparams((2, 2, 44100, frames, "NONE", "NONE"))
        target.writeframes(pcm)
    return clean.getvalue()


@router.post("")
async def submit(prompt: str = Form(..., max_length=1000), duration: int = Form(..., ge=10, le=120),
                 consent: bool = Form(False), mac_only: bool = Form(False), lyrics: str = Form("", max_length=4000),
                 seed: int = Form(0, ge=0, le=2147483647), file: UploadFile | None = File(None),
                 idempotency_key: uuid.UUID | None = Header(None),
                 user=Depends(_user), db: Session = Depends(get_db),
                 feature=Depends(feature_flags.require_feature_enabled("creation_enabled"))):
    if consent == mac_only or not prompt.strip():
        raise HTTPException(422, "Consent and prompt required")
    audio = None
    if file:
        audio = _wav(await manager.read_upload_limited(file, manager.MAX_ANALYSIS_BYTES), duration)
    tid = str(uuid.uuid4())
    fingerprint = ""
    if idempotency_key:
        tid = str(uuid.uuid5(uuid.NAMESPACE_URL, f"hhm:colab:{user}:{idempotency_key}"))
        fields = json.dumps([prompt, duration, consent, mac_only, lyrics, seed]).encode()
        fingerprint = hashlib.sha256(fields + (audio or b"")).hexdigest()
        prior = db.get(Task, tid)
        if prior:
            if prior.user_id != user or json.loads(prior.params_json).get("fingerprint") != fingerprint:
                raise HTTPException(409, "Conflicting music request")
            return _summary(prior)
    if not _accepting(db) or mac_only and not dispatch.automatic(db):
        raise HTTPException(409, "Colab closed")
    enabled = db.execute(update(SystemSetting).where(
        SystemSetting.key == SETTING, SystemSetting.value == "1"
    ).values(value="1"))
    if not enabled.rowcount:
        raise HTTPException(409, "Colab closed")
    if mac_only and not dispatch.automatic(db):
        raise HTTPException(409, "Automatic queue closed")
    if db.query(Task).filter(Task.user_id == user, Task.status.in_((*ACTIVE, "queued", "running")),
                             Task.params_json.contains('"colab_consent":')).count() >= 5:
        raise HTTPException(429, "Queue full")
    lyrics = lyrics.strip()
    instrumental = generator_service._is_instrumental_request({}, lyrics)
    params = dict(prompt=generator_service._prepend_trigger_tag(prompt.strip(), {}, instrumental),
                  duration=duration, seed=seed or random.randint(1, 2147483647),
                  lyrics="[Instrumental]" if instrumental else lyrics, colab_consent=consent, mac_only=mac_only,
                  lora=lora_adapter.GHM_V1_PREVIEW_NAME, strength=1.0)
    if fingerprint:
        params["fingerprint"] = fingerprint
    row = Task(id=tid, user_id=user, kind="cover" if audio else "generate",
               status="colab_mac" if mac_only else "colab_wait", created_at=datetime.now(timezone.utc), params_json=json.dumps(params))
    source = manager.colab_source(row.id)
    try:
        if audio:
            source.write_bytes(audio)
        db.add(row)
        if mac_only:
            db.flush()
            db.add(MusicDispatch(task_id=row.id, slot=int(time.time()), packet=0, position=0))
        db.commit()
    except IntegrityError:
        db.rollback()
        source.unlink(missing_ok=True)
        if idempotency_key:
            prior = db.get(Task, tid)
            if prior and prior.user_id == user and json.loads(prior.params_json).get("fingerprint") == fingerprint:
                return _summary(prior)
        raise HTTPException(409, "Conflicting music request") from None
    except Exception:
        source.unlink(missing_ok=True)
        raise
    return _summary(row)


@router.post("/export")
def export_batch(ids: list[uuid.UUID], db: Session = Depends(get_db), admin=Depends(require_admin_fresh)):
    if not 1 <= len(ids) <= 5 or len(set(ids)) != len(ids):
        raise HTTPException(422, "Select 1-5 jobs")
    batch = io.BytesIO()
    jobs = []
    with zipfile.ZipFile(batch, "w") as archive:
        for value in ids:
            tid = str(value)
            if db.query(Task).filter(Task.status.in_(MANUAL), Task.id == tid).update({"status": "colab_sent"}) != 1:
                raise HTTPException(409, "Job unavailable")
            row = db.get(Task, tid)
            params = json.loads(row.params_json)
            if params.get("colab_consent") is not True:
                raise HTTPException(403, "Missing consent")
            job = {key: params[key] for key in ("prompt", "lyrics", "duration", "seed")}
            job.update(id=tid, task="cover" if row.kind == "cover" else "text2music")
            if row.kind == "cover":
                source = manager.colab_source(tid)
                if not source.is_file():
                    raise HTTPException(409, "Missing source")
                archive.writestr(tid + ".wav", source.read_bytes())
            jobs.append(job)
        archive.writestr("jobs.json", json.dumps(jobs, ensure_ascii=False))
    db.commit()
    return Response(batch.getvalue(), media_type="application/zip", headers={"Cache-Control": "no-store"})


@router.post("/result")
async def receive(file: UploadFile = File(...), db: Session = Depends(get_db), admin=Depends(require_admin_fresh)):
    try:
        tid = str(uuid.UUID((file.filename or "").removesuffix(".wav")))
    except ValueError:
        raise HTTPException(422, "Expected job ID.wav") from None
    data = await manager.read_upload_limited(file, MAX_OUTPUT)
    dispatch.lock(db)
    return save_result(db, tid, data)


def save_result(db, tid, data, session=None, attempt=None):
    expected = "colab_gpu" if session else "colab_sent"
    row = db.get(Task, tid)
    if session:
        item = db.get(MusicDispatch, tid)
        if not item or item.session_id != session.id or item.attempt != attempt:
            raise HTTPException(409, "Invalid attempt")
    if not row or row.kind not in ("cover", "generate") or row.status not in (expected, "done"):
        raise HTTPException(409, "Job unavailable")
    params = json.loads(row.params_json)
    if not params.get("colab_consent") or not row.user_id or row.user_id.startswith("deleted:"):
        raise HTTPException(409, "Wrong job")
    data = _wav(data, params["duration"], output=True)
    digest = hashlib.sha256(data).hexdigest()
    if row.status == "done":
        if json.loads(row.result_json).get("colab_sha256") == digest:
            return _summary(row)
        raise HTTPException(409, "Different result")
    result = dict(audio_url=f"/api/music/generated/{tid}.wav", info="Colab · GHM V1 Preview", colab_sha256=digest)
    if session:
        if not item.claimed_at:
            raise HTTPException(409, "Input not delivered")
        session.completed += 1
    changed = db.query(Task).filter_by(id=tid, status=expected).update(
        dict(status="done", result_json=json.dumps(result), finished_at=datetime.now(timezone.utc)))
    if not changed:
        raise HTTPException(409, "Job changed")
    dest = manager.generated_dir() / f"{tid}.wav"
    temp = dest.with_suffix(".part")
    try:
        temp.write_bytes(data)
        os.replace(temp, dest)
        db.commit()
    except Exception:
        temp.unlink(missing_ok=True)
        dest.unlink(missing_ok=True)
        raise
    manager.colab_source(tid).unlink(missing_ok=True)
    generator_service._notify_task_update(tid)
    return _summary(row)


def _dispatch_to_mac(db: Session, task_id: uuid.UUID):
    dispatch.lock(db)
    tid = str(task_id)
    row = db.get(Task, tid)
    if not row or row.kind not in ("generate", "cover"):
        raise HTTPException(404, "Job not found")
    if row.status in ("queued", "running"):
        raise HTTPException(409, "Task is already queued or running on Mac")
    if row.status == "colab_gpu":
        raise HTTPException(409, "Task is currently processing on Colab GPU")
    if row.status not in (*MANUAL, "error"):
        raise HTTPException(409, "Job unavailable")
    reason = dispatch.invalid_reason(row, local=True)
    if reason is not None:
        row.status = "error"
        row.error = reason
        row.finished_at = crud._utc_now()
        item = db.get(MusicDispatch, tid)
        if item is not None:
            db.delete(item)
        db.commit()
        generator_service._notify_task_update(tid)
        raise HTTPException(400, reason)
    if not lora_adapter.resolve(lora_adapter.GHM_V1_PREVIEW_NAME) or not ace_step_engine.api_available():
        raise HTTPException(503, "Mac AI offline")
    with generator_service.TASKS_LOCK:
        active = generator_service.TASKS.get(tid)
        if active and active.get("status") in ("queued", "running"):
            raise HTTPException(409, "Task is already queued or running on Mac")
    prev_status = row.status
    prev_error = row.error
    prev_finished = row.finished_at
    changed = db.query(Task).filter(
        Task.id == tid, Task.status.in_((*MANUAL, "error"))
    ).update({"status": "queued", "error": "", "finished_at": None})
    if changed != 1:
        raise HTTPException(409, "Job unavailable")
    item = db.get(MusicDispatch, tid)
    if item:
        item.mac_attempts += 1
    db.expire(row)
    row = db.get(Task, tid)
    entry = dispatch.mac_entry(row)
    db.commit()
    try:
        generator_service.enqueue(entry)
    except Exception:
        db.query(Task).filter_by(id=tid, status="queued").update(
            {"status": prev_status, "error": prev_error, "finished_at": prev_finished}
        )
        db.commit()
        raise
    generator_service._notify_task_update(tid)
    return {"status": "queued", "id": tid, "dispatched": True}


@router.post("/{task_id}/mac")
def fallback(task_id: uuid.UUID, db: Session = Depends(get_db), admin=Depends(require_admin_fresh)):
    return _dispatch_to_mac(db, task_id)


@router.post("/schedule")
def schedule(enabled: bool, db: Session = Depends(get_db), admin=Depends(require_admin_fresh)):
    dispatch.lock(db)
    if enabled and not settings.auth_required:
        raise HTTPException(409, "Authentication required")
    if not enabled:
        close_session(db)
    crud.set_system_setting(db, dispatch.AUTOMATIC, "1" if enabled else "0")
    return _queue_info(db)


def close_session(db):
    session = dispatch.latest(db)
    if session and not session.closed:
        session.closed = int(time.time())
        session.digest = ""
        for row, item in dispatch.ordered(db).filter(Task.status.in_(("colab_gpu", "colab_ready"))):
            row.status = "colab_mac"
            item.attempt = ""


@router.post("/session")
def start_session(response: Response, rate: float = Query(gt=0, le=1000), minutes: int = Query(30, ge=1, le=60),
                  packets: int = Query(3, ge=1, le=20), db: Session = Depends(get_db),
                  admin=Depends(require_admin_fresh)):
    dispatch.lock(db)
    now = int(time.time())
    if not dispatch.automatic(db) or dispatch.state(dispatch.latest(db), now) in ("loading", "ready", "busy"):
        raise HTTPException(409, "Check schedule or active session")
    close_session(db)
    db.flush()
    for row, item in dispatch.ordered(db).filter(Task.status == "colab_mac", MusicDispatch.mac_attempts == 0):
        if dispatch.valid(row) and not item.session_id:
            row.status = "colab_ready"
    secret = secrets.token_urlsafe(32)
    db.add(MusicSession(digest=hashlib.sha256(secret.encode()).hexdigest(), started=now,
                        expires=now + minutes * 60, heartbeat=now, state="loading", rate=rate, remaining=packets))
    db.commit()
    response.headers["Cache-Control"] = "no-store"
    return dict(key=secret)


@router.post("/stop")
def stop_session(db: Session = Depends(get_db), admin=Depends(require_admin_fresh)):
    dispatch.lock(db)
    close_session(db)
    db.commit()
    return dict(state="closed")


def worker(db: Session = Depends(get_db), authorization: str = Header("")):
    dispatch.lock(db)
    session = dispatch.latest(db)
    now = int(time.time())
    digest = hashlib.sha256(authorization.removeprefix("Bearer ").encode()).hexdigest()
    if (not dispatch.automatic(db) or not authorization.startswith("Bearer ") or not session
            or not secrets.compare_digest(session.digest, digest)
            or dispatch.state(session, now) not in ("loading", "ready", "busy")):
        raise HTTPException(401, "Inactive session")
    session.heartbeat = now
    return session


@router.post("/worker/close")
def finish(db: Session = Depends(get_db), session=Depends(worker)):
    close_session(db)
    db.commit()
    return dict(state="closed")


@router.post("/worker/pulse")
def pulse(db: Session = Depends(get_db), session=Depends(worker)):
    seconds = session.expires - session.heartbeat
    db.commit()
    return dict(seconds=seconds)


@router.post("/worker/claim")
def claim(db: Session = Depends(get_db), session=Depends(worker)):
    active = dispatch.ordered(db).filter(Task.status == "colab_gpu", MusicDispatch.session_id == session.id)
    group = active.all()
    if not group and session.remaining:
        ready = dispatch.ordered(db).filter(Task.status == "colab_ready")
        first = ready.first()
        if first:
            head = first[1]
            group = ready.filter(MusicDispatch.slot == head.slot, MusicDispatch.packet == head.packet).all()
            session.remaining -= 1
            for row, item in group:
                item.session_id = session.id
                item.attempt = str(uuid.uuid4())
                row.status = "colab_gpu"
    session.state = "busy" if group else "ready"
    jobs = [dict(id=row.id, attempt=item.attempt) for row, item in group]
    db.commit()
    for job in jobs:
        generator_service._notify_task_update(job["id"])
    return dict(jobs=jobs)


@router.post("/worker/input")
def job_input(task_id: uuid.UUID, attempt: uuid.UUID, db: Session = Depends(get_db), session=Depends(worker)):
    item = db.get(MusicDispatch, str(task_id))
    row = db.get(Task, str(task_id))
    if (not item or item.session_id != session.id or item.attempt != str(attempt)
            or row.status != "colab_gpu" or not dispatch.valid(row)):
        raise HTTPException(409, "Job unavailable")
    params = json.loads(row.params_json)
    job = {key: params[key] for key in ("prompt", "lyrics", "duration", "seed")}
    job.update(id=row.id, task="cover" if row.kind == "cover" else "text2music")
    batch = io.BytesIO()
    with zipfile.ZipFile(batch, "w") as archive:
        if row.kind == "cover":
            archive.writestr(row.id + ".wav", manager.colab_source(row.id).read_bytes())
        archive.writestr("jobs.json", json.dumps([job]))
    item.claimed_at = session.heartbeat
    db.commit()
    generator_service._notify_task_update(job["id"])
    return Response(batch.getvalue(), media_type="application/zip", headers={"Cache-Control": "no-store"})


@router.post("/worker/result")
def worker_result(task_id: uuid.UUID, attempt: uuid.UUID, digest: str = Form(...), file: UploadFile = File(...),
                  db: Session = Depends(get_db), session=Depends(worker)):
    data = file.file.read(MAX_OUTPUT + 1)
    if len(data) > MAX_OUTPUT or hashlib.sha256(data).hexdigest() != digest:
        raise HTTPException(422, "Invalid upload")
    return save_result(db, str(task_id), data, session, str(attempt))


@router.post("/{task_id}/retry")
def retry(task_id: uuid.UUID, db: Session = Depends(get_db), admin=Depends(require_admin_fresh)):
    return _dispatch_to_mac(db, task_id)
