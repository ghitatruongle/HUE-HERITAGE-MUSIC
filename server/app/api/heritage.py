from typing import Optional
from pathlib import Path
import asyncio
import hashlib
import uuid

from fastapi import APIRouter, UploadFile, File, Form, Depends, HTTPException, Request
from fastapi.responses import FileResponse
from pydantic import BaseModel
from sqlalchemy.orm import Session
from ..rate_limit import RATE_LIMIT_DETAIL, RATE_LIMIT_HEADERS

from ..database.session import SessionLocal, acquire_write_slot, get_db, write_slot
from ..database import crud
from ..config import settings
from .. import security_log
from ..services import feature_flags, heritage_service, user_inflight
from ..storage import manager
from ..audio_access import require_audio_access, sign_path
from .auth import require_admin_fresh, require_user, resolve_bearer_user

router = APIRouter(prefix="/heritage", tags=["heritage"])

METADATA_FORM_FIELDS = [
    "genre", "composer", "performers", "artisans", "collector", "recorded_time",
    "location", "lyrics", "instruments", "tonal", "description", "notes",
]


def _collect_metadata(**kwargs):
    return {k: v for k, v in kwargs.items() if v not in (None, "")}


@router.get("")
def list_heritage(
    request: Request,
    q: str = "",
    category: str = "",
    sort: str = "newest",
    limit: int = 50,
    offset: int = 0,
    db: Session = Depends(get_db),
):
    viewer = resolve_bearer_user(request, db)
    lim = max(1, min(limit, 200))
    cat = (category or "").strip().lower()
    items = crud.list_items(db, q, lim, offset=offset, viewer=viewer, category=cat, sort=sort)
    total = crud.count_items(db, q, viewer=viewer, category=cat)
    expose_audio = feature_flags.is_heritage_audio_public(db)
    return {
        "items": [heritage_service.item_to_dict(i, expose_audio=expose_audio, viewer=viewer) for i in items],
        "total": total,
    }


def _check_upload_permission_and_quota(user_id: Optional[str], request: Request, data_len: int):
    db = SessionLocal()
    try:
        uploader = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
        visibility = "admin_only" if crud.is_admin_user(uploader) else "public"
        uploader_id = uploader.id if uploader is not None else None
        is_admin = crud.is_admin_user(uploader)
        if uploader is not None and not is_admin and settings.user_storage_quota_mb > 0:
            used = crud.user_storage_bytes(db, uploader.id)
            limit_bytes = settings.user_storage_quota_mb * 1024 * 1024
            if used + data_len > limit_bytes:
                return None, None, f"storage quota exceeded: {used // (1024 * 1024)}MB used of {settings.user_storage_quota_mb}MB"
        return uploader_id, visibility, ""
    finally:
        db.close()


def _ingest_heritage_db(
    path, digest: str, size: int, filename: str, title: str, kind: str, artist: str,
    uploader_id: Optional[str], visibility: str, metadata: dict,
):
    with write_slot:
        db = SessionLocal()
        try:
            uploader = crud.get_user_by_id(db, uploader_id) if uploader_id else None
            item, created = heritage_service.ingest_saved(
                db, path, digest, size, filename, title, kind, artist,
                owner_user_id=uploader_id,
                visibility=visibility, **metadata,
            )
            if not created and not crud.can_view_item(item, uploader):
                return None, False
            result = heritage_service.item_to_dict(item)
            result["created"] = created
            return result, True
        finally:
            db.close()


@router.post("/upload")
async def upload_heritage(
    request: Request,
    file: UploadFile = File(...),
    title: str = Form(""),
    type: str = Form(""),
    artist: str = Form(""),
    genre: str = Form(""),
    composer: str = Form(""),
    performers: str = Form(""),
    artisans: str = Form(""),
    collector: str = Form(""),
    recorded_time: str = Form(""),
    location: str = Form(""),
    lyrics: str = Form(""),
    lyrics_with_ornaments: str = Form(""),
    mode_system: str = Form(""),
    verse_structure: str = Form(""),
    instruments: str = Form(""),
    tonal: str = Form(""),
    description: str = Form(""),
    notes: str = Form(""),
    bpm: str = Form(""),
    source: str = Form(""),
    license: str = Form(""),
    user_id: Optional[str] = Depends(require_user),
):
    data = await manager.read_upload_limited(file, manager.MAX_SIZE)
    ext = Path(file.filename or "").suffix.lower()
    if ext not in manager.ALLOWED_EXT:
        raise HTTPException(status_code=400, detail="unsupported type")
    if not manager.audio_magic_ok(ext, data[:16]):
        raise HTTPException(status_code=400, detail="file content does not match its extension")
    bpm_val = None
    bpm_raw = (bpm or "").strip()
    if bpm_raw:
        try:
            bpm_val = float(bpm_raw)
        except ValueError:
            raise HTTPException(status_code=400, detail="bad bpm")
        if not (0.0 < bpm_val <= 300.0):
            raise HTTPException(status_code=400, detail="bad bpm")
    metadata = _collect_metadata(
        genre=genre, composer=composer, performers=performers, artisans=artisans,
        collector=collector, recorded_time=recorded_time, location=location,
        lyrics=lyrics, lyrics_with_ornaments=lyrics_with_ornaments,
        mode_system=mode_system, verse_structure=verse_structure,
        instruments=instruments, tonal=tonal,
        description=description, notes=notes, bpm=bpm_val, source=source, license=license,
    )
    uploader_id, visibility, quota_err = await asyncio.to_thread(
        _check_upload_permission_and_quota, user_id, request, len(data)
    )
    if quota_err:
        raise HTTPException(status_code=413, detail=quota_err)
    if not user_inflight.try_acquire(user_inflight.user_key("heritage-upload", user_id)):
        raise HTTPException(status_code=429, detail=RATE_LIMIT_DETAIL, headers=RATE_LIMIT_HEADERS)
    try:
        path, digest, _fresh = await asyncio.to_thread(
            heritage_service.save_upload_payload, data, file.filename or "audio.wav"
        )
        result, allowed = await asyncio.to_thread(
            _ingest_heritage_db,
            path, digest, len(data), file.filename or "audio.wav", title, type, artist,
            uploader_id, visibility, metadata,
        )
        if not allowed:
            raise HTTPException(status_code=404, detail="upload rejected: duplicate content")
        return result
    finally:
        user_inflight.release(user_inflight.user_key("heritage-upload", user_id))


class YoutubeHeritageRequest(BaseModel):
    title: str
    youtube_url: str
    type: str = ""
    genre: str = ""
    artist: str = ""
    composer: str = ""
    performers: str = ""
    artisans: str = ""
    collector: str = ""
    recorded_time: str = ""
    location: str = ""
    source: str = ""
    license: str = ""
    lyrics: str = ""
    lyrics_with_ornaments: str = ""
    mode_system: str = ""
    verse_structure: str = ""
    rhyme_guide: str = ""
    instruments: str = ""
    tonal: str = ""
    description: str = ""
    notes: str = ""
    bpm: Optional[float] = None
    is_instrumental: bool = False
    featured_in_creation: bool = True
    visibility: str = "public"


class HeritageUpdateRequest(BaseModel):
    title: Optional[str] = None
    type: Optional[str] = None
    genre: Optional[str] = None
    artist: Optional[str] = None
    composer: Optional[str] = None
    performers: Optional[str] = None
    artisans: Optional[str] = None
    collector: Optional[str] = None
    recorded_time: Optional[str] = None
    location: Optional[str] = None
    source: Optional[str] = None
    license: Optional[str] = None
    lyrics: Optional[str] = None
    lyrics_with_ornaments: Optional[str] = None
    mode_system: Optional[str] = None
    verse_structure: Optional[str] = None
    rhyme_guide: Optional[str] = None
    instruments: Optional[str] = None
    tonal: Optional[str] = None
    description: Optional[str] = None
    notes: Optional[str] = None
    bpm: Optional[float] = None
    youtube_url: Optional[str] = None
    is_instrumental: Optional[bool] = None
    featured_in_creation: Optional[bool] = None
    visibility: Optional[str] = None


@router.post("/youtube")
def create_youtube_heritage(
    req: YoutubeHeritageRequest,
    admin_id: str = Depends(require_admin_fresh),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    title = req.title.strip()
    if not title:
        raise HTTPException(status_code=400, detail="title required")
    normalized_url = heritage_service.normalize_youtube_url(req.youtube_url)
    if not normalized_url:
        raise HTTPException(status_code=400, detail="invalid youtube url")
    vis = (req.visibility or "public").strip()
    if vis not in ("public", "admin_only"):
        raise HTTPException(status_code=400, detail="visibility must be public or admin_only")
    if req.bpm is not None and not (0.0 < req.bpm <= 300.0):
        raise HTTPException(status_code=400, detail="bad bpm")
    yt_id = heritage_service.extract_youtube_id(normalized_url)
    digest = hashlib.sha256(f"yt:{yt_id}:{uuid.uuid4().hex}".encode("utf-8")).hexdigest()
    item = crud.create_item(
        db,
        title=title,
        type=req.type.strip(),
        sha256=digest,
        filename="",
        size=0,
        artist=req.artist.strip(),
        owner_user_id=admin_id,
        visibility=vis,
        genre=req.genre.strip(),
        composer=req.composer.strip(),
        performers=req.performers.strip(),
        artisans=req.artisans.strip(),
        collector=req.collector.strip(),
        recorded_time=req.recorded_time.strip(),
        location=req.location.strip(),
        source=req.source.strip(),
        license=req.license.strip(),
        lyrics=req.lyrics,
        lyrics_with_ornaments=req.lyrics_with_ornaments,
        mode_system=req.mode_system.strip(),
        verse_structure=req.verse_structure.strip(),
        rhyme_guide=req.rhyme_guide.strip(),
        instruments=req.instruments.strip(),
        tonal=req.tonal.strip(),
        description=req.description.strip(),
        notes=req.notes.strip(),
        bpm=req.bpm,
        youtube_url=normalized_url,
        is_instrumental=bool(req.is_instrumental),
        featured_in_creation=bool(req.featured_in_creation),
    )
    from .admin import invalidate_stats_cache

    invalidate_stats_cache()
    security_log.security_event("heritage_youtube_created", admin=admin_id, item_id=item.id, youtube_id=yt_id)
    return heritage_service.item_to_dict(item, expose_audio=feature_flags.is_heritage_audio_public(db))


@router.patch("/{item_id}")
def update_heritage(
    item_id: str,
    req: HeritageUpdateRequest,
    admin_id: str = Depends(require_admin_fresh),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    item = crud.get_item(db, item_id)
    if not item:
        raise HTTPException(status_code=404, detail="not found")
    updates: dict = {}
    if req.title is not None:
        title = req.title.strip()
        if not title:
            raise HTTPException(status_code=400, detail="title required")
        updates["title"] = title
    if req.youtube_url is not None:
        raw_yt = req.youtube_url.strip()
        if not raw_yt:
            updates["youtube_url"] = ""
        else:
            normalized = heritage_service.normalize_youtube_url(raw_yt)
            if not normalized:
                raise HTTPException(status_code=400, detail="invalid youtube url")
            updates["youtube_url"] = normalized
    if req.visibility is not None:
        vis = req.visibility.strip()
        if vis not in ("public", "admin_only"):
            raise HTTPException(status_code=400, detail="visibility must be public or admin_only")
        updates["visibility"] = vis
    if req.bpm is not None:
        if not (0.0 < req.bpm <= 300.0):
            raise HTTPException(status_code=400, detail="bad bpm")
        updates["bpm"] = req.bpm
    for field in (
        "type", "genre", "artist", "composer", "performers", "artisans", "collector",
        "recorded_time", "location", "source", "license", "lyrics", "lyrics_with_ornaments",
        "mode_system", "verse_structure", "rhyme_guide", "instruments", "tonal",
        "description", "notes", "is_instrumental", "featured_in_creation",
    ):
        val = getattr(req, field)
        if val is not None:
            updates[field] = val
    updated = crud.update_item_metadata(db, item_id, **updates) if updates else item
    if any(k in updates for k in ("lyrics", "lyrics_with_ornaments", "is_instrumental")):
        from ..services import compare_service

        compare_service.invalidate_reference(f"lesson:{updated.sha256 or updated.id}:")
    from .admin import invalidate_stats_cache

    invalidate_stats_cache()
    security_log.security_event("heritage_updated", admin=admin_id, item_id=item_id)
    return heritage_service.item_to_dict(updated, expose_audio=feature_flags.is_heritage_audio_public(db))


@router.get("/{item_id}")
def get_heritage(request: Request, item_id: str, db: Session = Depends(get_db)):
    viewer = resolve_bearer_user(request, db)
    item = crud.get_item(db, item_id)
    if not item or not crud.can_view_item(item, viewer):
        raise HTTPException(status_code=404, detail="not found")
    return heritage_service.item_to_dict(item, expose_audio=feature_flags.is_heritage_audio_public(db), viewer=viewer)


@router.delete("/{item_id}")
def delete_own_heritage(
    item_id: str,
    request: Request,
    user_id: Optional[str] = Depends(require_user),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    caller = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
    if caller is None or not getattr(caller, "active", True):
        raise HTTPException(status_code=401, detail="authentication required")
    item = crud.get_item(db, item_id)
    if not item:
        raise HTTPException(status_code=404, detail="not found")
    is_owner = bool(item.owner_user_id and item.owner_user_id == caller.id)
    is_admin = crud.is_admin_user(caller)
    if not is_owner and not is_admin:
        raise HTTPException(status_code=403, detail="forbidden")
    deleted_id, title, removed = heritage_service.delete_heritage_item_and_files(db, item)
    security_log.security_event("heritage_item_deleted", actor=caller.username, item_id=deleted_id, title=title)
    return {"deleted": deleted_id, "title": title, "files_removed": removed}


@router.get("/{item_id}/audio")
def download_audio(item_id: str, db: Session = Depends(get_db), access: Optional[str] = Depends(require_audio_access)):
    item = crud.get_item(db, item_id)
    if not item:
        raise HTTPException(status_code=404, detail="not found")
    if not feature_flags.is_heritage_audio_public(db):
        raise HTTPException(status_code=403, detail="heritage audio hidden for copyright protection")
    if not item.filename:
        raise HTTPException(status_code=404, detail="no local audio for item")
    if not manager.safe_original_name(item.filename):
        raise HTTPException(status_code=400, detail="bad filename")
    path = manager.original_dir() / item.filename
    if not path.exists():
        raise HTTPException(status_code=404, detail="file missing")
    return FileResponse(path)


@router.get("/{item_id}/audio-url")
def issue_audio_url(request: Request, item_id: str, db: Session = Depends(get_db), user_id: Optional[str] = Depends(require_user)):
    viewer = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
    item = crud.get_item(db, item_id)
    if not item or not crud.can_view_item(item, viewer):
        raise HTTPException(status_code=404, detail="not found")
    if not feature_flags.is_heritage_audio_public(db):
        raise HTTPException(status_code=403, detail="heritage audio hidden for copyright protection")
    if not heritage_service.has_local_audio(item):
        raise HTTPException(status_code=404, detail="no local audio for item")
    token = sign_path(f"/api/heritage/{item_id}/audio", scope=f"vis:{getattr(item, 'visibility', None) or 'public'}")
    return {"url": token["url"], "expires": token["expires"]}


@router.get("/{item_id}/local-source")
def download_local_source(request: Request, item_id: str, db: Session = Depends(get_db), user_id: Optional[str] = Depends(require_user)):
    viewer = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
    item = crud.get_item(db, item_id)
    if not item or not crud.can_view_item(item, viewer):
        raise HTTPException(status_code=404, detail="not found")
    has_browser_headers = bool(
        request.headers.get("origin")
        or request.headers.get("sec-fetch-mode")
        or request.headers.get("sec-fetch-site")
    )
    is_native = request.headers.get("x-hue-client", "").strip().lower() == "native-app" and not has_browser_headers
    if not feature_flags.is_heritage_audio_public(db) and not is_native:
        raise HTTPException(status_code=403, detail="heritage audio hidden for copyright protection")
    if not item.filename:
        raise HTTPException(status_code=404, detail="no local audio for item")
    if not manager.safe_original_name(item.filename):
        raise HTTPException(status_code=400, detail="bad filename")
    path = manager.original_dir() / item.filename
    if not path.exists():
        raise HTTPException(status_code=404, detail="file missing")
    return FileResponse(path, headers={"Cache-Control": "private, no-store"})
