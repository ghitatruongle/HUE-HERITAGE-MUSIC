import uuid
from datetime import date, datetime
from typing import Optional
from sqlalchemy import String, Integer, Float, Text, DateTime, ForeignKey, Boolean, func, Index
from sqlalchemy.orm import Mapped, mapped_column
from .session import Base


class User(Base):
    __tablename__ = "users"
    __table_args__ = (Index("ix_users_role_active", "role", "active"),)
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    username: Mapped[str] = mapped_column(String(128), unique=True)
    email: Mapped[str] = mapped_column(String(256), unique=True, default="")
    password_hash: Mapped[str] = mapped_column(String(256), default="")
    role: Mapped[str] = mapped_column(String(16), default="user")
    active: Mapped[int] = mapped_column(Integer, default=1)
    token_epoch: Mapped[int] = mapped_column(Integer, default=0)
    must_change_password: Mapped[int] = mapped_column(Integer, default=0)
    avatar: Mapped[str] = mapped_column(String(256), default="")
    is_beta: Mapped[int] = mapped_column(Integer, default=0)
    beta_source: Mapped[str] = mapped_column(String(32), default="")
    beta_invite_id: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    beta_updated_at: Mapped[Optional[datetime]] = mapped_column(DateTime, nullable=True)
    beta_updated_by: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())


class HeritageItem(Base):
    __tablename__ = "heritage_items"
    __table_args__ = (
        Index("ix_heritage_visibility_created", "visibility", "created_at"),
        Index("ix_heritage_owner", "owner_user_id"),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    title: Mapped[str] = mapped_column(String(256))
    type: Mapped[str] = mapped_column(String(128), default="")
    genre: Mapped[str] = mapped_column(String(128), default="")
    artist: Mapped[str] = mapped_column(String(256), default="")
    composer: Mapped[str] = mapped_column(String(256), default="")
    performers: Mapped[str] = mapped_column(String(512), default="")
    artisans: Mapped[str] = mapped_column(String(512), default="")
    collector: Mapped[str] = mapped_column(String(256), default="")
    recorded_time: Mapped[str] = mapped_column(String(128), default="")
    location: Mapped[str] = mapped_column(String(256), default="")
    source: Mapped[str] = mapped_column(String(256), default="")
    license: Mapped[str] = mapped_column(String(256), default="")
    lyrics: Mapped[str] = mapped_column(Text, default="")
    instruments: Mapped[str] = mapped_column(String(512), default="")
    bpm: Mapped[float] = mapped_column(Float, nullable=True)
    tonal: Mapped[str] = mapped_column(String(128), default="")
    description: Mapped[str] = mapped_column(Text, default="")
    notes: Mapped[str] = mapped_column(Text, default="")
    mode_system: Mapped[str] = mapped_column(String(128), default="")
    verse_structure: Mapped[str] = mapped_column(String(128), default="")
    rhyme_guide: Mapped[str] = mapped_column(Text, default="")
    lyrics_with_ornaments: Mapped[str] = mapped_column(Text, default="")
    is_instrumental: Mapped[bool] = mapped_column(Boolean, default=False)
    audio_backing_path: Mapped[str] = mapped_column(String(512), default="")
    featured_in_creation: Mapped[bool] = mapped_column(Boolean, default=True)
    youtube_url: Mapped[str] = mapped_column(String(512), default="")
    owner_user_id: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    visibility: Mapped[str] = mapped_column(String(16), default="public")
    sha256: Mapped[str] = mapped_column(String(64), unique=True)
    filename: Mapped[str] = mapped_column(String(256))
    size: Mapped[int] = mapped_column(Integer, default=0)
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())


class AudioFile(Base):
    __tablename__ = "audio_files"
    __table_args__ = (Index("ix_audio_files_item_kind", "item_id", "kind"),)
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    item_id: Mapped[str] = mapped_column(String(36), ForeignKey("heritage_items.id"))
    kind: Mapped[str] = mapped_column(String(32), default="original")
    path: Mapped[str] = mapped_column(String(512))
    sha256: Mapped[str] = mapped_column(String(64))
    size: Mapped[int] = mapped_column(Integer, default=0)


class Task(Base):
    __tablename__ = "tasks"
    __table_args__ = (
        Index("ix_tasks_user_created", "user_id", "created_at"),
        Index("ix_tasks_user_kind_created", "user_id", "kind", "created_at"),
        Index("ix_tasks_status_finished", "status", "finished_at"),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    kind: Mapped[str] = mapped_column(String(64), default="generic")
    status: Mapped[str] = mapped_column(String(32), default="pending")
    params_json: Mapped[str] = mapped_column(Text, default="")
    result_json: Mapped[str] = mapped_column(Text, default="")
    error: Mapped[str] = mapped_column(Text, default="")
    user_id: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    saved: Mapped[int] = mapped_column(Integer, default=0)
    saved_title: Mapped[str] = mapped_column(String(256), default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())
    finished_at: Mapped[datetime] = mapped_column(DateTime, nullable=True)


class PracticeSession(Base):
    __tablename__ = "practice_sessions"
    __table_args__ = (
        Index("ix_practice_user_lesson", "user_id", "lesson_id"),
        Index("ix_practice_created", "created_at"),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    user_id: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    lesson_id: Mapped[str] = mapped_column(String(64), default="")
    section: Mapped[int] = mapped_column(Integer, default=0)
    score: Mapped[float] = mapped_column(Float, default=0.0)
    pitch_score: Mapped[float] = mapped_column(Float, default=0.0)
    rhythm_score: Mapped[float] = mapped_column(Float, default=0.0)
    stability_score: Mapped[float] = mapped_column(Float, default=0.0)
    reference: Mapped[str] = mapped_column(String(16), default="original")
    metrics_json: Mapped[str] = mapped_column(Text, default="")
    user_midi: Mapped[str] = mapped_column(String(128), default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())


class InviteCode(Base):
    __tablename__ = "invite_codes"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    code: Mapped[str] = mapped_column(String(128), unique=True)
    note: Mapped[str] = mapped_column(String(256), default="")
    max_uses: Mapped[int] = mapped_column(Integer, default=1)
    used_count: Mapped[int] = mapped_column(Integer, default=0)
    expires_at: Mapped[Optional[datetime]] = mapped_column(DateTime, nullable=True)
    used_by: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    used_at: Mapped[Optional[datetime]] = mapped_column(DateTime, nullable=True)
    revoked_at: Mapped[Optional[datetime]] = mapped_column(DateTime, nullable=True)
    revoked_by: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())


class RevokedInviteCode(Base):
    __tablename__ = "revoked_invite_codes"
    code: Mapped[str] = mapped_column(String(128), primary_key=True)
    revoked_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())
    revoked_by: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    source: Mapped[str] = mapped_column(String(32), default="db")


class BetaAuditLog(Base):
    __tablename__ = "beta_audit_logs"
    __table_args__ = (
        Index("ix_beta_audit_target_created", "target_user_id", "created_at"),
        Index("ix_beta_audit_created", "created_at"),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    actor_user_id: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    actor_username: Mapped[str] = mapped_column(String(128), default="")
    actor_role: Mapped[str] = mapped_column(String(16), default="")
    target_user_id: Mapped[str] = mapped_column(String(64), index=True)
    target_username: Mapped[str] = mapped_column(String(128), default="")
    old_is_beta: Mapped[int] = mapped_column(Integer, default=0)
    new_is_beta: Mapped[int] = mapped_column(Integer, default=0)
    source: Mapped[str] = mapped_column(String(32), default="")
    invite_id: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())


class CrashReport(Base):
    __tablename__ = "crash_reports"
    __table_args__ = (Index("ix_crash_reports_created", "created_at"),)
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    user_id: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    app_version: Mapped[str] = mapped_column(String(64), default="")
    platform: Mapped[str] = mapped_column(String(64), default="")
    summary: Mapped[str] = mapped_column(String(512), default="")
    detail: Mapped[str] = mapped_column(Text, default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())


class ArtifactOwner(Base):
    __tablename__ = "artifact_owners"
    __table_args__ = (Index("ix_artifact_owners_user_kind", "user_id", "kind"),)
    sha256: Mapped[str] = mapped_column(String(64), primary_key=True)
    user_id: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    kind: Mapped[str] = mapped_column(String(32), default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())


class ArtifactAccess(Base):
    __tablename__ = "artifact_access"
    __table_args__ = (Index("ix_artifact_access_user", "user_id"),)
    sha256: Mapped[str] = mapped_column(String(64), primary_key=True)
    user_id: Mapped[str] = mapped_column(String(64), primary_key=True)
    kind: Mapped[str] = mapped_column(String(32), default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())


class DailyVisits(Base):
    __tablename__ = "daily_visits"
    day: Mapped[date] = mapped_column(primary_key=True)
    count: Mapped[int] = mapped_column(Integer)


class SystemSetting(Base):
    __tablename__ = "system_settings"
    key: Mapped[str] = mapped_column(String(64), primary_key=True)
    value: Mapped[str] = mapped_column(String(256), default="")
    updated_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now(), onupdate=func.now())


class OfflineProgress(Base):
    __tablename__ = "offline_progress"
    __table_args__ = (Index("ix_offline_user_created", "user_id", "created_at"),)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    take_id: Mapped[str] = mapped_column(String(64), primary_key=True)
    lesson_id: Mapped[str] = mapped_column(String(64))
    section: Mapped[int] = mapped_column(Integer)
    score: Mapped[float] = mapped_column(Float)
    pitch_score: Mapped[float] = mapped_column(Float)
    rhythm_score: Mapped[float] = mapped_column(Float)
    stability_score: Mapped[float] = mapped_column(Float)
    created_at: Mapped[datetime] = mapped_column(DateTime)


class MusicDispatch(Base):
    __tablename__ = "music_dispatch"
    task_id: Mapped[str] = mapped_column(ForeignKey("tasks.id", ondelete="CASCADE"), primary_key=True)
    slot: Mapped[int] = mapped_column(Integer, index=True)
    packet: Mapped[int] = mapped_column(Integer)
    position: Mapped[int] = mapped_column(Integer)
    session_id: Mapped[str] = mapped_column(String(36), default="")
    attempt: Mapped[str] = mapped_column(String(36), default="")
    claimed_at: Mapped[int] = mapped_column(Integer, default=0)
    mac_attempts: Mapped[int] = mapped_column(Integer, default=0)


class MusicSession(Base):
    __tablename__ = "music_sessions"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    digest: Mapped[str] = mapped_column(String(64))
    started: Mapped[int] = mapped_column(Integer, index=True)
    expires: Mapped[int] = mapped_column(Integer)
    heartbeat: Mapped[int] = mapped_column(Integer)
    closed: Mapped[int] = mapped_column(Integer, default=0)
    state: Mapped[str] = mapped_column(String(16))
    rate: Mapped[float] = mapped_column(Float)
    remaining: Mapped[int] = mapped_column(Integer)
    completed: Mapped[int] = mapped_column(Integer, default=0)


class AboutEntry(Base):
    __tablename__ = "about_entries"
    __table_args__ = (
        Index("ix_about_entries_topic_sort", "topic", "sort_order", "created_at"),
    )
    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    topic: Mapped[str] = mapped_column(String(32), index=True)
    sort_order: Mapped[int] = mapped_column(Integer, default=0)
    tag_vi: Mapped[str] = mapped_column(String(128), default="")
    tag_en: Mapped[str] = mapped_column(String(128), default="")
    title_vi: Mapped[str] = mapped_column(String(256))
    title_en: Mapped[str] = mapped_column(String(256), default="")
    subtitle_vi: Mapped[str] = mapped_column(String(512), default="")
    subtitle_en: Mapped[str] = mapped_column(String(512), default="")
    summary_vi: Mapped[str] = mapped_column(Text, default="")
    summary_en: Mapped[str] = mapped_column(Text, default="")
    highlights_json_vi: Mapped[str] = mapped_column(Text, default="[]")
    highlights_json_en: Mapped[str] = mapped_column(Text, default="[]")
    match_terms_json: Mapped[str] = mapped_column(Text, default="[]")
    motif: Mapped[str] = mapped_column(String(32), default="lotus")
    accent_index: Mapped[int] = mapped_column(Integer, default=0)
    source_url: Mapped[str] = mapped_column(String(512), default="")
    source_label_vi: Mapped[str] = mapped_column(String(256), default="")
    source_label_en: Mapped[str] = mapped_column(String(256), default="")
    image_filename: Mapped[str] = mapped_column(String(256), default="")
    image_rev: Mapped[int] = mapped_column(Integer, default=0)
    content_version: Mapped[int] = mapped_column(Integer, default=1)
    is_builtin: Mapped[int] = mapped_column(Integer, default=0)
    created_by: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    updated_by: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now(), onupdate=func.now())
