"""Database session and connection management."""

from sqlalchemy import create_engine
from sqlalchemy.orm import declarative_base, sessionmaker
from app.core.config import settings

# Base class for declarative database models
Base = declarative_base()

# SQLAlchemy Engine
# Note: In Phase 1, PostgreSQL connection is not initiated on startup
# to allow development before a local or remote PostgreSQL instance is created.
engine = None
SessionLocal = None


def get_db():
    """Dependency generator that provides a transactional database session."""
    global engine, SessionLocal
    if engine is None:
        engine = create_engine(
            settings.DATABASE_URL,
            pool_pre_ping=True,
            echo=settings.DEBUG,
        )
        SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)

    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()

