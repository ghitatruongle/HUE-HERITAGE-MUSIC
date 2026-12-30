import getpass
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from app.api import auth as auth_api
from app.config import settings
from app.database import crud
from app.database.session import SessionLocal, init_db


def main() -> int:
    password = os.environ.get("HHM_ADMIN_PASSWORD", "")
    if not password:
        password = getpass.getpass(f"Password for {settings.admin_truong_username}: ")
        confirm = getpass.getpass("Confirm password: ")
        if password != confirm:
            print("Password confirmation mismatch", file=sys.stderr)
            return 1
    if not auth_api._admin_password_ok(password):
        print("Admin password must be at least 12 characters with letters and digits", file=sys.stderr)
        return 1
    email = os.environ.get("HHM_ADMIN_EMAIL", "").strip().lower()
    init_db()
    db = SessionLocal()
    try:
        user = crud.bootstrap_admin_truong(db, auth_api.hash_password(password), email=email, role="admin")
        print(f"Configured admin account: {user.username}")
    finally:
        db.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
