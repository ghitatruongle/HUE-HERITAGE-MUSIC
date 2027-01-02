import os
from pathlib import Path
from threading import Lock

import numpy as np
import uvicorn
from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import FileResponse, Response
from starlette.concurrency import run_in_threadpool
from starlette.middleware.trustedhost import TrustedHostMiddleware

from audio import Lab, RATE, arguments
from scoring import compare, compare_service, retry

FILES = Path(__file__).resolve().parent
MAX_SECONDS = 60
TITLES = {
    "L01": "Tự tình Hò giã gạo",
    "L02": "Hò giã gạo xứ Huế",
    "L03": "Hò Mái Nhì chuyển Nam Bình",
    "L04": "Tứ Đại Cảnh",
    "L05": "Nón bài thơ xứ Huế",
    "L06": "Lý Mười Thương",
    "L07": "Lý Ngựa Ô",
}


def grade(lab, key, samples, speed):
    if len(samples) < RATE or np.std(samples) < 0.001:
        return retry("weak")
    if np.mean(np.abs(samples) > 0.999) > 0.005:
        return retry("clipping")
    signal = compare_service._downsample_bleed_sig(samples, RATE)
    for vocal in (True, False):
        reference = compare_service._downsample_bleed_sig(lab.samples(key, vocal), RATE)
        if compare_service._detect_reference_bleed(reference, signal):
            return retry("bleed")
    reference = lab.reference(key)
    take = lab.pitch(samples)
    result = compare(reference, take, speed)
    if result["score"] is not None and hasattr(lab, "suggest"):
        result["review"] = lab.suggest(reference, take, len(samples) / RATE)
    return result


def create_app(lab):
    app = FastAPI(openapi_url=None, docs_url=None, redoc_url=None)
    app.add_middleware(TrustedHostMiddleware, allowed_hosts=["127.0.0.1", "localhost"])
    lock = Lock()

    @app.middleware("http")
    async def private(request, call_next):
        origin = request.headers.get("origin")
        if origin and origin != f"http://{request.headers.get('host')}":
            return Response(status_code=403)
        if request.headers.get("sec-fetch-site") == "cross-site" and request.url.path != "/":
            return Response(status_code=403)
        response = await call_next(request)
        response.headers["Cache-Control"] = "no-store"
        response.headers["Cross-Origin-Resource-Policy"] = "same-origin"
        response.headers["Content-Security-Policy"] = (
            "default-src 'self'; media-src 'self' blob:; style-src 'self' 'unsafe-inline'; "
            "frame-ancestors 'none'; base-uri 'none'"
        )
        return response

    @app.get("/")
    def home():
        return FileResponse(FILES / "index.html")

    @app.get("/lab.js")
    def javascript():
        return FileResponse(FILES / "lab.js", media_type="text/javascript")

    @app.get("/phrases")
    def phrases():
        return [dict(key=key, title=TITLES[item["lesson"]], number=item["index"] + 1,
                     text=item["lyrics"], duration=round(item["end"] - item["start"], 2))
                for key, item in lab.rows.items()]

    @app.get("/audio/{key}")
    def sample(key: str, vocal: bool = True):
        if key not in lab.rows:
            raise HTTPException(404)
        return FileResponse(lab.path(key, vocal), media_type="audio/wav")

    @app.post("/grade/{key}")
    async def score(key: str, speed: float, request: Request):
        if key not in lab.rows or not 0.5 <= speed <= 1.5:
            raise HTTPException(400)
        if request.headers.get("content-type") != "application/octet-stream":
            raise HTTPException(415)
        limit = 2 * MAX_SECONDS * RATE
        body = bytearray()
        async for chunk in request.stream():
            if len(body) + len(chunk) > limit:
                raise HTTPException(413)
            body.extend(chunk)
        if not body or len(body) % 2:
            raise HTTPException(400)
        samples = np.frombuffer(body, dtype="<i2").astype(np.float32) / 32768
        if not lock.acquire(blocking=False):
            raise HTTPException(429)
        try:
            return await run_in_threadpool(grade, lab, key, samples, speed)
        finally:
            lock.release()

    return app


if __name__ == "__main__":
    os.umask(0o077)
    uvicorn.run(create_app(Lab(arguments())), host="127.0.0.1", port=8100,
                access_log=False, proxy_headers=False, log_level="warning")
