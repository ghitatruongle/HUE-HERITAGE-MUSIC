import re
from pathlib import Path
from urllib.parse import parse_qs, urlparse
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session
from ..database import crud
from ..storage import manager

YOUTUBE_ID_RE = re.compile(r"^[A-Za-z0-9_-]{11}$")
YOUTUBE_HOSTS = {
    "youtube.com",
    "www.youtube.com",
    "m.youtube.com",
    "music.youtube.com",
    "youtu.be",
    "youtube-nocookie.com",
    "www.youtube-nocookie.com",
}


def extract_youtube_id(url: str) -> str:
    raw = (url or "").strip()
    if not raw:
        return ""
    if "://" not in raw and (raw.startswith("youtube.com/") or raw.startswith("www.youtube.com/") or raw.startswith("youtu.be/") or raw.startswith("m.youtube.com/") or raw.startswith("music.youtube.com/")):
        raw = f"https://{raw}"
    try:
        parsed = urlparse(raw)
    except ValueError:
        return ""
    if parsed.scheme not in ("http", "https"):
        return ""
    host = (parsed.hostname or "").lower()
    if host not in YOUTUBE_HOSTS:
        return ""
    path_parts = [p for p in parsed.path.split("/") if p]
    candidate = ""
    if host == "youtu.be":
        if path_parts:
            candidate = path_parts[0]
    elif path_parts and path_parts[0] == "watch":
        candidate = parse_qs(parsed.query).get("v", [""])[0]
    elif len(path_parts) >= 2 and path_parts[0] in ("embed", "shorts", "live", "v"):
        candidate = path_parts[1]
    elif not path_parts:
        candidate = parse_qs(parsed.query).get("v", [""])[0]
    if YOUTUBE_ID_RE.match(candidate):
        return candidate
    return ""


def normalize_youtube_url(url: str) -> str:
    vid = extract_youtube_id(url)
    if not vid:
        return ""
    return f"https://www.youtube.com/watch?v={vid}"


def has_local_audio(item) -> bool:
    filename = getattr(item, "filename", "") or ""
    if not filename or not manager.safe_original_name(filename):
        return False
    return (manager.original_dir() / filename).exists()


def item_to_dict(item, expose_audio: bool = True, viewer=None):
    yt_url = getattr(item, "youtube_url", "") or ""
    yt_id = extract_youtube_id(yt_url) if yt_url else ""
    owner_id = getattr(item, "owner_user_id", None)
    is_owner = bool(viewer is not None and owner_id and owner_id == getattr(viewer, "id", None))
    can_delete = bool(is_owner or crud.is_admin_user(viewer))
    return {
        "id": item.id,
        "title": item.title,
        "type": item.type,
        "genre": item.genre,
        "artist": item.artist,
        "composer": item.composer,
        "performers": item.performers,
        "artisans": item.artisans,
        "collector": item.collector,
        "recorded_time": item.recorded_time,
        "location": item.location,
        "source": item.source,
        "license": item.license,
        "lyrics": item.lyrics,
        "instruments": item.instruments,
        "bpm": item.bpm,
        "tonal": item.tonal,
        "description": item.description,
        "notes": item.notes,
        "mode_system": getattr(item, "mode_system", ""),
        "verse_structure": getattr(item, "verse_structure", ""),
        "rhyme_guide": getattr(item, "rhyme_guide", ""),
        "lyrics_with_ornaments": getattr(item, "lyrics_with_ornaments", ""),
        "is_instrumental": bool(getattr(item, "is_instrumental", False)),
        "audio_backing_path": (getattr(item, "audio_backing_path", "") or "") if expose_audio else "",
        "featured_in_creation": bool(getattr(item, "featured_in_creation", True)),
        "youtube_url": yt_url,
        "youtube_id": yt_id,
        "has_audio": has_local_audio(item) if expose_audio else False,
        "visibility": getattr(item, "visibility", None) or "public",
        "is_owner": is_owner,
        "can_delete": can_delete,
        "sha256": item.sha256,
        "filename": item.filename if expose_audio else "",
        "size": item.size if expose_audio else 0,
        "created_at": str(item.created_at),
    }


def delete_heritage_item_and_files(db: Session, item):
    import shutil
    from ..config import settings
    from ..database.models import ArtifactAccess, ArtifactOwner, AudioFile, PracticeSession
    from . import compare_service, lesson_service

    storage_root = Path(settings.storage_dir).resolve()
    removed = []
    files = db.query(AudioFile).filter(AudioFile.item_id == item.id).all()
    for f in files:
        p = Path(f.path)
        try:
            if p.exists() and p.resolve().is_relative_to(storage_root):
                p.unlink()
                removed.append(f.kind)
        except OSError:
            pass
    if item.filename and manager.safe_original_name(item.filename):
        orig_path = manager.original_dir() / item.filename
        try:
            if orig_path.exists() and orig_path.resolve().is_relative_to(storage_root):
                orig_path.unlink()
                removed.append("original_file")
        except OSError:
            pass
    try:
        cache_file = lesson_service._lesson_cache_path(item)
        if cache_file.exists():
            cache_file.unlink()
            removed.append("lesson_cache")
        key = item.sha256 or item.id
        section_dir = lesson_service.lessons_dir() / key
        if section_dir.exists():
            shutil.rmtree(section_dir, ignore_errors=True)
            removed.append("lesson_sections")
        samples_dir = storage_root / "heritage" / "lesson_samples" / key
        if samples_dir.exists():
            shutil.rmtree(samples_dir, ignore_errors=True)
            removed.append("lesson_samples")
        compare_service.invalidate_reference(f"lesson:{key}:")
        if item.sha256:
            compare_service.invalidate_reference(f"heritage:{item.sha256}")
            compare_service.invalidate_reference(f"sha:{item.sha256}")
    except Exception:
        pass
    db.query(PracticeSession).filter(PracticeSession.lesson_id == item.id).delete()
    if item.sha256:
        db.query(ArtifactAccess).filter(ArtifactAccess.sha256 == item.sha256).delete()
        db.query(ArtifactOwner).filter(ArtifactOwner.sha256 == item.sha256).delete()
    title = item.title
    item_id = item.id
    crud.delete_heritage_item(db, item_id)
    return item_id, title, removed


def save_upload_payload(data: bytes, filename: str):
    return manager.save_original(data, filename)


def ingest_saved(db: Session, path, digest: str, data_len: int, filename: str, title: str, type: str, artist: str = "", owner_user_id: str | None = None, visibility: str = "public", **metadata):
    existing = crud.get_by_sha(db, digest)
    if existing:
        return existing, False
    name = title if title else Path(filename).stem
    try:
        item = crud.create_item(
            db, name, type, digest, path.name, data_len, artist=artist,
            owner_user_id=owner_user_id, visibility=visibility, **metadata,
        )
        try:
            crud.create_audio(db, item.id, "original", str(path), digest, data_len)
        except Exception:
            db.rollback()
            orphan = crud.get_by_sha(db, digest)
            if orphan is not None and orphan.id == item.id:
                db.delete(orphan)
                db.commit()
            raise
        return item, True
    except IntegrityError:
        db.rollback()
        existing = crud.get_by_sha(db, digest)
        if existing:
            return existing, False
        raise


def ingest_upload(db: Session, data: bytes, filename: str, title: str, type: str, artist: str = "", owner_user_id: str | None = None, visibility: str = "public", **metadata):
    path, digest, _ = save_upload_payload(data, filename)
    return ingest_saved(db, path, digest, len(data), filename, title, type, artist, owner_user_id=owner_user_id, visibility=visibility, **metadata)
