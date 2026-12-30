from __future__ import annotations

import json
import threading
import uuid

from sqlalchemy import exc  # noqa: F401 — dùng exc.IntegrityError ở record_artifact_owner
from datetime import datetime, timedelta
from typing import Optional
from sqlalchemy.orm import Session
from sqlalchemy import func, or_
from .models import MusicDispatch, OfflineProgress, HeritageItem, AudioFile, User, Task, PracticeSession, CrashReport, ArtifactOwner, ArtifactAccess, SystemSetting, InviteCode, RevokedInviteCode, BetaAuditLog


METADATA_FIELDS = [
    "genre", "composer", "performers", "artisans", "collector", "recorded_time",
    "location", "source", "license", "lyrics", "instruments", "tonal", "description", "notes",
    "mode_system", "verse_structure", "rhyme_guide", "lyrics_with_ornaments",
    "is_instrumental", "audio_backing_path", "featured_in_creation", "youtube_url",
]

SEARCH_FIELDS = [
    "title", "type", "genre", "artist", "composer", "performers", "artisans",
    "collector", "recorded_time", "location", "instruments", "description",
    "mode_system", "verse_structure", "lyrics", "lyrics_with_ornaments", "notes", "tonal",
]


def get_item(db: Session, item_id: str):
    return db.get(HeritageItem, item_id)


def get_by_sha(db: Session, sha: str):
    return db.query(HeritageItem).filter(HeritageItem.sha256 == sha).first()


def is_admin_user(user) -> bool:
    if user is None:
        return False
    if (user.role or "user") != "admin":
        return False
    from ..config import settings

    return user.username == settings.admin_truong_username


def _visibility_filter(viewer):
    if is_admin_user(viewer):
        return None
    return or_(HeritageItem.visibility.is_(None), HeritageItem.visibility == "public")


def can_view_item(item, viewer) -> bool:
    if item is None:
        return False
    if is_admin_user(viewer):
        return True
    return (getattr(item, "visibility", None) or "public") == "public"


def _escape_like(raw: str) -> str:
    return raw.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


def _fold_text(value: str) -> str:
    import unicodedata

    s = (value or "").replace("đ", "d").replace("Đ", "d").lower()
    return "".join(ch for ch in unicodedata.normalize("NFD", s) if unicodedata.category(ch) != "Mn")


def _search_filter(q: str, use_vi_fold: bool = True):
    if not q:
        return None
    if use_vi_fold:
        like = "%" + _escape_like(_fold_text(q)) + "%"
        return or_(*[func.vi_fold(getattr(HeritageItem, f)).like(like, escape="\\") for f in SEARCH_FIELDS])
    like = "%" + _escape_like(q) + "%"
    return or_(*[getattr(HeritageItem, f).like(like, escape="\\") for f in SEARCH_FIELDS])


def _category_filter(category: str, use_vi_fold: bool = True):
    cat = (category or "").strip().lower()
    if not cat or cat == "all":
        return None
    combined_expr = (
        func.vi_fold(func.coalesce(HeritageItem.type, "") + " " + func.coalesce(HeritageItem.genre, ""))
        if use_vi_fold
        else func.lower(func.coalesce(HeritageItem.type, "") + " " + func.coalesce(HeritageItem.genre, ""))
    )
    is_nha_nhac = or_(
        combined_expr.like("%nha nhac%"),
        combined_expr.like("%cung dinh%"),
    )
    is_khi_nhac = or_(
        HeritageItem.is_instrumental.is_(True),
        combined_expr.like("%doc tau%"),
        combined_expr.like("%hoa tau%"),
        combined_expr.like("%khi nhac%"),
        combined_expr.like("%nhac cu%"),
    )
    if cat == "nhanhac":
        return is_nha_nhac
    if cat == "khinhac":
        return (~is_nha_nhac) & is_khi_nhac
    if cat == "cahue":
        return (~is_nha_nhac) & (~is_khi_nhac)
    return None


def _is_sqlite(db: Session) -> bool:
    try:
        return db.get_bind().dialect.name == "sqlite"
    except Exception:
        return True


def _clamp_offset(offset: int) -> int:
    return max(0, min(int(offset), 10**9))


def list_items(
    db: Session,
    q: str = "",
    limit: int = 50,
    offset: int = 0,
    viewer=None,
    include_private: bool = False,
    category: str = "",
    sort: str = "newest",
):
    use_fold = _is_sqlite(db)
    query = db.query(HeritageItem)
    vf = None if include_private else _visibility_filter(viewer)
    if vf is not None:
        query = query.filter(vf)
    cf = _category_filter(category, use_vi_fold=use_fold)
    if cf is not None:
        query = query.filter(cf)
    sf = _search_filter(q, use_vi_fold=use_fold)
    if sf is not None:
        query = query.filter(sf)
    order_col = (
        func.vi_fold(HeritageItem.title).asc()
        if (sort == "title" and use_fold)
        else (HeritageItem.title.asc() if sort == "title" else HeritageItem.created_at.desc())
    )
    return (
        query.order_by(order_col)
        .offset(_clamp_offset(offset))
        .limit(max(1, int(limit)))
        .all()
    )


def count_items(db: Session, q: str = "", viewer=None, include_private: bool = False, category: str = "") -> int:
    use_fold = _is_sqlite(db)
    query = db.query(HeritageItem)
    vf = None if include_private else _visibility_filter(viewer)
    if vf is not None:
        query = query.filter(vf)
    cf = _category_filter(category, use_vi_fold=use_fold)
    if cf is not None:
        query = query.filter(cf)
    sf = _search_filter(q, use_vi_fold=use_fold)
    if sf is not None:
        query = query.filter(sf)
    return query.count()


def get_creation_tunes(db: Session, viewer=None):
    query = db.query(HeritageItem).filter(HeritageItem.featured_in_creation.is_(True))
    vf = _visibility_filter(viewer)
    if vf is not None:
        query = query.filter(vf)
    return query.order_by(HeritageItem.title.asc()).all()


def update_item_metadata(db: Session, item_id: str, **fields):
    item = db.get(HeritageItem, item_id)
    if not item:
        return None
    for k, v in fields.items():
        if hasattr(item, k) and v is not None:
            setattr(item, k, v)
    db.commit()
    db.refresh(item)
    return item


def create_item(db: Session, title: str, type: str, sha256: str, filename: str, size: int, artist: str = "", owner_user_id: Optional[str] = None, visibility: str = "public", **metadata):
    fields = {k: v for k, v in metadata.items() if k != "bpm"}
    item = HeritageItem(
        title=title, type=type, artist=artist, sha256=sha256, filename=filename, size=size,
        bpm=metadata.get("bpm"),
        owner_user_id=owner_user_id,
        visibility=visibility if visibility in ("public", "admin_only") else "public",
        **fields,
    )
    db.add(item)
    db.commit()
    db.refresh(item)
    return item


def create_audio(db: Session, item_id: str, kind: str, path: str, sha256: str, size: int):
    audio = AudioFile(item_id=item_id, kind=kind, path=path, sha256=sha256, size=size)
    db.add(audio)
    db.commit()
    db.refresh(audio)
    return audio


def has_audio(db: Session, item_id: str, kind: str, path: str):
    return db.query(AudioFile).filter(AudioFile.item_id == item_id, AudioFile.kind == kind, AudioFile.path == path).first() is not None


def get_user(db: Session, username: str):
    val = (username or "").strip()
    if not val:
        return None
    exact = db.query(User).filter(User.username == val).first()
    if exact is not None:
        return exact
    return db.query(User).filter(func.lower(User.username) == val.lower()).first()


def get_user_ci(db: Session, username: str):
    val = (username or "").strip().lower()
    if not val:
        return None
    return db.query(User).filter(func.lower(User.username) == val).first()


def get_user_by_email(db: Session, email: str):
    return db.query(User).filter(User.email == email).first()


def get_user_by_identifier(db: Session, identifier: str):
    val = identifier.strip()
    if "@" in val:
        return get_user_by_email(db, val.lower())
    return get_user(db, val)


def get_user_by_id(db: Session, user_id: str):
    return db.get(User, user_id)


def list_users(
    db: Session,
    limit: int = 0,
    offset: int = 0,
    beta_filter: str = "all",
    q: str = "",
    minimal: bool = False,
):
    base = db.query(User)
    bf = (beta_filter or "all").strip().lower()
    if bf == "beta":
        base = base.filter(User.is_beta == 1)
    elif bf == "non_beta":
        base = base.filter(or_(User.is_beta == 0, User.is_beta.is_(None)))
    term = (q or "").strip().lower()
    if term:
        like = "%" + _escape_like(term) + "%"
        if minimal:
            base = base.filter(func.lower(User.username).like(like, escape="\\"))
        else:
            base = base.filter(
                or_(
                    func.lower(User.username).like(like, escape="\\"),
                    func.lower(User.email).like(like, escape="\\"),
                )
            )
    base = base.order_by(User.created_at)
    total = base.count()
    query = base
    if offset and int(offset) > 0:
        query = query.offset(_clamp_offset(offset))
    if limit and int(limit) > 0:
        query = query.limit(max(1, int(limit)))
    rows = query.all()
    items = []
    for u in rows:
        entry = {
            "id": u.id,
            "username": u.username,
            "email": "" if minimal else u.email,
            "role": u.role or "user",
            "active": (u.active if u.active is not None else 1) == 1,
            "is_beta": bool(getattr(u, "is_beta", 0)),
            "beta_source": getattr(u, "beta_source", "") or "",
            "beta_updated_at": (u.beta_updated_at.isoformat() + "Z") if getattr(u, "beta_updated_at", None) else None,
            "avatar": f"/api/avatars/{u.id}" if (getattr(u, "avatar", "") or "") else "",
            "created_at": str(u.created_at),
        }
        if not minimal:
            entry["must_change_password"] = bool(getattr(u, "must_change_password", 0))
        items.append(entry)
    return total, items


def bootstrap_admin_truong(db: Session, password_hash: str, email: str = "", role: str = "admin"):
    from ..config import settings

    username = settings.admin_truong_username
    safe_email = (email or "").strip().lower() or f"{username}@no-email.local"
    target_role = role if role in ("admin", "user") else "admin"
    existing = db.query(User).filter(func.lower(User.username) == username.lower()).first()
    if existing is not None:
        existing.username = username
        existing.email = safe_email
        existing.password_hash = password_hash
        existing.role = target_role
        existing.active = 1
        existing.must_change_password = 0
        existing.token_epoch = (existing.token_epoch or 0) + 1
        db.commit()
        db.refresh(existing)
        return existing
    user = User(
        username=username,
        email=safe_email,
        password_hash=password_hash,
        must_change_password=0,
        role=target_role,
        active=1,
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    return user


def list_beta_audit_logs(db: Session, limit: int = 50, offset: int = 0, user_id: str = ""):
    base = db.query(BetaAuditLog)
    uid = (user_id or "").strip()
    if uid:
        base = base.filter(BetaAuditLog.target_user_id == uid)
    base = base.order_by(BetaAuditLog.created_at.desc(), BetaAuditLog.id.desc())
    total = base.count()
    rows = base.offset(_clamp_offset(offset)).limit(max(1, min(int(limit), 200))).all()
    return total, [
        {
            "id": r.id,
            "actor_user_id": r.actor_user_id,
            "actor_username": r.actor_username or "",
            "actor_role": r.actor_role or "",
            "target_user_id": r.target_user_id,
            "target_username": r.target_username or "",
            "old_is_beta": bool(r.old_is_beta),
            "new_is_beta": bool(r.new_is_beta),
            "source": r.source or "",
            "invite_id": r.invite_id,
            "created_at": (r.created_at.isoformat() + "Z") if r.created_at else None,
        }
        for r in rows
    ]


def bump_token_epoch(db: Session, user_id: str) -> int:
    """Tăng epoch NGUYÊN TỬ (UPDATE trong SQL) — race giữa các luồng không mất increments."""
    from sqlalchemy import update

    result = db.execute(
        update(User).where(User.id == user_id).values(token_epoch=User.token_epoch + 1)
    )
    db.commit()
    if result.rowcount == 0:
        return 0
    db.expire_all()
    user = db.get(User, user_id)
    return user.token_epoch if user else 0


def delete_user_everything(db: Session, user_id: str):
    from pathlib import Path
    from ..config import settings
    from ..database.models import Task

    user = db.get(User, user_id)
    if not user:
        return False
    avatar_name = (getattr(user, "avatar", "") or "").strip()
    sessions = db.query(PracticeSession).filter(PracticeSession.user_id == user_id).all()
    midi_names = [s.user_midi for s in sessions if getattr(s, "user_midi", "")]
    db.query(Task).filter(Task.user_id == user_id).update({Task.user_id: f"deleted:{user_id}"[:64]})
    db.query(OfflineProgress).filter_by(user_id=user_id).delete()
    db.query(PracticeSession).filter(PracticeSession.user_id == user_id).delete()
    db.query(ArtifactAccess).filter(ArtifactAccess.user_id == user_id).delete()
    db.query(ArtifactOwner).filter(ArtifactOwner.user_id == user_id).delete()
    db.delete(user)
    db.commit()
    storage_root = Path(settings.storage_dir)
    if avatar_name:
        try:
            av_path = storage_root / "avatars" / Path(avatar_name).name
            if av_path.is_file():
                av_path.unlink(missing_ok=True)
        except OSError:
            pass
    for mn in midi_names:
        try:
            mp = storage_root / "heritage" / "midi" / Path(mn).name
            if mp.is_file():
                mp.unlink(missing_ok=True)
        except OSError:
            pass
    return True


def _utf8_safe(value: str) -> str:
    return (value or "").encode("utf-8", "replace").decode("utf-8")


def create_crash_report(db: Session, user_id: Optional[str], app_version: str, platform: str, summary: str, detail: str) -> str:
    row = CrashReport(
        user_id=user_id,
        app_version=_utf8_safe(app_version)[:64],
        platform=_utf8_safe(platform)[:64],
        summary=_utf8_safe(summary)[:500],
        detail=_utf8_safe(detail),
    )
    db.add(row)
    db.commit()
    return row.id


def list_crash_reports(db: Session, limit: int = 100, offset: int = 0):
    return (
        db.query(CrashReport)
        .order_by(CrashReport.created_at.desc())
        .offset(_clamp_offset(offset))
        .limit(max(1, min(500, limit)))
        .all()
    )


def clear_crash_reports(db: Session) -> int:
    deleted = db.query(CrashReport).delete()
    db.commit()
    return deleted


def _utc_now() -> datetime:
    from datetime import timezone
    return datetime.now(timezone.utc).replace(tzinfo=None)


def prune_old_crash_reports(db: Session, retention_days: int) -> int:
    if retention_days <= 0:
        return 0
    cutoff = _utc_now() - timedelta(days=retention_days)
    deleted = db.query(CrashReport).filter(CrashReport.created_at < cutoff).delete()
    db.commit()
    return deleted


def user_storage_bytes(db: Session, user_id: Optional[str]) -> int:
    if not user_id:
        return 0
    total = (
        db.query(func.coalesce(func.sum(AudioFile.size), 0))
        .join(HeritageItem, HeritageItem.id == AudioFile.item_id)
        .filter(HeritageItem.owner_user_id == user_id)
        .filter(AudioFile.kind == "original")
        .scalar()
    )
    return int(total or 0)


def set_user_active(db: Session, user_id: str, active: bool):
    user = db.get(User, user_id)
    if not user:
        return None
    user.active = 1 if active else 0
    db.commit()
    db.refresh(user)
    return user


def set_user_role(db: Session, user_id: str, role: str):
    user = db.get(User, user_id)
    if not user:
        return None
    user.role = role if role in ("user", "worker") else "user"
    db.commit()
    db.refresh(user)
    return user


def reset_user_password(db: Session, user_id: str, password_hash: str):
    user = db.get(User, user_id)
    if not user:
        return None
    user.password_hash = password_hash
    db.commit()
    db.refresh(user)
    return user


def set_user_avatar(db: Session, user_id: str, avatar_name: str):
    user = db.get(User, user_id)
    if not user:
        return None
    user.avatar = avatar_name
    db.commit()
    db.refresh(user)
    return user


def create_user(db: Session, username: str, password_hash: str, email: str = "", must_change_password: bool = False, role: str = "user"):
    from sqlalchemy.exc import IntegrityError
    safe_email = email.strip() or f"{username}@no-email.local"
    user = User(username=username, email=safe_email, password_hash=password_hash, must_change_password=1 if must_change_password else 0, role=role if role in ("user", "worker") else "user")
    db.add(user)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise
    db.refresh(user)
    return user


def set_must_change_password(db: Session, user_id: str, flag: bool):
    user = db.get(User, user_id)
    if not user:
        return None
    user.must_change_password = 1 if flag else 0
    db.commit()
    db.refresh(user)
    return user


def delete_heritage_item(db: Session, item_id: str):
    item = db.get(HeritageItem, item_id)
    if not item:
        return None
    db.query(AudioFile).filter(AudioFile.item_id == item.id).delete()
    db.delete(item)
    db.commit()
    return item


def update_user_password(db: Session, user_id: str, password_hash: str):
    user = db.get(User, user_id)
    if not user:
        return None
    user.password_hash = password_hash
    db.commit()
    db.refresh(user)
    return user


def change_password_cas(db: Session, user_id: str, old_hash: str, new_hash: str):
    from sqlalchemy import text

    result = db.execute(
        text(
            "UPDATE users SET password_hash = :nh, must_change_password = 0, "
            "token_epoch = token_epoch + 1 WHERE id = :uid AND password_hash = :oh"
        ),
        {"nh": new_hash, "uid": user_id, "oh": old_hash},
    )
    db.commit()
    if result.rowcount != 1:
        return None
    row = db.execute(text("SELECT token_epoch FROM users WHERE id = :uid"), {"uid": user_id}).first()
    return int(row[0]) if row else None


def create_invite_code(
    db: Session,
    code: str,
    note: str = "",
    max_uses: int = 1,
    expires_at: Optional[datetime] = None,
):
    from ..database.models import InviteCode
    row = InviteCode(
        code=code,
        note=note,
        max_uses=max(0, int(max_uses)),
        used_count=0,
        expires_at=expires_at,
    )
    db.add(row)
    try:
        db.commit()
    except exc.IntegrityError:
        db.rollback()
        raise
    db.refresh(row)
    return row


def get_invite_code(db: Session, code: str):
    from ..database.models import InviteCode
    return db.query(InviteCode).filter(InviteCode.code == code).first()


def invite_is_active(row, now: Optional[datetime] = None) -> bool:
    if row is None:
        return False
    if getattr(row, "revoked_at", None) is not None:
        return False
    ref = now or _utc_now()
    if row.expires_at is not None and row.expires_at <= ref:
        return False
    max_uses = 1 if getattr(row, "max_uses", None) is None else int(row.max_uses)
    used_count = int(getattr(row, "used_count", 0) or 0)
    if max_uses == 1 and row.used_by is not None and used_count == 0:
        used_count = 1
    if max_uses > 0 and used_count >= max_uses:
        return False
    return True


def _active_invite_filters(invite_cls, now: datetime):
    return (
        invite_cls.revoked_at.is_(None),
        or_(invite_cls.expires_at.is_(None), invite_cls.expires_at > now),
        or_(invite_cls.max_uses == 0, invite_cls.used_count < invite_cls.max_uses),
        or_(invite_cls.max_uses != 1, invite_cls.used_by.is_(None)),
    )


def is_code_revoked(db: Session, code: str) -> bool:
    c = (code or "").strip()
    if not c:
        return False
    if db.get(RevokedInviteCode, c) is not None:
        return True
    return (
        db.query(InviteCode.id)
        .filter(InviteCode.code == c, InviteCode.revoked_at.isnot(None))
        .first()
        is not None
    )


def revoked_invite_codes_map(db: Session) -> dict[str, RevokedInviteCode]:
    return {r.code: r for r in db.query(RevokedInviteCode).all()}


def revoke_invite_by_id(db: Session, invite_id: str, admin_id: str):
    row = db.get(InviteCode, invite_id)
    if not row:
        return None
    now = _utc_now()
    if row.revoked_at is None:
        row.revoked_at = now
        row.revoked_by = admin_id
    if db.get(RevokedInviteCode, row.code) is None:
        db.add(
            RevokedInviteCode(
                code=row.code,
                revoked_at=row.revoked_at,
                revoked_by=row.revoked_by,
                source="db",
            )
        )
    db.commit()
    db.refresh(row)
    return row


def revoke_invite_by_code(db: Session, code: str, admin_id: str, source: str = "external"):
    c = (code or "").strip()
    now = _utc_now()
    db_row = db.query(InviteCode).filter(InviteCode.code == c).first()
    if db_row is not None and db_row.revoked_at is None:
        db_row.revoked_at = now
        db_row.revoked_by = admin_id
    rev = db.get(RevokedInviteCode, c)
    if rev is None:
        rev = RevokedInviteCode(
            code=c,
            revoked_at=db_row.revoked_at if db_row is not None and db_row.revoked_at is not None else now,
            revoked_by=db_row.revoked_by if db_row is not None and db_row.revoked_by else admin_id,
            source=source,
        )
        db.add(rev)
    db.commit()
    db.refresh(rev)
    return rev


def mark_invite_used(db: Session, code: str, user_id: str) -> bool:
    from sqlalchemy import update
    if is_code_revoked(db, code):
        return False
    now = _utc_now()
    result = db.execute(
        update(InviteCode)
        .where(InviteCode.code == code, *_active_invite_filters(InviteCode, now))
        .values(used_count=InviteCode.used_count + 1, used_by=user_id, used_at=now)
    )
    db.commit()
    return result.rowcount > 0


def unused_invite_codes(db: Session):
    now = _utc_now()
    revoked_subq = db.query(RevokedInviteCode.code)
    rows = (
        db.query(InviteCode.code)
        .filter(*_active_invite_filters(InviteCode, now), ~InviteCode.code.in_(revoked_subq))
        .all()
    )
    return [row.code for row in rows]


def count_active_invites(db: Session) -> int:
    now = _utc_now()
    revoked_subq = db.query(RevokedInviteCode.code)
    return (
        db.query(InviteCode)
        .filter(*_active_invite_filters(InviteCode, now), ~InviteCode.code.in_(revoked_subq))
        .count()
    )


def create_task(db: Session, kind: str, params: Optional[dict] = None, user_id: Optional[str] = None):
    task = Task(kind=kind, params_json=json.dumps(params or {}), user_id=user_id)
    db.add(task)
    db.commit()
    db.refresh(task)
    return task


def update_task(db: Session, task_id: str, status: Optional[str] = None, result: Optional[dict] = None, error: Optional[str] = None, finished: bool = False):
    task = db.get(Task, task_id)
    if not task:
        return None
    if status is not None:
        task.status = status
    if result is not None:
        task.result_json = json.dumps(result)
    if error is not None:
        task.error = error
    if finished:
        task.finished_at = _utc_now()
    db.commit()
    db.refresh(task)
    return task


def set_task_saved(db: Session, task_id: str, saved: bool, title: Optional[str] = None):
    task = db.get(Task, task_id)
    if not task:
        return None
    task.saved = 1 if saved else 0
    if title is not None:
        task.saved_title = _utf8_safe(title).strip()[:256]
    db.commit()
    db.refresh(task)
    return task


def saved_task_ids(db: Session) -> set[str]:
    rows = db.query(Task.id).filter(Task.saved == 1).all()
    return {str(r[0]) for r in rows if r and r[0]}


def list_generated_tasks(
    db: Session,
    user_id: Optional[str],
    saved_only: bool = False,
    limit: int = 100,
    offset: int = 0,
    task_ids: Optional[list[str]] = None,
):
    kinds = ("generate", "cover", "sing_original", "sing_new_lyrics")
    query = db.query(Task).filter(Task.kind.in_(kinds))
    if user_id is not None:
        query = query.filter(Task.user_id == user_id)
    if saved_only:
        query = query.filter(Task.saved == 1)
    if task_ids is not None:
        cleaned = [tid.strip() for tid in task_ids if tid and tid.strip()][:50]
        if not cleaned:
            return []
        query = query.filter(Task.id.in_(cleaned))
    safe_offset = max(0, int(offset))
    safe_limit = max(1, min(int(limit), 500))
    return query.order_by(Task.created_at.desc()).offset(safe_offset).limit(safe_limit).all()


def delete_task_row(db: Session, task_id: str) -> bool:
    task = db.get(Task, task_id)
    if not task:
        return False
    db.delete(task)
    db.commit()
    return True


def get_task(db: Session, task_id: str):
    return db.get(Task, task_id)


def list_tasks(db: Session, kind: str = "", status: str = "", limit: int = 100, user_id: Optional[str] = None):
    query = db.query(Task)
    if kind:
        query = query.filter(Task.kind == kind)
    if status:
        query = query.filter(Task.status == status)
    if user_id is not None:
        query = query.filter(Task.user_id == user_id)
    return query.order_by(Task.created_at.desc()).limit(limit).all()


def fail_stale_running_tasks(db: Session, reason: str = "interrupted by server restart", include_pending: bool = False):
    statuses = ["running"]
    if include_pending:
        statuses.extend(["pending", "queued"])
    stale = db.query(Task).filter(Task.status.in_(statuses)).all()
    for task in stale:
        item = db.get(MusicDispatch, task.id)
        if item and item.mac_attempts <= 1:
            task.status = "colab_mac"
            continue
        task.status = "error"
        task.error = reason
        task.finished_at = _utc_now()
    db.commit()
    return len(stale)


def prune_old_tasks(db: Session, days: int = 30) -> int:
    if days <= 0:
        return 0
    from datetime import timedelta

    cutoff = _utc_now() - timedelta(days=int(days))
    query = db.query(Task).filter(Task.finished_at.isnot(None), Task.finished_at < cutoff, Task.saved == 0)
    count = query.count()
    if count:
        query.delete(synchronize_session=False)
        db.commit()
    return count


def practice_take_id(user_id: str, take_id: str) -> str:
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"hhm/practice/{user_id}/{take_id}"))


def practice_session_id(
    user_id: str,
    take_id: str,
    engine: str = "classic",
    engine_version: str = "",
    mode: str = "standard",
) -> str:
    clean_engine = (engine or "classic").strip().lower() or "classic"
    if clean_engine == "classic":
        return practice_take_id(user_id, take_id)
    return str(
        uuid.uuid5(
            uuid.NAMESPACE_URL,
            f"hhm/practice/{user_id}/{take_id}/{clean_engine}/{engine_version}/{mode}",
        )
    )


def create_practice_session(
    db: Session,
    user_id: Optional[str],
    lesson_id: str,
    section: int,
    score: float,
    pitch_score: float,
    rhythm_score: float,
    stability_score: float,
    reference: str = "original",
    metrics: Optional[dict] = None,
    user_midi: str = "",
    take_id: str = "",
    engine: str = "classic",
    engine_version: str = "",
    mode: str = "standard",
):
    clean_engine = (engine or "classic").strip().lower() or "classic"
    row = PracticeSession(
        user_id=user_id,
        lesson_id=lesson_id,
        section=int(section),
        score=float(score or 0.0),
        pitch_score=float(pitch_score or 0.0),
        rhythm_score=float(rhythm_score or 0.0),
        stability_score=float(stability_score or 0.0),
        reference=reference or "original",
        metrics_json=json.dumps(metrics or {}),
        user_midi=user_midi or "",
    )
    if take_id and user_id:
        row.id = practice_session_id(
            user_id,
            take_id,
            engine=clean_engine,
            engine_version=engine_version,
            mode=mode,
        )
        previous = db.get(PracticeSession, row.id)
        if previous is not None:
            row.created_at = previous.created_at
        row = db.merge(row)
        if clean_engine == "classic":
            db.query(OfflineProgress).filter_by(user_id=user_id, take_id=take_id).delete()
    else:
        db.add(row)
    db.commit()
    db.refresh(row)
    return row


def get_practice_session_by_midi(db: Session, midi_name: str):
    return db.query(PracticeSession).filter(PracticeSession.user_midi == midi_name).first()


_artifact_owner_lock = threading.Lock()


def _ensure_artifact_access(db: Session, sha256: str, user_id: Optional[str], kind: str = "") -> None:
    if not user_id:
        return
    if db.get(ArtifactAccess, (sha256, user_id)) is not None:
        return
    try:
        db.add(ArtifactAccess(sha256=sha256, user_id=user_id, kind=kind))
        db.commit()
    except exc.IntegrityError:
        db.rollback()


def has_artifact_access(db: Session, sha256: str, user_id: Optional[str]) -> bool:
    if not user_id:
        return False
    return db.get(ArtifactAccess, (sha256, user_id)) is not None


def record_artifact_owner(db: Session, sha256: str, user_id: Optional[str], kind: str = ""):
    with _artifact_owner_lock:
        row = db.get(ArtifactOwner, sha256)
        if row is not None:
            if user_id and not row.user_id:
                row.user_id = user_id
                row.kind = kind or row.kind
                db.commit()
            _ensure_artifact_access(db, sha256, user_id, kind)
            return row
        row = ArtifactOwner(sha256=sha256, user_id=user_id, kind=kind)
        try:
            db.add(row)
            db.commit()
            _ensure_artifact_access(db, sha256, user_id, kind)
            return row
        except exc.IntegrityError:
            db.rollback()
            row = db.get(ArtifactOwner, sha256)
            if row is not None:
                if user_id and not row.user_id:
                    row.user_id = user_id
                    row.kind = kind or row.kind
                    db.commit()
                _ensure_artifact_access(db, sha256, user_id, kind)
                return row
            raise


def get_artifact_owner(db: Session, sha256: str):
    return db.get(ArtifactOwner, sha256)


def list_practice_sessions(db: Session, user_id: str, lesson_id: Optional[str] = None, limit: int = 100):
    query = db.query(PracticeSession).filter(PracticeSession.user_id == user_id)
    if lesson_id:
        query = query.filter(PracticeSession.lesson_id == lesson_id)
    return query.order_by(PracticeSession.created_at.desc(), PracticeSession.id.desc()).limit(max(1, min(int(limit), 500))).all()


def practice_session_to_dict(row: PracticeSession) -> dict:
    metrics = _safe_json_loads(row.metrics_json)
    engine = str(metrics.get("engine") or "classic")
    engine_version = str(metrics.get("engine_version") or metrics.get("scoring_version") or "dsp_v2")
    return {
        "id": row.id,
        "take_id": str(metrics.get("take_id") or ""),
        "user_id": row.user_id,
        "lesson_id": row.lesson_id,
        "section": row.section,
        "score": row.score,
        "pitch_score": row.pitch_score,
        "rhythm_score": row.rhythm_score,
        "stability_score": row.stability_score,
        "reference": row.reference,
        "engine": engine,
        "engine_version": engine_version,
        "mode": str(metrics.get("mode") or "standard"),
        "score_valid": bool(metrics.get("score_valid", True)),
        "quality_status": str(metrics.get("quality_status") or "ok"),
        "key_shift_cents": metrics.get("key_shift_cents"),
        "coverage": metrics.get("coverage"),
        "metrics": metrics,
        "created_at": str(row.created_at),
    }


def learning_stats(db: Session, limit: int = 50) -> dict:
    from datetime import timedelta, timezone
    from sqlalchemy import func as _func

    total = db.query(PracticeSession).count()
    active_users = db.query(PracticeSession.user_id).filter(PracticeSession.user_id.isnot(None)).distinct().count()
    cutoff = datetime.now(timezone.utc).replace(tzinfo=None) - timedelta(days=7)
    recent = db.query(PracticeSession).filter(PracticeSession.created_at >= cutoff).count()
    rows = (
        db.query(
            PracticeSession.lesson_id,
            _func.count(PracticeSession.id),
            _func.avg(PracticeSession.score),
        )
        .group_by(PracticeSession.lesson_id)
        .order_by(_func.count(PracticeSession.id).desc())
        .limit(max(1, min(int(limit), 200)))
        .all()
    )
    hardest = (
        db.query(
            PracticeSession.lesson_id,
            _func.avg(PracticeSession.score),
        )
        .group_by(PracticeSession.lesson_id)
        .having(_func.count(PracticeSession.id) >= 3)
        .order_by(_func.avg(PracticeSession.score).asc())
        .limit(5)
        .all()
    )
    return {
        "total_sessions": total,
        "active_users": active_users,
        "sessions_last_7d": recent,
        "by_lesson": [
            {"lesson_id": lid, "sessions": cnt, "avg_score": round(float(avg or 0.0), 1)}
            for lid, cnt, avg in rows
        ],
        "hardest_lessons": [
            {"lesson_id": lid, "avg_score": round(float(avg or 0.0), 1)}
            for lid, avg in hardest
        ],
    }


def _safe_json_loads(val: str) -> dict:
    if not val:
        return {}
    try:
        data = json.loads(val)
        return data if isinstance(data, dict) else {"data": data}
    except Exception:
        return {}


def task_to_dict(task: Task):
    params = _safe_json_loads(task.params_json)
    params.pop("audio_path", None)
    params.pop("uploaded_src_path", None)
    return {
        "id": task.id,
        "kind": task.kind,
        "status": task.status,
        "params": params,
        "result": _safe_json_loads(task.result_json),
        "error": task.error or "",
        "user_id": task.user_id,
        "saved": bool(getattr(task, "saved", 0)),
        "saved_title": getattr(task, "saved_title", "") or "",
        "created_at": str(task.created_at),
        "finished_at": str(task.finished_at) if task.finished_at else None,
    }


def get_system_setting(db: Session, key: str, default: str = "") -> str:
    row = db.get(SystemSetting, key)
    if row is None:
        return default
    return row.value if row.value is not None else default


def set_system_setting(db: Session, key: str, value: str) -> str:
    row = db.get(SystemSetting, key)
    val = str(value)
    if row is None:
        row = SystemSetting(key=key, value=val)
        db.add(row)
    else:
        row.value = val
    db.commit()
    db.refresh(row)
    try:
        from ..services import feature_flags
        feature_flags.invalidate_cache()
    except Exception:
        pass
    return row.value


def get_system_settings(db: Session, keys: list[str]) -> dict[str, str]:
    rows = db.query(SystemSetting).filter(SystemSetting.key.in_(keys)).all()
    return {r.key: r.value for r in rows}
