from typing import List, Optional
import asyncio
import hashlib
import json
import logging
import math
import re
import secrets
import threading
import time

from fastapi import APIRouter, UploadFile, File, Depends, HTTPException, Request
from fastapi.responses import FileResponse, Response
from datetime import datetime, timezone, timedelta
from pydantic import BaseModel, ConfigDict, Field, AwareDatetime
from sqlalchemy.dialects.sqlite import insert
from ..database.models import OfflineProgress, PracticeSession
from sqlalchemy.orm import Session
from ..rate_limit import RATE_LIMIT_DETAIL, RATE_LIMIT_HEADERS

from ..config import SERVER_DIR, settings
from ..database.session import acquire_write_slot, get_db
from ..database import crud
from ..services import (
    compare_service,
    feature_flags,
    heritage_service,
    lesson_service,
    scale_service,
    user_inflight,
    vocal_preview_service,
)
from ..storage import manager
from ..audio_access import require_audio_access, verify_path
from .auth import require_user, resolve_bearer_user, require_admin, require_admin_fresh

router = APIRouter(prefix="/lessons", tags=["lessons"])
MAX_BYTES = manager.MAX_ANALYSIS_BYTES
PRACTICE_CLIPS = (SERVER_DIR / ".env").resolve().with_name("practice_clips.json")


def _clip_catalog(*, lesson_only=False):
    path = PRACTICE_CLIPS.with_name("lesson_only_clips.json") if lesson_only else PRACTICE_CLIPS
    try:
        catalog = json.loads(path.read_text(encoding="utf-8"))
        return catalog if isinstance(catalog, dict) else {}
    except (OSError, ValueError):
        return {}


def _approved_clips(item):
    if lesson_service.is_instrumental_item(item):
        return {}
    clips = _clip_catalog(lesson_only=item.visibility != "public").get(item.id)
    return clips if isinstance(clips, dict) else {}


def _shared_lesson(item):
    approved = _approved_clips(item)
    if not approved:
        return None
    lesson = lesson_service._try_cached_lesson(item)
    if not lesson or {str(s["index"]) for s in lesson["sections"]} != set(approved):
        return None
    return lesson


@router.get("/{lesson_id}/sections/{section}/practice.wav")
def practice_clip(lesson_id: str, section: int, db: Session = Depends(get_db)):
    item = crud.get_item(db, lesson_id)
    expected = _approved_clips(item).get(str(section)) if item else None
    if not expected:
        raise HTTPException(status_code=404, detail="practice clip unavailable")
    lesson = lesson_service._try_cached_lesson(item)
    if not lesson or not any(s["index"] == section for s in lesson["sections"]):
        raise HTTPException(status_code=404, detail="practice clip unavailable")
    path = lesson_service.lessons_dir() / (item.sha256 or item.id) / f"{section:02d}.wav"
    try:
        data = path.read_bytes()
    except OSError:
        raise HTTPException(status_code=404, detail="practice clip unavailable")
    if hashlib.sha256(data).hexdigest() != expected:
        raise HTTPException(status_code=404, detail="practice clip unavailable")
    return Response(data, media_type="audio/wav", headers={"Cache-Control": "private, no-store"})


def _lesson_audio_guard(request: Request, item, db: Session):
    user = resolve_bearer_user(request, db)
    if user is not None:
        if not crud.can_view_item(item, user):
            raise HTTPException(status_code=404, detail="not found")
        return
    if not settings.auth_required:
        if (getattr(item, "visibility", None) or "public") != "public":
            raise HTTPException(status_code=404, detail="not found")
        return
    scope = f"vis:{getattr(item, 'visibility', None) or 'public'}"
    if not verify_path(request.url.path, request.query_params.get("e"), request.query_params.get("s"), scope=scope):
        raise HTTPException(status_code=401, detail="authentication or signed url required")


def _load_item(lesson_id: str):
    from ..database.session import SessionLocal

    db = SessionLocal()
    try:
        return crud.get_item(db, lesson_id)
    finally:
        db.close()


def _section_exists(item, section: int) -> bool:
    try:
        lesson = lesson_service.get_lesson(item)
    except ValueError:
        return False
    return any(s["index"] == section for s in lesson.get("sections", []))


@router.post("/{lesson_id}/sections/{section}/sample.wav")
async def upload_lesson_sample(
    request: Request,
    lesson_id: str,
    section: int,
    file: UploadFile = File(...),
    admin_id: str = Depends(require_admin_fresh),
):
    if manager.content_length_exceeds(request, MAX_BYTES):
        raise HTTPException(status_code=413, detail="file too large")
    data = await manager.read_upload_limited(file, MAX_BYTES)

    def _validate_and_save():
        item = _load_item(lesson_id)
        if not item:
            return None, "lesson not found", 404
        if not _section_exists(item, section):
            return None, "section not found", 404
        try:
            manager.save_lesson_sample(item.sha256 or item.id, section, data)
        except ValueError as e:
            msg = str(e)
            if "too large" in msg:
                return None, "file too large", 413
            return None, msg, 400
        return item.sha256 or item.id, None, 200

    sha_key, err, status = await asyncio.to_thread(_validate_and_save)
    if err:
        raise HTTPException(status_code=status, detail=err)
    if sha_key:
        compare_service.invalidate_reference(f"lesson:{sha_key}:{section}:")
    from .. import security_log

    security_log.security_event("lesson_sample_uploaded", admin=admin_id, lesson=lesson_id, section=section, size=len(data))
    return {"saved": True, "section": section, "size": len(data)}


@router.get("/{lesson_id}/sections/{section}/sample.wav")
def get_lesson_sample(request: Request, lesson_id: str, section: int, db: Session = Depends(get_db)):
    item = crud.get_item(db, lesson_id)
    if not item:
        raise HTTPException(status_code=404, detail="lesson not found")
    _lesson_audio_guard(request, item, db)
    path = manager.lesson_sample_path(item.sha256 or item.id, section)
    if not path.exists():
        raise HTTPException(status_code=404, detail="sample not found")
    return FileResponse(path, media_type="audio/wav")


@router.get("/{lesson_id}/sections/{section}/audio.wav")
def get_lesson_section_audio(request: Request, lesson_id: str, section: int, db: Session = Depends(get_db)):
    item = crud.get_item(db, lesson_id)
    if not item:
        raise HTTPException(status_code=404, detail="lesson not found")
    _lesson_audio_guard(request, item, db)
    if not feature_flags.is_heritage_audio_public(db):
        raise HTTPException(status_code=403, detail="heritage audio hidden for copyright protection")
    sha = item.sha256 or item.id
    path = manager.lesson_sample_path(sha, section)
    if not path.exists():
        try:
            path = lesson_service.section_wav(item, section)
        except ValueError:
            raise HTTPException(status_code=404, detail="section audio not found")
    if path is None or not path.exists():
        raise HTTPException(status_code=404, detail="section audio not found")
    return FileResponse(path, media_type="audio/wav", headers={"Cache-Control": "private, no-cache"})


@router.get("/{lesson_id}/sections/{section}/local-audio.wav")
def get_lesson_section_local_audio(request: Request, lesson_id: str, section: int, db: Session = Depends(get_db)):
    item = crud.get_item(db, lesson_id)
    if not item:
        raise HTTPException(status_code=404, detail="lesson not found")
    _lesson_audio_guard(request, item, db)
    has_browser_headers = bool(
        request.headers.get("origin")
        or request.headers.get("sec-fetch-mode")
        or request.headers.get("sec-fetch-site")
    )
    is_native = request.headers.get("x-hue-client", "").strip().lower() == "native-app" and not has_browser_headers
    if not feature_flags.is_heritage_audio_public(db) and not is_native:
        raise HTTPException(status_code=403, detail="heritage audio hidden for copyright protection")
    sha = item.sha256 or item.id
    path = manager.lesson_sample_path(sha, section)
    if not path.exists():
        try:
            path = lesson_service.section_wav(item, section)
        except ValueError:
            raise HTTPException(status_code=404, detail="section audio not found")
    if path is None or not path.exists():
        raise HTTPException(status_code=404, detail="section audio not found")
    return FileResponse(path, media_type="audio/wav", headers={"Cache-Control": "private, no-store"})


@router.get("/{lesson_id}/sections/{section}/admin-audio.wav")
def get_lesson_section_admin_audio(
    lesson_id: str,
    section: int,
    admin_id: str = Depends(require_admin),
    db: Session = Depends(get_db),
):
    item = crud.get_item(db, lesson_id)
    if not item:
        raise HTTPException(status_code=404, detail="lesson not found")
    sha = item.sha256 or item.id
    path = manager.lesson_sample_path(sha, section)
    if not path.exists():
        try:
            path = lesson_service.section_wav(item, section)
        except ValueError:
            raise HTTPException(status_code=404, detail="section audio not found")
    if path is None or not path.exists():
        raise HTTPException(status_code=404, detail="section audio not found")
    return FileResponse(path, media_type="audio/wav", headers={"Cache-Control": "private, no-store"})


@router.delete("/{lesson_id}/sections/{section}/sample.wav")
def delete_lesson_sample(lesson_id: str, section: int, admin_id: str = Depends(require_admin_fresh)):
    item = _load_item(lesson_id)
    if not item:
        raise HTTPException(status_code=404, detail="lesson not found")
    removed = manager.delete_lesson_sample(item.sha256 or item.id, section)
    compare_service.invalidate_reference(f"lesson:{item.sha256 or item.id}:{section}:")
    from .. import security_log

    security_log.security_event("lesson_sample_deleted", admin=admin_id, lesson=lesson_id, section=section, removed=removed)
    return {"deleted": removed, "section": section}


@router.get("")
def list_lessons(request: Request, db: Session = Depends(get_db), include_practice_clips: bool = False):
    viewer = resolve_bearer_user(request, db)
    items = crud.get_creation_tunes(db, viewer=viewer)
    lessons = [s for s in (lesson_service.lesson_summary(it) for it in items) if s is not None]
    if not lessons:
        items = crud.list_items(db, limit=100, viewer=viewer)
        lessons = [s for s in (lesson_service.lesson_summary(it) for it in items) if s is not None]
    if include_practice_clips:
        listed = {entry["id"] for entry in lessons}
        for lesson_id in _clip_catalog(lesson_only=True):
            if lesson_id in listed:
                continue
            item = crud.get_item(db, lesson_id)
            if not item or not _shared_lesson(item):
                continue
            summary = lesson_service.lesson_summary(item)
            if summary:
                summary["artist"] = ""
                lessons.append(summary)
    return sorted(lessons, key=lambda entry: entry.get("lyrics_only", False))


@router.get("/scales")
def list_scales():
    return scale_service.list_scales()


@router.get("/scales/{scale_id}/reference.wav")
def scale_reference(scale_id: str, transpose: int = 0, access=Depends(require_audio_access)):
    try:
        wav = scale_service.reference_wav(scale_id, transpose)
    except ValueError:
        raise HTTPException(status_code=404, detail="unknown scale")
    return Response(content=wav, media_type="audio/wav", headers={"Cache-Control": "public, max-age=86400"})


@router.post("/scales/{scale_id}/practice")
async def practice_scale(
    request: Request,
    scale_id: str,
    file: UploadFile = File(...),
    transpose: int = 0,
    octave_normalize: bool = True,
    user_id: Optional[str] = Depends(require_user),
):
    if manager.content_length_exceeds(request, MAX_BYTES):
        raise HTTPException(status_code=413, detail="file too large")
    data = await manager.read_upload_limited(file, MAX_BYTES)
    if not manager.is_valid_audio_magic(data):
        raise HTTPException(status_code=400, detail="invalid audio format")
    _practice_slot_acquire(user_id)
    try:
        if octave_normalize:
            return await user_inflight.run_dsp(scale_service.practice_scale, scale_id, data, transpose)
        return await user_inflight.run_dsp(scale_service.practice_scale, scale_id, data, transpose, False)
    except ValueError as e:
        msg = str(e)
        if msg == "unknown scale":
            raise HTTPException(status_code=404, detail="unknown scale")
        if "empty contour" in msg:
            raise HTTPException(status_code=400, detail="empty pitch contour (silence or unvoiced audio)")
        raise HTTPException(status_code=400, detail="wav decode failed")
    finally:
        _practice_slot_release(user_id)


PRACTICE_MIDI_NAME = re.compile(r"^practice_[A-Za-z0-9]{8,32}(_\d+_\d{10})?\.mid$")
PRACTICE_MAX_INFLIGHT_PER_USER = 2
_PRACTICE_INFLIGHT: dict = {}
_PRACTICE_INFLIGHT_LOCK = threading.Lock()


def _practice_slot_acquire(user_id: Optional[str]) -> None:
    if not user_id:
        return
    limit = max(1, int(getattr(settings, "heavy_inflight_per_user", PRACTICE_MAX_INFLIGHT_PER_USER)))
    with _PRACTICE_INFLIGHT_LOCK:
        current = _PRACTICE_INFLIGHT.get(user_id, 0)
        if current >= limit:
            raise HTTPException(status_code=429, detail=RATE_LIMIT_DETAIL, headers=RATE_LIMIT_HEADERS)
        _PRACTICE_INFLIGHT[user_id] = current + 1


def _practice_slot_release(user_id: Optional[str]) -> None:
    if not user_id:
        return
    with _PRACTICE_INFLIGHT_LOCK:
        remaining = _PRACTICE_INFLIGHT.get(user_id, 0) - 1
        if remaining <= 0:
            _PRACTICE_INFLIGHT.pop(user_id, None)
        else:
            _PRACTICE_INFLIGHT[user_id] = remaining


@router.get("/practice-midi/{name}")
def download_practice_midi(
    name: str,
    request: Request,
    db: Session = Depends(get_db),
):
    if not PRACTICE_MIDI_NAME.fullmatch(name):
        raise HTTPException(status_code=400, detail="bad filename")
    session = crud.get_practice_session_by_midi(db, name)
    viewer = resolve_bearer_user(request, db)
    if viewer is not None:
        if session is not None and session.user_id and viewer.id != session.user_id and not crud.is_admin_user(viewer):
            raise HTTPException(status_code=404, detail="not found")
        if session is None and settings.auth_required:
            raise HTTPException(status_code=404, detail="not found")
    elif settings.auth_required:
        scope = f"pm:{session.user_id}" if (session is not None and session.user_id) else ""
        if not verify_path(request.url.path, request.query_params.get("e"), request.query_params.get("s"), scope=scope):
            raise HTTPException(status_code=401, detail="authentication or signed url required")
        if session is None:
            raise HTTPException(status_code=404, detail="not found")
    path = manager.midi_dir() / name
    if not path.exists():
        raise HTTPException(status_code=404, detail="not found")
    return FileResponse(path, media_type="audio/midi")


class OfflineScore(BaseModel):
    model_config = ConfigDict(extra="forbid", allow_inf_nan=False)
    take_id: str = Field(pattern=r"^[a-zA-Z0-9_-]{12,64}$")
    lesson_id: str = Field(pattern=r"^[a-zA-Z0-9_-]{1,64}$")
    section: int = Field(ge=0, le=9999)
    score: float = Field(ge=0, le=100)
    pitch_score: float = Field(ge=0, le=100)
    rhythm_score: float = Field(ge=0, le=100)
    stability_score: float = Field(ge=0, le=100)
    created_at: AwareDatetime


@router.post("/offline-progress")
def sync_offline_progress(
    entries: List[OfflineScore],
    user_id: Optional[str] = Depends(require_user),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    if not user_id:
        raise HTTPException(status_code=401, detail="authentication required")
    if not 1 <= len(entries) <= 120:
        raise HTTPException(status_code=422, detail="invalid batch size")
    viewer = crud.get_user_by_id(db, user_id)
    allowed = set()
    for lesson_id in {e.lesson_id for e in entries}:
        item = crud.get_item(db, lesson_id)
        if item and (crud.can_view_item(item, viewer) or _shared_lesson(item)):
            allowed.add(lesson_id)
    accepted = []
    now = datetime.now(timezone.utc)
    for entry in entries:
        if entry.lesson_id not in allowed or entry.created_at > now + timedelta(minutes=5):
            continue
        if db.get(PracticeSession, crud.practice_take_id(user_id, entry.take_id)):
            accepted.append(entry.take_id)
            continue
        values = entry.model_dump()
        values["created_at"] = entry.created_at.astimezone(timezone.utc).replace(tzinfo=None)
        db.execute(insert(OfflineProgress).values(user_id=user_id, **values).on_conflict_do_nothing())
        accepted.append(entry.take_id)
    rows = db.query(OfflineProgress).filter_by(user_id=user_id)
    stale = rows.order_by(OfflineProgress.created_at.desc(), OfflineProgress.take_id.desc()).offset(500).all()
    for row in stale:
        db.delete(row)
    db.commit()
    return {"accepted": accepted}


@router.get("/my-progress")
def my_progress(
    lesson_id: str = "",
    limit: int = 100,
    user_id: Optional[str] = Depends(require_user),
    db: Session = Depends(get_db),
):
    utc_now = time.gmtime()
    utc_today = time.strftime("%Y-%m-%d", utc_now)
    utc_iso = time.strftime("%Y-%m-%dT%H:%M:%S", utc_now)
    if not user_id:
        return {"items": [], "server_history": False, "server_today": utc_today, "server_utc_now": utc_iso}
    rows = crud.list_practice_sessions(db, user_id, lesson_id or None, limit=limit)
    limit = max(1, min(limit, 500))
    offline = db.query(OfflineProgress).filter_by(user_id=user_id)
    if lesson_id:
        offline = offline.filter_by(lesson_id=lesson_id)
    items = [crud.practice_session_to_dict(r) for r in rows]
    ps_ids = {r.id for r in rows}
    seen_take_ids = set()
    for row in offline.order_by(OfflineProgress.created_at.desc(), OfflineProgress.take_id.desc()).limit(limit):
        if row.take_id in seen_take_ids or crud.practice_take_id(user_id, row.take_id) in ps_ids:
            continue
        seen_take_ids.add(row.take_id)
        items.append({
            "take_id": row.take_id, "lesson_id": row.lesson_id, "section": row.section,
            "score": row.score, "pitch_score": row.pitch_score, "rhythm_score": row.rhythm_score,
            "stability_score": row.stability_score, "created_at": str(row.created_at),
            "reference": "local_offline",
            "engine": vocal_preview_service.CLASSIC_ENGINE_ID,
            "engine_version": vocal_preview_service.CLASSIC_ENGINE_VERSION,
            "mode": "standard",
            "score_valid": True,
        })
    items.sort(key=lambda entry: entry["created_at"], reverse=True)
    return {
        "items": items[:limit],
        "server_history": True,
        "server_today": utc_today,
        "server_utc_now": utc_iso,
    }


def _user_can_use_ai_preview(user) -> bool:
    return (
        user is not None
        and getattr(user, "active", 1) != 0
        and (
            crud.is_admin_user(user)
            or (user.role or "user") == "worker"
            or bool(getattr(user, "is_beta", 0))
        )
    )


class _AiReferenceMissingError(Exception):
    pass


@router.get("/engines")
def list_scoring_engines(request: Request, db: Session = Depends(get_db)):
    viewer = resolve_bearer_user(request, db)
    engines = [
        {
            "id": vocal_preview_service.CLASSIC_ENGINE_ID,
            "version": vocal_preview_service.CLASSIC_ENGINE_VERSION,
            "available": True,
            "modes": ["standard", "freestyle"],
            "speed_min": 0.4,
            "speed_max": 1.5,
        }
    ]
    if _user_can_use_ai_preview(viewer):
        engines.append(
            {
                "id": vocal_preview_service.ENGINE_ID,
                "version": vocal_preview_service.ENGINE_VERSION,
                "available": vocal_preview_service.is_available(db),
                "modes": ["freestyle"],
                "speed_min": vocal_preview_service.SPEED_MIN,
                "speed_max": vocal_preview_service.SPEED_MAX,
            }
        )
    return {"default": vocal_preview_service.CLASSIC_ENGINE_ID, "engines": engines}


class SectionEditItem(BaseModel):
    start: float
    end: float
    lyrics: str = ""


class UpdateSectionsRequest(BaseModel):
    sections: List[SectionEditItem]
    practice_video_id: Optional[str] = None


def _enrich_lesson_detail(lesson: dict, item, db: Session, *, admin_playback: bool = False) -> dict:
    lesson_id = item.id
    lyrics_text = "\n".join(lesson_service.clean_lyric_lines(item.lyrics_with_ornaments or item.lyrics or ""))
    sha = item.sha256 or item.id
    contour = lesson.get("contour") or {}
    c_times = contour.get("times", [])
    c_f0 = contour.get("f0", [])
    public_audio = feature_flags.is_heritage_audio_public(db)
    has_audio = heritage_service.has_local_audio(item)
    approved = _approved_clips(item)
    for s in lesson.get("sections", []):
        sample_path = manager.lesson_sample_path(sha, s["index"])
        has_sample = sample_path.exists()
        s["has_sample"] = has_sample
        s["sample_rev"] = int(sample_path.stat().st_mtime_ns) if has_sample else 0
        s["sample_url"] = f"/api/lessons/{lesson_id}/sections/{s['index']}/sample.wav" if has_sample else ""
        s["practice_url"] = (
            f"/api/lessons/{lesson_id}/sections/{s['index']}/practice.wav"
            if not has_sample and str(s["index"]) in approved else ""
        )
        s["practice_sha256"] = approved.get(str(s["index"]), "") if s["practice_url"] else ""
        if admin_playback and has_audio and not has_sample and not s["practice_url"]:
            s["practice_url"] = f"/api/lessons/{lesson_id}/sections/{s['index']}/admin-audio.wav"
        s["audio_url"] = (
            s["sample_url"]
            if has_sample
            else (f"/api/lessons/{lesson_id}/sections/{s['index']}/audio.wav" if (public_audio and has_audio) else "")
        )
        sec_lines = lesson_service.clean_lyric_lines(s.get("lyrics") or "")
        lt = s.get("line_times")
        if lt is None:
            lt = lesson_service.section_line_times(c_times, c_f0, s["start"], s["end"], sec_lines)
        s["line_times"] = lt
    lesson.update(
        {
            "lyrics": lyrics_text,
            "reference_video_id": heritage_service.extract_youtube_id(getattr(item, "youtube_url", "") or ""),
            "lyrics_plain": (item.lyrics or "").strip(),
            "lyrics_with_ornaments": (item.lyrics_with_ornaments or "").strip(),
            "mode_system": item.mode_system,
            "bpm": item.bpm,
            "verse_structure": item.verse_structure,
            "alignment_mode": lesson.get("alignment_mode") or "auto_dsp",
            "manual_aligned": bool(lesson.get("manual_aligned", False)),
            "audio_duration": float(lesson.get("audio_duration") or 0.0),
            "lyrics_hash": lesson.get("lyrics_hash") or "",
        }
    )
    return lesson


@router.get("/{lesson_id}")
def lesson_detail(request: Request, lesson_id: str, db: Session = Depends(get_db)):
    viewer = resolve_bearer_user(request, db)
    item = crud.get_item(db, lesson_id)
    if not item:
        raise HTTPException(status_code=404, detail="lesson not found")
    if not crud.can_view_item(item, viewer):
        lesson = _shared_lesson(item)
        if not lesson:
            raise HTTPException(status_code=404, detail="lesson not found")
        approved = _approved_clips(item)
        sections = [
            {
                "practice_sha256": approved.get(str(s["index"]), ""),
                **{key: s[key] for key in ("index", "start", "end", "duration", "lyrics", "line_times") if key in s},
                "practice_url": f"/api/lessons/{lesson_id}/sections/{s['index']}/practice.wav",
            }
            for s in lesson["sections"]
        ]
        return {
            "id": lesson_id, "title": item.title, "sections": sections,
            "lyrics": "\n".join(s.get("lyrics", "") for s in sections),
            "contour": lesson.get("contour", {}), "mode_system": item.mode_system,
            "bpm": item.bpm, "alignment_mode": lesson.get("alignment_mode"),
            "audio_duration": lesson.get("audio_duration"),
        }
    duration = lesson_service.lyrics_only_duration(item)
    if duration is None:
        try:
            lesson = lesson_service.get_lesson(item)
        except ValueError as e:
            if str(e) != "audio too short for lesson":
                raise HTTPException(status_code=400, detail=str(e))
            duration = 0.0
    if duration is not None:
        lesson = {
            "id": item.id, "title": item.title, "sections": [], "lyrics_only": True,
            "alignment_mode": "lyrics_only", "audio_duration": duration,
            "contour": {"times": [], "f0": []},
        }
    return _enrich_lesson_detail(lesson, item, db, admin_playback=crud.is_admin_user(viewer))


@router.put("/{lesson_id}/sections")
async def update_lesson_sections(
    lesson_id: str,
    req: UpdateSectionsRequest,
    admin_id: str = Depends(require_admin_fresh),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    item = crud.get_item(db, lesson_id)
    if not item:
        raise HTTPException(status_code=404, detail="lesson not found")
    video_id = req.practice_video_id
    if video_id and not heritage_service.YOUTUBE_ID_RE.fullmatch(video_id):
        raise HTTPException(status_code=400, detail="invalid practice video")
    raw_sections = [{"start": s.start, "end": s.end, "lyrics": s.lyrics} for s in req.sections]
    def _save():
        worker_item = _load_item(lesson_id)
        if not worker_item:
            return None
        if video_id is None:
            return lesson_service.save_manual_sections(worker_item, raw_sections)
        return lesson_service.save_manual_sections(worker_item, raw_sections, practice_video_id=video_id)

    try:
        lesson = await asyncio.to_thread(_save)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    if lesson is None:
        raise HTTPException(status_code=404, detail="lesson not found")
    from .. import security_log

    security_log.security_event("lesson_sections_updated", admin=admin_id, lesson=lesson_id, sections=len(raw_sections))
    return _enrich_lesson_detail(lesson, item, db)


@router.post("/{lesson_id}/rebuild")
async def rebuild_lesson_sections(
    lesson_id: str,
    admin_id: str = Depends(require_admin_fresh),
    db: Session = Depends(get_db),
):
    item = crud.get_item(db, lesson_id)
    if not item:
        raise HTTPException(status_code=404, detail="lesson not found")
    def _rebuild():
        worker_item = _load_item(lesson_id)
        if not worker_item:
            return None
        return lesson_service.build_lesson(worker_item, True)

    try:
        lesson = await asyncio.to_thread(_rebuild)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    if lesson is None:
        raise HTTPException(status_code=404, detail="lesson not found")
    from .. import security_log

    security_log.security_event(
        "lesson_rebuilt",
        admin=admin_id,
        lesson=lesson_id,
        mode=lesson.get("alignment_mode", "auto_dsp"),
        sections=len(lesson.get("sections", [])),
    )
    return _enrich_lesson_detail(lesson, item, db)


def _load_practice_item(lesson_id: str, user_id: Optional[str], section: int):
    from ..database.session import SessionLocal
    from ..database import crud as _crud

    db = SessionLocal()
    try:
        item = _crud.get_item(db, lesson_id)
        viewer = _crud.get_user_by_id(db, user_id) if user_id else None
        if not item:
            return None
        if not _crud.can_view_item(item, viewer):
            if str(section) not in _approved_clips(item) or not _shared_lesson(item):
                return None
        return item
    finally:
        db.close()


def _save_practice_session_db(user_id: str, lesson_id: str, section: int, result: dict, take_id: str = "") -> None:
    from ..database.session import SessionLocal

    m = result["metrics"]
    engine = str(result.get("engine") or m.get("engine") or vocal_preview_service.CLASSIC_ENGINE_ID)
    engine_version = str(
        result.get("engine_version")
        or m.get("engine_version")
        or m.get("scoring_version")
        or vocal_preview_service.CLASSIC_ENGINE_VERSION
    )
    mode = str(m.get("mode") or "standard")
    stored_metrics = {
        "mean_abs_cents": m.get("mean_abs_cents"),
        "ornament": m.get("ornament"),
        "matched_notes": m.get("matched_notes"),
        "unmatched_notes": m.get("unmatched_notes"),
        "missing_notes": m.get("missing_notes"),
        "summary_hint": m.get("summary_hint"),
        "mode": mode,
        "key_shift_cents": m.get("key_shift_cents", 0.0),
        "quality_status": m.get("quality_status", "ok"),
        "score_valid": bool(m.get("score_valid", True)),
        "scoring_version": m.get("scoring_version", engine_version),
        "engine": engine,
        "engine_version": engine_version,
        "ai_status": m.get("ai_status", ""),
        "coverage": m.get("coverage"),
        "reference_sha256": m.get("reference_sha256", ""),
        "sample_rev": m.get("sample_rev", 0),
        "speed": m.get("speed"),
        **({"take_id": take_id} if take_id else {}),
    }
    db2 = SessionLocal()
    try:
        crud.create_practice_session(
            db2,
            user_id,
            lesson_id,
            section,
            m.get("score", 0.0),
            m.get("pitch_score", 0.0),
            m.get("rhythm_score", 0.0),
            m.get("stability_score", 0.0),
            result.get("reference", "original"),
            metrics=stored_metrics,
            user_midi=result.get("user_midi", ""),
            take_id=take_id,
            engine=engine,
            engine_version=engine_version,
            mode=mode,
        )
    finally:
        db2.close()


def _verify_ai_preview_access(request: Request, user_id: Optional[str]) -> str:
    from ..database.session import SessionLocal

    db = SessionLocal()
    try:
        user = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
        if user is None:
            raise HTTPException(status_code=401, detail="authentication required")
        if getattr(user, "active", 1) == 0:
            raise HTTPException(status_code=403, detail="account disabled")
        if not _user_can_use_ai_preview(user):
            raise HTTPException(status_code=403, detail="beta or staff access required for AI vocal preview")
        if not vocal_preview_service.is_available(db):
            raise HTTPException(status_code=503, detail="vocal preview engine unavailable")
        return user.id
    finally:
        db.close()


@router.post("/{lesson_id}/practice")
async def practice_section(
    request: Request,
    lesson_id: str,
    section: int,
    speed: float = 1.0,
    take_id: str = "",
    mode: Optional[str] = None,
    engine: str = "classic",
    file: UploadFile = File(...),
    user_id: Optional[str] = Depends(require_user),
):
    if take_id and not re.fullmatch(r"[a-zA-Z0-9_-]{12,64}", take_id):
        raise HTTPException(status_code=400, detail="bad take id")
    clean_engine = (engine or vocal_preview_service.CLASSIC_ENGINE_ID).strip().lower() or vocal_preview_service.CLASSIC_ENGINE_ID
    if clean_engine not in (vocal_preview_service.CLASSIC_ENGINE_ID, vocal_preview_service.ENGINE_ID):
        raise HTTPException(status_code=400, detail="bad engine")
    effective_user_id = user_id
    if clean_engine == vocal_preview_service.ENGINE_ID:
        effective_user_id = await asyncio.to_thread(_verify_ai_preview_access, request, user_id)
        clean_mode = (mode or "freestyle").strip().lower()
        if clean_mode != "freestyle":
            raise HTTPException(status_code=400, detail="AI vocal preview supports freestyle mode only")
        if not math.isfinite(speed) or not vocal_preview_service.SPEED_MIN <= speed <= vocal_preview_service.SPEED_MAX:
            raise HTTPException(status_code=400, detail="speed must be between 0.5 and 1.5 for AI vocal preview")
    else:
        if not math.isfinite(speed) or not 0.4 <= speed <= 1.5:
            raise HTTPException(status_code=400, detail="bad speed")
        clean_mode = (mode or "standard").strip().lower()
        if clean_mode not in ("standard", "freestyle"):
            raise HTTPException(status_code=400, detail="bad mode")
    item = await asyncio.to_thread(_load_practice_item, lesson_id, effective_user_id, section)
    if not item:
        raise HTTPException(status_code=404, detail="lesson not found")
    if manager.content_length_exceeds(request, MAX_BYTES):
        raise HTTPException(status_code=413, detail="file too large")
    data = await manager.read_upload_limited(file, MAX_BYTES)
    if not manager.is_valid_audio_magic(data):
        raise HTTPException(status_code=400, detail="invalid audio format")

    if clean_engine == vocal_preview_service.ENGINE_ID:
        def _run_ai():
            sha = item.sha256 or item.id
            lesson = lesson_service.get_lesson(item)
            section_info = None
            for s in lesson.get("sections", []):
                if s["index"] == section:
                    section_info = s
                    break
            if section_info is None:
                return None
            sample_path = manager.lesson_sample_path(sha, section)
            mix_path = lesson_service.lessons_dir() / sha / f"{section:02d}.wav"
            ref_mix_bytes = mix_path.read_bytes() if mix_path.exists() else None
            if sample_path.exists():
                ref_vocal_bytes = sample_path.read_bytes()
                reference_kind = "sample"
                sample_rev = int(sample_path.stat().st_mtime_ns)
            else:
                vocal_path = lesson_service.lessons_dir() / sha / f"{section:02d}_vocal.wav"
                if vocal_path.exists() and vocal_path.stat().st_size > 1600:
                    ref_vocal_bytes = vocal_path.read_bytes()
                    reference_kind = "vocal"
                    sample_rev = 0
                else:
                    raise _AiReferenceMissingError()
            result = vocal_preview_service.grade_audio(
                ref_vocal_bytes,
                data,
                speed=speed,
                ref_mix_bytes=ref_mix_bytes,
            )
            result["section"] = section_info
            result["lesson_id"] = lesson_id
            result["lesson_title"] = item.title
            result["reference"] = reference_kind
            result["metrics"]["sample_rev"] = sample_rev
            return result

        _practice_slot_acquire(effective_user_id)
        if not vocal_preview_service.try_acquire_slot():
            _practice_slot_release(effective_user_id)
            raise HTTPException(
                status_code=429,
                detail=RATE_LIMIT_DETAIL,
                headers=RATE_LIMIT_HEADERS,
            )
        try:
            result = await asyncio.to_thread(_run_ai)
        except _AiReferenceMissingError:
            raise HTTPException(
                status_code=422,
                detail={"code": "ai_reference_missing", "message": "vocal reference unavailable for AI preview"},
            )
        except vocal_preview_service.VocalPreviewUnavailableError:
            raise HTTPException(status_code=503, detail="vocal preview engine unavailable")
        except vocal_preview_service.VocalPreviewBusyError:
            raise HTTPException(
                status_code=429,
                detail=RATE_LIMIT_DETAIL,
                headers=RATE_LIMIT_HEADERS,
            )
        except vocal_preview_service.VocalPreviewInputError:
            raise HTTPException(status_code=400, detail="wav decode failed")
        finally:
            vocal_preview_service.release_slot()
            _practice_slot_release(effective_user_id)
        if result is None:
            raise HTTPException(status_code=404, detail="section not found")
        result["take_id"] = take_id
        if effective_user_id and result.get("metrics") and result["metrics"].get("score_valid"):
            try:
                await asyncio.to_thread(_save_practice_session_db, effective_user_id, lesson_id, section, result, take_id)
                result["progress_saved"] = True
            except Exception:
                result["progress_saved"] = False
                logging.getLogger(__name__).warning("practice session save failed", exc_info=True)
        else:
            result["progress_saved"] = False
        return result

    def _run():
        sha = item.sha256 or item.id
        sample_path = manager.lesson_sample_path(sha, section)
        if sample_path.exists():
            reference = sample_path.read_bytes()
            reference_kind = "sample"
        else:
            wav_path = lesson_service.section_grading_wav(item, section)
            if wav_path is None:
                return None
            reference = wav_path.read_bytes()
            reference_kind = "vocal" if wav_path.name.endswith("_vocal.wav") else "original"
        ref_hash = hashlib.sha256(reference).hexdigest()[:16]
        ref_key = f"lesson:{item.sha256 or item.id}:{section}:{reference_kind}:{ref_hash}"
        try:
            result = compare_service.compare(reference, data, sample_key=ref_key, include_warped_full=True, speed=speed, mode=clean_mode)
        except compare_service.CompareEmptyError as exc:
            if reference_kind == "vocal" and exc.code == "reference_invalid":
                fallback_path = lesson_service.section_wav(item, section)
                if fallback_path is None:
                    raise
                reference = fallback_path.read_bytes()
                reference_kind = "original"
                ref_hash = hashlib.sha256(reference).hexdigest()[:16]
                ref_key = f"lesson:{item.sha256 or item.id}:{section}:{reference_kind}:{ref_hash}"
                result = compare_service.compare(reference, data, sample_key=ref_key, include_warped_full=True, speed=speed, mode=clean_mode)
            else:
                raise
        section_info = None
        lesson = lesson_service.get_lesson(item)
        for s in lesson.get("sections", []):
            if s["index"] == section:
                section_info = s
        section_for_words = section_info
        if reference_kind == "sample" and section_info is not None:
            sample_state = compare_service._reference_state(reference, ref_key)
            s_times_full = sample_state.get("times") or []
            s_f0_full = sample_state.get("f0") or []
            sec_lines = lesson_service.clean_lyric_lines(section_info.get("lyrics") or "")
            if s_times_full and sec_lines:
                sample_end = s_times_full[-1] + 0.02
                sample_lt = lesson_service.section_line_times(s_times_full, s_f0_full, 0.0, sample_end, sec_lines)
                if sample_lt:
                    sec_start = float(section_info.get("start") or 0.0)
                    section_for_words = dict(section_info)
                    section_for_words["line_times"] = [
                        {"start": round(sec_start + w["start"], 3), "end": round(sec_start + w["end"], 3)}
                        for w in sample_lt
                    ]
        result["section"] = section_info
        result["lesson_id"] = lesson_id
        result["lesson_title"] = item.title
        result["reference"] = reference_kind
        result["engine"] = vocal_preview_service.CLASSIC_ENGINE_ID
        result["engine_version"] = vocal_preview_service.CLASSIC_ENGINE_VERSION
        result.setdefault("anchors", [])
        metrics = result.get("metrics")
        if isinstance(metrics, dict):
            metrics.setdefault("engine", vocal_preview_service.CLASSIC_ENGINE_ID)
            metrics.setdefault("engine_version", vocal_preview_service.CLASSIC_ENGINE_VERSION)
            metrics.setdefault("scoring_version", vocal_preview_service.CLASSIC_ENGINE_VERSION)
            metrics.setdefault("mode", clean_mode)
            metrics.setdefault("speed", round(float(speed), 3))
        result["words"] = lesson_service.word_feedback(section_for_words, result)
        result.pop("sample_full", None)
        result["words_alignment"] = lesson_service.WORDS_ALIGNMENT
        if result.get("notes"):
            try:
                from ..services import midi_service

                bpm_val = int(item.bpm) if item.bpm and item.bpm > 0 else 60
                user_midi = midi_service.write_midi(result["notes"], bpm_val)
                mid_name = f"practice_{secrets.token_hex(12)}_{section}_{int(time.time())}.mid"
                mid_dir = manager.midi_dir()
                mid_dir.mkdir(parents=True, exist_ok=True)
                (mid_dir / mid_name).write_bytes(user_midi)
                result["user_midi"] = mid_name
            except Exception:
                logging.getLogger(__name__).warning("practice midi save failed", exc_info=True)
        return result

    _practice_slot_acquire(effective_user_id)
    try:
        result = await user_inflight.run_dsp(_run)
    except compare_service.CompareEmptyError as e:
        raise HTTPException(status_code=422, detail={"code": e.code, "message": e.message})
    except ValueError as e:
        msg = str(e)
        logging.getLogger(__name__).warning("practice section error: %s", msg)
        if "empty contour" in msg:
            raise HTTPException(status_code=400, detail="empty pitch contour (silence or unvoiced audio)")
        raise HTTPException(status_code=400, detail="wav decode failed")
    finally:
        _practice_slot_release(effective_user_id)
    if result is None:
        raise HTTPException(status_code=404, detail="section not found")
    result["take_id"] = take_id
    result["progress_saved"] = True
    if effective_user_id and result.get("metrics"):
        try:
            await asyncio.to_thread(_save_practice_session_db, effective_user_id, lesson_id, section, result, take_id)
            result["progress_saved"] = True
        except Exception:
            result["progress_saved"] = False
            logging.getLogger(__name__).warning("practice session save failed", exc_info=True)
    return result
