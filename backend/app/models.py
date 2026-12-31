import datetime
import uuid

from sqlalchemy import (
    Column, String, Boolean, ForeignKey, Date, Time, DateTime, Text, Integer, Float, Index,
)
from sqlalchemy.orm import relationship, backref

from .database import Base


def gen_id():
    return str(uuid.uuid4())


class User(Base):
    __tablename__ = "users"

    id = Column(String, primary_key=True, default=gen_id)
    username = Column(String, unique=True, index=True, nullable=False)
    name = Column(String, nullable=False)
    password_hash = Column(String, nullable=False)
    custom_palettes = Column(Text, default="[]")  # JSON list of {id, name, colors}, shared by all your devices
    glass_palettes = Column(Text, default="[]")  # the same for design B (Mac, iPhone, iPad): {id, name, accent, shapes}
    # Lecture summaries (Claude). The key is write-only in the UI.
    anthropic_api_key = Column(String, default="")
    summary_instructions = Column(Text, default="")  # empty = the built-in default
    credit_warn_below = Column(Float, default=2.0)  # dollars
    summary_model = Column(String, default="")  # empty = summaries.MODEL
    summary_mode = Column(String, default="")  # batch or standard; empty = batch
    auto_topics = Column(Boolean, default=True)  # tag topics along with each summary
    # Morning digest: a notification with today's work, at digest_time (local, "HH:MM").
    digest_enabled = Column(Boolean, default=True)
    digest_time = Column(String, default="07:30")
    # What family members see of this person's schedule (schedule.py). Nothing until turned on.
    share_classes = Column(Boolean, default=False)
    share_week = Column(Boolean, default=False)
    share_day = Column(Boolean, default=False)
    digest_sent_on = Column(Date, nullable=True)  # the last day a digest went out to push devices
    notes_rev = Column(Integer, default=0)  # goes up with every change to this person's notes (notes.py)
    drawings_rev = Column(Integer, default=0)  # goes up with every change to handwriting (drawings.py)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)

    classes = relationship("ClassModel", back_populates="owner", cascade="all, delete-orphan")


class ClassModel(Base):
    __tablename__ = "classes"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False)

    name = Column(String, nullable=False)
    class_number = Column(String, default="")
    section = Column(String, default="")
    professor = Column(String, default="")
    location = Column(String, default="")
    room = Column(String, default="")
    meeting_days = Column(String, default="")  # e.g. "MWF"
    start_time = Column(String, default="")  # store as "HH:MM" text for flexibility
    end_time = Column(String, default="")
    term = Column(String, default="")
    credits = Column(String, default="")
    notes = Column(Text, default="")
    site_url = Column(String, default="")  # course website, opened from assignment titles
    nicknames = Column(String, default="")  # comma-separated names quick add recognizes, e.g. "orgo, ochem"
    color = Column(String, default="#6366f1")  # hex color for the class
    icon_color = Column(String, default="")  # "#RRGGBB" for the icon alone; empty = a soft shade of the class's color
    icon = Column(String, default="")  # a name from the Apple apps' list, like "flask"; empty = picked from the class's name
    archived = Column(Boolean, default=False)  # hidden from the dashboard/planner once a semester is over
    summary_instructions = Column(Text, default="")  # overrides the account default for this class
    created_at = Column(DateTime, default=datetime.datetime.utcnow)

    owner = relationship("User", back_populates="classes")
    assignments = relationship("Assignment", back_populates="klass", cascade="all, delete-orphan")


class Assignment(Base):
    __tablename__ = "assignments"

    id = Column(String, primary_key=True, default=gen_id)
    class_id = Column(String, ForeignKey("classes.id"), nullable=False)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False)

    title = Column(String, nullable=False)
    type = Column(String, default="homework")  # homework, reading, exam, project, quiz, other
    description = Column(Text, default="")

    due_date = Column(Date, nullable=False)
    due_time = Column(String, default="")  # "HH:MM" or ""
    preferred_date = Column(Date, nullable=True)
    scheduled_date = Column(Date, nullable=True)  # used by weekly planner, defaults to preferred/due

    points = Column(String, default="")
    status = Column(String, default="not_started")  # not_started, in_progress, done
    progress = Column(Integer, default=0)  # 0-100

    # Set for assignments that came from Canvas / Learning Suite sync, so re-syncs update instead of duplicating.
    external_source = Column(String, default="")  # "canvas" or "learning_suite"
    external_uid = Column(String, nullable=True, index=True)
    external_url = Column(String, default="")
    external_course = Column(String, default="")  # "<sync source id>|<course name>", for per-course settings

    # Recurring assignments: every copy made from one "repeats" rule shares a series id.
    series_id = Column(String, nullable=True, index=True)

    # Study plans: a review session points at the exam or quiz it prepares for.
    study_for_id = Column(String, ForeignKey("assignments.id"), nullable=True, index=True)
    estimated_minutes = Column(Integer, nullable=True)  # also sizes blocks on the daily planner
    # Flexible tests: the first day you're allowed to take it (due_date is the last).
    # The day you plan to take it is scheduled_date.
    window_start = Column(Date, nullable=True)

    created_at = Column(DateTime, default=datetime.datetime.utcnow)
    updated_at = Column(DateTime, default=datetime.datetime.utcnow, onupdate=datetime.datetime.utcnow)

    klass = relationship("ClassModel", back_populates="assignments")
    files = relationship("AssignmentFile", back_populates="assignment", cascade="all, delete-orphan")
    blocks = relationship("WorkBlock", back_populates="assignment", cascade="all, delete-orphan")
    subtasks = relationship(
        "Subtask", back_populates="assignment", cascade="all, delete-orphan",
        order_by="(Subtask.position, Subtask.created_at)",
    )
    study_sessions = relationship(
        "Assignment", foreign_keys=[study_for_id], order_by="Assignment.due_date",
        backref=backref("study_for", remote_side=[id]),
    )

    @property
    def file_count(self) -> int:
        return len(self.files)


class AssignmentFile(Base):
    """A file attached to an assignment. The bytes live on disk under DATA_DIR/uploads."""
    __tablename__ = "assignment_files"

    id = Column(String, primary_key=True, default=gen_id)
    assignment_id = Column(String, ForeignKey("assignments.id"), nullable=False, index=True)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    filename = Column(String, nullable=False)  # original name, shown to the user
    content_type = Column(String, default="application/octet-stream")
    size = Column(Integer, default=0)
    stored_name = Column(String, nullable=False)  # name on disk (random, never user-controlled)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)

    assignment = relationship("Assignment", back_populates="files")


class WorkBlock(Base):
    """A stretch of time on the daily planner, for an assignment or anything else (title only)."""
    __tablename__ = "work_blocks"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    assignment_id = Column(String, ForeignKey("assignments.id"), nullable=True, index=True)
    title = Column(String, default="")  # used when there's no assignment
    date = Column(Date, nullable=False, index=True)
    start = Column(String, nullable=False)  # "HH:MM"
    minutes = Column(Integer, default=60)
    done = Column(Boolean, default=False)  # for blocks with no assignment
    created_at = Column(DateTime, default=datetime.datetime.utcnow)

    assignment = relationship("Assignment", back_populates="blocks")


class Todo(Base):
    """Something to do outside school. Private: schedule.py never shows these to family."""
    __tablename__ = "todos"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    title = Column(String, nullable=False)
    date = Column(Date, nullable=True)  # the day it shows on in the planners; none = any time
    status = Column(String, default="not_started")  # not_started, in_progress, done
    position = Column(Integer, default=0, nullable=False)  # the order they were dragged into; ties go by age
    created_at = Column(DateTime, default=datetime.datetime.utcnow)


class AssignmentTemplate(Base):
    """A reusable assignment setup, like "Lab report" with its usual steps."""
    __tablename__ = "assignment_templates"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    name = Column(String, nullable=False)
    title = Column(String, default="")  # default assignment title; empty = the template name
    type = Column(String, default="homework")
    description = Column(Text, default="")
    points = Column(String, default="")
    due_time = Column(String, default="")
    lead_days = Column(Integer, nullable=True)  # preferred date this many days before the due date
    subtasks = Column(Text, default="[]")  # JSON list of {"title": str}
    created_at = Column(DateTime, default=datetime.datetime.utcnow)
class Subtask(Base):
    """One checklist item inside an assignment. Ticking items drives the assignment's progress."""
    __tablename__ = "subtasks"

    id = Column(String, primary_key=True, default=gen_id)
    assignment_id = Column(String, ForeignKey("assignments.id"), nullable=False, index=True)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    title = Column(String, nullable=False)
    done = Column(Boolean, default=False)
    position = Column(Integer, default=0)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)

    assignment = relationship("Assignment", back_populates="subtasks")


class SyncSource(Base):
    """A Canvas / Learning Suite calendar feed or a Canvas API token to pull assignments from."""
    __tablename__ = "sync_sources"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)

    kind = Column(String, nullable=False)  # canvas_feed, learning_suite_feed, canvas_api
    label = Column(String, default="")
    url = Column(String, default="")  # feed URL, or Canvas base URL for canvas_api
    token = Column(String, default="")  # Canvas access token (canvas_api only)
    class_id = Column(String, ForeignKey("classes.id"), nullable=True)  # Learning Suite feeds are per course
    enabled = Column(Boolean, default=True)

    last_synced_at = Column(DateTime, nullable=True)
    last_status = Column(String, default="")
    # JSON: {"include_new": bool, "courses": {name: {"class_id", "skip"}}, "last_run": {...}}
    settings = Column(Text, default="")
    created_at = Column(DateTime, default=datetime.datetime.utcnow)



class Recording(Base):
    """One class period or session. Its audio is one or more parts (a restart
    after a problem adds a part), played back to back as one timeline."""
    __tablename__ = "recordings"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    class_id = Column(String, ForeignKey("classes.id"), nullable=True, index=True)  # none = one-off session
    title = Column(String, default="")
    kind = Column(String, default="lecture")  # lecture, review, other
    date = Column(Date, nullable=False, index=True)
    speaker_names = Column(Text, default="{}")  # JSON {"SPEAKER_00": "Professor"}
    marks = Column(Text, default="[]")  # JSON sorted list of seconds on the combined timeline
    summary_status = Column(String, default="none")  # none, queued, done, failed
    summary_md = Column(Text, default="")
    summary_edited = Column(Boolean, default=False)  # you changed Claude's text by hand
    summary_instructions = Column(Text, default="")  # the instructions used for the current summary
    topics_status = Column(String, default="none")  # none, queued, done, failed
    created_at = Column(DateTime, default=datetime.datetime.utcnow)

    topic_tags = relationship("RecordingTopic", back_populates="recording", cascade="all, delete-orphan")
    topic_pairs = relationship("TopicPair", back_populates="recording", cascade="all, delete-orphan")
    explanations = relationship("Explanation", back_populates="recording", cascade="all, delete-orphan",
                                order_by="Explanation.created_at.desc()")
    parts = relationship(
        "RecordingPart", back_populates="recording", cascade="all, delete-orphan",
        order_by="(RecordingPart.started_at, RecordingPart.created_at)",
    )


class RecordingPart(Base):
    """One continuous piece of audio, stored at DATA_DIR/recordings/<owner>/<id>.<ext>."""
    __tablename__ = "recording_parts"

    id = Column(String, primary_key=True, default=gen_id)
    recording_id = Column(String, ForeignKey("recordings.id"), nullable=False, index=True)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    started_at = Column(DateTime, default=datetime.datetime.utcnow)
    duration_sec = Column(Float, default=0)
    source = Column(String, default="upload")  # upload, mac
    original_name = Column(String, default="")
    content_type = Column(String, default="application/octet-stream")
    ext = Column(String, default="m4a")
    size = Column(Integer, default=0)
    chunks_received = Column(Integer, default=0)
    last_chunk_size = Column(Integer, default=0)
    # recording (still uploading), waiting, transcribing, transcribed, failed
    status = Column(String, default="recording", index=True)
    progress = Column(Integer, default=0)
    error = Column(Text, default="")
    claimed_at = Column(DateTime, nullable=True)
    claimed_by = Column(String, nullable=True)  # whose Mac app is transcribing it
    progress_at = Column(DateTime, nullable=True)
    processing_sec = Column(Float, nullable=True)
    words = Column(Integer, nullable=True)
    speakers = Column(Integer, nullable=True)
    audio_deleted_at = Column(DateTime, nullable=True)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)

    recording = relationship("Recording", back_populates="parts")
    lines = relationship(
        "TranscriptLine", back_populates="part", cascade="all, delete-orphan", order_by="TranscriptLine.idx",
    )


class TranscriptLine(Base):
    """One transcript line. Indexed for search by the transcript_fts table
    (see database.run_light_migrations)."""
    __tablename__ = "transcript_lines"

    id = Column(Integer, primary_key=True, autoincrement=True)
    part_id = Column(String, ForeignKey("recording_parts.id"), nullable=False, index=True)
    idx = Column(Integer, default=0)
    start = Column(Float, default=0)
    end = Column(Float, default=0)
    speaker = Column(String, default="")
    text = Column(Text, default="")
    original = Column(Text, nullable=True)  # what the machine heard, once you've corrected the line

    part = relationship("RecordingPart", back_populates="lines")


class SummaryJob(Base):
    """One request to Claude for a lecture summary, kept as the usage log."""
    __tablename__ = "summary_jobs"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    recording_id = Column(String, ForeignKey("recordings.id", ondelete="SET NULL"), nullable=True, index=True)
    # Set instead of recording_id when the request was for an exam study guide.
    study_guide_id = Column(String, nullable=True, index=True)
    recording_title = Column(String, default="")  # kept for the usage log after a recording is deleted
    batch_id = Column(String, default="")
    model = Column(String, default="")
    mode = Column(String, default="batch")  # batch (half price) or standard
    kind = Column(String, default="summary")  # summary, topics, explain, match
    billed_to = Column(String, nullable=True, index=True)  # whose key it used; empty = the owner's own (family.py)
    status = Column(String, default="queued")  # queued, done, failed
    error = Column(Text, default="")
    instructions = Column(Text, default="")
    input_chars = Column(Integer, default=0)  # size of the text sent, to improve estimates (estimates.py)
    input_tokens = Column(Integer, default=0)
    output_tokens = Column(Integer, default=0)
    cost_usd = Column(Float, default=0.0)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)
    ended_at = Column(DateTime, nullable=True)


class CreditTopUp(Base):
    """Money added to the Anthropic account, entered by hand (Anthropic has no balance API)."""
    __tablename__ = "credit_topups"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    amount_usd = Column(Float, nullable=False)
    date = Column(Date, nullable=False)
    note = Column(String, default="")
    created_at = Column(DateTime, default=datetime.datetime.utcnow)


class Term(Base):
    """A term (semester) by the name used on classes ("Winter 2027"): its dates, finals
    week and days off, for the lecture schedule, the digest and the dashboard."""
    __tablename__ = "terms"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    name = Column(String, nullable=False)
    start_date = Column(Date, nullable=True)  # first day of class
    end_date = Column(Date, nullable=True)  # last day of class (finals not included)
    finals_start = Column(Date, nullable=True)  # finals week, optional
    finals_end = Column(Date, nullable=True)
    days_off = Column(Text, default="[]")  # JSON [{"start": "2027-02-15", "end": "2027-02-15", "label": "Presidents Day"}]


class Topic(Base):
    """A concept taught in a class ("Mitosis"), found in lecture transcripts by Claude.
    Topics are shared by all of a class's lectures, so one concept is one topic."""
    __tablename__ = "topics"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    class_id = Column(String, ForeignKey("classes.id"), nullable=True, index=True)  # none = one-off sessions
    name = Column(String, nullable=False)
    key = Column(String, nullable=False, index=True)  # normalized name, for matching
    description = Column(Text, default="")
    created_at = Column(DateTime, default=datetime.datetime.utcnow)

    tags = relationship("RecordingTopic", back_populates="topic", cascade="all, delete-orphan")


class RecordingTopic(Base):
    """One topic in one lecture: how long it took, how strongly it was stressed, and when."""
    __tablename__ = "recording_topics"

    id = Column(String, primary_key=True, default=gen_id)
    recording_id = Column(String, ForeignKey("recordings.id"), nullable=False, index=True)
    topic_id = Column(String, ForeignKey("topics.id"), nullable=False, index=True)
    emphasis = Column(Integer, default=2)  # 1 passing mention .. 5 stressed hard / "on the exam"
    minutes = Column(Float, default=0)
    exam = Column(Boolean, default=False)  # the professor tied it to a test or assignment
    why = Column(Text, default="")  # what made it stand out
    moments = Column(Text, default="[]")  # JSON [{"t": seconds, "note": str}]
    position = Column(Integer, default=0)

    recording = relationship("Recording", back_populates="topic_tags")
    topic = relationship("Topic", back_populates="tags")


class TopicPair(Base):
    """Two topics a lecture connected, for the concept map."""
    __tablename__ = "topic_pairs"

    id = Column(String, primary_key=True, default=gen_id)
    recording_id = Column(String, ForeignKey("recordings.id"), nullable=False, index=True)
    a_id = Column(String, ForeignKey("topics.id"), nullable=False, index=True)
    b_id = Column(String, ForeignKey("topics.id"), nullable=False, index=True)
    how = Column(String, default="")  # "is a step of", "explains", ...

    recording = relationship("Recording", back_populates="topic_pairs")


class AssignmentTopic(Base):
    """A topic tied to an assignment by hand or by Claude, or hidden from its automatic matches."""
    __tablename__ = "assignment_topics"

    id = Column(String, primary_key=True, default=gen_id)
    assignment_id = Column(String, ForeignKey("assignments.id"), nullable=False, index=True)
    topic_id = Column(String, ForeignKey("topics.id"), nullable=False, index=True)
    source = Column(String, default="manual")  # manual, claude, hidden
    created_at = Column(DateTime, default=datetime.datetime.utcnow)


class Explanation(Base):
    """A plainer explanation or analogy for a passage of a lecture summary."""
    __tablename__ = "explanations"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    recording_id = Column(String, ForeignKey("recordings.id"), nullable=False, index=True)
    passage = Column(Text, default="")
    style = Column(String, default="simpler")  # simpler, analogy, example
    source = Column(String, default="summary")  # summary or transcript
    answer_md = Column(Text, default="")
    model = Column(String, default="")
    cost_usd = Column(Float, default=0.0)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)

    recording = relationship("Recording", back_populates="explanations")


class ClassMaterial(Base):
    """Slides, a reading, an old exam or notes added to a class, to build study guides from.
    The bytes live at DATA_DIR/materials/<owner>/<stored_name>; the text pulled out of
    the file is kept here so the cost of a guide can be estimated before sending."""
    __tablename__ = "class_materials"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    class_id = Column(String, ForeignKey("classes.id"), nullable=False, index=True)
    kind = Column(String, default="other")  # slides, reading, old_exam, notes, other
    title = Column(String, default="")
    filename = Column(String, default="")
    content_type = Column(String, default="application/octet-stream")
    size = Column(Integer, default=0)
    stored_name = Column(String, default="")  # random, never user-controlled; empty for pasted text
    text = Column(Text, default="")
    words = Column(Integer, default=0)
    note = Column(String, default="")  # e.g. "No text found. Is it a scan?"
    # The class meeting it goes with, like a lecture's notes, so a lecture nobody recorded can have files too.
    lecture_date = Column(Date, nullable=True)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)


class StudyGuide(Base):
    """A study guide for one exam, written by Claude from the class's lectures
    since the previous exam and any materials you pick."""
    __tablename__ = "study_guides"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    class_id = Column(String, ForeignKey("classes.id"), nullable=False, index=True)
    exam_id = Column(String, ForeignKey("assignments.id", ondelete="SET NULL"), nullable=True, index=True)
    title = Column(String, default="")
    source = Column(String, default="summaries")  # summaries (transcript when there's none) or transcripts
    recording_ids = Column(Text, default="[]")  # JSON list of the lectures picked, oldest first
    material_ids = Column(Text, default="[]")  # JSON list of class materials picked
    note_ids = Column(Text, nullable=True)  # JSON list of notes picked; none = not picked yet
    lecture_map = Column(Text, default="{}")  # JSON {"L1": recording id} from the last build, for [L1 12:34] links
    next_lecture_map = Column(Text, default="")  # the same for a build that hasn't come back yet
    instructions = Column(Text, default="")  # empty = the default
    status = Column(String, default="none")  # none, queued, done, failed
    content_md = Column(Text, default="")
    edited = Column(Boolean, default=False)
    built_at = Column(DateTime, nullable=True)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)
    updated_at = Column(DateTime, default=datetime.datetime.utcnow, onupdate=datetime.datetime.utcnow)


class NoteFolder(Base):
    """A semester's or a class's folder of notes. The id stays the same when the folder is
    renamed or moved, so the Mac app can move the folder in the vault instead of remaking it."""
    __tablename__ = "note_folders"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    kind = Column(String, nullable=False)  # term, class
    term = Column(String, default="")  # the semester's name; for a class, the semester it's in
    class_id = Column(String, ForeignKey("classes.id"), nullable=True, index=True)
    name = Column(String, nullable=False)  # the folder's name on disk


class Note(Base):
    """A Markdown note, for one class meeting (kind lecture) or anything else (kind note).
    It's a file at <folder>/<path> in the Obsidian vault. Deleted notes stay as a marker so
    every Mac hears about it; their text is kept for 30 days."""
    __tablename__ = "notes"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    folder_id = Column(String, ForeignKey("note_folders.id"), nullable=False, index=True)
    class_id = Column(String, ForeignKey("classes.id"), nullable=True, index=True)  # none = General
    kind = Column(String, default="note")  # lecture, note
    date = Column(Date, nullable=False)  # the class meeting, or the day it was made
    path = Column(String, nullable=False)  # inside its folder, "Lecture notes/2027-01-06 Biology 210.md"
    auto_named = Column(Boolean, default=False)  # CourseLoad chose the file name and nobody has changed it
    body = Column(Text, default="")
    rev = Column(Integer, default=0, index=True)  # User.notes_rev when anything about it last changed
    body_rev = Column(Integer, default=0)  # User.notes_rev when the text last changed
    # The last save's sender and what it started from, so a save sent twice isn't taken for a clash.
    last_client = Column(String, default="")
    last_base = Column(Integer, default=0)
    copy_of = Column(String, nullable=True)  # the note this is the other copy of
    created_at = Column(DateTime, default=datetime.datetime.utcnow)
    updated_at = Column(DateTime, default=datetime.datetime.utcnow)
    deleted_at = Column(DateTime, nullable=True)
    off_schedule = Column(Boolean, default=False)  # deleted by a schedule change, not by a person


class Drawing(Base):
    """Handwriting from the iPad: a page of its own, a class meeting's, or on one page of a file (see drawings.py).
    The drawing and its PDF are in DATA_DIR/ink. Deleted ones stay as a marker, like notes."""
    __tablename__ = "drawings"

    id = Column(String, primary_key=True, default=gen_id)  # made by the device
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    class_id = Column(String, ForeignKey("classes.id"), nullable=True, index=True)  # none = General
    term = Column(String, default="")  # General's semester; a class has its own
    kind = Column(String, default="page")  # page, lecture, file
    date = Column(Date, nullable=False)  # the class meeting, or the day it was made
    title = Column(String, default="")
    paper = Column(String, default="grid")  # grid, plain, lined, dotted
    file_kind = Column(String, nullable=True)  # assignment, material
    file_id = Column(String, nullable=True, index=True)
    file_page = Column(Integer, nullable=True)
    stored = Column(String, default="")  # the files' name; empty once a deleted one is forgotten
    ink_hash = Column(String, default="")
    ink_size = Column(Integer, default=0)
    pdf_size = Column(Integer, default=0)
    blank = Column(Boolean, default=False)  # everything on it was erased
    text = Column(Text, default="")  # what the handwriting says, for searching. Never sent to Claude.
    text_rev = Column(Integer, default=0)  # the ink_rev it was read from
    rev = Column(Integer, default=0, index=True)  # User.drawings_rev when anything about it last changed
    ink_rev = Column(Integer, default=0)  # User.drawings_rev when the drawing last changed
    # The last save's sender and what it started from, so a save sent twice isn't taken for a clash.
    last_client = Column(String, default="")
    last_base = Column(Integer, default=0)
    copy_of = Column(String, nullable=True, index=True)  # the page this is the other copy of
    first_rev = Column(Integer, default=0)  # a copy's ink_rev when it was made
    created_at = Column(DateTime, default=datetime.datetime.utcnow)
    updated_at = Column(DateTime, default=datetime.datetime.utcnow)
    deleted_at = Column(DateTime, nullable=True)


class ShareLink(Base):
    """A read-only link to something you made, for people without an account.
    The token is the only key, so it's long and random; deleting the row revokes it."""
    __tablename__ = "share_links"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    kind = Column(String, default="study_guide")
    target_id = Column(String, nullable=False, index=True)
    token = Column(String, unique=True, index=True, nullable=False)
    label = Column(String, default="")  # who it's for, so you know which to revoke
    views = Column(Integer, default=0)
    last_viewed_at = Column(DateTime, nullable=True)
    expires_at = Column(DateTime, nullable=True)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)


class PushSubscription(Base):
    """A browser or home-screen app that receives notifications (Web Push)."""
    __tablename__ = "push_subscriptions"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    endpoint = Column(Text, nullable=False, unique=True)
    p256dh = Column(String, nullable=False)
    auth = Column(String, nullable=False)
    label = Column(String, default="")  # "iPhone", "Mac", shown in Settings
    last_ok_at = Column(DateTime, nullable=True)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)


class RecordingPhoto(Base):
    """A photo (a whiteboard, a slide) taken during a lecture, pinned to a moment
    on the recording's combined timeline. Stored at
    DATA_DIR/recordings/<owner>/photos/<recording id>/<id>.<ext>."""
    __tablename__ = "recording_photos"

    id = Column(String, primary_key=True, default=gen_id)
    recording_id = Column(String, ForeignKey("recordings.id"), nullable=False, index=True)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    at_sec = Column(Float, default=0)  # seconds on the recording's combined timeline
    taken_at = Column(DateTime, nullable=True)  # wall-clock time (UTC) the photo was taken
    ext = Column(String, default="jpg")
    content_type = Column(String, default="image/jpeg")
    size = Column(Integer, default=0)
    width = Column(Integer, nullable=True)
    height = Column(Integer, nullable=True)
    caption = Column(String, default="")
    source_id = Column(String, default="", index=True)  # the phone's id for the original, so a retry doesn't add it twice
    deleted_at = Column(DateTime, nullable=True)  # the file was removed (end-of-semester cleanup)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)

    recording = relationship("Recording", backref=backref(
        "photos", cascade="all, delete-orphan", order_by="RecordingPhoto.at_sec"))


class AccountRequest(Base):
    """Someone who asked for an account. It becomes a User only when the app's owner approves it."""
    __tablename__ = "account_requests"

    id = Column(String, primary_key=True, default=gen_id)
    username = Column(String, nullable=False, index=True)  # not unique: a repeat must not replace the first
    name = Column(String, nullable=False)
    password_hash = Column(String, nullable=False)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)


class FamilyMember(Base):
    """Someone who shares the owner's Claude key and Mac (see family.py)."""
    __tablename__ = "family_members"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    member_id = Column(String, ForeignKey("users.id"), nullable=False, unique=True)  # one family each
    status = Column(String, default="invited")  # invited, joined
    created_at = Column(DateTime, default=datetime.datetime.utcnow)


class Calendar(Base):
    """A calendar link (Google Calendar's private iCal address) shown in the planner. See calendars.py."""
    __tablename__ = "calendars"

    id = Column(String, primary_key=True, default=gen_id)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False, index=True)
    name = Column(String, default="")
    url = Column(Text, nullable=False)  # works like a password: never sent to a browser
    color = Column(String, default="#2D6296")
    shared = Column(Boolean, default=True)  # family members see it, if this person shares their day or week
    last_synced_at = Column(DateTime, nullable=True)
    error = Column(Text, default="")  # why the last refresh failed; empty when it worked
    created_at = Column(DateTime, default=datetime.datetime.utcnow)

    events = relationship("CalendarEvent", cascade="all, delete-orphan")
    hidden = relationship("HiddenSeries", cascade="all, delete-orphan")


class HiddenSeries(Base):
    """A repeating calendar event its owner doesn't want in CourseLoad. Kept apart from the events, which
    are replaced on every refresh."""
    __tablename__ = "hidden_series"

    calendar_id = Column(String, ForeignKey("calendars.id"), primary_key=True)
    series = Column(String, primary_key=True)  # calendars.series_key


class CalendarEvent(Base):
    """One date of one event, in the app's time zone. Replaced on every refresh."""
    __tablename__ = "calendar_events"

    id = Column(Integer, primary_key=True, autoincrement=True)
    calendar_id = Column(String, ForeignKey("calendars.id"), nullable=False, index=True)
    owner_id = Column(String, ForeignKey("users.id"), nullable=False)
    uid = Column(String, default="")
    title = Column(String, default="")
    place = Column(String, default="")
    start_date = Column(Date, nullable=False)
    start_time = Column(String, default="")  # "HH:MM"; empty = all day
    end_date = Column(Date, nullable=False)  # the last day it's on
    end_time = Column(String, default="")
    private = Column(Boolean, default=False)  # family sees "Busy"
    busy = Column(Boolean, default=True)  # False when it's marked free in the calendar

    __table_args__ = (Index("ix_calendar_events_owner_dates", "owner_id", "start_date", "end_date"),)
