"""Database session, engine configuration, pooling, and SQLAlchemy Base metadata."""

from __future__ import annotations

from typing import Any, Dict

from sqlalchemy import create_engine, event
from sqlalchemy.engine import Engine
from sqlalchemy.orm import Session, declarative_base, sessionmaker

from app.core.config import normalize_database_url, settings

Base = declarative_base()


def build_engine(database_url: str | None = None) -> Engine:
    """Creates a SQLAlchemy engine supporting PostgreSQL (pooled) and local SQLite."""
    url = normalize_database_url(database_url or settings.DATABASE_URL)
    is_sqlite = url.lower().startswith("sqlite")

    if is_sqlite:
        eng = create_engine(
            url,
            connect_args={"check_same_thread": False},
            pool_pre_ping=True,
            echo=settings.DB_ECHO,
        )

        @event.listens_for(eng, "connect")
        def _enable_sqlite_fks(dbapi_connection, _connection_record):
            cursor = dbapi_connection.cursor()
            cursor.execute("PRAGMA foreign_keys=ON")
            cursor.close()

        return eng

    return create_engine(
        url,
        connect_args={
            "connect_timeout": settings.DB_CONNECT_TIMEOUT,
            "application_name": "kabadisetu_api",
        },
        pool_size=settings.DB_POOL_SIZE,
        max_overflow=settings.DB_MAX_OVERFLOW,
        pool_timeout=settings.DB_POOL_TIMEOUT,
        pool_recycle=settings.DB_POOL_RECYCLE,
        pool_pre_ping=True,
        pool_use_lifo=True,
        echo=settings.DB_ECHO,
    )


engine: Engine = build_engine()
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)


def configure_engine(database_url: str | None = None) -> Engine:
    """Rebinds module-level engine and SessionLocal cleanly (disposing any prior pool)."""
    global engine
    old_engine = engine
    new_engine = build_engine(database_url)
    engine = new_engine
    SessionLocal.configure(bind=new_engine)
    if old_engine is not None and old_engine is not new_engine:
        old_engine.dispose()
    return new_engine


def get_pool_status(eng: Engine | None = None) -> Dict[str, Any]:
    """Returns non-sensitive connection pool telemetry for health diagnostics."""
    target = eng or engine
    pool = getattr(target, "pool", None)
    dialect = target.dialect.name if getattr(target, "dialect", None) else "unknown"
    info: Dict[str, Any] = {"dialect": dialect, "pool_class": type(pool).__name__ if pool else "none"}
    for attr, key in (
        ("size", "pool_size"),
        ("checkedin", "checked_in"),
        ("checkedout", "checked_out"),
        ("overflow", "overflow"),
    ):
        fn = getattr(pool, attr, None)
        if callable(fn):
            try:
                info[key] = int(fn())
            except Exception:
                pass
    return info


def with_row_lock(query, db: Session):
    """Applies SELECT ... FOR UPDATE on dialects that support row-level locking (e.g. PostgreSQL)."""
    bind = db.get_bind()
    dialect_name = bind.dialect.name if bind is not None and getattr(bind, "dialect", None) else ""
    if dialect_name and dialect_name != "sqlite":
        return query.with_for_update()
    return query


def get_db():
    """FastAPI dependency yielding a transactional database session with safe rollback."""
    db = SessionLocal()
    try:
        yield db
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()
