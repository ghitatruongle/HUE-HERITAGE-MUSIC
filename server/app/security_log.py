import logging
import os
import threading
from logging.handlers import RotatingFileHandler
from pathlib import Path

from .config import BASE_DIR

LOG_DIR = BASE_DIR / "logs"
MAX_BYTES = 5 * 1024 * 1024
BACKUP_COUNT = 3

_logger: logging.Logger | None = None
_LOG_LOCK = threading.Lock()


def _get_logger() -> logging.Logger:
    global _logger
    if _logger is not None:
        return _logger
    with _LOG_LOCK:
        if _logger is not None:
            return _logger
        if os.environ.get("HUE_SECURITY_LOG"):
            target = Path(os.environ["HUE_SECURITY_LOG"])
        else:
            LOG_DIR.mkdir(parents=True, exist_ok=True)
            target = LOG_DIR / "security.log"
        logger = logging.getLogger("hue_security")
        logger.setLevel(logging.INFO)
        if not logger.handlers:
            handler = RotatingFileHandler(target, encoding="utf-8", maxBytes=MAX_BYTES, backupCount=BACKUP_COUNT)
            handler.setFormatter(logging.Formatter("%(asctime)s\t%(levelname)s\t%(message)s"))
            logger.addHandler(handler)
        logger.propagate = False
        _logger = logger
    return _logger


def _clean(value) -> str:
    text = str(value)
    return text.replace("\r", " ").replace("\n", " ").replace("\t", " ")


def security_event(event: str, **fields) -> None:
    parts = [_clean(event)]
    for key, value in fields.items():
        parts.append(f"{_clean(key)}={_clean(value)}")
    _get_logger().info("\t".join(parts))


MAX_SCAN_LINES = 20000


def _log_files():
    if os.environ.get("HUE_SECURITY_LOG"):
        base = Path(os.environ["HUE_SECURITY_LOG"])
    else:
        base = LOG_DIR / "security.log"
    return [base] + [base.with_name(base.name + f".{i}") for i in (1, 2, 3)]


def _parse_line(line: str):
    parts = line.split("\t")
    if len(parts) < 3:
        return None
    fields = {}
    for p in parts[3:]:
        key, _, value = p.partition("=")
        if key:
            fields[key] = value
    return {"ts": parts[0], "level": parts[1], "event": parts[2], "fields": fields}


def _iter_lines_reverse(path: Path, chunk_size: int = 65536):
    with path.open("rb") as fh:
        fh.seek(0, os.SEEK_END)
        pos = fh.tell()
        rem = b""
        while pos > 0:
            step = min(chunk_size, pos)
            pos -= step
            fh.seek(pos)
            data = fh.read(step) + rem
            parts = data.split(b"\n")
            rem = parts[0]
            for raw in reversed(parts[1:]):
                if raw:
                    yield raw.decode("utf-8", errors="replace")
        if rem:
            yield rem.decode("utf-8", errors="replace")


def read_events(limit: int = 100, offset: int = 0, event: str = "", q: str = "", *, allowed_events: frozenset[str] | None = None) -> dict:
    matched = []
    scanned = 0
    truncated = False
    for path in _log_files():
        if truncated:
            break
        if not path.exists():
            continue
        try:
            for line in _iter_lines_reverse(path):
                scanned += 1
                if scanned > MAX_SCAN_LINES:
                    truncated = True
                    break
                line = line.strip()
                if not line:
                    continue
                rec = _parse_line(line)
                if rec is None:
                    continue
                if allowed_events is not None and rec["event"] not in allowed_events:
                    continue
                if event and rec["event"] != event:
                    continue
                if q and q.lower() not in line.lower():
                    continue
                matched.append(rec)
        except OSError:
            continue
    return {
        "total": len(matched),
        "truncated": truncated,
        "events": matched[max(0, int(offset)): max(0, int(offset)) + max(1, int(limit))],
    }
