import threading
import unicodedata

from sqlalchemy import create_engine, event, inspect, text
from sqlalchemy.orm import DeclarativeBase, sessionmaker
from ..config import settings


class Base(DeclarativeBase):
    pass


engine = create_engine(
    settings.database_url,
    connect_args={"check_same_thread": False, "timeout": 30},
    pool_size=settings.db_pool_size,
    max_overflow=settings.db_max_overflow,
    pool_timeout=60,
)


def _vi_fold(value):
    if value is None:
        return ""
    s = str(value).replace("đ", "d").replace("Đ", "d").lower()
    return "".join(ch for ch in unicodedata.normalize("NFD", s) if unicodedata.category(ch) != "Mn")


@event.listens_for(engine, "connect")
def _set_sqlite_pragmas(dbapi_connection, connection_record):
    if not settings.database_url.startswith("sqlite"):
        return
    try:
        dbapi_connection.create_function("vi_fold", 1, _vi_fold)
    except Exception:
        pass
    cursor = dbapi_connection.cursor()
    cursor.execute("PRAGMA journal_mode=WAL")
    cursor.execute("PRAGMA synchronous=NORMAL")
    cursor.execute("PRAGMA busy_timeout=30000")
    cursor.execute("PRAGMA foreign_keys=ON")
    cursor.execute("PRAGMA temp_store=MEMORY")
    cursor.execute("PRAGMA cache_size=-32000")
    cursor.execute("PRAGMA mmap_size=134217728")
    cursor.close()


SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False)

write_slot = threading.BoundedSemaphore(max(1, int(settings.db_write_slots)))


def acquire_write_slot():
    write_slot.acquire()
    try:
        yield
    finally:
        write_slot.release()

MIGRATION_COLUMNS = {
    "practice_sessions": {
        "user_midi": "VARCHAR(128) DEFAULT '' NOT NULL",
    },
    "users": {
        "password_hash": "VARCHAR(256) DEFAULT '' NOT NULL",
        "email": "VARCHAR(256) DEFAULT '' NOT NULL",
        "role": "VARCHAR(16) DEFAULT 'user' NOT NULL",
        "active": "INTEGER DEFAULT 1 NOT NULL",
        "token_epoch": "INTEGER DEFAULT 0 NOT NULL",
        "must_change_password": "INTEGER DEFAULT 0 NOT NULL",
        "avatar": "VARCHAR(256) DEFAULT '' NOT NULL",
        "is_beta": "INTEGER DEFAULT 0 NOT NULL",
        "beta_source": "VARCHAR(32) DEFAULT '' NOT NULL",
        "beta_invite_id": "VARCHAR(64)",
        "beta_updated_at": "DATETIME",
        "beta_updated_by": "VARCHAR(64)",
    },
    "heritage_items": {
        "genre": "VARCHAR(128) DEFAULT '' NOT NULL",
        "composer": "VARCHAR(256) DEFAULT '' NOT NULL",
        "performers": "VARCHAR(512) DEFAULT '' NOT NULL",
        "artisans": "VARCHAR(512) DEFAULT '' NOT NULL",
        "collector": "VARCHAR(256) DEFAULT '' NOT NULL",
        "recorded_time": "VARCHAR(128) DEFAULT '' NOT NULL",
        "location": "VARCHAR(256) DEFAULT '' NOT NULL",
        "lyrics": "TEXT DEFAULT '' NOT NULL",
        "instruments": "VARCHAR(512) DEFAULT '' NOT NULL",
        "bpm": "FLOAT",
        "tonal": "VARCHAR(128) DEFAULT '' NOT NULL",
        "description": "TEXT DEFAULT '' NOT NULL",
        "notes": "TEXT DEFAULT '' NOT NULL",
        "mode_system": "VARCHAR(128) DEFAULT '' NOT NULL",
        "verse_structure": "VARCHAR(128) DEFAULT '' NOT NULL",
        "rhyme_guide": "TEXT DEFAULT '' NOT NULL",
        "lyrics_with_ornaments": "TEXT DEFAULT '' NOT NULL",
        "is_instrumental": "BOOLEAN DEFAULT 0 NOT NULL",
        "audio_backing_path": "VARCHAR(512) DEFAULT '' NOT NULL",
        "featured_in_creation": "BOOLEAN DEFAULT 1 NOT NULL",
        "youtube_url": "VARCHAR(512) DEFAULT '' NOT NULL",
        "owner_user_id": "VARCHAR(64)",
        "visibility": "VARCHAR(16) DEFAULT 'public' NOT NULL",
    },
    "tasks": {
        "user_id": "VARCHAR(64)",
        "saved": "INTEGER DEFAULT 0 NOT NULL",
        "saved_title": "VARCHAR(256) DEFAULT '' NOT NULL",
    },
    "invite_codes": {
        "max_uses": "INTEGER DEFAULT 1 NOT NULL",
        "used_count": "INTEGER DEFAULT 0 NOT NULL",
        "expires_at": "DATETIME",
        "revoked_at": "DATETIME",
        "revoked_by": "VARCHAR(64)",
    },
    "about_entries": {
        "sort_order": "INTEGER DEFAULT 0 NOT NULL",
        "tag_vi": "VARCHAR(128) DEFAULT '' NOT NULL",
        "tag_en": "VARCHAR(128) DEFAULT '' NOT NULL",
        "title_en": "VARCHAR(256) DEFAULT '' NOT NULL",
        "subtitle_vi": "VARCHAR(512) DEFAULT '' NOT NULL",
        "subtitle_en": "VARCHAR(512) DEFAULT '' NOT NULL",
        "summary_vi": "TEXT DEFAULT '' NOT NULL",
        "summary_en": "TEXT DEFAULT '' NOT NULL",
        "highlights_json_vi": "TEXT DEFAULT '[]' NOT NULL",
        "highlights_json_en": "TEXT DEFAULT '[]' NOT NULL",
        "match_terms_json": "TEXT DEFAULT '[]' NOT NULL",
        "motif": "VARCHAR(32) DEFAULT 'lotus' NOT NULL",
        "accent_index": "INTEGER DEFAULT 0 NOT NULL",
        "source_url": "VARCHAR(512) DEFAULT '' NOT NULL",
        "source_label_vi": "VARCHAR(256) DEFAULT '' NOT NULL",
        "source_label_en": "VARCHAR(256) DEFAULT '' NOT NULL",
        "image_filename": "VARCHAR(256) DEFAULT '' NOT NULL",
        "image_rev": "INTEGER DEFAULT 0 NOT NULL",
        "content_version": "INTEGER DEFAULT 1 NOT NULL",
        "is_builtin": "INTEGER DEFAULT 0 NOT NULL",
        "created_by": "VARCHAR(64)",
        "updated_by": "VARCHAR(64)",
        "updated_at": "DATETIME",
    },
}


SCHEMA_VERSION = 1


def _ensure_schema_version():
    with engine.begin() as conn:
        conn.execute(
            text(
                "CREATE TABLE IF NOT EXISTS schema_meta "
                "(key VARCHAR(64) PRIMARY KEY, value VARCHAR(64) NOT NULL)"
            )
        )
        conn.execute(
            text("INSERT OR IGNORE INTO schema_meta (key, value) VALUES ('schema_version', :v)"),
            {"v": str(SCHEMA_VERSION)},
        )


PERFORMANCE_INDEXES = (
    "CREATE INDEX IF NOT EXISTS ix_audio_files_item_kind ON audio_files (item_id, kind)",
    "CREATE INDEX IF NOT EXISTS ix_tasks_user_created ON tasks (user_id, created_at)",
    "CREATE INDEX IF NOT EXISTS ix_tasks_user_kind_created ON tasks (user_id, kind, created_at)",
    "CREATE INDEX IF NOT EXISTS ix_tasks_status_finished ON tasks (status, finished_at)",
    "CREATE INDEX IF NOT EXISTS ix_heritage_visibility_created ON heritage_items (visibility, created_at)",
    "CREATE INDEX IF NOT EXISTS ix_heritage_owner ON heritage_items (owner_user_id)",
    "CREATE INDEX IF NOT EXISTS ix_practice_created ON practice_sessions (created_at)",
    "CREATE INDEX IF NOT EXISTS ix_crash_reports_created ON crash_reports (created_at)",
    "CREATE INDEX IF NOT EXISTS ix_artifact_owners_user_kind ON artifact_owners (user_id, kind)",
    "CREATE INDEX IF NOT EXISTS ix_artifact_access_user ON artifact_access (user_id)",
    "CREATE INDEX IF NOT EXISTS ix_users_role_active ON users (role, active)",
    "CREATE INDEX IF NOT EXISTS ix_about_entries_topic_sort ON about_entries (topic, sort_order, created_at)",
    "CREATE INDEX IF NOT EXISTS ix_beta_audit_target_created ON beta_audit_logs (target_user_id, created_at)",
    "CREATE INDEX IF NOT EXISTS ix_beta_audit_created ON beta_audit_logs (created_at)",
)


def _ensure_indexes():
    with engine.begin() as conn:
        for ddl in PERFORMANCE_INDEXES:
            conn.execute(text(ddl))
    try:
        with engine.begin() as conn:
            conn.execute(
                text("CREATE UNIQUE INDEX IF NOT EXISTS uq_users_username_lower ON users (lower(username))")
            )
    except Exception:
        pass


def init_db():
    from . import models
    Base.metadata.create_all(bind=engine)
    insp = inspect(engine)
    for table, cols in MIGRATION_COLUMNS.items():
        if table not in insp.get_table_names():
            continue
        existing = {c["name"] for c in insp.get_columns(table)}
        for col, ddl in cols.items():
            if col not in existing:
                with engine.begin() as conn:
                    conn.execute(text(f"ALTER TABLE {table} ADD COLUMN {col} {ddl}"))
    _ensure_indexes()
    _ensure_schema_version()
    with engine.begin() as conn:
        conn.execute(
            text("UPDATE invite_codes SET used_count = 1 WHERE used_by IS NOT NULL AND used_count = 0")
        )
    _enforce_admin_truong()
    from .seed_about import seed_default_about_entries

    db = SessionLocal()
    try:
        seed_default_about_entries(db)
    finally:
        db.close()


def _enforce_admin_truong():
    from ..config import settings
    with engine.begin() as conn:
        row = conn.execute(
            text("SELECT id, role FROM users WHERE username = :name"),
            {"name": settings.admin_truong_username},
        ).first()
        if row is not None and (row.role or "user") != "admin":
            conn.execute(
                text("UPDATE users SET role = 'admin', token_epoch = token_epoch + 1 WHERE id = :id"),
                {"id": row.id},
            )
        conn.execute(
            text(
                "UPDATE users SET role = 'user' WHERE username <> :name "
                "AND (role IS NULL OR (role <> 'user' AND role <> 'worker'))"
            ),
            {"name": settings.admin_truong_username},
        )
        conn.execute(
            text(
                "UPDATE users SET role = 'user', token_epoch = token_epoch + 1 WHERE role = 'worker' AND id NOT IN ("
                "SELECT id FROM users WHERE role = 'worker' ORDER BY created_at DESC, id DESC LIMIT :cap)"
            ),
            {"cap": max(1, int(settings.worker_max_active))},
        )


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
