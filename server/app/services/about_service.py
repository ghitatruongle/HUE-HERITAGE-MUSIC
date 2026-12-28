from __future__ import annotations

import json
import os
import re
import tempfile
import unicodedata
import uuid
from datetime import datetime, timezone
from io import BytesIO
from pathlib import Path
from typing import Iterable, Optional
from urllib.parse import urlparse

from fastapi import HTTPException
from PIL import Image, ImageOps
from sqlalchemy.orm import Session

from ..config import settings
from ..database.models import AboutEntry, User

VALID_TOPICS = ("traditions", "instruments", "artisans")
VALID_MOTIFS = (
    "gate",
    "moon",
    "boat",
    "incense",
    "lotus",
    "stage",
    "fiddle",
    "zither",
    "pear",
    "mono",
    "flute",
)
DEFAULT_MOTIF_BY_TOPIC = {
    "traditions": "lotus",
    "instruments": "moon",
    "artisans": "boat",
}
IMAGE_CONTENT_TYPES = {
    "image/png": "png",
    "image/jpeg": "jpg",
    "image/jpg": "jpg",
    "image/webp": "webp",
}
IMAGE_EXT_MAP = {
    ".png": "png",
    ".jpg": "jpg",
    ".jpeg": "jpg",
    ".webp": "webp",
}
IMAGE_MEDIA_BY_EXT = {
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
}


def utc_now() -> datetime:
    return datetime.now(timezone.utc).replace(tzinfo=None)


def about_images_dir() -> Path:
    return Path(settings.storage_dir) / "about_images"


def safe_image_name(name: str) -> bool:
    if not name or Path(name).name != name or ".." in name or "/" in name or "\\" in name:
        return False
    return Path(name).suffix.lower() in IMAGE_MEDIA_BY_EXT


def resolve_image_ext(content_type: str, filename: str) -> Optional[str]:
    clean_ct = (content_type or "").split(";", 1)[0].strip().lower()
    if clean_ct in IMAGE_CONTENT_TYPES:
        return IMAGE_CONTENT_TYPES[clean_ct]
    if not clean_ct or clean_ct == "application/octet-stream":
        return IMAGE_EXT_MAP.get(Path(filename or "").suffix.lower())
    return None


def image_magic_ok(raw: bytes, ext: str) -> bool:
    if ext == "png":
        return raw.startswith(b"\x89PNG\r\n\x1a\n")
    if ext == "jpg":
        return raw.startswith(b"\xff\xd8\xff")
    if ext == "webp":
        return len(raw) >= 12 and raw[:4] == b"RIFF" and raw[8:12] == b"WEBP"
    return False


def save_entry_image_file(entry_id: str, rev: int, raw: bytes, ext: str) -> str:
    safe_id = re.sub(r"[^a-zA-Z0-9_-]", "", entry_id)[:64] or "entry"
    try:
        with Image.open(BytesIO(raw)) as opened:
            if opened.width * opened.height > settings.about_image_max_pixels:
                raise HTTPException(status_code=400, detail="image dimensions too large")
            image = ImageOps.exif_transpose(opened)
            image.thumbnail((1200, 1200))
            if ext == "jpg":
                image = image.convert("RGB")
            elif ext == "png" and image.mode not in ("RGB", "RGBA", "L", "LA", "P"):
                image = image.convert("RGBA")
            elif ext == "webp" and image.mode not in ("RGB", "RGBA"):
                image = image.convert("RGBA")
            image.load()
            target_dir = about_images_dir()
            target_dir.mkdir(parents=True, exist_ok=True)
            name = f"{safe_id}_{rev}_{uuid.uuid4().hex[:6]}.{ext}"
            fd, tmp_name = tempfile.mkstemp(dir=str(target_dir), suffix=f".{ext}.part")
            os.close(fd)
            tmp_path = Path(tmp_name)
            try:
                if ext == "jpg":
                    image.save(tmp_path, format="JPEG", quality=85, optimize=True)
                elif ext == "png":
                    image.save(tmp_path, format="PNG", optimize=True)
                else:
                    image.save(tmp_path, format="WEBP", quality=85)
                os.replace(tmp_path, target_dir / name)
            except Exception:
                try:
                    tmp_path.unlink(missing_ok=True)
                except OSError:
                    pass
                raise
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=400, detail="image must be png, jpeg, or webp")
    return name


def remove_image_file(filename: str) -> None:
    if not safe_image_name(filename):
        return
    try:
        (about_images_dir() / filename).unlink(missing_ok=True)
    except OSError:
        pass


def normalize_topic(raw: str) -> str:
    topic = (raw or "").strip().lower()
    if topic not in VALID_TOPICS:
        raise HTTPException(status_code=400, detail="invalid topic")
    return topic


def normalize_motif(raw: Optional[str], topic: str) -> str:
    motif = (raw or "").strip().lower()
    if not motif:
        return DEFAULT_MOTIF_BY_TOPIC.get(topic, "lotus")
    if motif not in VALID_MOTIFS:
        raise HTTPException(status_code=400, detail="invalid motif")
    return motif


def normalize_accent(raw: Optional[int], fallback: int = 0) -> int:
    if raw is None:
        return max(0, min(5, int(fallback)))
    val = int(raw)
    if val < 0 or val > 5:
        raise HTTPException(status_code=400, detail="invalid accent index")
    return val


def normalize_text(raw: Optional[str], max_len: int, detail: str, *, required: bool = False) -> str:
    text = (raw or "").strip()
    if required and not text:
        raise HTTPException(status_code=400, detail=detail)
    if len(text) > max_len:
        raise HTTPException(status_code=400, detail=detail)
    return text


def normalize_source_url(raw: Optional[str]) -> str:
    url = (raw or "").strip()
    if not url:
        return ""
    if len(url) > 512 or any(ch.isspace() or ord(ch) < 32 for ch in url):
        raise HTTPException(status_code=400, detail="invalid source url")
    parsed = urlparse(url)
    if parsed.scheme.lower() not in ("http", "https") or not parsed.netloc:
        raise HTTPException(status_code=400, detail="invalid source url")
    return url


def normalize_string_list(
    items: Optional[Iterable[str]],
    max_items: int,
    max_item_len: int,
    detail: str,
) -> list[str]:
    if items is None:
        return []
    cleaned: list[str] = []
    for raw in items:
        s = str(raw).strip()
        if not s:
            continue
        if len(s) > max_item_len:
            raise HTTPException(status_code=400, detail=detail)
        cleaned.append(s)
    if len(cleaned) > max_items:
        raise HTTPException(status_code=400, detail=detail)
    return cleaned


def _slugify(value: str) -> str:
    folded = (value or "").replace("đ", "d").replace("Đ", "d").lower()
    ascii_str = "".join(
        ch for ch in unicodedata.normalize("NFD", folded) if unicodedata.category(ch) != "Mn"
    )
    slug = re.sub(r"[^a-z0-9]+", "-", ascii_str).strip("-")
    return slug[:40].strip("-")


def generate_entry_id(db: Session, title_vi: str) -> str:
    base = _slugify(title_vi)
    if base and db.get(AboutEntry, base) is None:
        return base
    suffix = uuid.uuid4().hex[:8]
    if base:
        candidate = f"{base[:31].strip('-')}-{suffix}"
        if db.get(AboutEntry, candidate) is None:
            return candidate
    return f"about-{uuid.uuid4().hex[:10]}"


def _parse_json_list(raw: str) -> list[str]:
    try:
        parsed = json.loads(raw or "[]")
        if isinstance(parsed, list):
            return [str(x) for x in parsed if str(x).strip()]
    except (ValueError, TypeError):
        pass
    return []


def _iso_or_empty(dt: Optional[datetime]) -> str:
    if dt is None:
        return ""
    return dt.isoformat()


def entry_to_dict(entry: AboutEntry, position: int, updated_by_username: str = "") -> dict:
    has_image = bool(entry.image_filename and safe_image_name(entry.image_filename))
    image_rev = int(entry.image_rev or 0)
    image_url = f"/api/about/{entry.id}/image?v={image_rev}" if has_image else ""
    return {
        "id": entry.id,
        "topic": entry.topic,
        "sort_order": int(entry.sort_order or 0),
        "index_label": f"{position:02d}",
        "tag_vi": entry.tag_vi or "",
        "tag_en": entry.tag_en or "",
        "title_vi": entry.title_vi or "",
        "title_en": entry.title_en or "",
        "subtitle_vi": entry.subtitle_vi or "",
        "subtitle_en": entry.subtitle_en or "",
        "summary_vi": entry.summary_vi or "",
        "summary_en": entry.summary_en or "",
        "highlights_vi": _parse_json_list(entry.highlights_json_vi),
        "highlights_en": _parse_json_list(entry.highlights_json_en),
        "match_terms": _parse_json_list(entry.match_terms_json),
        "motif": entry.motif or DEFAULT_MOTIF_BY_TOPIC.get(entry.topic, "lotus"),
        "accent_index": int(entry.accent_index or 0) % 6,
        "source_url": entry.source_url or "",
        "source_label_vi": entry.source_label_vi or "",
        "source_label_en": entry.source_label_en or "",
        "image_url": image_url,
        "has_image": has_image,
        "image_rev": image_rev,
        "version": int(getattr(entry, "content_version", 1) or 1),
        "is_builtin": bool(entry.is_builtin),
        "updated_by_username": updated_by_username,
        "updated_at": _iso_or_empty(entry.updated_at or entry.created_at),
    }


def serialize_single_entry(db: Session, entry: AboutEntry) -> dict:
    siblings = (
        db.query(AboutEntry.id)
        .filter(AboutEntry.topic == entry.topic)
        .order_by(AboutEntry.sort_order.asc(), AboutEntry.created_at.asc(), AboutEntry.id.asc())
        .all()
    )
    position = 1
    for idx, (sid,) in enumerate(siblings, start=1):
        if sid == entry.id:
            position = idx
            break
    username = ""
    if entry.updated_by:
        user = db.get(User, entry.updated_by)
        if user is not None:
            username = user.username
    return entry_to_dict(entry, position, updated_by_username=username)


def list_catalog(db: Session, topic: Optional[str] = None) -> dict:
    query = db.query(AboutEntry)
    if topic is not None:
        query = query.filter(AboutEntry.topic == topic)
    rows = query.order_by(
        AboutEntry.topic.asc(),
        AboutEntry.sort_order.asc(),
        AboutEntry.created_at.asc(),
        AboutEntry.id.asc(),
    ).all()
    grouped: dict[str, list[dict]] = {t: [] for t in VALID_TOPICS}
    latest_dt: Optional[datetime] = None
    for row in rows:
        bucket = grouped.setdefault(row.topic, [])
        position = len(bucket) + 1
        bucket.append(entry_to_dict(row, position))
        ts = row.updated_at or row.created_at
        if ts is not None and (latest_dt is None or ts > latest_dt):
            latest_dt = ts
    return {
        "traditions": grouped.get("traditions", []),
        "instruments": grouped.get("instruments", []),
        "artisans": grouped.get("artisans", []),
        "max_image_bytes": int(settings.about_image_max_bytes),
        "updated_at": _iso_or_empty(latest_dt),
    }
