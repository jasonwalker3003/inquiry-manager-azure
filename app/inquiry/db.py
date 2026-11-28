"""Database tables and connection. SQLAlchemy lets the same code use SQLite locally and Azure SQL in the cloud."""

import logging
import time
from datetime import date, datetime, timezone

from sqlalchemy import Boolean, Date, DateTime, Integer, String, Unicode, UnicodeText, create_engine
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, sessionmaker

log = logging.getLogger(__name__)


def utcnow() -> datetime:
    return datetime.now(timezone.utc).replace(tzinfo=None)


class Base(DeclarativeBase):
    pass


class Enquiry(Base):
    __tablename__ = "enquiries"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow, index=True)
    name: Mapped[str] = mapped_column(Unicode(100))
    email: Mapped[str] = mapped_column(Unicode(254))
    subject: Mapped[str] = mapped_column(Unicode(200))
    message: Mapped[str] = mapped_column(UnicodeText)
    attachment_blob: Mapped[str | None] = mapped_column(Unicode(300), nullable=True)
    # new -> processed -> resolved, or failed after repeated processing errors
    status: Mapped[str] = mapped_column(String(20), default="new", index=True)
    category: Mapped[str | None] = mapped_column(String(20), nullable=True)
    priority: Mapped[str | None] = mapped_column(String(10), nullable=True)
    summary: Mapped[str | None] = mapped_column(Unicode(500), nullable=True)
    triaged_by: Mapped[str | None] = mapped_column(String(20), nullable=True)  # "ai" or "rules"
    draft_reply: Mapped[str | None] = mapped_column(UnicodeText, nullable=True)
    draft_sources: Mapped[str | None] = mapped_column(Unicode(500), nullable=True)
    alerted: Mapped[bool] = mapped_column(Boolean, default=False)
    processed_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    resolved_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)


class JobRun(Base):
    """One row per job per day. The primary key makes it a lock: only one instance can insert it."""

    __tablename__ = "job_runs"

    job: Mapped[str] = mapped_column(String(50), primary_key=True)
    run_date: Mapped[date] = mapped_column(Date, primary_key=True)
    ran_at: Mapped[datetime] = mapped_column(DateTime, default=utcnow)
    instance: Mapped[str | None] = mapped_column(String(100), nullable=True)


def make_session_factory(url: str) -> sessionmaker:
    kwargs = {"pool_pre_ping": True}
    if url.startswith("sqlite"):
        kwargs["connect_args"] = {"check_same_thread": False}
        if url in ("sqlite://", "sqlite:///:memory:"):
            from sqlalchemy.pool import StaticPool

            kwargs["poolclass"] = StaticPool
    else:
        kwargs["pool_recycle"] = 1800
    engine = create_engine(url, **kwargs)
    _create_tables(engine)
    return sessionmaker(bind=engine, expire_on_commit=False)


def _create_tables(engine, attempts: int = 6) -> None:
    # Azure SQL serverless pauses when idle; the first connection can take up to a minute while it
    # resumes, and two instances starting together may race to create the same tables.
    for attempt in range(1, attempts + 1):
        try:
            Base.metadata.create_all(engine)
            return
        except Exception as exc:  # noqa: BLE001
            if attempt == attempts:
                raise
            log.warning("Database not ready (attempt %s/%s): %s", attempt, attempts, exc)
            time.sleep(10)
