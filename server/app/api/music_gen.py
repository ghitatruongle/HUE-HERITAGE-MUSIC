from __future__ import annotations

import asyncio
import hashlib
import json
import math
import re
import threading
import time
import uuid
from pathlib import Path
from typing import Optional

from fastapi import APIRouter, Body, Depends, File, Form, HTTPException, Request, UploadFile
from pydantic import BaseModel
from fastapi.responses import FileResponse, StreamingResponse
from sqlalchemy.orm import Session
from ..rate_limit import RATE_LIMIT_DETAIL, RATE_LIMIT_HEADERS

from ..client_ip import request_client_ip
from ..config import settings
from ..database.session import get_db
from ..database import crud
from ..services import feature_flags, generator_service, heritage_service
from ..storage import manager
from ..audio_access import require_audio_access, sha_access_scope, sha_viewable, sign_path, HERITAGE_AUDIO_RE
from .auth import require_user, resolve_bearer_user

router = APIRouter(tags=["music_gen"])

GENERATED_NAME = re.compile(r"^[A-Za-z0-9_-]{1,80}\.(?:mp3|wav)$")


def _submit(request, *args, extra, user_id):
    key = request.headers.get("Idempotency-Key")
    if key and user_id:
        try:
            extra["request_id"] = str(uuid.UUID(key))
        except ValueError:
            raise HTTPException(422, "Invalid request ID") from None
    return generator_service.create_task(*args, extra=extra, user_id=user_id)


def _validate_generation(duration: int, strength: float) -> None:
    if duration < 10 or duration > 300:
        raise HTTPException(status_code=400, detail="bad duration")
    if not math.isfinite(strength) or strength < 0 or strength > 1:
        raise HTTPException(status_code=400, detail="bad strength")


PLAYABLE_PREFIXES = (
    "/api/heritage/",
    "/api/lessons/",
    "/api/music/generated/",
    "/api/music/restored/",
    "/api/music/midi/",
    "/api/music/musicxml/",
)
PLAYABLE_SUFFIXES = (
    "/audio",
    ".mp3",
    ".wav",
    ".mid",
    ".musicxml",
)

LESSON_SAMPLE_RE = re.compile(r"^/api/lessons/([A-Za-z0-9-]+)/sections/(\d+)/sample\.wav$")
LESSON_SECTION_AUDIO_RE = re.compile(r"^/api/lessons/([A-Za-z0-9-]+)/sections/(\d+)/audio\.wav$")
LESSON_SCALE_REF_RE = re.compile(r"^/api/lessons/scales/([A-Za-z0-9_-]+)/reference\.wav$")
LESSON_PRACTICE_MIDI_RE = re.compile(r"^/api/lessons/practice-midi/([A-Za-z0-9_.-]+\.mid)$")
SHA_PLAYABLE_RE = re.compile(r"^/api/music/(?:restored|midi|musicxml)/([a-fA-F0-9]{64})$")


@router.get("/music/play-url")
def issue_play_url(
    request: Request,
    path: str = "",
    user_id: Optional[str] = Depends(require_user),
    db: Session = Depends(get_db),
):
    cleaned = (path or "").split("?")[0].strip()
    is_sha_path = SHA_PLAYABLE_RE.match(cleaned) is not None
    if (
        not cleaned.startswith(PLAYABLE_PREFIXES)
        or (not is_sha_path and not cleaned.endswith(PLAYABLE_SUFFIXES))
        or ".." in cleaned
        or "%" in cleaned
        or " " in cleaned
    ):
        raise HTTPException(status_code=400, detail="bad path")
    scope = ""
    m = HERITAGE_AUDIO_RE.match(cleaned)
    sm = LESSON_SAMPLE_RE.match(cleaned)
    am = LESSON_SECTION_AUDIO_RE.match(cleaned)
    if cleaned.startswith("/api/lessons/") and not (
        sm or am or LESSON_SCALE_REF_RE.match(cleaned) or LESSON_PRACTICE_MIDI_RE.match(cleaned)
    ):
        raise HTTPException(status_code=400, detail="bad path")
    matched = m or sm or am
    if matched:
        viewer = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
        item = crud.get_item(db, matched.group(1))
        if item is None or not crud.can_view_item(item, viewer):
            raise HTTPException(status_code=404, detail="not found")
        if (m or am) and not feature_flags.is_heritage_audio_public(db):
            raise HTTPException(status_code=403, detail="heritage audio hidden for copyright protection")
        scope = f"vis:{getattr(item, 'visibility', None) or 'public'}"
    for prefix in ("/api/music/midi/", "/api/music/musicxml/", "/api/music/restored/"):
        if cleaned.startswith(prefix):
            sha = cleaned[len(prefix):].split("/")[0]
            if not manager.is_sha256(sha):
                raise HTTPException(status_code=400, detail="bad path")
            viewer = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
            if not sha_viewable(db, request, sha, viewer=viewer):
                raise HTTPException(status_code=404, detail="not found")
            scope = sha_access_scope(db, sha)
            break
    if cleaned.startswith("/api/lessons/practice-midi/"):
        midi_name = cleaned[len("/api/lessons/practice-midi/"):]
        ps = crud.get_practice_session_by_midi(db, midi_name)
        if ps is not None and ps.user_id:
            viewer = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
            if viewer is None or (viewer.id != ps.user_id and not crud.is_admin_user(viewer)):
                raise HTTPException(status_code=404, detail="not found")
            scope = f"pm:{ps.user_id}"
        elif ps is None and settings.auth_required:
            raise HTTPException(status_code=404, detail="not found")
    if cleaned.startswith("/api/music/generated/"):
        gen_task = crud.get_task(db, cleaned.split("/")[-1].split(".")[0])
        if gen_task is not None and gen_task.user_id:
            viewer = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
            if viewer is None or (viewer.id != gen_task.user_id and not crud.is_admin_user(viewer)):
                raise HTTPException(status_code=404, detail="not found")
            scope = f"gen:{gen_task.user_id}"
    token = sign_path(cleaned, scope=scope)
    return {"url": token["url"], "expires": token["expires"]}


@router.get("/music/generated/{filename}")
def download_generated(
    filename: str,
    request: Request,
    download: bool = False,
    db: Session = Depends(get_db),
    access: Optional[str] = Depends(require_audio_access),
):
    if not GENERATED_NAME.fullmatch(filename):
        raise HTTPException(status_code=400, detail="bad filename")
    task = crud.get_task(db, filename.split(".")[0])
    if task is not None and task.user_id and access != "signed":
        viewer = resolve_bearer_user(request, db)
        if viewer is None or (viewer.id != task.user_id and not crud.is_admin_user(viewer)):
            raise HTTPException(status_code=404, detail="not found")
    path = manager.generated_dir() / filename
    if not path.exists():
        raise HTTPException(status_code=404, detail="not found")
    media_type = "audio/wav" if path.suffix.lower() == ".wav" else "audio/mpeg"
    headers = {"Cache-Control": "private, max-age=3600, immutable"}
    if download:
        headers["Content-Disposition"] = f'attachment; filename="{filename}"'
    return FileResponse(
        path,
        media_type=media_type,
        headers=headers,
    )


def _extra(**kwargs):
    return {k: v for k, v in kwargs.items() if v not in (None, "")}


class GenerateBody(BaseModel):
    prompt: Optional[str] = None
    duration: Optional[int] = None
    lora: Optional[str] = None
    strength: Optional[float] = None
    seed: Optional[int] = None
    lyrics: Optional[str] = None
    genre: Optional[str] = None
    instruments: Optional[str] = None
    tempo: Optional[str] = None
    mood: Optional[str] = None
    vocal: Optional[str] = None
    style_mode: Optional[str] = None
    vocal_language: Optional[str] = None
    bpm: Optional[int] = None
    keyscale: Optional[str] = None
    timesignature: Optional[str] = None


class CoverBody(BaseModel):
    heritage_id: Optional[str] = None
    style: Optional[str] = None
    lyrics: Optional[str] = None
    duration: Optional[int] = None
    lora: Optional[str] = None
    strength: Optional[float] = None
    seed: Optional[int] = None
    tempo: Optional[str] = None
    mood: Optional[str] = None
    vocal: Optional[str] = None
    style_mode: Optional[str] = None
    vocal_language: Optional[str] = None
    bpm: Optional[int] = None
    keyscale: Optional[str] = None
    timesignature: Optional[str] = None


class SingOriginalBody(BaseModel):
    heritage_id: Optional[str] = None
    vocal: Optional[str] = None
    tempo: Optional[str] = None
    lora: Optional[str] = None
    strength: Optional[float] = None
    duration: Optional[int] = None
    seed: Optional[int] = None
    style_mode: Optional[str] = None
    vocal_language: Optional[str] = None
    bpm: Optional[int] = None
    keyscale: Optional[str] = None
    timesignature: Optional[str] = None


class SaveCreationBody(BaseModel):
    title: Optional[str] = None


GENERATION_KINDS = ("generate", "cover", "sing_original", "sing_new_lyrics")


@router.get("/music/generate")
@router.get("/music/models")
def list_models(user_id: Optional[str] = Depends(require_user)):
    return generator_service.models_info()


@router.post("/music/generate")
def generate(
    request: Request,
    prompt: str = "",
    duration: int = 60,
    lora: str = "",
    strength: float = 0.8,
    seed: int = 0,
    lyrics: str = "",
    genre: str = "",
    instruments: str = "",
    tempo: str = "",
    mood: str = "",
    vocal: str = "",
    style_mode: str = "hue",
    vocal_language: str = "vi",
    bpm: Optional[int] = None,
    keyscale: str = "",
    timesignature: str = "",
    body: Optional[GenerateBody] = Body(default=None),
    user_id: Optional[str] = Depends(require_user),
    _feature: None = Depends(feature_flags.require_feature_enabled("creation_enabled")),
):
    if body is not None:
        if body.prompt is not None:
            prompt = body.prompt
        if body.duration is not None:
            duration = body.duration
        if body.lora is not None:
            lora = body.lora
        if body.strength is not None:
            strength = body.strength
        if body.seed is not None:
            seed = body.seed
        if body.lyrics is not None:
            lyrics = body.lyrics
        if body.genre is not None:
            genre = body.genre
        if body.instruments is not None:
            instruments = body.instruments
        if body.tempo is not None:
            tempo = body.tempo
        if body.mood is not None:
            mood = body.mood
        if body.vocal is not None:
            vocal = body.vocal
        if body.style_mode is not None:
            style_mode = body.style_mode
        if body.vocal_language is not None:
            vocal_language = body.vocal_language
        if body.bpm is not None:
            bpm = body.bpm
        if body.keyscale is not None:
            keyscale = body.keyscale
        if body.timesignature is not None:
            timesignature = body.timesignature
    if not prompt.strip():
        raise HTTPException(status_code=400, detail="empty prompt")
    _validate_generation(duration, strength)
    return _submit(
        request,
        "generate",
        prompt.strip(),
        duration,
        lora.strip(),
        strength,
        seed,
        extra=_extra(
            lyrics=lyrics,
            genre=genre,
            instruments=instruments,
            tempo=tempo,
            mood=mood,
            vocal=vocal,
            style_mode=(style_mode or "hue").strip().lower(),
            vocal_language=(vocal_language or "vi").strip(),
            bpm=bpm,
            keyscale=(keyscale or "").strip(),
            timesignature=(timesignature or "").strip(),
        ),
        user_id=user_id,
    )


@router.post("/music/cover")
def cover(
    request: Request,
    heritage_id: str = "",
    style: str = "",
    lyrics: str = "",
    duration: int = 60,
    lora: str = "",
    strength: float = 0.8,
    seed: int = 0,
    tempo: str = "",
    mood: str = "",
    vocal: str = "",
    style_mode: str = "hue",
    vocal_language: str = "vi",
    bpm: Optional[int] = None,
    keyscale: str = "",
    timesignature: str = "",
    body: Optional[CoverBody] = Body(default=None),
    db: Session = Depends(get_db),
    user_id: Optional[str] = Depends(require_user),
    _feature: None = Depends(feature_flags.require_feature_enabled("creation_enabled")),
):
    if body is not None:
        if body.heritage_id is not None:
            heritage_id = body.heritage_id
        if body.style is not None:
            style = body.style
        if body.lyrics is not None:
            lyrics = body.lyrics
        if body.duration is not None:
            duration = body.duration
        if body.lora is not None:
            lora = body.lora
        if body.strength is not None:
            strength = body.strength
        if body.seed is not None:
            seed = body.seed
        if body.tempo is not None:
            tempo = body.tempo
        if body.mood is not None:
            mood = body.mood
        if body.vocal is not None:
            vocal = body.vocal
        if body.style_mode is not None:
            style_mode = body.style_mode
        if body.vocal_language is not None:
            vocal_language = body.vocal_language
        if body.bpm is not None:
            bpm = body.bpm
        if body.keyscale is not None:
            keyscale = body.keyscale
        if body.timesignature is not None:
            timesignature = body.timesignature
    if not heritage_id.strip() or not style.strip():
        raise HTTPException(status_code=400, detail="missing params")
    _validate_generation(duration, strength)
    item = crud.get_item(db, heritage_id.strip())
    if not item:
        raise HTTPException(status_code=404, detail="heritage item not found")
    viewer = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
    if not crud.can_view_item(item, viewer):
        raise HTTPException(status_code=404, detail="heritage item not found")
    prompt = f"cover heritage {heritage_id.strip()}: {style.strip()}"
    inst_item = getattr(item, "is_instrumental", False)
    vocal_clean = vocal.strip()
    is_inst = vocal_clean.lower() in ("không lời", "khong loi", "instrumental", "none") or (
        inst_item and not vocal_clean and not lyrics.strip()
    )
    if is_inst:
        lyrics_text = ""
        effective_vocal = "Không lời"
    elif lyrics.strip():
        lyrics_text = lyrics.strip()
        effective_vocal = vocal_clean or "Nữ"
    else:
        lyrics_text = item.lyrics_with_ornaments or item.lyrics
        effective_vocal = vocal_clean
    eff_bpm = bpm
    if eff_bpm is None and getattr(item, "bpm", None):
        try:
            eff_bpm = int(round(float(item.bpm)))
        except (TypeError, ValueError):
            eff_bpm = None
    eff_keyscale = (keyscale or "").strip() or (getattr(item, "tonal", "") or "").strip()
    return _submit(
        request,
        "cover",
        prompt,
        duration,
        lora.strip(),
        strength,
        seed,
        extra=_extra(
            heritage_id=heritage_id.strip(),
            style=style.strip(),
            lyrics=lyrics_text,
            genre=item.genre or item.type,
            instruments=item.instruments,
            tempo=tempo,
            mood=mood,
            vocal=effective_vocal,
            style_mode=(style_mode or "hue").strip().lower(),
            vocal_language=(vocal_language or "vi").strip(),
            bpm=eff_bpm,
            keyscale=eff_keyscale,
            timesignature=(timesignature or "").strip(),
        ),
        user_id=user_id,
    )


@router.post("/music/cover-upload")
async def cover_upload(
    request: Request,
    file: UploadFile = File(...),
    style: str = Form(""),
    lyrics: str = Form(""),
    heritage_id: str = Form(""),
    duration: int = Form(60),
    lora: str = Form(""),
    strength: float = Form(0.8),
    seed: int = Form(0),
    tempo: str = Form("Vừa"),
    mood: str = Form("Trữ tình"),
    vocal: str = Form("Nữ"),
    style_mode: str = Form("hue"),
    vocal_language: str = Form("vi"),
    bpm: Optional[int] = Form(None),
    keyscale: str = Form(""),
    timesignature: str = Form(""),
    db: Session = Depends(get_db),
    user_id: Optional[str] = Depends(require_user),
    _feature: None = Depends(feature_flags.require_feature_enabled("creation_enabled")),
):
    _validate_generation(duration, strength)
    hid_clean = heritage_id.strip()
    if hid_clean:
        item = crud.get_item(db, hid_clean)
        viewer = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
        if not item or not crud.can_view_item(item, viewer):
            raise HTTPException(status_code=404, detail="heritage item not found")
    if manager.content_length_exceeds(request, manager.MAX_ANALYSIS_BYTES):
        raise HTTPException(status_code=413, detail="file too large")
    ext = Path(file.filename or "").suffix.lower()
    if ext not in manager.ALLOWED_EXT:
        raise HTTPException(status_code=400, detail="unsupported type")
    data = await manager.read_upload_limited(file, manager.MAX_ANALYSIS_BYTES)
    if not manager.audio_magic_ok(ext, data[:16]):
        raise HTTPException(status_code=400, detail="file content does not match its extension")
    style_clean = style.strip() or "Traditional Hue folk arrangement"
    vocal_clean = vocal.strip()
    is_inst = vocal_clean.lower() in ("không lời", "khong loi", "instrumental", "none")
    lyrics_text = "" if is_inst else lyrics.strip()
    effective_vocal = "Không lời" if is_inst else (vocal_clean or "Nữ")
    tmp_path = manager.temp_dir() / f"cover_src_{uuid.uuid4().hex}{ext}"
    prompt = f"cover uploaded audio: {style_clean}"
    extra_payload = _extra(
        heritage_id=hid_clean,
        uploaded_src_path=str(tmp_path.resolve()),
        style=style_clean,
        lyrics=lyrics_text,
        tempo=tempo.strip(),
        mood=mood.strip(),
        vocal=effective_vocal,
        style_mode=(style_mode or "hue").strip().lower(),
        vocal_language=(vocal_language or "vi").strip(),
        bpm=bpm,
        keyscale=(keyscale or "").strip(),
        timesignature=(timesignature or "").strip(),
    )

    def _write_and_enqueue():
        try:
            tmp_path.parent.mkdir(parents=True, exist_ok=True)
            tmp_path.write_bytes(data)
            if request.headers.get("Idempotency-Key"):
                extra_payload["source_digest"] = hashlib.sha256(data).hexdigest()
            task = _submit(
                request,
                "cover",
                prompt,
                duration,
                lora.strip(),
                strength,
                seed,
                extra=extra_payload,
                user_id=user_id,
            )
            if task.pop("replayed", False) or task.get("status") in ("rejected", "blocked"):
                tmp_path.unlink(missing_ok=True)
            return task
        except Exception:
            tmp_path.unlink(missing_ok=True)
            raise

    return await asyncio.to_thread(_write_and_enqueue)


@router.get("/music/heritage-tunes")
def list_heritage_tunes(request: Request, db: Session = Depends(get_db)):
    viewer = resolve_bearer_user(request, db)
    items = crud.get_creation_tunes(db, viewer=viewer)
    if not items:
        items = crud.list_items(db, limit=50, viewer=viewer)
    expose = feature_flags.is_heritage_audio_public(db)
    return [heritage_service.item_to_dict(i, expose_audio=expose) for i in items]


@router.post("/music/sing-original")
def sing_original(
    request: Request,
    heritage_id: str = "",
    vocal: str = "Nữ",
    tempo: str = "Vừa",
    lora: str = "",
    strength: float = 0.8,
    duration: int = 60,
    seed: int = 0,
    style_mode: str = "hue",
    vocal_language: str = "vi",
    bpm: Optional[int] = None,
    keyscale: str = "",
    timesignature: str = "",
    body: Optional[SingOriginalBody] = Body(default=None),
    db: Session = Depends(get_db),
    user_id: Optional[str] = Depends(require_user),
    _feature: None = Depends(feature_flags.require_feature_enabled("creation_enabled")),
):
    if body is not None:
        if body.heritage_id is not None:
            heritage_id = body.heritage_id
        if body.vocal is not None:
            vocal = body.vocal
        if body.tempo is not None:
            tempo = body.tempo
        if body.lora is not None:
            lora = body.lora
        if body.strength is not None:
            strength = body.strength
        if body.duration is not None:
            duration = body.duration
        if body.seed is not None:
            seed = body.seed
        if body.style_mode is not None:
            style_mode = body.style_mode
        if body.vocal_language is not None:
            vocal_language = body.vocal_language
        if body.bpm is not None:
            bpm = body.bpm
        if body.keyscale is not None:
            keyscale = body.keyscale
        if body.timesignature is not None:
            timesignature = body.timesignature
    if not heritage_id.strip():
        raise HTTPException(status_code=400, detail="missing heritage_id")
    _validate_generation(duration, strength)
    item = crud.get_item(db, heritage_id.strip())
    if not item:
        raise HTTPException(status_code=404, detail="heritage item not found")
    viewer = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
    if not crud.can_view_item(item, viewer):
        raise HTTPException(status_code=404, detail="heritage item not found")
    lyrics_text = "" if getattr(item, "is_instrumental", False) else (item.lyrics_with_ornaments or item.lyrics)
    effective_vocal = "Không lời" if getattr(item, "is_instrumental", False) else vocal
    eff_bpm = bpm
    if eff_bpm is None and getattr(item, "bpm", None):
        try:
            eff_bpm = int(round(float(item.bpm)))
        except (TypeError, ValueError):
            eff_bpm = None
    eff_keyscale = (keyscale or "").strip() or (getattr(item, "tonal", "") or "").strip()
    prompt = f"original heritage recreation {item.title}: {item.mode_system or item.tonal or item.genre}"
    return _submit(
        request,
        "sing_original",
        prompt,
        duration,
        lora.strip(),
        strength,
        seed,
        extra=_extra(
            heritage_id=heritage_id.strip(),
            lyrics=lyrics_text,
            genre=item.genre or item.type,
            instruments=item.instruments,
            tempo=tempo,
            mood="Truyen thong",
            vocal=effective_vocal,
            style_mode=(style_mode or "hue").strip().lower(),
            vocal_language=(vocal_language or "vi").strip(),
            bpm=eff_bpm,
            keyscale=eff_keyscale,
            timesignature=(timesignature or "").strip(),
        ),
        user_id=user_id,
    )


class SingNewLyricsBody(BaseModel):
    heritage_id: Optional[str] = None
    new_lyrics: str = ""
    vocal: Optional[str] = None
    tempo: Optional[str] = None
    mood: Optional[str] = None
    lora: Optional[str] = None
    strength: Optional[float] = None
    duration: Optional[int] = None
    seed: Optional[int] = None
    style_mode: Optional[str] = None
    vocal_language: Optional[str] = None
    bpm: Optional[int] = None
    keyscale: Optional[str] = None
    timesignature: Optional[str] = None


@router.post("/music/sing-new-lyrics")
def sing_new_lyrics(
    request: Request,
    heritage_id: str = "",
    new_lyrics: str = "",
    vocal: str = "Nữ",
    tempo: str = "Vừa",
    mood: str = "Trữ tình",
    lora: str = "",
    strength: float = 0.8,
    duration: int = 60,
    seed: int = 0,
    style_mode: str = "hue",
    vocal_language: str = "vi",
    bpm: Optional[int] = None,
    keyscale: str = "",
    timesignature: str = "",
    body: Optional[SingNewLyricsBody] = Body(default=None),
    db: Session = Depends(get_db),
    user_id: Optional[str] = Depends(require_user),
    _feature: None = Depends(feature_flags.require_feature_enabled("creation_enabled")),
):
    if body is not None:
        if body.heritage_id is not None:
            heritage_id = body.heritage_id
        if body.new_lyrics.strip():
            new_lyrics = body.new_lyrics
        if body.vocal is not None:
            vocal = body.vocal
        if body.tempo is not None:
            tempo = body.tempo
        if body.mood is not None:
            mood = body.mood
        if body.lora is not None:
            lora = body.lora
        if body.strength is not None:
            strength = body.strength
        if body.duration is not None:
            duration = body.duration
        if body.seed is not None:
            seed = body.seed
        if body.style_mode is not None:
            style_mode = body.style_mode
        if body.vocal_language is not None:
            vocal_language = body.vocal_language
        if body.bpm is not None:
            bpm = body.bpm
        if body.keyscale is not None:
            keyscale = body.keyscale
        if body.timesignature is not None:
            timesignature = body.timesignature
    if not heritage_id.strip() or not new_lyrics.strip():
        raise HTTPException(status_code=400, detail="missing heritage_id or new_lyrics")
    _validate_generation(duration, strength)
    item = crud.get_item(db, heritage_id.strip())
    if not item:
        raise HTTPException(status_code=404, detail="heritage item not found")
    viewer = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
    if not crud.can_view_item(item, viewer):
        raise HTTPException(status_code=404, detail="heritage item not found")
    prompt = f"sing new lyrics on heritage melody {item.title}: {item.mode_system or item.tonal or item.genre}"
    return _submit(
        request,
        "sing_new_lyrics",
        prompt,
        duration,
        lora.strip(),
        strength,
        seed,
        extra=_extra(
            heritage_id=heritage_id.strip(),
            lyrics=new_lyrics.strip(),
            genre=item.genre or item.type,
            instruments=item.instruments,
            tempo=tempo,
            mood=mood,
            vocal=vocal,
            style_mode=(style_mode or "hue").strip().lower(),
            vocal_language=(vocal_language or "vi").strip(),
            bpm=bpm,
            keyscale=(keyscale or "").strip(),
            timesignature=(timesignature or "").strip(),
        ),
        user_id=user_id,
    )


@router.get("/music/creations")
def list_creations(
    saved_only: bool = False,
    limit: int = 100,
    offset: int = 0,
    ids: str = "",
    compact: bool = False,
    db: Session = Depends(get_db),
    user_id: Optional[str] = Depends(require_user),
):
    task_ids = [part.strip() for part in ids.split(",") if part.strip()][:50] if ids.strip() else None
    rows = crud.list_generated_tasks(
        db,
        user_id=user_id,
        saved_only=saved_only,
        limit=limit,
        offset=offset,
        task_ids=task_ids,
    )
    out = []
    compact_keys = ("prompt", "duration", "style", "vocal", "heritage_id", "mac_only")
    for row in rows:
        d = crud.task_to_dict(row)
        result = d.get("result") or {}
        audio_url = result.get("audio_url") or ""
        if audio_url and row.status == "done":
            audio_url = generator_service._signed_audio_url(audio_url, user_id=row.user_id)
        elif row.status != "done":
            audio_url = ""
        params = d.get("params") or {}
        if compact and isinstance(params, dict):
            params = {k: params[k] for k in compact_keys if k in params}
        out.append(
            {
                "id": row.id,
                "kind": row.kind,
                "status": row.status,
                "saved": bool(getattr(row, "saved", 0)),
                "saved_title": getattr(row, "saved_title", "") or "",
                "audio_url": audio_url,
                "info": result.get("info", ""),
                "params": params,
                "error": d.get("error", ""),
                "created_at": d.get("created_at"),
                "finished_at": d.get("finished_at"),
            }
        )
    return out


def _require_creation_owner(db: Session, task_id: str, user_id: Optional[str]):
    row = crud.get_task(db, task_id)
    if not row or row.kind not in GENERATION_KINDS:
        raise HTTPException(status_code=404, detail="not found")
    if settings.auth_required and row.user_id and row.user_id != user_id:
        caller = crud.get_user_by_id(db, user_id) if user_id else None
        if not caller or not crud.is_admin_user(caller):
            raise HTTPException(status_code=404, detail="not found")
    return row


@router.post("/music/creations/{task_id}/save")
def save_creation(
    task_id: str,
    title: Optional[str] = None,
    body: Optional[SaveCreationBody] = Body(default=None),
    db: Session = Depends(get_db),
    user_id: Optional[str] = Depends(require_user),
):
    _require_creation_owner(db, task_id, user_id)
    eff_title = body.title if body is not None and body.title is not None else title
    updated = crud.set_task_saved(db, task_id, True, title=eff_title)
    return {
        "id": updated.id,
        "saved": bool(updated.saved),
        "saved_title": updated.saved_title or "",
    }


@router.delete("/music/creations/{task_id}/save")
def unsave_creation(
    task_id: str,
    db: Session = Depends(get_db),
    user_id: Optional[str] = Depends(require_user),
):
    _require_creation_owner(db, task_id, user_id)
    updated = crud.set_task_saved(db, task_id, False)
    return {
        "id": updated.id,
        "saved": bool(updated.saved),
        "saved_title": updated.saved_title or "",
    }


@router.delete("/music/creations/{task_id}")
def delete_creation(
    task_id: str,
    db: Session = Depends(get_db),
    user_id: Optional[str] = Depends(require_user),
):
    row = _require_creation_owner(db, task_id, user_id)
    if row.status in ("running", "pending", "queued", "colab_wait", "colab_sent", "colab_ready", "colab_gpu", "colab_mac"):
        generator_service.cancel_task(task_id)
    gen_dir = manager.generated_dir()
    for ext in ("mp3", "wav"):
        (gen_dir / f"{task_id}.{ext}").unlink(missing_ok=True)
    with generator_service.TASKS_LOCK:
        generator_service.TASKS.pop(task_id, None)
    crud.delete_task_row(db, task_id)
    return {"deleted": True, "id": task_id}


@router.get("/music/task/{task_id}")
def gen_task(
    task_id: str,
    db: Session = Depends(get_db),
    user_id: Optional[str] = Depends(require_user),
):
    task = generator_service.get_task(task_id)
    if not task:
        raise HTTPException(status_code=404, detail="not found")
    if settings.auth_required and task.get("user_id") and task["user_id"] != user_id:
        caller = crud.get_user_by_id(db, user_id) if user_id else None
        if not caller or not crud.is_admin_user(caller):
            raise HTTPException(status_code=404, detail="not found")
    return task


@router.post("/music/task/{task_id}/cancel")
def cancel_gen_task(
    task_id: str,
    db: Session = Depends(get_db),
    user_id: Optional[str] = Depends(require_user),
):
    task = generator_service.get_task(task_id)
    if not task:
        raise HTTPException(status_code=404, detail="not found")
    if settings.auth_required and task.get("user_id") and task["user_id"] != user_id:
        caller = crud.get_user_by_id(db, user_id) if user_id else None
        if not caller or not crud.is_admin_user(caller):
            raise HTTPException(status_code=404, detail="not found")
    task = generator_service.cancel_task(task_id)
    if not task:
        raise HTTPException(status_code=404, detail="not found")
    return task


NON_TERMINAL_STATUSES = ("running", "pending", "queued", "colab_wait", "colab_sent", "colab_ready", "colab_gpu", "colab_mac")

_SSE_LOCK = threading.Lock()
_SSE_ACTIVE: dict = {}
_SSE_LIMIT_PER_CLIENT = 8


@router.get("/music/task/{task_id}/events")
async def gen_task_events(request: Request, task_id: str):
    def _authorize_events():
        uid = require_user(request) if settings.auth_required else None
        t = generator_service.get_task(task_id)
        is_admin = False
        if settings.auth_required and t and t.get("user_id") and t["user_id"] != uid and uid:
            from ..database.session import SessionLocal

            db = SessionLocal()
            try:
                caller = crud.get_user_by_id(db, uid)
                is_admin = bool(caller and crud.is_admin_user(caller))
            finally:
                db.close()
        return uid, t, is_admin

    user_id, task, is_admin = await asyncio.to_thread(_authorize_events)
    if not task:
        raise HTTPException(status_code=404, detail="not found")
    if settings.auth_required and task.get("user_id") and task["user_id"] != user_id and not is_admin:
        raise HTTPException(status_code=404, detail="not found")
    key = user_id or request_client_ip(request)
    with _SSE_LOCK:
        if _SSE_ACTIVE.get(key, 0) >= _SSE_LIMIT_PER_CLIENT:
            raise HTTPException(status_code=429, detail=RATE_LIMIT_DETAIL, headers=RATE_LIMIT_HEADERS)
        _SSE_ACTIVE[key] = _SSE_ACTIVE.get(key, 0) + 1

    async def stream():
        loop = asyncio.get_running_loop()
        ev = asyncio.Event()
        generator_service.register_task_waiter(task_id, loop, ev)
        try:
            deadline = time.time() + 960.0
            last_json = None
            while time.time() < deadline:
                if await request.is_disconnected():
                    return
                ev.clear()
                payload = await asyncio.to_thread(generator_service.get_task, task_id)
                if payload is None:
                    yield "event: gone\ndata: {}\n\n"
                    return
                encoded = json.dumps(payload, ensure_ascii=False)
                if encoded != last_json:
                    last_json = encoded
                    yield f"data: {encoded}\n\n"
                if payload.get("status") not in NON_TERMINAL_STATUSES:
                    return
                try:
                    await asyncio.wait_for(ev.wait(), timeout=15.0)
                except asyncio.TimeoutError:
                    yield ": ping\n\n"
        finally:
            generator_service.unregister_task_waiter(task_id, ev)
            with _SSE_LOCK:
                remaining = _SSE_ACTIVE.get(key, 0) - 1
                if remaining > 0:
                    _SSE_ACTIVE[key] = remaining
                else:
                    _SSE_ACTIVE.pop(key, None)

    return StreamingResponse(
        stream(),
        media_type="text/event-stream",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )
