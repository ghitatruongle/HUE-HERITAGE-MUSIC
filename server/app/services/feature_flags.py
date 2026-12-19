import threading
import time
from typing import Optional

from fastapi import HTTPException, Request
from sqlalchemy.orm import Session

from ..config import settings
from ..database import crud
from ..database.session import SessionLocal

FEATURE_KEYS = ("creation_enabled", "transcription_enabled", "heritage_audio_public")

_cache_lock = threading.Lock()
_cached_features: Optional[dict[str, bool]] = None
_cached_expires_at: float = 0.0


def invalidate_cache() -> None:
    global _cached_features, _cached_expires_at
    with _cache_lock:
        _cached_features = None
        _cached_expires_at = 0.0


def _parse_bool(raw: str, default: bool = True) -> bool:
    val = (raw or "").strip().lower()
    if not val:
        return default
    return val not in ("0", "false", "no", "off")


def get_features(db: Session) -> dict[str, bool]:
    global _cached_features, _cached_expires_at
    ttl = float(getattr(settings, "feature_flags_cache_ttl", 0.0) or 0.0)
    if ttl > 0.0:
        now = time.monotonic()
        with _cache_lock:
            if _cached_features is not None and now < _cached_expires_at:
                return dict(_cached_features)
    stored = crud.get_system_settings(db, list(FEATURE_KEYS))
    result = {
        key: _parse_bool(stored.get(key, ""), default=True)
        for key in FEATURE_KEYS
    }
    if ttl > 0.0:
        with _cache_lock:
            _cached_features = dict(result)
            _cached_expires_at = time.monotonic() + ttl
    return result


def is_feature_enabled(db: Session, key: str) -> bool:
    if key not in FEATURE_KEYS:
        return True
    ttl = float(getattr(settings, "feature_flags_cache_ttl", 0.0) or 0.0)
    if ttl > 0.0:
        return get_features(db).get(key, True)
    return _parse_bool(crud.get_system_setting(db, key, "true"), default=True)


def is_heritage_audio_public(db: Session) -> bool:
    return is_feature_enabled(db, "heritage_audio_public")


def set_features(db: Session, updates: dict[str, bool]) -> dict[str, bool]:
    for key in FEATURE_KEYS:
        if key in updates and updates[key] is not None:
            crud.set_system_setting(db, key, "true" if bool(updates[key]) else "false")
    invalidate_cache()
    return get_features(db)


def require_feature_enabled(key: str):
    def _guard(request: Request) -> None:
        with SessionLocal() as db:
            if is_feature_enabled(db, key):
                return
            from ..api.auth import resolve_bearer_user

            viewer = resolve_bearer_user(request, db)
            if crud.is_admin_user(viewer):
                return
            raise HTTPException(status_code=503, detail="feature under maintenance")

    return _guard
