import threading
import time
from typing import Literal, Optional
from datetime import datetime, timedelta
from pathlib import Path

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy import func as sqlfunc
from sqlalchemy.orm import Session

from ..config import settings
from ..database.session import acquire_write_slot, get_db
from ..database import crud
from ..database.models import AudioFile, HeritageItem, InviteCode, Task, User
from .. import security_log
from ..services import feature_flags, heritage_service, visits, vocal_preview_service
from .auth import require_admin, require_admin_fresh, require_staff

router = APIRouter(prefix="/admin", tags=["admin"])

STATS_TTL_SECONDS = 30.0
GENERATED_TTL_SECONDS = 60.0
_stats_lock = threading.Lock()
_stats_cache: dict = {"data": None, "ts": 0.0, "generated": None, "generated_ts": 0.0}


def invalidate_stats_cache() -> None:
    with _stats_lock:
        _stats_cache["data"] = None
        _stats_cache["generated"] = None


def _engine_online() -> bool:
    try:
        from ..ai import ace_step_engine

        return ace_step_engine.api_available()
    except Exception:
        return False


def _scan_generated_bytes() -> int:
    generated_dir = Path(settings.storage_dir) / "generated"
    if not generated_dir.exists():
        return 0
    try:
        return sum(f.stat().st_size for f in generated_dir.rglob("*") if f.is_file())
    except OSError:
        return 0


@router.get("/stats")
def admin_stats(refresh: int = 0, staff_id: str = Depends(require_staff), db: Session = Depends(get_db)):
    now = time.time()
    with _stats_lock:
        cached = _stats_cache["data"]
        cache_ts = _stats_cache["ts"]
        cached_generated = _stats_cache["generated"]
        cached_generated_ts = _stats_cache["generated_ts"]
    if refresh or cached is None or now - cache_ts >= STATS_TTL_SECONDS:
        invites_total = db.query(InviteCode).count()
        invites_unused = crud.count_active_invites(db)
        items_total = db.query(HeritageItem).count()
        items_bytes = db.query(sqlfunc.coalesce(sqlfunc.sum(HeritageItem.size), 0)).scalar() or 0
        derived_files = db.query(AudioFile).filter(AudioFile.kind != "original").count()
        derived_bytes = (
            db.query(sqlfunc.coalesce(sqlfunc.sum(AudioFile.size), 0))
            .filter(AudioFile.kind != "original")
            .scalar()
            or 0
        )
        tasks_by_status = {row[0] or "unknown": row[1] for row in db.query(Task.status, sqlfunc.count()).group_by(Task.status).all()}
        tasks_by_kind = {row[0] or "unknown": row[1] for row in db.query(Task.kind, sqlfunc.count()).group_by(Task.kind).all()}
        generated_bytes = cached_generated
        if generated_bytes is None or now - cached_generated_ts > GENERATED_TTL_SECONDS:
            generated_bytes = _scan_generated_bytes()
            with _stats_lock:
                _stats_cache["generated"] = generated_bytes
                _stats_cache["generated_ts"] = now
        cached = {
            "invites": {"total": invites_total, "unused": invites_unused},
            "storage": {
                "items_total": items_total,
                "items_bytes": items_bytes,
                "derived_files": derived_files,
                "derived_bytes": derived_bytes,
                "generated_bytes": generated_bytes,
            },
            "tasks": {"by_status": tasks_by_status, "by_kind": tasks_by_kind},
            "engine_online": _engine_online(),
        }
        with _stats_lock:
            _stats_cache["data"] = cached
            _stats_cache["ts"] = now
    users_total = db.query(User).count()
    users_active = db.query(User).filter(User.active == 1).count()
    workers_active = db.query(User).filter(User.role == "worker", User.active == 1).count()
    users_beta = db.query(User).filter(User.is_beta == 1, User.active == 1).count()
    payload = dict(cached)
    payload["visits"] = visits.summary(db)
    payload["users"] = {
        "total": users_total,
        "active": users_active,
        "workers": workers_active,
        "beta": users_beta,
    }
    return payload


def _staff_viewer(db: Session, staff_id: str):
    return crud.get_user_by_id(db, staff_id)


@router.get("/storage")
def admin_storage(
    q: str = "",
    limit: int = 100,
    offset: int = 0,
    staff_id: str = Depends(require_staff),
    db: Session = Depends(get_db),
):
    admin_user = _staff_viewer(db, staff_id)
    lim = max(1, min(limit, 200))
    items = crud.list_items(db, q, lim, offset=max(0, offset), viewer=admin_user, include_private=True)
    total = crud.count_items(db, q, viewer=admin_user, include_private=True)
    item_ids = [i.id for i in items]
    files_map: dict = {}
    if item_ids:
        for f in db.query(AudioFile).filter(AudioFile.item_id.in_(item_ids)).all():
            files_map.setdefault(f.item_id, []).append(f)
    owner_ids = {i.owner_user_id for i in items if getattr(i, "owner_user_id", None)}
    owner_map: dict = {}
    if owner_ids:
        for u in db.query(User).filter(User.id.in_(owner_ids)).all():
            owner_map[u.id] = u.username
    original_dir = Path(settings.storage_dir) / "heritage" / "original"
    rows = []
    for item in items:
        files = files_map.get(item.id, [])
        derived = [f for f in files if f.kind != "original"]
        has_audio = bool(item.filename and (original_dir / item.filename).exists())
        yt_url = getattr(item, "youtube_url", "") or ""
        rows.append(
            {
                "id": item.id,
                "title": item.title,
                "type": item.type,
                "filename": item.filename,
                "size": item.size,
                "created_at": str(item.created_at),
                "original_exists": has_audio,
                "has_audio": has_audio,
                "youtube_url": yt_url,
                "youtube_id": heritage_service.extract_youtube_id(yt_url) if yt_url else "",
                "lyrics": item.lyrics or "",
                "lyrics_with_ornaments": getattr(item, "lyrics_with_ornaments", "") or "",
                "visibility": getattr(item, "visibility", None) or "public",
                "owner_username": owner_map.get(getattr(item, "owner_user_id", None), ""),
                "derived_files": [{"kind": f.kind, "size": f.size} for f in derived],
                "derived_bytes": sum(f.size for f in derived),
            }
        )
    return {
        "items_total": total,
        "count": len(rows),
        "items": rows,
    }


class VisibilityRequest(BaseModel):
    visibility: str


@router.patch("/storage/{item_id}/visibility")
def admin_set_visibility(
    item_id: str,
    req: VisibilityRequest,
    admin_id: str = Depends(require_admin_fresh),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    item = crud.get_item(db, item_id)
    if not item:
        raise HTTPException(status_code=404, detail="item not found")
    vis = req.visibility.strip()
    if vis not in ("public", "admin_only"):
        raise HTTPException(status_code=400, detail="visibility must be public or admin_only")
    old = getattr(item, "visibility", None) or "public"
    item.visibility = vis
    db.commit()
    db.refresh(item)
    invalidate_stats_cache()
    security_log.security_event(
        "admin_visibility_changed", admin=admin_id, item_id=item_id, title=item.title, old=old, new=vis
    )
    return {"id": item.id, "title": item.title, "visibility": item.visibility}


@router.delete("/storage/{item_id}")
def admin_delete_storage_item(
    item_id: str,
    admin_id: str = Depends(require_admin_fresh),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    item = crud.get_item(db, item_id)
    if not item:
        raise HTTPException(status_code=404, detail="item not found")
    from ..services import heritage_service

    item_id, title, removed = heritage_service.delete_heritage_item_and_files(db, item)
    invalidate_stats_cache()
    security_log.security_event("storage_item_deleted", admin=admin_id, item_id=item_id, title=title)
    return {"deleted": item_id, "title": title, "files_removed": removed}


@router.post("/maintenance/cleanup")
def admin_cleanup(
    admin_id: str = Depends(require_admin_fresh),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    from ..services import maintenance

    result = maintenance.run_maintenance(db)
    details = result["details"]
    tasks_deleted = details.get("tasks", {}).get("deleted", 0)
    invalidate_stats_cache()
    security_log.security_event(
        "admin_cleanup_run", admin=admin_id, freed_bytes=result["freed_bytes"], tasks_deleted=tasks_deleted
    )
    return {"freed_bytes": result["freed_bytes"], "details": details}


@router.get("/crash-reports")
def admin_list_crash_reports(
    limit: int = 100,
    offset: int = 0,
    admin_id: str = Depends(require_admin),
    db: Session = Depends(get_db),
):
    rows = crud.list_crash_reports(db, limit=limit, offset=offset)
    return {
        "items": [
            {
                "id": r.id,
                "user_id": r.user_id,
                "app_version": r.app_version,
                "platform": r.platform,
                "summary": r.summary,
                "created_at": r.created_at.isoformat() if r.created_at else None,
            }
            for r in rows
        ]
    }


@router.get("/crash-reports/{report_id}")
def admin_crash_report_detail(
    report_id: str,
    admin_id: str = Depends(require_admin),
    db: Session = Depends(get_db),
):
    from ..database.models import CrashReport

    row = db.get(CrashReport, report_id)
    if not row:
        raise HTTPException(status_code=404, detail="crash report not found")
    return {
        "id": row.id,
        "user_id": row.user_id,
        "app_version": row.app_version,
        "platform": row.platform,
        "summary": row.summary,
        "detail": row.detail,
        "created_at": row.created_at.isoformat() if row.created_at else None,
    }


@router.delete("/crash-reports")
def admin_clear_crash_reports(
    admin_id: str = Depends(require_admin_fresh),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    deleted = crud.clear_crash_reports(db)
    security_log.security_event("crash_reports_cleared", admin=admin_id, deleted=deleted)
    return {"deleted": deleted}


@router.get("/learning/stats")
def admin_learning_stats(staff_id: str = Depends(require_staff), db: Session = Depends(get_db)):
    return crud.learning_stats(db)


@router.get("/security/events")
def admin_security_events(
    limit: int = 100,
    offset: int = 0,
    event: str = "",
    q: str = "",
    admin_id: str = Depends(require_admin),
):
    lim = max(1, min(limit, 500))
    return security_log.read_events(limit=lim, offset=max(0, offset), event=event.strip(), q=q.strip())


def _parse_log_ts(value: str):
    try:
        return datetime.strptime(value.strip(), "%Y-%m-%d %H:%M:%S,%f")
    except (ValueError, TypeError):
        return None


@router.get("/security/summary")
def admin_security_summary(admin_id: str = Depends(require_admin)):
    data = security_log.read_events(limit=5000, offset=0)
    cutoff = datetime.now() - timedelta(hours=24)
    counts: dict = {}
    last_admin_login = None
    for rec in data["events"]:
        ts = _parse_log_ts(rec["ts"])
        if ts is not None and ts >= cutoff:
            counts[rec["event"]] = counts.get(rec["event"], 0) + 1
        if rec["event"] == "admin_login" and last_admin_login is None:
            last_admin_login = {"ts": rec["ts"], "fields": rec["fields"]}
    return {
        "window_hours": 24,
        "scanned_total": data["total"],
        "truncated": data["truncated"],
        "counts": counts,
        "last_admin_login": last_admin_login,
    }


class VocalPreviewRequest(BaseModel):
    enabled: bool


@router.get("/vocal-preview")
def vocal_preview_status(admin_id: str = Depends(require_admin), db: Session = Depends(get_db)):
    enabled = vocal_preview_service.is_enabled(db)
    return {"enabled": enabled, "ready": vocal_preview_service.engine_ready() if enabled else False}


@router.patch("/vocal-preview")
def update_vocal_preview(
    req: VocalPreviewRequest,
    admin_id: str = Depends(require_admin_fresh),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    if req.enabled and not vocal_preview_service.engine_ready():
        raise HTTPException(status_code=503, detail="vocal preview engine unavailable")
    crud.set_system_setting(db, vocal_preview_service.ENABLE_KEY, "true" if req.enabled else "false")
    security_log.security_event("admin_vocal_preview_updated", admin=admin_id, enabled=req.enabled)
    return {"enabled": req.enabled, "ready": req.enabled}


class HolidayThemeRequest(BaseModel):
    holiday_theme: Literal["default", "new_year", "lunar_new_year"]


@router.patch("/holiday-theme")
def admin_update_holiday_theme(
    req: HolidayThemeRequest,
    admin_id: str = Depends(require_admin_fresh),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    crud.set_system_setting(db, "holiday_theme", req.holiday_theme)
    security_log.security_event("admin_holiday_theme_updated", admin=admin_id, holiday_theme=req.holiday_theme)
    return {"holiday_theme": req.holiday_theme}


class FeatureFlagsRequest(BaseModel):
    creation_enabled: Optional[bool] = None
    transcription_enabled: Optional[bool] = None
    heritage_audio_public: Optional[bool] = None


@router.patch("/features")
def admin_update_features(
    req: FeatureFlagsRequest,
    admin_id: str = Depends(require_admin_fresh),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    updates = {}
    if req.creation_enabled is not None:
        updates["creation_enabled"] = req.creation_enabled
    if req.transcription_enabled is not None:
        updates["transcription_enabled"] = req.transcription_enabled
    if req.heritage_audio_public is not None:
        updates["heritage_audio_public"] = req.heritage_audio_public
    result = feature_flags.set_features(db, updates)
    security_log.security_event("admin_features_updated", admin=admin_id, **result)
    return result
