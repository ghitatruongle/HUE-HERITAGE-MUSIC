import collections
import json
import threading
import time
import uuid
from pathlib import Path
from typing import Optional

from fastapi import HTTPException
from sqlalchemy.exc import IntegrityError

from ..ai import ace_step_engine, lora_adapter
from ..audio_access import sign_path
from ..config import settings
from ..database.session import SessionLocal
from ..database import crud
from ..database.models import Task
from ..storage import manager
from . import heritage_service

TRIGGER_VOCAL = "hue_heritage_vocal, authentic Hue dialect singing"
TRIGGER_NHA_NHAC = "hue_heritage_nha_nhac"
TRIGGER_SOLO = "hue_heritage_solo_instrument"
_TRIGGER_PREFIXES = ("hue_heritage_vocal", "hue_heritage_nha_nhac", "hue_heritage_solo_instrument")

TASKS = {}
TASKS_LOCK = threading.Lock()
MAX_TASKS = 200

_GENERATION_SEMAPHORE = threading.Semaphore(max(1, settings.generation_concurrency))
_QUEUE_LOCK = threading.Lock()
_QUEUE_COND = threading.Condition(_QUEUE_LOCK)
_FIFO_QUEUE: collections.deque = collections.deque()
_ACTIVE_WORKERS = 0
_WORKERS_STARTED = 0

_WAITERS_LOCK = threading.Lock()
_TASK_WAITERS: dict = {}


def register_task_waiter(task_id: str, loop, event) -> None:
    with _WAITERS_LOCK:
        _TASK_WAITERS.setdefault(task_id, []).append((loop, event))


def unregister_task_waiter(task_id: str, event) -> None:
    with _WAITERS_LOCK:
        entries = _TASK_WAITERS.get(task_id)
        if not entries:
            return
        remaining = [(lp, ev) for lp, ev in entries if ev is not event]
        if remaining:
            _TASK_WAITERS[task_id] = remaining
        else:
            _TASK_WAITERS.pop(task_id, None)


def _notify_task_update(task_id: str) -> None:
    with _WAITERS_LOCK:
        entries = list(_TASK_WAITERS.get(task_id) or ())
    for loop, event in entries:
        try:
            loop.call_soon_threadsafe(event.set)
        except Exception:
            pass


def _update_queue_positions_locked() -> list[str]:
    changed = []
    with TASKS_LOCK:
        for idx, entry in enumerate(_FIFO_QUEUE):
            tid = entry[0]
            task = TASKS.get(tid)
            if task is not None and task.get("status") == "queued":
                new_pos = idx + 1
                if task.get("queue_position") != new_pos:
                    task["queue_position"] = new_pos
                    changed.append(tid)
    return changed


def _unlink_temp_if_safe(raw_path: str) -> None:
    cleaned = str(raw_path or "").strip()
    if not cleaned:
        return
    try:
        temp_root = manager.temp_dir().resolve()
        cand = Path(cleaned).resolve()
        if cand.is_relative_to(temp_root) and cand.is_file():
            cand.unlink(missing_ok=True)
    except Exception:
        pass


def _ensure_workers_locked() -> None:
    global _WORKERS_STARTED
    target = max(1, int(settings.generation_concurrency))
    while _WORKERS_STARTED < target:
        t = threading.Thread(target=_fifo_worker_loop, name=f"hhm-gen-{_WORKERS_STARTED + 1}", daemon=True)
        t.start()
        _WORKERS_STARTED += 1


def _fifo_worker_loop() -> None:
    global _ACTIVE_WORKERS
    while True:
        with _QUEUE_COND:
            while not _FIFO_QUEUE:
                _QUEUE_COND.wait()
        sem = _GENERATION_SEMAPHORE
        sem.acquire()
        entry = None
        changed = []
        with _QUEUE_COND:
            if _FIFO_QUEUE:
                entry = _FIFO_QUEUE.popleft()
                _ACTIVE_WORKERS += 1
                changed = _update_queue_positions_locked()
        if entry is None:
            sem.release()
            continue
        for ctid in changed:
            _notify_task_update(ctid)
        tid, db_task_id, prompt, duration, seed, lora, strength, extra, kind = entry
        try:
            _run_generation_core(tid, db_task_id, prompt, duration, seed, lora, strength, extra, kind)
        finally:
            with _QUEUE_COND:
                _ACTIVE_WORKERS = max(0, _ACTIVE_WORKERS - 1)
            sem.release()


def models_info():
    st = ace_step_engine.status()
    return {
        "base": st["engine"],
        "base_ready": st["weights_found"],
        "mode": st.get("mode", ""),
        "adapters": lora_adapter.list_adapters(),
    }


def create_task(kind, prompt, duration, lora, strength, seed, extra=None, user_id=None):
    extra = extra or {}
    reason = ""
    if lora and not lora_adapter.resolve(lora):
        status = "rejected"
        reason = "lora not found"
    elif not ace_step_engine.api_available():
        status = "blocked"
        reason = "engine offline (acestep-api not reachable)"
    else:
        status = "queued"
    params = {"prompt": prompt, "duration": duration, "lora": lora, "strength": strength, "seed": seed, **extra}
    db = SessionLocal()
    try:
        key = extra.get("request_id")
        if key and user_id:
            tid = str(uuid.uuid5(uuid.NAMESPACE_URL, f"hhm:music:{user_id}:{key}"))
            db.add(Task(id=tid, kind=kind, user_id=user_id, status=status,
                        params_json=json.dumps(params), error=reason,
                        finished_at=crud._utc_now() if reason else None))
            try:
                db.commit()
            except IntegrityError:
                db.rollback()
                prior = db.get(Task, tid)
                if not prior or prior.user_id != user_id or prior.kind != kind:
                    raise HTTPException(409, "Conflicting music request") from None
                original = json.loads(prior.params_json)
                original.pop("uploaded_src_path", None)
                params.pop("uploaded_src_path", None)
                if original != params:
                    raise HTTPException(409, "Conflicting music request") from None
                return {**get_task(tid), "replayed": True}
        else:
            saved = crud.create_task(db, kind, params, user_id=user_id)
            tid = saved.id
            if reason:
                crud.update_task(db, saved.id, status=status, error=reason, finished=True)
            else:
                crud.update_task(db, saved.id, status="queued")
    finally:
        db.close()
    task = {"id": tid, "kind": kind, "status": status, "created_at": time.time(), "user_id": user_id}
    if reason:
        task["reason"] = reason
    task["task_db_id"] = tid
    with TASKS_LOCK:
        if len(TASKS) >= MAX_TASKS:
            oldest = [
                k
                for k in sorted(TASKS, key=lambda k: TASKS[k]["created_at"])
                if TASKS[k].get("status") not in ("running", "queued", "pending")
            ]
            for k in oldest[: max(0, len(TASKS) - MAX_TASKS + 1)]:
                TASKS.pop(k, None)
        TASKS[tid] = task
        snapshot = dict(task)
    if status == "queued":
        enqueue((tid, tid, prompt, duration, seed, lora, strength, dict(extra), kind))
        with TASKS_LOCK:
            snapshot = dict(TASKS.get(tid, snapshot))
    _notify_task_update(tid)
    return snapshot


def enqueue(entry):
    with _QUEUE_COND:
        _ensure_workers_locked()
        _FIFO_QUEUE.append(entry)
        changed = _update_queue_positions_locked()
        _QUEUE_COND.notify()
    for tid in changed:
        _notify_task_update(tid)
    _notify_task_update(entry[0])


def _fold_extra(prompt: str, extra: dict) -> str:
    if not extra:
        return prompt
    bits = [prompt]
    for key in ("genre", "instruments", "tempo", "mood", "vocal"):
        val = extra.get(key)
        if val not in (None, ""):
            bits.append(f"{key}: {val}")
    return "; ".join(bits)


def _is_instrumental_request(extra: dict, lyrics_text: str) -> bool:
    vocal = str((extra or {}).get("vocal") or "").strip().lower()
    if vocal in ("không lời", "khong loi", "instrumental", "none"):
        return True
    cleaned = (lyrics_text or "").strip()
    return not cleaned or cleaned.lower() == "[instrumental]"


def _prepend_trigger_tag(prompt: str, extra: dict, instrumental: bool) -> str:
    style_mode = str((extra or {}).get("style_mode") or "hue").strip().lower()
    if style_mode == "neutral":
        return (prompt or "").strip()
    low = (prompt or "").lower()
    if any(tag in low for tag in _TRIGGER_PREFIXES):
        return prompt
    if not instrumental:
        tag = TRIGGER_VOCAL
    else:
        haystack = " ".join(
            str(x or "")
            for x in (
                prompt,
                (extra or {}).get("genre"),
                (extra or {}).get("instruments"),
                (extra or {}).get("style"),
            )
        ).lower()
        nha_nhac_markers = (
            "nhã nhạc",
            "nha nhac",
            "cung đình",
            "cung dinh",
            "hòa tấu",
            "hoa tau",
            "đại nhạc",
            "dai nhac",
            "tiểu nhạc",
            "tieu nhac",
            "ngũ tuyệt",
            "ngu tuyet",
        )
        if any(m in haystack for m in nha_nhac_markers):
            tag = TRIGGER_NHA_NHAC
        else:
            tag = TRIGGER_SOLO
    cleaned = (prompt or "").strip()
    return f"{tag}, {cleaned}" if cleaned else tag


def _resolve_cover_source(db, kind: str, extra: dict) -> tuple[str, str]:
    if kind not in ("cover", "sing_original", "sing_new_lyrics"):
        return "text2music", ""
    uploaded_raw = str((extra or {}).get("uploaded_src_path") or "").strip()
    if uploaded_raw:
        try:
            temp_root = manager.temp_dir().resolve()
            cand = Path(uploaded_raw).resolve()
            if cand.is_relative_to(temp_root) and cand.is_file():
                return "cover", str(cand)
        except Exception:
            pass
        if "uploaded_src_path" in (extra or {}):
            return "text2music", ""
    hid = str((extra or {}).get("heritage_id") or "").strip()
    if not hid:
        return "text2music", ""
    item = crud.get_item(db, hid)
    if item is None or not heritage_service.has_local_audio(item):
        return "text2music", ""
    return "cover", str((manager.original_dir() / item.filename).resolve())


def _trim_cover_source_if_needed(src_path: str, tid: str, target_duration: Optional[float] = None) -> tuple[str, Optional[Path]]:
    if not src_path:
        return "", None
    max_sec = float(getattr(settings, "acestep_cover_max_src_seconds", 78.0) or 78.0)
    if target_duration is not None:
        try:
            req_sec = float(target_duration)
            if req_sec > 0:
                cap = max(10.0, req_sec)
                max_sec = min(max_sec, cap) if max_sec > 0 else cap
        except (TypeError, ValueError):
            pass
    if max_sec <= 0:
        return src_path, None
    try:
        import soundfile as sf

        info = sf.info(src_path)
        if info.duration <= max_sec:
            return src_path, None
        max_frames = max(1, int(round(info.samplerate * max_sec)))
        data, sr = sf.read(src_path, frames=max_frames, always_2d=True, dtype="float32")
        trimmed = manager.temp_dir() / f"cover_trim_{tid}_{uuid.uuid4().hex[:8]}.wav"
        trimmed.parent.mkdir(parents=True, exist_ok=True)
        sf.write(str(trimmed), data, sr, subtype="PCM_16")
        return str(trimmed.resolve()), trimmed
    except Exception:
        try:
            import librosa
            import soundfile as sf

            dur = float(librosa.get_duration(path=src_path))
            if dur <= max_sec:
                return src_path, None
            y, sr = librosa.load(src_path, sr=None, mono=False, duration=max_sec)
            data = y.T if getattr(y, "ndim", 1) == 2 else y
            trimmed = manager.temp_dir() / f"cover_trim_{tid}_{uuid.uuid4().hex[:8]}.wav"
            trimmed.parent.mkdir(parents=True, exist_ok=True)
            sf.write(str(trimmed), data, sr, subtype="PCM_16")
            return str(trimmed.resolve()), trimmed
        except Exception:
            return src_path, None


def _should_invalidate_engine(exc: Exception) -> bool:
    import httpx

    if isinstance(exc, httpx.HTTPStatusError) and exc.response is not None and 400 <= exc.response.status_code < 500:
        return False
    return True


def _run_generation_core(tid, db_task_id, prompt, duration, seed, lora="", strength=0.8, extra=None, kind="generate"):
    def _cancelled():
        with TASKS_LOCK:
            task = TASKS.get(tid)
            if task is not None:
                return bool(task.get("cancel_requested"))
        db_check = SessionLocal()
        try:
            row = crud.get_task(db_check, db_task_id)
            return bool(row and row.status == "cancelled")
        finally:
            db_check.close()

    db = SessionLocal()
    batch = bool((extra or {}).get("batch"))

    def record(status, result=None, error=None, finished=False):
        if not batch:
            crud.update_task(db, db_task_id, status=status, result=result, error=error, finished=finished)
            return True
        values = {"status": status, "error": error or ""}
        if result:
            values["result_json"] = json.dumps(result)
        if finished:
            values["finished_at"] = crud._utc_now()
        expected = "queued" if status == "running" else "running"
        changed = db.query(Task).filter_by(id=db_task_id, status=expected).update(values)
        db.commit()
        return bool(changed)

    trimmed_path: Optional[Path] = None
    try:
        if _cancelled():
            raise ace_step_engine.GenerationCancelled("cancelled while queued")
        with TASKS_LOCK:
            task = TASKS.get(tid)
            if task is not None:
                task["status"] = "running"
                task.pop("queue_position", None)
        if not record("running"):
            return
        _notify_task_update(tid)
        extra_data = extra or {}
        lyrics_text = str(extra_data.get("lyrics") or "")
        is_inst = _is_instrumental_request(extra_data, lyrics_text)
        prompt_extra = {k: v for k, v in extra_data.items() if not (is_inst and k == "vocal")}
        folded = _fold_extra(prompt, prompt_extra)
        engine_prompt = _prepend_trigger_tag(folded, extra_data, is_inst)
        task_type, src_audio_path = _resolve_cover_source(db, kind, extra_data)
        if task_type == "cover" and src_audio_path:
            src_audio_path, trimmed_path = _trim_cover_source_if_needed(src_audio_path, tid, target_duration=duration)
        vocal_language = str(extra_data.get("vocal_language") or "vi").strip() or "vi"
        gen_kwargs = {
            "lora": lora,
            "strength": strength,
            "should_cancel": _cancelled,
            "lyrics": "" if is_inst else lyrics_text,
            "instrumental": is_inst,
            "vocal_language": vocal_language,
            "task_type": task_type,
            "src_audio_path": src_audio_path,
            "cover_noise_strength": ace_step_engine.DEFAULT_COVER_NOISE_STRENGTH,
            "audio_cover_strength": ace_step_engine.DEFAULT_AUDIO_COVER_STRENGTH,
        }
        if extra_data.get("bpm") not in (None, ""):
            gen_kwargs["bpm"] = extra_data.get("bpm")
        if extra_data.get("keyscale") not in (None, ""):
            gen_kwargs["keyscale"] = str(extra_data.get("keyscale"))
        if extra_data.get("timesignature") not in (None, ""):
            gen_kwargs["timesignature"] = str(extra_data.get("timesignature"))
        result = ace_step_engine.generate(engine_prompt, duration, seed, **gen_kwargs)
        if batch and _cancelled():
            raise ace_step_engine.GenerationCancelled("cancelled")
        audio_bytes = result["audio"]
        ext = "wav" if len(audio_bytes) >= 12 and audio_bytes[:4] == b"RIFF" and audio_bytes[8:12] == b"WAVE" else "mp3"
        dest = manager.generated_dir() / f"{tid}.{ext}"
        dest.write_bytes(audio_bytes)
        audio_url = f"/api/music/generated/{tid}.{ext}"
        with TASKS_LOCK:
            task = TASKS.get(tid)
            if task is not None:
                task["status"] = "done"
                task["audio_url"] = audio_url
                task["info"] = result.get("info", "")
        recorded = record(
            status="done",
            result={"audio_url": audio_url, "info": result.get("info", "")},
            finished=True,
        )
        if not recorded:
            dest.unlink(missing_ok=True)
        _notify_task_update(tid)
    except ace_step_engine.GenerationCancelled:
        with TASKS_LOCK:
            task = TASKS.get(tid)
            if task is not None:
                task["status"] = "cancelled"
                task["reason"] = "cancelled by user"
                task.pop("cancel_requested", None)
                task.pop("queue_position", None)
        record("cancelled", error="cancelled by user", finished=True)
        _notify_task_update(tid)
    except Exception as e:
        from ..services.task_error import safe_task_error

        if _should_invalidate_engine(e):
            ace_step_engine.invalidate_availability()
        safe_err = safe_task_error(e)
        with TASKS_LOCK:
            task = TASKS.get(tid)
            if task is not None:
                task["status"] = "error"
                task["reason"] = safe_err
                task.pop("queue_position", None)

        db.rollback()
        record("error", error=safe_err, finished=True)
        _notify_task_update(tid)
    finally:
        if trimmed_path is not None:
            _unlink_temp_if_safe(str(trimmed_path))
        if not batch or db.query(Task.id).filter(Task.id == tid, Task.status.in_(("done", "cancelled"))).first():
            _unlink_temp_if_safe(str((extra or {}).get("uploaded_src_path") or ""))
        db.close()


def _run_generation(tid, db_task_id, prompt, duration, seed, lora="", strength=0.8, extra=None, kind="generate"):
    _run_generation_core(tid, db_task_id, prompt, duration, seed, lora=lora, strength=strength, extra=extra, kind=kind)


def cancel_task(task_id):
    removed_entry = None
    changed_positions = []
    with _QUEUE_COND:
        for entry in list(_FIFO_QUEUE):
            if entry[0] == task_id:
                _FIFO_QUEUE.remove(entry)
                removed_entry = entry
                break
        if removed_entry is not None:
            changed_positions = _update_queue_positions_locked()
    if removed_entry is not None:
        _, db_task_id, _, _, _, _, _, extra, _ = removed_entry
        _unlink_temp_if_safe(str((extra or {}).get("uploaded_src_path") or ""))
        with TASKS_LOCK:
            task = TASKS.get(task_id)
            if task is not None:
                task["status"] = "cancelled"
                task["reason"] = "cancelled by user"
                task.pop("cancel_requested", None)
                task.pop("queue_position", None)
                snap = dict(task)
            else:
                snap = None
        db = SessionLocal()
        try:
            crud.update_task(db, db_task_id, status="cancelled", error="cancelled by user", finished=True)
            if snap is None:
                row = crud.get_task(db, db_task_id)
                if row:
                    snap = crud.task_to_dict(row)
        finally:
            db.close()
        for ctid in changed_positions:
            _notify_task_update(ctid)
        _notify_task_update(task_id)
        return snap
    with TASKS_LOCK:
        task = TASKS.get(task_id)
        if task is not None:
            if task.get("status") in ("running", "pending", "queued"):
                task["cancel_requested"] = True
            snap = dict(task)
        else:
            snap = None
    if snap is not None:
        _notify_task_update(task_id)
        return snap
    db = SessionLocal()
    try:
        row = crud.get_task(db, task_id)
        if not row:
            return None
        if row.status in ("colab_wait", "colab_sent", "colab_ready", "colab_gpu", "colab_mac"):
            changed = db.query(Task).filter(Task.id == task_id, Task.status.in_(("colab_wait", "colab_sent", "colab_ready", "colab_gpu", "colab_mac", "running", "queued"))).update(
                dict(status="cancelled", error="cancelled by user", finished_at=crud._utc_now()))
            db.commit()
            if changed:
                _unlink_temp_if_safe(str(manager.colab_source(task_id)))
                _notify_task_update(task_id)
            db.refresh(row)
            return crud.task_to_dict(row)
        if row.status in ("running", "pending", "queued"):
            db.query(Task).filter(Task.id == task_id, Task.status.in_(("running", "pending", "queued"))).update(
                dict(status="cancelled", error="cancelled by user", finished_at=crud._utc_now()))
            db.commit()
            _notify_task_update(task_id)
            row = crud.get_task(db, task_id)
        payload = crud.task_to_dict(row)
        if payload.get("error") and not payload.get("reason"):
            payload["reason"] = payload["error"]
        return payload
    finally:
        db.close()


def _signed_audio_url(audio_url, user_id=None):
    if not audio_url:
        return audio_url
    if not settings.auth_required:
        return audio_url
    path = audio_url.split("?")[0]
    scope = f"gen:{user_id}" if user_id else ""
    return sign_path(path, scope=scope)["url"]


def get_task(task_id):
    with TASKS_LOCK:
        cached = TASKS.get(task_id)
        if cached:
            payload = dict(cached)
            if payload.get("audio_url"):
                payload["audio_url"] = _signed_audio_url(payload["audio_url"], user_id=payload.get("user_id"))
            return payload
    db = SessionLocal()
    try:
        task = crud.get_task(db, task_id)
        if not task:
            return None
        payload = crud.task_to_dict(task)
        if payload.get("error") and not payload.get("reason"):
            payload["reason"] = payload["error"]
        if task.kind:
            result = payload.get("result") or {}
            audio_url = result.get("audio_url")
            if audio_url:
                payload["audio_url"] = _signed_audio_url(audio_url, user_id=task.user_id)
            if result.get("info"):
                payload["info"] = result.get("info")
        return payload
    finally:
        db.close()
