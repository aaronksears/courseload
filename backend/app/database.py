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
    if "users" in insp.get_table_names():
        user_cols = {c["name"] for c in insp.get_columns("users")}
        with engine.begin() as conn:
            for col, ddl in {
                "glass_palettes": "TEXT DEFAULT '[]'",
                "anthropic_api_key": "VARCHAR DEFAULT ''",
                "summary_instructions": "TEXT DEFAULT ''",
                "credit_warn_below": "FLOAT DEFAULT 2.0",
                "summary_model": "VARCHAR DEFAULT ''",
                "summary_mode": "VARCHAR DEFAULT ''",
                "auto_topics": "BOOLEAN DEFAULT 1",
                "digest_enabled": "BOOLEAN DEFAULT 1",
                "digest_time": "VARCHAR DEFAULT '07:30'",
                "digest_sent_on": "DATE",
                "share_classes": "BOOLEAN DEFAULT 0",
                "share_week": "BOOLEAN DEFAULT 0",
                "share_day": "BOOLEAN DEFAULT 0",
                "notes_rev": "INTEGER DEFAULT 0",
                "drawings_rev": "INTEGER DEFAULT 0",
            }.items():
                if col not in user_cols:
                    conn.execute(text(f"ALTER TABLE users ADD COLUMN {col} {ddl}"))
    if "todos" in insp.get_table_names() and "position" not in {c["name"] for c in insp.get_columns("todos")}:
        with engine.begin() as conn:
            conn.execute(text("ALTER TABLE todos ADD COLUMN position INTEGER NOT NULL DEFAULT 0"))
    _create_transcript_search()
    if "classes" in insp.get_table_names():
        class_cols = {c["name"] for c in insp.get_columns("classes")}
        with engine.begin() as conn:
            if "summary_instructions" not in class_cols:
                conn.execute(text("ALTER TABLE classes ADD COLUMN summary_instructions TEXT DEFAULT ''"))
            if "archived" not in class_cols:
                conn.execute(text("ALTER TABLE classes ADD COLUMN archived BOOLEAN DEFAULT 0"))
            if "site_url" not in class_cols:
                conn.execute(text("ALTER TABLE classes ADD COLUMN site_url VARCHAR DEFAULT ''"))
            if "nicknames" not in class_cols:
                conn.execute(text("ALTER TABLE classes ADD COLUMN nicknames VARCHAR DEFAULT ''"))
            if "icon" not in class_cols:
                conn.execute(text("ALTER TABLE classes ADD COLUMN icon VARCHAR DEFAULT ''"))
            if "icon_color" not in class_cols:
                conn.execute(text("ALTER TABLE classes ADD COLUMN icon_color VARCHAR DEFAULT ''"))
    if "terms" in insp.get_table_names():
        term_cols = {c["name"] for c in insp.get_columns("terms")}
        with engine.begin() as conn:
            for col in ("finals_start", "finals_end"):
                if col not in term_cols:
                    conn.execute(text(f"ALTER TABLE terms ADD COLUMN {col} DATE"))
    if "summary_jobs" in insp.get_table_names():
        job_cols = {c["name"] for c in insp.get_columns("summary_jobs")}
        with engine.begin() as conn:
            if "mode" not in job_cols:
                conn.execute(text("ALTER TABLE summary_jobs ADD COLUMN mode VARCHAR DEFAULT 'batch'"))
            if "kind" not in job_cols:
                conn.execute(text("ALTER TABLE summary_jobs ADD COLUMN kind VARCHAR DEFAULT 'summary'"))
            if "input_chars" not in job_cols:
                conn.execute(text("ALTER TABLE summary_jobs ADD COLUMN input_chars INTEGER DEFAULT 0"))
            if "billed_to" not in job_cols:
                conn.execute(text("ALTER TABLE summary_jobs ADD COLUMN billed_to VARCHAR"))
                conn.execute(text("CREATE INDEX IF NOT EXISTS ix_summary_jobs_billed_to ON summary_jobs (billed_to)"))
            if "study_guide_id" not in job_cols:
                conn.execute(text("ALTER TABLE summary_jobs ADD COLUMN study_guide_id VARCHAR"))
                conn.execute(text("CREATE INDEX IF NOT EXISTS ix_summary_jobs_study_guide_id ON summary_jobs (study_guide_id)"))
    if "study_guides" in insp.get_table_names():
        if "note_ids" not in {c["name"] for c in insp.get_columns("study_guides")}:
            with engine.begin() as conn:
                conn.execute(text("ALTER TABLE study_guides ADD COLUMN note_ids TEXT"))
        if "next_lecture_map" not in {c["name"] for c in insp.get_columns("study_guides")}:
            with engine.begin() as conn:
                conn.execute(text("ALTER TABLE study_guides ADD COLUMN next_lecture_map TEXT DEFAULT ''"))
    if "class_materials" in insp.get_table_names() and "lecture_date" not in {c["name"] for c in insp.get_columns("class_materials")}:
        with engine.begin() as conn:
            conn.execute(text("ALTER TABLE class_materials ADD COLUMN lecture_date DATE"))
    if "recordings" in insp.get_table_names():
        rec_cols = {c["name"] for c in insp.get_columns("recordings")}
        with engine.begin() as conn:
            if "summary_edited" not in rec_cols:
                conn.execute(text("ALTER TABLE recordings ADD COLUMN summary_edited BOOLEAN DEFAULT 0"))
            if "topics_status" not in rec_cols:
                conn.execute(text("ALTER TABLE recordings ADD COLUMN topics_status VARCHAR DEFAULT 'none'"))
    if "recording_parts" in insp.get_table_names():
        if "claimed_by" not in {c["name"] for c in insp.get_columns("recording_parts")}:
            with engine.begin() as conn:
                conn.execute(text("ALTER TABLE recording_parts ADD COLUMN claimed_by VARCHAR"))
    if "transcript_lines" in insp.get_table_names():
        if "original" not in {c["name"] for c in insp.get_columns("transcript_lines")}:
            with engine.begin() as conn:
                conn.execute(text("ALTER TABLE transcript_lines ADD COLUMN original TEXT"))
    if "explanations" in insp.get_table_names():
        if "source" not in {c["name"] for c in insp.get_columns("explanations")}:
            with engine.begin() as conn:
                conn.execute(text("ALTER TABLE explanations ADD COLUMN source VARCHAR DEFAULT 'summary'"))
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

    # Reopened assignments used to keep the 100% they were finished with
    if "progress" in have:
        with engine.begin() as conn:
            conn.execute(text("""
                UPDATE assignments SET progress = 0 WHERE progress >= 100 AND (status = 'not_started' OR (status = 'in_progress'
                    AND id NOT IN (SELECT assignment_id FROM subtasks)
                    AND id NOT IN (SELECT study_for_id FROM assignments WHERE study_for_id IS NOT NULL)))"""))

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


def _create_transcript_search():
    """Full-text search over transcript lines (SQLite FTS5), kept in step by triggers."""
    from sqlalchemy import text
    with engine.begin() as conn:
        conn.execute(text(
            "CREATE VIRTUAL TABLE IF NOT EXISTS transcript_fts USING fts5("
            "text, content='transcript_lines', content_rowid='id', tokenize='porter unicode61')"
        ))
        conn.execute(text(
            "CREATE TRIGGER IF NOT EXISTS transcript_lines_ai AFTER INSERT ON transcript_lines BEGIN "
            "INSERT INTO transcript_fts(rowid, text) VALUES (new.id, new.text); END"
        ))
        conn.execute(text(
            "CREATE TRIGGER IF NOT EXISTS transcript_lines_ad AFTER DELETE ON transcript_lines BEGIN "
            "INSERT INTO transcript_fts(transcript_fts, rowid, text) VALUES ('delete', old.id, old.text); END"
        ))
        conn.execute(text(
            "CREATE TRIGGER IF NOT EXISTS transcript_lines_au AFTER UPDATE ON transcript_lines BEGIN "
            "INSERT INTO transcript_fts(transcript_fts, rowid, text) VALUES ('delete', old.id, old.text); "
            "INSERT INTO transcript_fts(rowid, text) VALUES (new.id, new.text); END"
        ))
