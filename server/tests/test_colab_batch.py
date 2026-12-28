import io
import os
import json
import wave
import zipfile

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.api import colab, music_gen
from app.database.session import SessionLocal, init_db
from app.services import maintenance


@pytest.fixture
def client(monkeypatch):
    init_db()
    monkeypatch.setattr(colab.settings, "auth_required", True)
    app = FastAPI()
    app.include_router(colab.router)
    app.include_router(music_gen.router)
    app.dependency_overrides[colab.require_user] = lambda: "batch-owner"
    with TestClient(app) as client:
        assert client.post("/music/colab/mode?enabled=true").status_code == 401
        app.dependency_overrides[colab.require_admin_fresh] = lambda: "operator"
        assert client.post("/music/colab/mode?enabled=true").is_success
        yield client
        client.post("/music/colab/mode?enabled=false")


def audio(level=100):
    stream = io.BytesIO()
    with wave.open(stream, "wb") as wav:
        wav.setparams((2, 2, 44100, 0, "NONE", "NONE"))
        wav.writeframes(level.to_bytes(2, "little") * 882000)
    return stream.getvalue()


def test_batch_roundtrip(client):
    body = dict(prompt="Moon lute", duration=10)
    assert client.post("/music/colab", data=body).status_code == 422
    body["consent"] = True
    job = client.post("/music/colab", data=body, files={"file": ("private.wav", audio())}).json()
    tid = job["id"]
    result = {"file": (tid + ".wav", audio())}
    assert client.post("/music/colab/result", files=result).status_code == 409
    source = colab.manager.colab_source(tid)
    os.utime(source, (1, 1))
    with SessionLocal() as db:
        maintenance.run_storage_cleanup(db)
        assert source.exists()
        colab.crud.fail_stale_running_tasks(db, include_pending=True)
    package = client.post("/music/colab/export", json=[tid])
    with zipfile.ZipFile(io.BytesIO(package.content)) as bundle:
        assert sorted(bundle.namelist()) == sorted(["jobs.json", tid + ".wav"])
        manifest = json.loads(bundle.read("jobs.json"))
        assert manifest[0]["lyrics"] == "[Instrumental]"
        assert set(manifest[0]) == {"task", "prompt", "lyrics", "seed", "duration", "id"}
    for bad in (b"bad", audio(0), audio(32767), audio()[:-6]):
        assert client.post("/music/colab/result", files={"file": (tid + ".wav", bad)}).status_code == 422
    for _ in range(2):
        assert client.post("/music/colab/result", files=result).json()["status"] == "done"
    assert client.post("/music/colab/result", files={"file": (tid + ".wav", audio(5))}).status_code == 409
    assert not source.exists()
    assert client.get("/music/colab").json()["recent"][0]["audio_url"]
    assert client.get("/music/task/" + tid).json()["audio_url"]
    assert client.post("/music/colab/export", json=[tid]).status_code == 409


def test_cancel_and_fallback(client, monkeypatch):
    body = dict(prompt="Hue", duration=10, consent=True)
    tid = client.post("/music/colab", data=body).json()["id"]
    client.post("/music/colab/export", json=[tid])
    assert client.post(f"/music/task/{tid}/cancel").json()["status"] == "cancelled"
    assert client.post("/music/colab/result", files={"file": (tid + ".wav", audio())}).status_code == 409
    tid = client.post("/music/colab", data=body).json()["id"]
    monkeypatch.setattr(colab.lora_adapter, "resolve", lambda name: "preview")
    monkeypatch.setattr(colab.ace_step_engine, "api_available", lambda: False)
    assert client.post(f"/music/colab/{tid}/mac").status_code == 503
    queued = []
    monkeypatch.setattr(colab.ace_step_engine, "api_available", lambda: True)
    monkeypatch.setattr(colab.generator_service, "enqueue", queued.append)
    assert client.post(f"/music/colab/{tid}/mac").is_success
    assert client.post(f"/music/colab/{tid}/mac").status_code == 409
    assert len(queued) == 1
    assert client.post("/music/colab/export", json=[tid]).status_code == 409
    client.post(f"/music/task/{tid}/cancel")


@pytest.fixture
def scheduled(client, monkeypatch):
    from app.services import music_dispatch

    monkeypatch.setattr(colab.ace_step_engine, "api_available", lambda: False)
    root = "/music/colab"
    assert client.post(root + "/schedule?enabled=true").is_success
    yield client, music_dispatch
    client.post(root + "/schedule?enabled=false")
    with SessionLocal() as db:
        db.query(colab.MusicDispatch).delete()
        db.query(colab.MusicSession).delete()
        db.query(colab.SystemSetting).filter_by(key=music_dispatch.CURSOR).delete()
        db.query(colab.Task).filter(colab.Task.user_id.like("schedule-%")).delete()
        db.commit()


def add_jobs(count, epoch):
    from datetime import datetime, timezone
    import uuid

    ids = [str(uuid.uuid4()) for _ in range(count)]
    with SessionLocal() as db:
        for index, tid in enumerate(ids):
            params = dict(prompt="Hue", duration=10, seed=index, lyrics="[Instrumental]",
                          colab_consent=True, lora="preview", strength=1)
            db.add(colab.Task(id=tid, user_id=f"schedule-{index // 5}", kind="generate", status="colab_wait",
                              params_json=json.dumps(params), created_at=datetime.fromtimestamp(epoch, timezone.utc)))
        db.commit()
    return ids


def test_slots(scheduled):
    _, dispatch = scheduled
    base = 1800000000
    for minute in range(0, 60, 5):
        for count in range(13):
            now = base + minute * 60
            ids = add_jobs(count, now - 1)
            with SessionLocal() as db:
                expected = ids if minute % 15 == 0 or count > 5 else []
                assert dispatch.close_slots(db, now) == expected
                db.commit()
                assert dispatch.close_slots(db, now) == []
                assert [item.packet for _, item in dispatch.ordered(db)] == [i // 5 for i in range(len(expected))]
                db.query(colab.MusicDispatch).delete()
                db.query(colab.Task).filter(colab.Task.id.in_(ids)).delete()
                db.query(colab.SystemSetting).filter_by(key=dispatch.CURSOR).delete()
                db.commit()


def test_supervised(scheduled):
    import hashlib
    import time

    client, dispatch = scheduled
    root = "/music/colab"
    now = int(time.time()) // 900 * 900
    ids = add_jobs(7, now - 1)
    key = client.post(root + "/session?rate=2.73").json()["key"]
    headers = {"Authorization": "Bearer " + key}

    def call(path, **args):
        return client.post(root + "/worker/" + path, headers=headers, **args)

    assert client.post(root + "/worker/claim").status_code == 401
    assert call("pulse").is_success
    dispatch.tick(int(time.time()))
    first = call("claim").json()["jobs"]
    assert len(first) == 5 and first == call("claim").json()["jobs"]
    client.app.dependency_overrides[colab.require_user] = lambda: "schedule-0"
    assert client.get("/music/task/" + ids[6]).status_code == 404
    assert client.post("/music/task/" + ids[1] + "/cancel").is_success
    wav = audio()
    for job in first:
        params = dict(task_id=job["id"], attempt=job["attempt"])
        response = call("input", params=params)
        if job["id"] == ids[1]:
            assert response.status_code == 409
            continue
        assert response.is_success
        data = dict(digest=hashlib.sha256(wav).hexdigest())
        for _ in range(2):
            assert call("result", params=params, data=data, files={"file": ("job.wav", wav)}).is_success
    second = call("claim").json()["jobs"]
    assert [item["id"] for item in second] == ids[5:]
    assert client.get(root + "/admin").json()["session"]["completed"] == 4
    assert call("close").is_success
    assert call("pulse").status_code == 401
    with SessionLocal() as db:
        assert db.get(colab.Task, ids[5]).status == "colab_mac"
        assert db.get(colab.Task, ids[1]).status == "cancelled"


def test_missed_slot_and_expiry(scheduled, monkeypatch):
    import time
    from concurrent.futures import ThreadPoolExecutor

    client, dispatch = scheduled
    now = int(time.time())
    quarter = now // 900 * 900
    old = add_jobs(2, quarter - 1)
    later = add_jobs(3, quarter + 1)
    key = client.post("/music/colab/session?rate=2").json()["key"]
    with ThreadPoolExecutor(2) as pool:
        list(pool.map(dispatch.tick, [now, now]))
    response = client.post("/music/colab/worker/claim", headers={"Authorization": "Bearer " + key})
    assert [j["id"] for j in response.json()["jobs"]] == old
    with SessionLocal() as db:
        dispatch.latest(db).heartbeat = now - 121
        db.commit()
    entries = []
    monkeypatch.setattr(colab.lora_adapter, "resolve", lambda name: "preview")
    monkeypatch.setattr(colab.ace_step_engine, "api_available", lambda: True)
    monkeypatch.setattr(colab.generator_service, "enqueue", entries.append)
    dispatch.tick(now)
    dispatch.tick(now)
    assert [entry[0] for entry in entries] == old[:1]
    with SessionLocal() as db:
        assert db.get(colab.Task, later[0]).status == "colab_wait"
        colab.crud.fail_stale_running_tasks(db, include_pending=True)
    dispatch.tick(now)
    assert len(entries) == 2
    monkeypatch.setattr(colab.ace_step_engine, "generate", lambda *args, **kwargs: {"audio": audio()})
    colab.generator_service._run_generation_core(*entries[-1])
    with SessionLocal() as db:
        assert db.get(colab.Task, old[0]).status == "done"


@pytest.mark.parametrize("count,fail", [(0, False), (7, False), (1, True)])
def test_notebook_disconnect(scheduled, monkeypatch, count, fail, tmp_path):
    import ast
    import sys
    import time
    import tempfile
    import getpass
    from pathlib import Path
    from types import SimpleNamespace

    client, dispatch = scheduled
    root = "/music/colab"
    now = int(time.time())
    ids = add_jobs(count, now // 900 * 900 - 1)
    key = client.post(root + "/session?rate=2.73").json()["key"]
    dispatch.tick(now)
    released = []
    calls = []
    installed = []
    book = json.loads((Path(__file__).parents[2] / "training/HHM_Colab_Inference.ipynb").read_text())
    definitions = "".join(book["cells"][1]["source"])
    scope = {}
    exec(definitions, scope)
    ast.parse(scope["benchmark"])

    def post(url, **kwargs):
        path = url.split("/api")[1]
        calls.append(path.rsplit("/", 1)[-1])
        kwargs.pop("timeout")
        kwargs.pop("allow_redirects")
        return client.post(path, **kwargs)

    def install():
        installed.append(True)
        if fail:
            raise RuntimeError("simulated setup failure")

    class Engine:
        def __init__(self, folder, supervised):
            self.folder = folder
            self.stdin = self
            self.stdout = iter(["HHM_READY"])

        def write(self, line):
            tid = json.loads(line)["id"]
            (self.folder / (tid + ".wav")).write_bytes(audio())
            self.stdout = iter(["HHM_DONE " + tid])

        def flush(self):
            pass

        def poll(self):
            return 0

    temp = tempfile.TemporaryDirectory
    monkeypatch.setattr(tempfile, "TemporaryDirectory", lambda dir: temp(dir=tmp_path))
    monkeypatch.setattr("builtins.input", lambda prompt: "https://example.invalid")
    monkeypatch.setattr(getpass, "getpass", lambda prompt: key)
    monkeypatch.setitem(sys.modules, "requests", SimpleNamespace(post=post))
    runtime = SimpleNamespace(unassign=lambda: released.append(True))
    monkeypatch.setitem(sys.modules, "google.colab", SimpleNamespace(runtime=runtime))
    scope.update(install=install, start_engine=Engine)
    code = "".join(book["cells"][2]["source"])
    if fail:
        with pytest.raises(RuntimeError, match="simulated"):
            exec(code, scope)
    else:
        exec(code, scope)
    assert calls[-1] == "close"
    assert len(installed) == int(count > 0)
    assert released == [True]
    assert calls.count("result") == (0 if fail else count)
    with SessionLocal() as db:
        assert all(db.get(colab.Task, tid).status == ("colab_mac" if fail else "done") for tid in ids)


def test_mac_only(scheduled):
    client, dispatch = scheduled
    client.app.dependency_overrides[colab.require_user] = lambda: "schedule-mac"
    root = "/music/colab"
    tid = client.post(root, data=dict(prompt="Hue", duration=10, mac_only=True)).json()["id"]
    assert client.post(root + "/export", json=[tid]).status_code == 403
    key = client.post(root + "/session?rate=2").json()["key"]
    response = client.post(root + "/worker/claim", headers={"Authorization": "Bearer " + key})
    assert response.json()["jobs"] == []


def test_music_retry_and_cold_start(client, monkeypatch):
    import uuid
    from unittest.mock import Mock
    from types import SimpleNamespace

    engine = colab.ace_step_engine
    calls = []
    monkeypatch.setattr(engine, "api_available", lambda: True)
    monkeypatch.setattr(colab.generator_service, "enqueue", calls.append)
    headers = {"Idempotency-Key": str(uuid.uuid4())}
    data = dict(prompt="Moon lute", duration=15)
    first = client.post("/music/generate", headers=headers, json=data)
    assert first.is_success
    retry = client.post("/music/generate", headers=headers, json=data)
    assert first.json()["id"] == retry.json()["id"]
    assert len(calls) == 1
    assert client.post("/music/generate", headers=headers, json=dict(data, duration=30)).status_code == 409
    client.post("/music/task/" + first.json()["id"] + "/cancel")
    ready = False
    def health(*args, **kwargs):
        return SimpleNamespace(raise_for_status=lambda: None, json=lambda: {"data": {"models_initialized": ready}})
    def initialize(*args, **kwargs):
        nonlocal ready
        ready = True
        return health()
    post = Mock(side_effect=initialize)
    monkeypatch.setattr(engine, "_http_get", health)
    monkeypatch.setattr(engine, "_http_post", post)
    engine._ensure_initialized()
    engine._ensure_initialized()
    assert post.call_count == 1
    assert post.call_args.kwargs["json"]["init_llm"] is False


def test_batch_retry_after_lost_response(client):
    import uuid

    headers = {"Idempotency-Key": str(uuid.uuid4())}
    data = dict(prompt="Moon lute", duration=15, consent=True)
    first = client.post("/music/colab", headers=headers, data=data)
    assert first.is_success
    retry = client.post("/music/colab", headers=headers, data=data)
    assert first.json()["id"] == retry.json()["id"]
    assert client.post("/music/colab", headers=headers, data=dict(data, duration=30)).status_code == 409
    client.post("/music/task/" + first.json()["id"] + "/cancel")
