import asyncio
import json
import math
from typing import Optional

from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse
from sqlalchemy.orm import Session

from ..ai import basic_pitch_amt
from ..audio_access import require_sha_audio_access, sha_viewable
from ..database import crud
from ..database.session import SessionLocal, get_db
from ..rate_limit import RATE_LIMIT_DETAIL, RATE_LIMIT_HEADERS
from ..services import amt_eval, feature_flags, media_pipeline, user_inflight
from ..storage import manager
from .auth import require_user, resolve_bearer_user

router = APIRouter(tags=["transcription"])
LABEL = "Ký âm tự động – cần kiểm duyệt"
MAX_BYTES = manager.MAX_ANALYSIS_BYTES


def midi_dir():
    return manager.midi_dir()


def xml_dir():
    return manager.xml_dir()


def _check_heritage_transcribe(heritage_id: str, digest: str, user_id: Optional[str], request: Request):
    if not heritage_id:
        return None, 200, ""
    db = SessionLocal()
    try:
        item = crud.get_item(db, heritage_id)
        if not item:
            return None, 200, ""
        viewer = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
        if not crud.can_view_item(item, viewer):
            return None, 404, "not found"
        if item.sha256 != digest:
            return None, 400, "sha mismatch with heritage item"
        return item.id, 200, ""
    finally:
        db.close()


def _resolve_transcribe_item(item_id: str, user_id: Optional[str], request: Request):
    db = SessionLocal()
    try:
        item = crud.get_item(db, item_id)
        if not item:
            return None, 404, "not found"
        viewer = crud.get_user_by_id(db, user_id) if user_id else resolve_bearer_user(request, db)
        if not crud.can_view_item(item, viewer):
            return None, 404, "not found"
        if not manager.safe_original_name(item.filename):
            return None, 400, "bad filename"
        return (item.id, item.filename, item.title or item.filename), 200, ""
    finally:
        db.close()


def _record_transcribe_db(item_id: Optional[str], user_id: Optional[str], digest: str, mid_path: str, mid_size: int, xm_path: str, xm_size: int) -> None:
    db = SessionLocal()
    try:
        if item_id:
            if not crud.has_audio(db, item_id, "midi", mid_path):
                crud.create_audio(db, item_id, "midi", mid_path, digest, mid_size)
            if not crud.has_audio(db, item_id, "musicxml", xm_path):
                crud.create_audio(db, item_id, "musicxml", xm_path, digest, xm_size)
        else:
            crud.record_artifact_owner(db, digest, user_id, kind="transcribe")
    finally:
        db.close()


async def _run_transcribe_bytes(
    data: bytes,
    filename: str,
    bpm: float,
    engine: str,
    auto_bpm: bool,
    item_id: Optional[str],
    user_id: Optional[str],
):
    digest = await asyncio.to_thread(manager.sha256_bytes, data)
    eff_bpm = bpm
    detected_bpm = None
    if auto_bpm:
        try:
            detected_bpm = await user_inflight.run_dsp(media_pipeline.detect_bpm_from_bytes, data)
            eff_bpm = detected_bpm
        except ValueError:
            raise HTTPException(status_code=400, detail="wav decode failed")
    cached = False
    try:
        hit = await asyncio.to_thread(media_pipeline.load_cached_notes, digest, eff_bpm, engine)
    except Exception:
        hit = None
    if hit is not None:
        notes, used, engine_error = hit
        cached = True
    else:
        try:
            notes, used, engine_error = await user_inflight.run_dsp(
                media_pipeline.extract_notes, data, eff_bpm, engine
            )
        except ValueError:
            raise HTTPException(status_code=400, detail="wav decode failed")
        except basic_pitch_amt.EngineBusy as e:
            raise HTTPException(status_code=503, detail=str(e))
        await asyncio.to_thread(
            media_pipeline.save_cached_notes, digest, eff_bpm, engine, notes, used, engine_error
        )
    _, stem, mid, xm = await asyncio.to_thread(
        media_pipeline.write_artifacts, data, notes, eff_bpm, filename or "hue", digest
    )
    await asyncio.to_thread(
        _record_transcribe_db,
        item_id,
        user_id,
        digest,
        str(mid),
        mid.stat().st_size,
        str(xm),
        xm.stat().st_size,
    )
    result = {
        "label": LABEL,
        "engine": used,
        "cached": cached,
        "filename": filename,
        "bpm": eff_bpm,
        "sha": digest,
        "artifact": stem,
        "count": len(notes),
        "notes": notes,
    }
    if detected_bpm is not None:
        result["detected_bpm"] = detected_bpm
    if engine_error:
        result["engine_error"] = engine_error
    return result


@router.post("/music/transcribe")
async def transcribe(
    request: Request,
    file: UploadFile = File(...),
    bpm: float = Form(60.0),
    heritage_id: str = Form(""),
    engine: str = Form("basic_pitch"),
    auto_bpm: bool = Form(False),
    user_id: Optional[str] = Depends(require_user),
    _feature: None = Depends(feature_flags.require_feature_enabled("transcription_enabled")),
):
    if engine not in media_pipeline.VALID_ENGINES:
        raise HTTPException(status_code=400, detail="bad engine")
    if manager.content_length_exceeds(request, MAX_BYTES):
        raise HTTPException(status_code=413, detail="file too large")
    data = await manager.read_upload_limited(file, MAX_BYTES)
    if not manager.is_valid_audio_magic(data):
        raise HTTPException(status_code=400, detail="invalid audio format")
    if not auto_bpm and (not math.isfinite(bpm) or bpm < 1 or bpm > 300):
        raise HTTPException(status_code=400, detail="bad bpm")
    digest = await asyncio.to_thread(manager.sha256_bytes, data)
    item_id, status_err, detail_err = await asyncio.to_thread(
        _check_heritage_transcribe, heritage_id, digest, user_id, request
    )
    if status_err != 200:
        raise HTTPException(status_code=status_err, detail=detail_err)
    if not user_inflight.try_acquire(user_inflight.user_key("transcribe", user_id)):
        raise HTTPException(status_code=429, detail=RATE_LIMIT_DETAIL, headers=RATE_LIMIT_HEADERS)
    try:
        return await _run_transcribe_bytes(
            data, file.filename or "hue", bpm, engine, auto_bpm, item_id, user_id
        )
    finally:
        user_inflight.release(user_inflight.user_key("transcribe", user_id))


@router.post("/music/transcribe-item/{item_id}")
async def transcribe_item(
    item_id: str,
    request: Request,
    bpm: float = 60.0,
    engine: str = "basic_pitch",
    auto_bpm: bool = False,
    user_id: Optional[str] = Depends(require_user),
    _feature: None = Depends(feature_flags.require_feature_enabled("transcription_enabled")),
):
    if engine not in media_pipeline.VALID_ENGINES:
        raise HTTPException(status_code=400, detail="bad engine")
    if not auto_bpm and (not math.isfinite(bpm) or bpm < 1 or bpm > 300):
        raise HTTPException(status_code=400, detail="bad bpm")
    resolved, status_err, detail_err = await asyncio.to_thread(
        _resolve_transcribe_item, item_id, user_id, request
    )
    if status_err != 200:
        raise HTTPException(status_code=status_err, detail=detail_err)
    target_id, target_name, title = resolved
    path = manager.original_dir() / target_name
    if not path.exists():
        raise HTTPException(status_code=404, detail="file missing")
    try:
        if path.stat().st_size > MAX_BYTES:
            raise HTTPException(status_code=413, detail="file too large")
    except OSError:
        raise HTTPException(status_code=404, detail="file missing")
    if not user_inflight.try_acquire(user_inflight.user_key("transcribe", user_id)):
        raise HTTPException(status_code=429, detail=RATE_LIMIT_DETAIL, headers=RATE_LIMIT_HEADERS)
    try:
        try:
            data = await asyncio.to_thread(path.read_bytes)
        except OSError:
            raise HTTPException(status_code=404, detail="file missing")
        return await _run_transcribe_bytes(
            data, title, bpm, engine, auto_bpm, target_id, user_id
        )
    finally:
        user_inflight.release(user_inflight.user_key("transcribe", user_id))


def _find_artifact(directory, sha: str, ext: str, bpm: float = 0.0):
    if not manager.is_sha256(sha):
        return None
    if bpm > 0:
        p = directory / f"{sha}_{int(bpm)}.{ext}"
        if p.exists():
            return p
    legacy = directory / f"{sha}.{ext}"
    if legacy.exists():
        return legacy
    matches = sorted(directory.glob(f"{sha}_*.{ext}"))
    return matches[-1] if matches else None


def _safe_bpm(bpm: float) -> float:
    if not math.isfinite(bpm) or bpm <= 0 or bpm > 10**6:
        return 0.0
    return bpm


def _sha_viewable(db: Session, request: Request, sha: str) -> bool:
    return sha_viewable(db, request, sha)


@router.get("/music/midi/{sha}")
def download_midi(sha: str, request: Request, bpm: float = 0.0, db: Session = Depends(get_db)):
    require_sha_audio_access(request, db, sha)
    path = _find_artifact(midi_dir(), sha, "mid", _safe_bpm(bpm))
    if not path:
        raise HTTPException(status_code=404, detail="not found")
    return FileResponse(path, media_type="audio/midi", headers={"Cache-Control": "private, max-age=300"})


@router.get("/music/musicxml/{sha}")
def download_xml(sha: str, request: Request, bpm: float = 0.0, db: Session = Depends(get_db)):
    require_sha_audio_access(request, db, sha)
    path = _find_artifact(xml_dir(), sha, "musicxml", _safe_bpm(bpm))
    if not path:
        raise HTTPException(status_code=404, detail="not found")
    return FileResponse(path, media_type="application/xml", headers={"Cache-Control": "private, max-age=300"})


@router.post("/music/evaluate")
async def evaluate_transcription(
    request: Request,
    file: UploadFile = File(...),
    truth: str = Form("[]"),
    bpm: float = Form(60.0),
    engine: str = Form("basic_pitch"),
    user_id: Optional[str] = Depends(require_user),
    _feature: None = Depends(feature_flags.require_feature_enabled("transcription_enabled")),
):
    if engine not in media_pipeline.VALID_ENGINES:
        raise HTTPException(status_code=400, detail="bad engine")
    if manager.content_length_exceeds(request, MAX_BYTES):
        raise HTTPException(status_code=413, detail="file too large")
    data = await manager.read_upload_limited(file, MAX_BYTES)
    if not manager.is_valid_audio_magic(data):
        raise HTTPException(status_code=400, detail="invalid audio format")
    if not math.isfinite(bpm) or bpm <= 0 or bpm > 300:
        raise HTTPException(status_code=400, detail="bad bpm")
    try:
        items = json.loads(truth)
    except Exception:
        raise HTTPException(status_code=400, detail="bad truth")
    if not amt_eval.valid_truth(items):
        raise HTTPException(status_code=400, detail="bad truth")
    if not user_inflight.try_acquire(user_inflight.user_key("evaluate", user_id)):
        raise HTTPException(status_code=429, detail=RATE_LIMIT_DETAIL, headers=RATE_LIMIT_HEADERS)
    try:
        try:
            notes, used, _ = await user_inflight.run_dsp(
                media_pipeline.extract_notes, data, bpm, engine
            )
        except ValueError:
            raise HTTPException(status_code=400, detail="wav decode failed")
        except basic_pitch_amt.EngineBusy as e:
            raise HTTPException(status_code=503, detail=str(e))
        pred = [{"midi": n["midi"], "start": n["start"], "end": n["end"]} for n in notes]
        result = amt_eval.evaluate(pred, items)
        result["engine"] = used
        return result
    finally:
        user_inflight.release(user_inflight.user_key("evaluate", user_id))
