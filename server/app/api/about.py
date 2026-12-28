from __future__ import annotations

import asyncio
import json
from typing import Any, List, Optional

from fastapi import APIRouter, Depends, File, HTTPException, Request, Response, UploadFile
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from sqlalchemy import func, update
from sqlalchemy.orm import Session

from .. import security_log
from ..config import settings
from ..database import crud
from ..database.models import AboutEntry
from ..database.session import SessionLocal, acquire_write_slot, get_db, write_slot
from ..rate_limit import RATE_LIMIT_DETAIL, RATE_LIMIT_HEADERS
from ..services import about_service, user_inflight
from .auth import _role_of, require_admin_fresh, require_staff

router = APIRouter(prefix="/about", tags=["about"])


class AboutCreateRequest(BaseModel):
    topic: str
    title_vi: str
    title_en: str = ""
    tag_vi: str = ""
    tag_en: str = ""
    subtitle_vi: str = ""
    subtitle_en: str = ""
    summary_vi: str = ""
    summary_en: str = ""
    highlights_vi: List[str] = Field(default_factory=list)
    highlights_en: List[str] = Field(default_factory=list)
    match_terms: List[str] = Field(default_factory=list)
    motif: str = ""
    accent_index: int = 0
    source_url: str = ""
    source_label_vi: str = ""
    source_label_en: str = ""


class AboutUpdateRequest(BaseModel):
    title_vi: Optional[str] = None
    title_en: Optional[str] = None
    tag_vi: Optional[str] = None
    tag_en: Optional[str] = None
    subtitle_vi: Optional[str] = None
    subtitle_en: Optional[str] = None
    summary_vi: Optional[str] = None
    summary_en: Optional[str] = None
    highlights_vi: Optional[List[str]] = None
    highlights_en: Optional[List[str]] = None
    match_terms: Optional[List[str]] = None
    motif: Optional[str] = None
    accent_index: Optional[int] = None
    source_url: Optional[str] = None
    source_label_vi: Optional[str] = None
    source_label_en: Optional[str] = None
    expected_version: Optional[int] = None
    base_values: Optional[dict[str, Any]] = None


class AboutReorderRequest(BaseModel):
    topic: str
    ids: List[str]


def _require_variable_topic(topic: str):
    if topic == "traditions":
        raise HTTPException(status_code=403, detail="Music traditions allow text edits only")


def _actor_info(db: Session, user_id: str) -> tuple[str, str]:
    user = crud.get_user_by_id(db, user_id)
    if user is None:
        return "", "unknown"
    return user.username, _role_of(user)


@router.get("")
def get_about_catalog(
    response: Response,
    topic: str = "",
    db: Session = Depends(get_db),
):
    filtered_topic = about_service.normalize_topic(topic) if topic.strip() else None
    response.headers["Cache-Control"] = "no-cache"
    return about_service.list_catalog(db, topic=filtered_topic)


@router.get("/{entry_id}/image")
def get_about_image(entry_id: str, db: Session = Depends(get_db)):
    entry = db.get(AboutEntry, entry_id)
    if entry is None or not entry.image_filename or not about_service.safe_image_name(entry.image_filename):
        raise HTTPException(status_code=404, detail="about entry image not found")
    path = about_service.about_images_dir() / entry.image_filename
    if not path.is_file():
        raise HTTPException(status_code=404, detail="about entry image not found")
    media = about_service.IMAGE_MEDIA_BY_EXT.get(path.suffix.lower(), "application/octet-stream")
    return FileResponse(path, media_type=media, headers={"Cache-Control": "public, max-age=86400"})


@router.post("")
def create_about_entry(
    req: AboutCreateRequest,
    staff_id: str = Depends(require_staff),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    topic = about_service.normalize_topic(req.topic)
    _require_variable_topic(topic)
    title_vi = about_service.normalize_text(req.title_vi, 200, "title_vi required", required=True)
    title_en = about_service.normalize_text(req.title_en, 200, "invalid text length")
    tag_vi = about_service.normalize_text(req.tag_vi, 100, "invalid text length")
    tag_en = about_service.normalize_text(req.tag_en, 100, "invalid text length")
    subtitle_vi = about_service.normalize_text(req.subtitle_vi, 400, "invalid text length")
    subtitle_en = about_service.normalize_text(req.subtitle_en, 400, "invalid text length")
    summary_vi = about_service.normalize_text(req.summary_vi, 4000, "invalid text length")
    summary_en = about_service.normalize_text(req.summary_en, 4000, "invalid text length")
    highlights_vi = about_service.normalize_string_list(req.highlights_vi, 20, 300, "invalid list")
    highlights_en = about_service.normalize_string_list(req.highlights_en, 20, 300, "invalid list")
    match_terms = about_service.normalize_string_list(req.match_terms, 30, 100, "invalid list")
    motif = about_service.normalize_motif(req.motif, topic)
    accent_index = about_service.normalize_accent(req.accent_index, 0)
    source_url = about_service.normalize_source_url(req.source_url)
    source_label_vi = about_service.normalize_text(req.source_label_vi, 240, "invalid text length")
    source_label_en = about_service.normalize_text(req.source_label_en, 240, "invalid text length")

    max_order = db.query(func.max(AboutEntry.sort_order)).filter(AboutEntry.topic == topic).scalar() or 0
    now = about_service.utc_now()
    entry = AboutEntry(
        id=about_service.generate_entry_id(db, title_vi),
        topic=topic,
        sort_order=int(max_order) + 1,
        tag_vi=tag_vi,
        tag_en=tag_en,
        title_vi=title_vi,
        title_en=title_en,
        subtitle_vi=subtitle_vi,
        subtitle_en=subtitle_en,
        summary_vi=summary_vi,
        summary_en=summary_en,
        highlights_json_vi=json.dumps(highlights_vi, ensure_ascii=False),
        highlights_json_en=json.dumps(highlights_en, ensure_ascii=False),
        match_terms_json=json.dumps(match_terms, ensure_ascii=False),
        motif=motif,
        accent_index=accent_index,
        source_url=source_url,
        source_label_vi=source_label_vi,
        source_label_en=source_label_en,
        image_filename="",
        image_rev=0,
        content_version=1,
        is_builtin=0,
        created_by=staff_id,
        updated_by=staff_id,
        created_at=now,
        updated_at=now,
    )
    db.add(entry)
    db.commit()
    db.refresh(entry)
    actor_name, actor_role = _actor_info(db, staff_id)
    security_log.security_event(
        "about_entry_created",
        actor_id=staff_id,
        actor=actor_name,
        role=actor_role,
        entry_id=entry.id,
        topic=entry.topic,
        title=entry.title_vi,
    )
    return about_service.serialize_single_entry(db, entry)


@router.post("/reorder")
def reorder_about_entries(
    req: AboutReorderRequest,
    staff_id: str = Depends(require_staff),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    topic = about_service.normalize_topic(req.topic)
    _require_variable_topic(topic)
    existing = (
        db.query(AboutEntry)
        .filter(AboutEntry.topic == topic)
        .order_by(AboutEntry.sort_order.asc(), AboutEntry.created_at.asc(), AboutEntry.id.asc())
        .all()
    )
    by_id = {row.id: row for row in existing}
    ordered_ids: list[str] = []
    seen: set[str] = set()
    for raw_id in req.ids:
        if raw_id in by_id and raw_id not in seen:
            ordered_ids.append(raw_id)
            seen.add(raw_id)
    for row in existing:
        if row.id not in seen:
            ordered_ids.append(row.id)
    now = about_service.utc_now()
    for idx, entry_id in enumerate(ordered_ids, start=1):
        row = by_id[entry_id]
        row.sort_order = idx
        row.updated_by = staff_id
        row.updated_at = now
    db.commit()
    actor_name, actor_role = _actor_info(db, staff_id)
    security_log.security_event(
        "about_entries_reordered",
        actor_id=staff_id,
        actor=actor_name,
        role=actor_role,
        topic=topic,
        count=len(ordered_ids),
    )
    return about_service.list_catalog(db)


@router.get("/history")
def about_history(response: Response, admin_id: str = Depends(require_admin_fresh)):
    response.headers["Cache-Control"] = "private, no-store"
    actions = frozenset({
        "about_entry_created", "about_entry_updated", "about_entry_deleted",
        "about_image_updated", "about_image_deleted", "about_entries_reordered",
        "about_defaults_restored",
    })
    rows = security_log.read_events(limit=100, allowed_events=actions)["events"]
    return [
        {
            "time": row["ts"].split(",")[0],
            "action": row["event"],
            **{key: row["fields"].get(key, "") for key in ("actor", "role", "topic", "title")},
        }
        for row in rows
    ]


def _normalize_patch_field(field: str, raw: Any, topic: str, fallback_accent: int) -> tuple[str, Any, Any]:
    if field == "title_vi":
        val = about_service.normalize_text(raw, 200, "title_vi required", required=True)
        return "title_vi", val, val
    if field == "title_en":
        val = about_service.normalize_text(raw, 200, "invalid text length")
        return "title_en", val, val
    if field == "tag_vi":
        val = about_service.normalize_text(raw, 100, "invalid text length")
        return "tag_vi", val, val
    if field == "tag_en":
        val = about_service.normalize_text(raw, 100, "invalid text length")
        return "tag_en", val, val
    if field == "subtitle_vi":
        val = about_service.normalize_text(raw, 400, "invalid text length")
        return "subtitle_vi", val, val
    if field == "subtitle_en":
        val = about_service.normalize_text(raw, 400, "invalid text length")
        return "subtitle_en", val, val
    if field == "summary_vi":
        val = about_service.normalize_text(raw, 4000, "invalid text length")
        return "summary_vi", val, val
    if field == "summary_en":
        val = about_service.normalize_text(raw, 4000, "invalid text length")
        return "summary_en", val, val
    if field == "highlights_vi":
        vals = about_service.normalize_string_list(raw, 20, 300, "invalid list")
        return "highlights_json_vi", json.dumps(vals, ensure_ascii=False), vals
    if field == "highlights_en":
        vals = about_service.normalize_string_list(raw, 20, 300, "invalid list")
        return "highlights_json_en", json.dumps(vals, ensure_ascii=False), vals
    if field == "match_terms":
        vals = about_service.normalize_string_list(raw, 30, 100, "invalid list")
        return "match_terms_json", json.dumps(vals, ensure_ascii=False), vals
    if field == "motif":
        val = about_service.normalize_motif(raw, topic)
        return "motif", val, val
    if field == "accent_index":
        val = about_service.normalize_accent(raw, fallback_accent)
        return "accent_index", val, val
    if field == "source_url":
        val = about_service.normalize_source_url(raw)
        return "source_url", val, val
    if field == "source_label_vi":
        val = about_service.normalize_text(raw, 240, "invalid text length")
        return "source_label_vi", val, val
    if field == "source_label_en":
        val = about_service.normalize_text(raw, 240, "invalid text length")
        return "source_label_en", val, val
    raise HTTPException(status_code=400, detail="invalid field")


@router.patch("/{entry_id}")
def update_about_entry(
    entry_id: str,
    req: AboutUpdateRequest,
    staff_id: str = Depends(require_staff),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    entry = db.get(AboutEntry, entry_id)
    if entry is None:
        raise HTTPException(status_code=404, detail="about entry not found")
    requested_fields = req.model_fields_set - {"expected_version", "base_values"}
    if entry.topic == "traditions" and (
        ("motif" in requested_fields and req.motif != entry.motif)
        or ("accent_index" in requested_fields and req.accent_index != entry.accent_index)
    ):
        _require_variable_topic(entry.topic)
    if req.expected_version is None:
        raise HTTPException(
            status_code=428,
            detail={
                "code": "about_version_required",
                "message": "Vui lòng tải lại trang hoặc cập nhật ứng dụng trước khi chỉnh sửa.",
            },
        )
    col_updates: dict[str, Any] = {}
    normalized_values: dict[str, Any] = {}
    for field in requested_fields:
        col, col_val, norm_val = _normalize_patch_field(
            field, getattr(req, field), entry.topic, int(entry.accent_index or 0)
        )
        col_updates[col] = col_val
        normalized_values[field] = norm_val
    current_version = int(getattr(entry, "content_version", 1) or 1)
    current_dict = about_service.serialize_single_entry(db, entry)
    if req.expected_version != current_version:
        base_values = req.base_values or {}
        conflicting: list[str] = []
        for field in sorted(requested_fields):
            if normalized_values[field] == current_dict.get(field):
                continue
            if field not in base_values:
                conflicting.append(field)
                continue
            try:
                _, _, base_norm = _normalize_patch_field(
                    field, base_values[field], entry.topic, int(entry.accent_index or 0)
                )
            except HTTPException:
                conflicting.append(field)
                continue
            if base_norm != current_dict.get(field):
                conflicting.append(field)
        if conflicting:
            raise HTTPException(
                status_code=409,
                detail={
                    "code": "about_conflict",
                    "message": "about entry was updated by another editor",
                    "current": current_dict,
                    "conflicting_fields": conflicting,
                },
            )
    if not col_updates:
        return current_dict
    col_updates["updated_by"] = staff_id
    col_updates["updated_at"] = about_service.utc_now()
    col_updates["content_version"] = current_version + 1
    result = db.execute(
        update(AboutEntry)
        .where(AboutEntry.id == entry_id, AboutEntry.content_version == current_version)
        .values(**col_updates)
    )
    if result.rowcount != 1:
        db.rollback()
        latest = db.get(AboutEntry, entry_id)
        if latest is None:
            raise HTTPException(status_code=404, detail="about entry not found")
        latest_dict = about_service.serialize_single_entry(db, latest)
        raise HTTPException(
            status_code=409,
            detail={
                "code": "about_conflict",
                "message": "about entry was updated by another editor",
                "current": latest_dict,
                "conflicting_fields": sorted(requested_fields),
            },
        )
    db.commit()
    db.expire_all()
    entry = db.get(AboutEntry, entry_id)
    actor_name, actor_role = _actor_info(db, staff_id)
    security_log.security_event(
        "about_entry_updated",
        actor_id=staff_id,
        actor=actor_name,
        role=actor_role,
        entry_id=entry.id,
        topic=entry.topic,
        title=entry.title_vi,
    )
    return about_service.serialize_single_entry(db, entry)


def _authorize_about_image_upload(request: Request, entry_id: str) -> tuple[str, str, str, int]:
    db = SessionLocal()
    try:
        staff_id = require_staff(request, db)
        entry = db.get(AboutEntry, entry_id)
        if entry is None:
            raise HTTPException(status_code=404, detail="about entry not found")
        _require_variable_topic(entry.topic)
        actor_name, actor_role = _actor_info(db, staff_id)
        return staff_id, actor_name, actor_role, int(entry.image_rev or 0) + 1
    finally:
        db.close()


def _commit_about_image(entry_id: str, staff_id: str, filename: str, rev: int) -> tuple[str, Optional[dict]]:
    with write_slot:
        db = SessionLocal()
        try:
            entry = db.get(AboutEntry, entry_id)
            if entry is None:
                return "", None
            old_filename = entry.image_filename or ""
            entry.image_filename = filename
            entry.image_rev = max(rev, int(entry.image_rev or 0) + 1)
            entry.content_version = int(getattr(entry, "content_version", 1) or 1) + 1
            entry.updated_by = staff_id
            entry.updated_at = about_service.utc_now()
            db.commit()
            db.refresh(entry)
            return old_filename, about_service.serialize_single_entry(db, entry)
        finally:
            db.close()


@router.post("/{entry_id}/image")
async def upload_about_image(
    entry_id: str,
    request: Request,
    file: UploadFile = File(...),
):
    staff_id, actor_name, actor_role, next_rev = await asyncio.to_thread(
        _authorize_about_image_upload, request, entry_id
    )
    if not user_inflight.try_acquire(user_inflight.user_key("about-image", staff_id)):
        raise HTTPException(status_code=429, detail=RATE_LIMIT_DETAIL, headers=RATE_LIMIT_HEADERS)
    try:
        max_bytes = max(1, int(settings.about_image_max_bytes))
        raw = await file.read(max_bytes + 1)
        if not raw:
            raise HTTPException(status_code=400, detail="empty file")
        if len(raw) > max_bytes:
            raise HTTPException(status_code=413, detail="image too large (max 1MB)")
        ext = about_service.resolve_image_ext(file.content_type or "", file.filename or "")
        if ext is None or not about_service.image_magic_ok(raw, ext):
            raise HTTPException(status_code=400, detail="image must be png, jpeg, or webp")
        saved_name = await asyncio.to_thread(about_service.save_entry_image_file, entry_id, next_rev, raw, ext)
        old_name, payload = await asyncio.to_thread(_commit_about_image, entry_id, staff_id, saved_name, next_rev)
        if payload is None:
            about_service.remove_image_file(saved_name)
            raise HTTPException(status_code=404, detail="about entry not found")
        if old_name and old_name != saved_name:
            about_service.remove_image_file(old_name)
        security_log.security_event(
            "about_image_updated",
            actor_id=staff_id,
            actor=actor_name,
            role=actor_role,
            entry_id=entry_id,
            topic=payload["topic"],
            title=payload["title_vi"],
        )
        return payload
    finally:
        user_inflight.release(user_inflight.user_key("about-image", staff_id))


@router.delete("/{entry_id}/image")
def delete_about_image(
    entry_id: str,
    staff_id: str = Depends(require_staff),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    entry = db.get(AboutEntry, entry_id)
    if entry is None:
        raise HTTPException(status_code=404, detail="about entry not found")
    _require_variable_topic(entry.topic)
    old_filename = entry.image_filename or ""
    entry.image_filename = ""
    entry.image_rev = int(entry.image_rev or 0) + 1
    entry.content_version = int(getattr(entry, "content_version", 1) or 1) + 1
    entry.updated_by = staff_id
    entry.updated_at = about_service.utc_now()
    db.commit()
    db.refresh(entry)
    if old_filename:
        about_service.remove_image_file(old_filename)
    actor_name, actor_role = _actor_info(db, staff_id)
    security_log.security_event(
        "about_image_deleted",
        actor_id=staff_id,
        actor=actor_name,
        role=actor_role,
        entry_id=entry.id,
        topic=entry.topic,
        title=entry.title_vi,
    )
    return about_service.serialize_single_entry(db, entry)


@router.delete("/{entry_id}")
def delete_about_entry(
    entry_id: str,
    staff_id: str = Depends(require_staff),
    db: Session = Depends(get_db),
    _write_slot: None = Depends(acquire_write_slot),
):
    entry = db.get(AboutEntry, entry_id)
    if entry is None:
        raise HTTPException(status_code=404, detail="about entry not found")
    _require_variable_topic(entry.topic)
    topic = entry.topic
    title = entry.title_vi
    old_filename = entry.image_filename or ""
    db.delete(entry)
    db.commit()
    if old_filename:
        about_service.remove_image_file(old_filename)
    actor_name, actor_role = _actor_info(db, staff_id)
    security_log.security_event(
        "about_entry_deleted",
        actor_id=staff_id,
        actor=actor_name,
        role=actor_role,
        entry_id=entry_id,
        topic=topic,
        title=title,
    )
    return {"deleted": entry_id, "topic": topic}
