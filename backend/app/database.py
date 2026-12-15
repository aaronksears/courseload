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
    if "assignments" not in insp.get_table_names():
        return
    have = {c["name"] for c in insp.get_columns("assignments")}
    wanted = {
        "external_source": "VARCHAR DEFAULT ''",
        "external_uid": "VARCHAR",
        "external_url": "VARCHAR DEFAULT ''",
    }
    with engine.begin() as conn:
        for col, ddl in wanted.items():
            if col not in have:
                conn.execute(text(f"ALTER TABLE assignments ADD COLUMN {col} {ddl}"))
        conn.execute(text("CREATE INDEX IF NOT EXISTS ix_assignments_external_uid ON assignments (external_uid)"))
