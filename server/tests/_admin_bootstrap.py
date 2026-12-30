from typing import Optional

from app.api import auth as auth_api
from app.config import settings
from app.database import crud
from app.database.session import SessionLocal


def bootstrap_test_admin(
    password: str = "secret123",
    email: Optional[str] = None,
    role: str = "admin",
) -> dict:
    username = settings.admin_truong_username
    safe_email = (email or f"{username}@gmail.com").strip().lower()
    db = SessionLocal()
    try:
        user = crud.bootstrap_admin_truong(
            db,
            auth_api.hash_password(password),
            email=safe_email,
            role=role,
        )
        return {
            "id": user.id,
            "username": user.username,
            "email": user.email,
            "role": auth_api._role_of(user),
            "is_beta": bool(getattr(user, "is_beta", 0)),
            "must_change_password": bool(getattr(user, "must_change_password", 0)),
            "token": auth_api.make_token_for(user),
        }
    finally:
        db.close()
