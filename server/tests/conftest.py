import atexit
import os
import shutil
import sys
import tempfile
from pathlib import Path

import pytest

TESTS_DIR = Path(__file__).resolve().parent
ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

_tmp = Path(tempfile.mkdtemp(prefix="hue_heritage_test_"))
_fd, _db_path = tempfile.mkstemp(suffix=".db", dir=_tmp)
os.close(_fd)
os.environ["DATABASE_URL"] = "sqlite:///" + Path(_db_path).as_posix()
os.environ["STORAGE_DIR"] = str(_tmp / "storage")
os.environ["MODELS_DIR"] = str(_tmp / "models")
os.environ["HUE_SECURITY_LOG"] = str(_tmp / "security.log")
os.environ.setdefault("AUTH_REQUIRED", "false")
os.environ.setdefault("SECRET_KEY", "hue-test-secret-key-" + "0" * 48)
os.environ["AUTH_FLOOD_IP_LIMIT"] = "5000"
os.environ["REGISTER_IP_RATE_LIMIT"] = "5000"
os.environ["REGISTER_FAILURE_IP_LIMIT"] = "5000"
os.environ["HEAVY_RATE_LIMIT"] = "5000"
os.environ.setdefault("EMAIL_VERIFY_STRICT", "false")
os.environ.setdefault("EMAIL_VERIFY_DNS", "false")
os.environ.setdefault("FEATURE_FLAGS_CACHE_TTL", "0")


@pytest.fixture(autouse=True)
def _isolated_settings(monkeypatch):
    from app import rate_limit
    from app.config import settings
    from app.services import feature_flags

    monkeypatch.setattr(settings, "invite_codes", "TESTINVITE", raising=False)
    rate_limit.reset()
    feature_flags.invalidate_cache()
    yield


@atexit.register
def _cleanup():
    shutil.rmtree(_tmp, ignore_errors=True)
