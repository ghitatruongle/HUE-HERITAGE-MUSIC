import json
import logging
import time
from datetime import datetime, timezone
from zoneinfo import ZoneInfo

from sqlalchemy import literal_column, update

from ..ai import ace_step_engine, lora_adapter
from ..config import settings
from ..database import crud
from ..database.models import MusicDispatch, MusicSession, SystemSetting, Task
from ..database.session import SessionLocal
from ..storage import manager
from . import generator_service

ZONE = ZoneInfo("Asia/Ho_Chi_Minh")
AUTOMATIC = "colab_schedule"
CURSOR = "colab_last_slot"
PENDING = ("colab_wait", "colab_sent", "colab_ready", "colab_gpu", "colab_mac")
LEASE = 120


def automatic(db):
    return settings.auth_required and crud.get_system_setting(db, AUTOMATIC) == "1"


def clock(epoch):
    return datetime.fromtimestamp(epoch, ZONE).strftime("%H:%M")


def schedule(now):
    return dict(next_check=clock(now // 300 * 300 + 300), deadline=clock(now // 900 * 900 + 900))


def lock(db):
    db.execute(update(SystemSetting).where(SystemSetting.key == CURSOR).values(
        value=SystemSetting.value, updated_at=SystemSetting.updated_at))


def latest(db):
    return db.query(MusicSession).order_by(literal_column("rowid").desc()).first()


def state(session, now):
    if not session or session.closed:
        return "closed"
    if now >= session.expires:
        return "expired"
    if now >= session.heartbeat + LEASE:
        return "offline"
    return session.state


def invalid_reason(row, local=False):
    if not row.user_id or row.user_id.startswith("deleted:"):
        return "Invalid task owner"
    try:
        params = json.loads(row.params_json)
    except ValueError:
        return "Invalid task parameters"
    if not isinstance(params, dict) or not all(key in params for key in (
            "prompt", "duration", "lyrics", "seed", "lora", "strength")):
        return "Invalid task parameters"
    allowed = params.get("colab_consent") is True or local and params.get("mac_only") is True
    if not allowed or row.kind not in ("generate", "cover"):
        return "Missing consent or invalid task kind"
    if row.kind == "cover" and not manager.colab_source(row.id).is_file():
        return "Missing source WAV file — please re-upload and resubmit"
    return None


def valid(row, local=False):
    return invalid_reason(row, local=local) is None


def fail_invalid_waiting(db):
    rows = db.query(Task).filter(Task.status.in_(("colab_wait", "colab_ready", "colab_mac"))).all()
    failed = []
    for row in rows:
        reason = invalid_reason(row, local=(row.status == "colab_mac"))
        if reason is None:
            continue
        row.status = "error"
        row.error = reason
        row.finished_at = crud._utc_now()
        item = db.get(MusicDispatch, row.id)
        if item is not None:
            db.delete(item)
        failed.append(row.id)
    if failed:
        db.flush()
    return failed


def close_slots(db, now):
    failed = fail_invalid_waiting(db)
    last = db.get(SystemSetting, CURSOR)
    current = now // 300 * 300
    if last and int(last.value) >= current:
        return failed
    quarter = current // 900 * 900
    slots = [current]
    if quarter < current and (not last or int(last.value) < quarter):
        slots.insert(0, quarter)
    changed = list(failed)
    for slot in slots:
        cutoff = datetime.fromtimestamp(slot, timezone.utc).replace(tzinfo=None)
        rows = db.query(Task).filter(Task.status == "colab_wait", Task.created_at <= cutoff).order_by(
            Task.created_at, literal_column("rowid"))
        eligible = [row for row in rows if valid(row)]
        if slot % 900 and len(eligible) <= 5:
            continue
        for position, row in enumerate(eligible):
            row.status = "colab_ready"
            db.add(MusicDispatch(task_id=row.id, slot=slot, packet=position // 5, position=position))
            changed.append(row.id)
        db.flush()
    db.merge(SystemSetting(key=CURSOR, value=str(current)))
    return changed


def ordered(db):
    return db.query(Task, MusicDispatch).join(MusicDispatch).order_by(
        MusicDispatch.slot, MusicDispatch.position)


def mac_entry(row):
    params = json.loads(row.params_json)
    extra = {"lyrics": params["lyrics"], "batch": True}
    if row.kind == "cover":
        extra["uploaded_src_path"] = str(manager.colab_source(row.id))
    return (row.id, row.id, params["prompt"], params["duration"], params["seed"],
            params["lora"], params["strength"], extra, row.kind)


def send_mac():
    with SessionLocal() as db:
        if not db.query(Task.id).filter_by(status="colab_mac").first():
            return
        if not lora_adapter.resolve(lora_adapter.GHM_V1_PREVIEW_NAME) or not ace_step_engine.api_available():
            return
        lock(db)
        if not automatic(db):
            return
        waiting = ordered(db).filter(Task.status == "colab_mac").first()
        if not waiting or ordered(db).filter(Task.status.in_(("queued", "running"))).first():
            return
        row, item = waiting
        reason = invalid_reason(row, local=True)
        if reason is not None:
            row.status = "error"
            row.error = reason
            row.finished_at = crud._utc_now()
            db.commit()
            generator_service._notify_task_update(row.id)
            return
        entry = mac_entry(row)
        row.status = "queued"
        item.mac_attempts += 1
        db.commit()
        try:
            generator_service.enqueue(entry)
        except Exception:
            db.query(Task).filter_by(id=entry[0], status="queued").update({"status": "colab_mac"})
            db.commit()
            raise


def tick(now):
    with SessionLocal() as db:
        if not automatic(db):
            return
        last = crud.get_system_setting(db, CURSOR, "0")
        has_invalid_or_active = db.query(Task.id).filter(
            Task.status.in_(("colab_wait", "colab_ready", "colab_gpu", "colab_mac"))).first()
        if int(last) >= now // 300 * 300 and not has_invalid_or_active:
            return
        lock(db)
        if not automatic(db):
            return
        changed = close_slots(db, now)
        session = latest(db)
        available = state(session, now) in ("loading", "ready", "busy")
        for row, item in ordered(db).filter(Task.status.in_(("colab_gpu", "colab_ready"))):
            if available and (item.session_id == session.id or not item.session_id and session.remaining):
                continue
            item.attempt = ""
            row.status = "colab_mac"
            changed.append(row.id)
        db.commit()
    for tid in changed:
        generator_service._notify_task_update(tid)
    send_mac()


def run(stop):
    while not stop.is_set():
        try:
            tick(int(time.time()))
        except Exception as error:
            logging.getLogger(__name__).error("Music scheduler: %s", type(error).__name__)
        stop.wait(5 - time.time() % 5)
