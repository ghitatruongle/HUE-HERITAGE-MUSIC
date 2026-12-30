from contextlib import asynccontextmanager
from pathlib import Path
from typing import Optional
import hashlib
import logging
import os
import shutil
import threading

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.encoders import jsonable_encoder
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import FileResponse, JSONResponse, Response
from fastapi.staticfiles import StaticFiles
from starlette.datastructures import MutableHeaders
from .config import settings, INSECURE_SECRET_KEYS, MIN_SECRET_KEY_LENGTH
from .storage import manager as _storage_manager
from .api.router import api_router
from .database.session import init_db, SessionLocal
from .database import crud
from . import rate_limit
from .rate_limit import RATE_LIMIT_DETAIL, RATE_LIMIT_HEADERS

AUDIO_SUFFIXES = (
    ".mp3",
    ".wav",
    ".flac",
    ".ogg",
    ".m4a",
    ".aac",
    ".opus",
    ".aiff",
    ".mid",
    ".midi",
    ".musicxml",
)

HEAVY_POST_PREFIXES = ("/api/music/", "/api/lessons/")
HEAVY_POST_PATHS = ("/api/task", "/api/heritage/upload", "/api/crash-reports", "/api/auth/me/avatar")
LARGE_BODY_PREFIXES = ("/api/lessons/",)
LARGE_BODY_PATHS = (
    "/api/music/analyze-pitch",
    "/api/music/compare",
    "/api/music/compare-items",
    "/api/music/instruments",
    "/api/music/restore",
    "/api/music/transcribe",
    "/api/music/evaluate",
    "/api/music/cover-upload",
    "/api/music/colab",
)
NO_GZIP_MEDIA_PREFIXES = (
    "/api/music/restored/",
    "/api/music/generated/",
    "/api/music/midi/",
    "/api/music/musicxml/",
    "/api/avatars/",
)
LARGE_BODY_LIMIT = max(1, int(settings.large_body_limit))
COMPARE_BODY_LIMIT = _storage_manager.COMPARE_BODY_LIMIT


class SecurityHeadersMiddleware:
    CSP = (
        "default-src 'self'; "
        "script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' https://www.gstatic.com "
        "https://www.youtube.com/iframe_api https://www.youtube.com/s/player/; "
        "style-src 'self' 'unsafe-inline'; "
        "img-src 'self' data: blob: https://i.ytimg.com https://i3.ytimg.com; "
        "media-src 'self' blob: data:; "
        "font-src 'self' data: https://fonts.gstatic.com; "
        "connect-src 'self' blob: https://www.gstatic.com https://fonts.gstatic.com https://i.ytimg.com https://i3.ytimg.com; "
        "frame-src 'self' https://www.youtube.com https://www.youtube-nocookie.com; "
        "worker-src 'self' blob:; "
        "object-src 'none'; "
        "base-uri 'self'; "
        "form-action 'self'; "
        "frame-ancestors 'none'"
    )

    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        async def send_wrapper(message):
            if message["type"] == "http.response.start":
                headers = MutableHeaders(scope=message)
                path = scope.get("path", "")
                headers.setdefault("X-Content-Type-Options", "nosniff")
                headers.setdefault("X-Frame-Options", "DENY")
                if path.startswith("/api/") or path == "/health":
                    headers.setdefault("Referrer-Policy", "no-referrer")
                else:
                    headers.setdefault("Referrer-Policy", "strict-origin-when-cross-origin")
                headers.setdefault("Content-Security-Policy", self.CSP)
                if path.startswith("/api/auth/") or path.startswith("/api/admin/"):
                    headers.setdefault("Cache-Control", "no-store")
                    headers.setdefault("Pragma", "no-cache")
            await send(message)

        await self.app(scope, receive, send_wrapper)


class NoGzipAudioMiddleware:
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] == "http":
            path = scope.get("path", "")
            low = path.lower()
            if (
                low.endswith(AUDIO_SUFFIXES)
                or low.endswith("/audio")
                or low.endswith("/local-source")
                or (low.startswith("/api/about/") and low.endswith("/image"))
                or low.startswith(NO_GZIP_MEDIA_PREFIXES)
            ):
                headers = MutableHeaders(scope=scope)
                if "accept-encoding" in headers:
                    headers["accept-encoding"] = "identity"
        await self.app(scope, receive, send)


class HeavyRateLimitMiddleware:
    """Giới hạn POST nặng: ẩn danh theo IP (heavy_rate_limit/phút),
    người dùng đã đăng nhập (token HMAC hợp lệ) được hạn mức riêng rộng hơn."""

    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] == "http" and scope.get("method") == "POST":
            path = scope.get("path", "")
            heavy = path in HEAVY_POST_PATHS or any(path.startswith(p) for p in HEAVY_POST_PREFIXES)
            if heavy:
                headers = MutableHeaders(scope=scope)
                auth = headers.get("Authorization", "")
                if auth.startswith("Bearer "):
                    try:
                        from .api.auth import parse_token

                        user_id, _epoch = parse_token(auth[7:].strip())
                        bucket = f"heavy:user:{user_id}"
                        limit = max(1, settings.heavy_rate_limit) * 3
                    except HTTPException:
                        bucket = None
                        limit = 0
                else:
                    bucket = None
                    limit = 0
                if bucket is None:
                    from .client_ip import scope_client_ip

                    bucket = f"heavy:{scope_client_ip(scope)}"
                    limit = max(1, settings.heavy_rate_limit)
                if not rate_limit.hit_and_allow(bucket, limit):
                    from . import security_log

                    security_log.security_event("heavy_rate_limited", bucket=bucket, path=path)
                    response = JSONResponse(
                        {"detail": RATE_LIMIT_DETAIL},
                        status_code=429,
                        headers=RATE_LIMIT_HEADERS,
                    )
                    await response(scope, receive, send)
                    return
        await self.app(scope, receive, send)


def _json_nesting_exceeds(body: bytes, max_allowed: int = 64) -> bool:
    depth = 0
    in_string = False
    escaped = False
    for ch in body:
        if in_string:
            if escaped:
                escaped = False
            elif ch == 0x5C:
                escaped = True
            elif ch == 0x22:
                in_string = False
            continue
        if ch == 0x22:
            in_string = True
        elif ch in (0x7B, 0x5B):
            depth += 1
            if depth > max_allowed:
                return True
        elif ch in (0x7D, 0x5D):
            if depth > 0:
                depth -= 1
    return False


class BodyLimitMiddleware:
    def __init__(self, app, default_limit=2 * 1024 * 1024):
        self.app = app
        self.default_limit = default_limit

    def _limit_for(self, path: str) -> int:
        if path.startswith("/api/heritage/upload"):
            return max(1, int(settings.heritage_upload_max_bytes)) + 2 * 1024 * 1024
        if path in ("/api/music/compare", "/api/music/compare-items"):
            return 2 * max(1, int(settings.large_body_limit)) + 2 * 1024 * 1024
        if path in ("/api/music/colab/result", "/api/music/colab/worker/result"):
            return 22 * 1024 * 1024
        if path == "/api/auth/me/avatar":
            from .api.auth import AVATAR_MAX_BYTES

            return AVATAR_MAX_BYTES + 64 * 1024
        if path.startswith(LARGE_BODY_PREFIXES) or path in LARGE_BODY_PATHS:
            return max(1, int(settings.large_body_limit))
        return self.default_limit

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http" or scope.get("method") not in ("POST", "PUT", "PATCH"):
            await self.app(scope, receive, send)
            return
        path = scope.get("path", "")
        if not path.startswith("/api/"):
            await self.app(scope, receive, send)
            return
        limit = self._limit_for(path)
        if limit >= LARGE_BODY_LIMIT:
            await self._stream_limit(scope, receive, send, limit)
            return
        body = b""
        while True:
            msg = await receive()
            if msg["type"] == "http.request":
                body += msg.get("body", b"")
                if len(body) > limit:
                    response = JSONResponse({"detail": "request body too large"}, status_code=413)
                    await response(scope, receive, send)
                    return
                if not msg.get("more_body"):
                    break
            elif msg["type"] == "http.disconnect":
                return
        ct = b""
        for hname, hvalue in scope.get("headers", []):
            if hname == b"content-type":
                ct = hvalue.lower()
                break
        if b"json" in ct:
            if _json_nesting_exceeds(body, 64):
                response = JSONResponse({"detail": "json nesting too deep"}, status_code=400)
                await response(scope, receive, send)
                return
        sent = {"done": False}

        async def replay_receive():
            if not sent["done"]:
                sent["done"] = True
                return {"type": "http.request", "body": body, "more_body": False}
            return {"type": "http.disconnect"}

        await self.app(scope, replay_receive, send)

    async def _stream_limit(self, scope, receive, send, limit):
        from fastapi import HTTPException

        total = 0
        started = False

        async def counting_receive():
            nonlocal total
            msg = await receive()
            if msg["type"] == "http.request":
                total += len(msg.get("body", b""))
                if total > limit:
                    raise HTTPException(status_code=413, detail="file too large")
            return msg

        async def tracked_send(msg):
            nonlocal started
            if msg.get("type") == "http.response.start":
                started = True
            await send(msg)

        try:
            await self.app(scope, counting_receive, tracked_send)
        except HTTPException as exc:
            if not started:
                response = JSONResponse({"detail": exc.detail}, status_code=exc.status_code)
                await response(scope, receive, send)
            else:
                raise


SHED_EXEMPT_PATHS = {"/health", "/api/auth/login", "/api/auth/admin-unlock"}


class SheddingMiddleware:
    def __init__(self, app, max_in_flight=0):
        self.app = app
        self.max_in_flight = max_in_flight
        self.in_flight = 0

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http" or self.max_in_flight <= 0:
            await self.app(scope, receive, send)
            return
        path = scope.get("path") or ""
        if path in SHED_EXEMPT_PATHS or (path.startswith("/api/music/task/") and path.endswith("/events")):
            await self.app(scope, receive, send)
            return
        if self.in_flight >= self.max_in_flight:
            if self.in_flight == self.max_in_flight:
                logging.getLogger(__name__).warning(
                    "shed reject: in_flight=%s max=%s path=%s", self.in_flight, self.max_in_flight, scope.get("path")
                )
            response = JSONResponse(
                {"detail": "server busy, retry shortly"},
                status_code=503,
                headers={"Retry-After": "5", "Connection": "close"},
            )
            await response(scope, receive, send)
            return
        self.in_flight += 1
        try:
            await self.app(scope, receive, send)
        finally:
            self.in_flight -= 1


def _validate_secret_key() -> None:
    if not settings.auth_required:
        return
    key = settings.secret_key
    if key in INSECURE_SECRET_KEYS:
        raise RuntimeError(
            "AUTH_REQUIRED=true refuses a well-known placeholder SECRET_KEY; "
            "generate a long random value (e.g. python -c \"import secrets;print(secrets.token_hex(32))\") "
            "and set it in server/.env"
        )
    if len(key) < MIN_SECRET_KEY_LENGTH:
        raise RuntimeError(
            f"AUTH_REQUIRED=true requires SECRET_KEY of at least {MIN_SECRET_KEY_LENGTH} characters"
        )


def _warmup_lessons():
    import time as _time

    from .services import lesson_service

    _time.sleep(3.0)
    db = SessionLocal()
    try:
        items = crud.get_creation_tunes(db)
        if not items:
            items = crud.list_items(db, limit=100)
        ids = [item.id for item in items]
    except Exception:
        db.close()
        logging.getLogger(__name__).warning("lessons warmup skipped", exc_info=True)
        return
    db.close()
    for item_id in ids:
        item = None
        db = SessionLocal()
        try:
            item = crud.get_item(db, item_id)
            if item is not None and item in db:
                db.expunge(item)
        finally:
            db.close()
        if item is None or lesson_service.is_instrumental_item(item):
            continue
        if lesson_service.lyrics_only_duration(item) is not None or lesson_service._try_cached_lesson(item) is not None:
            continue
        try:
            lesson_service.get_lesson(item)
        except ValueError as exc:
            logging.getLogger(__name__).warning(
                "lesson warmup skipped for item %s: %s", item_id, exc
            )
            continue
        except Exception:
            logging.getLogger(__name__).warning(
                "lesson warmup failed for item %s", item_id, exc_info=True
            )
            continue


def _raise_fd_limit():
    try:
        import resource

        soft, hard = resource.getrlimit(resource.RLIMIT_NOFILE)
        target = 262144 if hard > 262144 else hard
        if soft < target:
            resource.setrlimit(resource.RLIMIT_NOFILE, (target, hard))
    except Exception:
        pass


def _maintenance_thread(stop_event: Optional[threading.Event] = None):
    import time

    from .services import maintenance

    interval = max(1, settings.maintenance_interval_hours) * 3600
    while True:
        if stop_event is not None:
            if stop_event.wait(interval):
                return
        else:
            time.sleep(interval)
        try:
            db = SessionLocal()
            try:
                maintenance.run_maintenance(db)
            finally:
                db.close()
        except Exception:
            logging.getLogger(__name__).exception("maintenance loop failed")


def _warmup_basic_pitch():
    import time

    from .ai import basic_pitch_amt

    if not basic_pitch_amt.available():
        return
    try:
        time.sleep(0.5)
        basic_pitch_amt.transcribe([0.0] * 1600, 16000)
    except Exception:
        logging.getLogger(__name__).warning("basic-pitch warmup skipped", exc_info=True)


def create_app() -> FastAPI:
    _raise_fd_limit()
    _validate_secret_key()
    init_db()
    db = SessionLocal()
    try:
        crud.fail_stale_running_tasks(db, include_pending=not settings.use_rq)
        crud.prune_old_tasks(db, settings.task_retention_days)
    finally:
        db.close()
    docs_open = settings.enable_docs
    stop_event = threading.Event()

    @asynccontextmanager
    async def lifespan(_app: FastAPI):
        import anyio.to_thread

        limiter = anyio.to_thread.current_default_thread_limiter()
        limiter.total_tokens = max(1, int(settings.thread_limiter_tokens))
        from .services import music_dispatch

        threading.Thread(target=music_dispatch.run, args=(stop_event,), daemon=True, name="music-dispatch").start()
        threading.Thread(target=_warmup_lessons, daemon=True).start()
        if settings.basic_pitch_warmup:
            threading.Thread(target=_warmup_basic_pitch, daemon=True, name="hue-bp-warmup").start()
        if settings.maintenance_interval_hours > 0:
            threading.Thread(target=_maintenance_thread, args=(stop_event,), daemon=True).start()
        try:
            yield
        finally:
            stop_event.set()

    application = FastAPI(
        title=settings.app_name,
        version="0.0.10-alpha",
        docs_url="/docs" if docs_open else None,
        redoc_url="/redoc" if docs_open else None,
        openapi_url="/openapi.json" if docs_open else None,
        lifespan=lifespan,
    )
    application.add_middleware(GZipMiddleware, minimum_size=1000)
    origins_cfg = settings.allowed_origins.strip()
    allow_origins = [o.strip() for o in origins_cfg.split(",") if o.strip()] if origins_cfg != "*" else ["*"]
    if settings.auth_required and origins_cfg == "*":
        allow_origins = []
    application.add_middleware(
        CORSMiddleware,
        allow_origins=allow_origins,
        allow_credentials=False,
        allow_methods=["*"],
        allow_headers=["*"],
    )
    application.add_middleware(NoGzipAudioMiddleware)
    application.add_middleware(HeavyRateLimitMiddleware)
    application.add_middleware(BodyLimitMiddleware)
    application.add_middleware(SheddingMiddleware, max_in_flight=settings.shed_concurrency)
    application.add_middleware(SecurityHeadersMiddleware)
    if settings.auth_required and origins_cfg == "*":
        import logging

        logging.getLogger(__name__).warning(
            "ALLOWED_ORIGINS=* suppressed while AUTH_REQUIRED=true; "
            "set an explicit origin list to re-enable cross-origin browser access"
        )
    from fastapi.exceptions import RequestValidationError
    from fastapi.responses import JSONResponse

    @application.exception_handler(RequestValidationError)
    async def validation_error_safe_handler(request, exc):
        try:
            detail = jsonable_encoder(exc.errors(), custom_encoder={bytes: lambda b: b.decode("utf-8", "replace")})
        except Exception:
            detail = [{"msg": "invalid request body"}]
        return JSONResponse(status_code=422, content={"detail": detail})

    @application.exception_handler(RecursionError)
    async def recursion_safe_handler(request, exc):
        return JSONResponse(status_code=400, content={"detail": "malformed body: nesting too deep"})

    application.include_router(api_router, prefix="/api")

    @application.get("/health")
    async def health():
        payload = {
            "status": "ok",
            "app": settings.app_name,
            "version": "0.0.10-alpha",
            "stage": "0.0.10-alpha",
            "music_idempotency": True,
            "about_editable": True,
        }
        if os.environ.get("HUE_HEALTH_EXTENDED") == "1":
            import asyncio

            def _extended():
                from .ai import ace_step_engine
                from .ai import basic_pitch_amt

                with SessionLocal() as db:
                    running = crud.list_tasks(db, status="running", limit=500)
                    queued = crud.list_tasks(db, status="queued", limit=500)
                try:
                    disk_free_gb = shutil.disk_usage(settings.storage_dir).free / 1024**3
                except Exception:
                    disk_free_gb = None
                try:
                    import subprocess as _sp

                    _rss_kb = int(_sp.check_output(["ps", "-o", "rss=", "-p", str(os.getpid())]).split()[0])
                    rss_mb = round(_rss_kb / 1024, 1)
                except Exception:
                    rss_mb = None
                try:
                    db_path = settings.database_url.replace("sqlite:///", "")
                    wal_mb = round(Path(db_path + "-wal").stat().st_size / 1024 / 1024, 2)
                except Exception:
                    wal_mb = None
                return {
                    "engine_online": ace_step_engine.api_available(),
                    "tasks_running": len(running),
                    "tasks_queued": len(queued),
                    "disk_free_gb": round(disk_free_gb, 1) if disk_free_gb is not None else None,
                    "rss_mb": rss_mb,
                    "threads": threading.active_count(),
                    "db_wal_mb": wal_mb,
                    "basic_pitch_stalled": basic_pitch_amt.stalled(),
                }

            payload.update(await asyncio.to_thread(_extended))
        return payload

    web_dir = Path(settings.web_dir)
    if web_dir.exists() and (web_dir / "index.html").exists():
        worker_fingerprint_cache = {"sig": None, "hash": "0"}
        worker_lock = threading.Lock()
        fingerprint_files = (
            "index.html",
            "flutter_bootstrap.js",
            "practice_worker.js",
            "version.json",
            "main.dart.js",
            "assets/AssetManifest.bin.json",
            "assets/FontManifest.json",
        )

        def _web_build_hash() -> str:
            sig = []
            for rel in fingerprint_files:
                p = web_dir / rel
                if p.is_file():
                    st = p.stat()
                    sig.append((rel, st.st_mtime_ns, st.st_size))
            sig_key = tuple(sig)
            with worker_lock:
                if worker_fingerprint_cache["sig"] == sig_key:
                    return worker_fingerprint_cache["hash"]
                digest = hashlib.sha256()
                for rel, _, _ in sig:
                    digest.update(rel.encode("utf-8"))
                    digest.update((web_dir / rel).read_bytes())
                val = digest.hexdigest()[:16]
                worker_fingerprint_cache["sig"] = sig_key
                worker_fingerprint_cache["hash"] = val
                return val

        for sub in ("assets", "canvaskit", "icons"):
            sub_dir = web_dir / sub
            if sub_dir.exists():
                application.mount(f"/{sub}", StaticFiles(directory=str(sub_dir)), name=f"web_{sub}")

        @application.api_route("/practice_worker.js", methods=["GET", "HEAD"])
        def serve_practice_worker():
            worker_path = web_dir / "practice_worker.js"
            if not worker_path.is_file():
                raise HTTPException(status_code=404, detail="Not Found")
            source = worker_path.read_text(encoding="utf-8")
            rendered = source.replace("__HHM_BUILD_ID__", _web_build_hash())
            return Response(
                content=rendered,
                media_type="application/javascript",
                headers={
                    "Cache-Control": "no-cache, no-store, must-revalidate, max-age=0",
                    "Pragma": "no-cache",
                    "Expires": "0",
                },
            )

        @application.api_route("/", methods=["GET", "HEAD"])
        def serve_root():
            return FileResponse(
                web_dir / "index.html",
                headers={
                    "Cache-Control": "no-cache, no-store, must-revalidate, max-age=0",
                    "Pragma": "no-cache",
                    "Expires": "0",
                },
            )

        @application.api_route("/{full_path:path}", methods=["GET", "HEAD"])
        def serve_web(full_path: str):
            if full_path.startswith("api/") or full_path == "api":
                raise HTTPException(status_code=404, detail="Not Found")
            if ".." in full_path or "%2e" in full_path.lower():
                raise HTTPException(status_code=400, detail="bad path")
            target = (web_dir / full_path).resolve()
            if not target.is_relative_to(web_dir.resolve()):
                raise HTTPException(status_code=400, detail="bad path")
            if full_path and target.is_file():
                if target.suffix in (".html", ".json", ".js", ".mjs", ".wasm", ".map") or target.name in ("index.html", "version.json", "flutter_bootstrap.js", "flutter_service_worker.js", "main.dart.js"):
                    headers = {
                        "Cache-Control": "no-cache, no-store, must-revalidate, max-age=0",
                        "Pragma": "no-cache",
                        "Expires": "0",
                    }
                else:
                    headers = {"Cache-Control": "public, max-age=3600"}
                return FileResponse(target, headers=headers)
            return FileResponse(
                web_dir / "index.html",
                headers={
                    "Cache-Control": "no-cache, no-store, must-revalidate, max-age=0",
                    "Pragma": "no-cache",
                    "Expires": "0",
                },
            )
    else:
        @application.get("/")
        def no_web():
            return {
                "status": "ok",
                "message": "Hue Heritage Music API running. Build Flutter Web app in app/ to enable web UI.",
            }

    return application


app = create_app()
