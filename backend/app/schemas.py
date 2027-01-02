import datetime
import json
import re
from typing import Optional
from pydantic import BaseModel, Field, field_validator, model_validator


# ---------- Auth ----------

class RegisterIn(BaseModel):
    username: str
    name: str
    password: str


class LoginIn(BaseModel):
    username: str
    password: str


class ChangePasswordIn(BaseModel):
    current_password: str
    new_password: str


class UserOut(BaseModel):
    id: str
    username: str
    name: str
    is_admin: bool = False
    mac_owner: str = ""  # the family owner's name, when their Mac transcribes this person's recordings
    account_requests: int = 0  # people waiting for approval; only counted for the app's owner

    class Config:
        from_attributes = True


# ---------- Classes ----------

class ClassIn(BaseModel):
    name: str
    class_number: str = ""
    section: str = ""
    professor: str = ""
    location: str = ""
    room: str = ""
    meeting_days: str = ""
    start_time: str = ""
    end_time: str = ""
    term: str = ""
    credits: str = ""
    notes: str = ""
    site_url: str = ""
    nicknames: str = ""
    color: str = "#6366f1"
    archived: Optional[bool] = None  # left out = unchanged
    summary_instructions: Optional[str] = None  # lecture summary instructions for this class; left out = unchanged
    # Left out = unchanged, so the website and older apps, which don't know about icons, can't clear one.
    icon: Optional[str] = Field(default=None, max_length=40, pattern=r"^[a-z0-9-]*$")
    icon_color: Optional[str] = Field(default=None, max_length=7, pattern=r"^(#[0-9A-Fa-f]{6})?$")


class ClassOut(ClassIn):
    id: str
    owner_id: str
    archived: bool = False
    summary_instructions: Optional[str] = ""

    class Config:
        from_attributes = True


# ---------- Assignments ----------

class AssignmentIn(BaseModel):
    title: str
    type: str = "homework"
    description: str = ""
    due_date: datetime.date
    due_time: str = ""
    preferred_date: Optional[datetime.date] = None
    scheduled_date: Optional[datetime.date] = None
    points: str = ""
    status: str = "not_started"
    progress: int = 0
    estimated_minutes: Optional[int] = None
    window_start: Optional[datetime.date] = None

    @field_validator("type")
    @classmethod
    def validate_type(cls, v):
        allowed = {"homework", "reading", "exam", "project", "quiz", "study", "other"}
        return v if v in allowed else "other"

    @field_validator("status")
    @classmethod
    def validate_status(cls, v):
        allowed = {"not_started", "in_progress", "done"}
        return v if v in allowed else "not_started"


class AssignmentUpdate(BaseModel):
    title: Optional[str] = None
    type: Optional[str] = None
    description: Optional[str] = None
    due_date: Optional[datetime.date] = None
    due_time: Optional[str] = None
    preferred_date: Optional[datetime.date] = None
    scheduled_date: Optional[datetime.date] = None
    points: Optional[str] = None
    status: Optional[str] = None
    progress: Optional[int] = None
    estimated_minutes: Optional[int] = None
    window_start: Optional[datetime.date] = None
    # Undo: exactly these checklist items end up ticked, instead of all or none following the status.
    done_items: Optional[list[str]] = None


class SubtaskOut(BaseModel):
    id: str
    title: str
    done: bool = False
    position: int = 0

    class Config:
        from_attributes = True


class SubtaskIn(BaseModel):
    title: str


class SubtaskUpdate(BaseModel):
    title: Optional[str] = None
    done: Optional[bool] = None


class SubtaskOrder(BaseModel):
    ids: list[str]


class AssignmentOut(BaseModel):
    id: str
    class_id: str
    owner_id: str
    title: str
    type: str
    description: str
    due_date: datetime.date
    due_time: str
    preferred_date: Optional[datetime.date]
    scheduled_date: Optional[datetime.date]
    points: str
    status: str
    progress: int
    external_source: Optional[str] = ""
    external_url: Optional[str] = ""
    series_id: Optional[str] = None
    file_count: int = 0
    subtasks: list[SubtaskOut] = []
    study_for_id: Optional[str] = None
    estimated_minutes: Optional[int] = None
    window_start: Optional[datetime.date] = None

    class Config:
        from_attributes = True


class RepeatRule(BaseModel):
    """How a recurring assignment repeats. Weekdays are 0 = Monday ... 6 = Sunday."""
    freq: str = "weekly"  # daily, weekly, biweekly, monthly
    weekdays: list[int] = []  # weekly / biweekly only; empty = the first due date's weekday
    until: datetime.date

    @field_validator("freq")
    @classmethod
    def validate_freq(cls, v):
        return v if v in {"daily", "weekly", "biweekly", "monthly"} else "weekly"

    @field_validator("weekdays")
    @classmethod
    def validate_weekdays(cls, v):
        return sorted({d for d in v if 0 <= d <= 6})


class AssignmentSeriesIn(AssignmentIn):
    repeat: RepeatRule
    template_id: Optional[str] = None  # copies the template's subtasks onto each one


class SeriesUpdate(BaseModel):
    """Fields copied to every later assignment in a series (dates stay as they are)."""
    title: Optional[str] = None
    type: Optional[str] = None
    description: Optional[str] = None
    due_time: Optional[str] = None
    points: Optional[str] = None


# ---------- Appearance ----------

_HEX = re.compile(r"^#[0-9a-fA-F]{6}$")
PALETTE_KEYS = ("paper", "surface", "ink", "accent", "bloom")


class CustomPalette(BaseModel):
    id: str
    name: str
    colors: dict[str, str]

    @field_validator("colors")
    @classmethod
    def validate_colors(cls, v):
        if set(v) != set(PALETTE_KEYS) or not all(_HEX.match(c) for c in v.values()):
            raise ValueError("A palette needs paper, surface, ink, accent and bloom as #RRGGBB colors")
        return v

    @field_validator("name", "id")
    @classmethod
    def validate_short(cls, v):
        return v.strip()[:80]


class CustomPalettesIn(BaseModel):
    palettes: list[CustomPalette]

    @field_validator("palettes")
    @classmethod
    def validate_count(cls, v):
        if len(v) > 50:
            raise ValueError("At most 50 custom palettes")
        return v


class GlassPalette(BaseModel):
    """A palette for design B: the color of buttons, and the five shapes behind the glass."""
    id: str
    name: str
    accent: str
    shapes: list[str]

    @field_validator("name", "id")
    @classmethod
    def validate_short(cls, v):
        v = v.strip()[:80]
        if not v:
            raise ValueError("A palette needs a name")
        return v

    @model_validator(mode="after")
    def validate_colors(self):
        if len(self.shapes) != 5 or not all(_HEX.match(c) for c in [self.accent, *self.shapes]):
            raise ValueError("A palette needs an accent and five shapes as #RRGGBB colors")
        return self


class GlassPalettesIn(BaseModel):
    palettes: list[GlassPalette] = Field(max_length=50)


# ---------- Templates ----------

class TemplateSubtask(BaseModel):
    title: str


class TemplateIn(BaseModel):
    name: str
    title: str = ""
    type: str = "homework"
    description: str = ""
    points: str = ""
    due_time: str = ""
    lead_days: Optional[int] = None
    subtasks: list[TemplateSubtask] = []

    @field_validator("type")
    @classmethod
    def validate_type(cls, v):
        return AssignmentIn.validate_type(v)

    @field_validator("name")
    @classmethod
    def validate_name(cls, v):
        if not v.strip():
            raise ValueError("Give the template a name")
        return v.strip()

    @field_validator("lead_days")
    @classmethod
    def validate_lead(cls, v):
        return None if v is None else max(0, min(60, v))


class TemplateOut(TemplateIn):
    id: str

    @field_validator("subtasks", mode="before")
    @classmethod
    def parse_subtasks(cls, v):
        if isinstance(v, str):
            try:
                v = json.loads(v or "[]")
            except ValueError:
                v = []
        return v

    class Config:
        from_attributes = True


class TemplateApplyIn(AssignmentIn):
    """The assignment to create; fields left at their defaults are filled from the template."""
    class_id: str


# ---------- Daily planner ----------

_HHMM = re.compile(r"^([01]\d|2[0-3]):[0-5]\d$")


class _BlockChecks(BaseModel):
    @field_validator("start", check_fields=False)
    @classmethod
    def validate_start(cls, v):
        if v is not None and not _HHMM.match(v):
            raise ValueError("start must be HH:MM")
        return v

    @field_validator("minutes", check_fields=False)
    @classmethod
    def validate_minutes(cls, v):
        if v is not None and not (5 <= v <= 24 * 60):
            raise ValueError("minutes must be between 5 and 1440")
        return v


class WorkBlockIn(_BlockChecks):
    date: datetime.date
    start: str
    minutes: int = 60
    assignment_id: Optional[str] = None
    title: str = ""
    done: bool = False


class WorkBlockUpdate(_BlockChecks):
    date: Optional[datetime.date] = None
    start: Optional[str] = None
    minutes: Optional[int] = None
    title: Optional[str] = None
    done: Optional[bool] = None


class WorkBlockOut(BaseModel):
    id: str
    assignment_id: Optional[str]
    title: str
    date: datetime.date
    start: str
    minutes: int
    done: bool

    class Config:
        from_attributes = True


class AssignmentFileOut(BaseModel):
    id: str
    assignment_id: str
    filename: str
    content_type: str
    size: int
    created_at: datetime.datetime

    class Config:
        from_attributes = True


class StudyPlanIn(BaseModel):
    take_date: datetime.date  # the day you'll take the test (no later than its due date)
    start_date: datetime.date  # first day you could study
    sessions: int = 5
    minutes: int = 45
    topics: list[str] = []
    window_start: Optional[datetime.date] = None
    skip_weekdays: list[int] = []  # 0 = Monday ... 6 = Sunday
    today: Optional[datetime.date] = None  # the browser's date, so plans never land in the past

    @field_validator("sessions")
    @classmethod
    def clamp_sessions(cls, v):
        return max(1, min(v, 30))

    @field_validator("minutes")
    @classmethod
    def clamp_minutes(cls, v):
        return max(5, min(v, 600))


class StudySessionPreview(BaseModel):
    date: datetime.date
    title: str


class StudyPlanPreview(BaseModel):
    take_date: datetime.date
    sessions: list[StudySessionPreview]


class RespreadIn(BaseModel):
    skip_weekdays: list[int] = []
    today: Optional[datetime.date] = None


class AssignmentsChanged(BaseModel):
    assignments: list[AssignmentOut] = []
    deleted: list[str] = []


# ---------- Lecture recordings ----------

RECORDING_KINDS = {"lecture", "review", "other"}


class RecordingIn(BaseModel):
    class_id: Optional[str] = None
    title: str = ""
    kind: str = "lecture"
    date: datetime.date

    @field_validator("kind")
    @classmethod
    def _kind(cls, v):
        if v not in RECORDING_KINDS:
            raise ValueError("kind must be lecture, review or other")
        return v


class RecordingUpdate(BaseModel):
    class_id: Optional[str] = None  # sending null moves it to "no class"
    title: Optional[str] = None
    kind: Optional[str] = None
    date: Optional[datetime.date] = None
    speaker_names: Optional[dict[str, str]] = None
    marks: Optional[list[float]] = None
    summary_md: Optional[str] = None  # your own edit of the summary

    @field_validator("kind")
    @classmethod
    def _kind(cls, v):
        if v is not None and v not in RECORDING_KINDS:
            raise ValueError("kind must be lecture, review or other")
        return v


class PartIn(BaseModel):
    source: str = "upload"  # upload, mac, iphone, android, windows
    original_name: str = ""
    content_type: str = ""
    started_at: Optional[datetime.datetime] = None


class PartFinishIn(BaseModel):
    duration_sec: Optional[float] = None


class TranscriptLineIn(BaseModel):
    start: float
    end: float
    speaker: str = ""
    text: str


class LineFix(BaseModel):
    was: str  # the text you were looking at, so a transcript that changed meanwhile isn't overwritten
    text: str = Field(max_length=5000)


class WordsFix(BaseModel):
    find: str = Field(min_length=1, max_length=300)
    replace: str = Field(min_length=1, max_length=300)


class TranscriptIn(BaseModel):
    lines: list[TranscriptLineIn]
    processing_sec: float = 0
    duration_sec: Optional[float] = None


class ProgressIn(BaseModel):
    progress: int


class FailIn(BaseModel):
    error: str = ""
