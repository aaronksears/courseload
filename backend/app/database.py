import os
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker, declarative_base

DATA_DIR = os.environ.get("DATA_DIR", "/data")
os.makedirs(DATA_DIR, exist_ok=True)
DB_PATH = os.path.join(DATA_DIR, "homework.db")
SQLALCHEMY_DATABASE_URL = f"sqlite:///{DB_PATH}"

engine = create_engine(
    SQLALCHEMY_DATABASE_URL, connect_args={"check_same_thread": False}
)
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
Base = declarative_base()


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def run_light_migrations():
    """Add columns that create_all() can't add to an existing SQLite table."""
    from sqlalchemy import inspect, text
    insp = inspect(engine)
    # Custom color palettes saved per account
    if "users" in insp.get_table_names() and "custom_palettes" not in {c["name"] for c in insp.get_columns("users")}:
        with engine.begin() as conn:
            conn.execute(text("ALTER TABLE users ADD COLUMN custom_palettes TEXT DEFAULT '[]'"))
    if "classes" in insp.get_table_names():
        class_cols = {c["name"] for c in insp.get_columns("classes")}
        with engine.begin() as conn:
            if "archived" not in class_cols:
                conn.execute(text("ALTER TABLE classes ADD COLUMN archived BOOLEAN DEFAULT 0"))
            if "site_url" not in class_cols:
                conn.execute(text("ALTER TABLE classes ADD COLUMN site_url VARCHAR DEFAULT ''"))
            if "nicknames" not in class_cols:
                conn.execute(text("ALTER TABLE classes ADD COLUMN nicknames VARCHAR DEFAULT ''"))
    if "sync_sources" in insp.get_table_names():
        if "settings" not in {c["name"] for c in insp.get_columns("sync_sources")}:
            with engine.begin() as conn:
                conn.execute(text("ALTER TABLE sync_sources ADD COLUMN settings TEXT DEFAULT ''"))
    if "assignments" not in insp.get_table_names():
        return
    have = {c["name"] for c in insp.get_columns("assignments")}
    wanted = {
        "external_source": "VARCHAR DEFAULT ''",
        "external_uid": "VARCHAR",
        "external_url": "VARCHAR DEFAULT ''",
        "external_course": "VARCHAR DEFAULT ''",
    }
    with engine.begin() as conn:
        for col, ddl in wanted.items():
            if col not in have:
                conn.execute(text(f"ALTER TABLE assignments ADD COLUMN {col} {ddl}"))
        conn.execute(text("CREATE INDEX IF NOT EXISTS ix_assignments_external_uid ON assignments (external_uid)"))

    # Recurring assignments
    if "series_id" not in have:
        with engine.begin() as conn:
            conn.execute(text("ALTER TABLE assignments ADD COLUMN series_id VARCHAR"))
            conn.execute(text("CREATE INDEX IF NOT EXISTS ix_assignments_series_id ON assignments (series_id)"))

    # Study plans and testing windows
    study_cols = {
        "study_for_id": "VARCHAR",
        "estimated_minutes": "INTEGER",
        "window_start": "DATE",
    }
    with engine.begin() as conn:
        for col, ddl in study_cols.items():
            if col not in have:
                conn.execute(text(f"ALTER TABLE assignments ADD COLUMN {col} {ddl}"))
        conn.execute(text("CREATE INDEX IF NOT EXISTS ix_assignments_study_for_id ON assignments (study_for_id)"))
