import datetime
from typing import Optional
from pydantic import BaseModel, field_validator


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
    color: str = "#6366f1"
    archived: Optional[bool] = None  # left out = unchanged


class ClassOut(ClassIn):
    id: str
    owner_id: str
    archived: bool = False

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

    @field_validator("type")
    @classmethod
    def validate_type(cls, v):
        allowed = {"homework", "reading", "exam", "project", "quiz", "other"}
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


class SeriesUpdate(BaseModel):
    """Fields copied to every later assignment in a series (dates stay as they are)."""
    title: Optional[str] = None
    type: Optional[str] = None
    description: Optional[str] = None
    due_time: Optional[str] = None
    points: Optional[str] = None


class AssignmentFileOut(BaseModel):
    id: str
    assignment_id: str
    filename: str
    content_type: str
    size: int
    created_at: datetime.datetime

    class Config:
        from_attributes = True
