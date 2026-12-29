"""The to-do list: things outside school. Each person sees only their own."""
import datetime
from typing import Literal, Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, field_validator
from sqlalchemy import func
from sqlalchemy.orm import Session

from .. import auth, models
from ..database import get_db

router = APIRouter(prefix="/api/todos", tags=["todos"])
Status = Literal["not_started", "in_progress", "done"]


def _title(v: str) -> str:
    v = " ".join(v.split())
    if not v:
        raise ValueError("Type what you need to do.")
    if len(v) > 300:
        raise ValueError("Keep it under 300 characters.")
    return v


class TodoIn(BaseModel):
    title: str
    date: Optional[datetime.date] = None
    status: Status = "not_started"
    _check = field_validator("title")(_title)


class TodoUpdate(BaseModel):
    """Only the fields sent are changed; a null date clears it."""
    title: str = ""
    date: Optional[datetime.date] = None
    status: Status = "not_started"
    _check = field_validator("title")(_title)


class TodoOut(BaseModel):
    id: str
    title: str
    date: Optional[datetime.date]
    status: str

    class Config:
        from_attributes = True


def _owned(todo_id: str, db: Session, user: models.User) -> models.Todo:
    t = db.query(models.Todo).filter(models.Todo.id == todo_id, models.Todo.owner_id == user.id).first()
    if not t:
        raise HTTPException(status_code=404, detail="To-do not found")
    return t


@router.get("", response_model=list[TodoOut])
def list_todos(user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return db.query(models.Todo).filter(models.Todo.owner_id == user.id).order_by(models.Todo.position, models.Todo.created_at).all()


@router.post("", response_model=TodoOut)
def create_todo(payload: TodoIn, user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    last = db.query(func.max(models.Todo.position)).filter(models.Todo.owner_id == user.id).scalar()
    t = models.Todo(owner_id=user.id, position=(last or 0) + 1, **payload.model_dump())
    db.add(t)
    db.commit()
    return t


class TodoOrder(BaseModel):
    ids: list[str]


@router.put("/order", response_model=list[TodoOut])
def order_todos(payload: TodoOrder, user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Saves the order they were dragged into. Any not named (added on another device meanwhile) go last."""
    todos = list_todos(user, db)
    place = {todo_id: i for i, todo_id in enumerate(payload.ids)}
    todos.sort(key=lambda t: place.get(t.id, len(place)))
    for i, t in enumerate(todos):
        t.position = i
    db.commit()
    return todos


@router.put("/{todo_id}", response_model=TodoOut)
def update_todo(todo_id: str, payload: TodoUpdate, user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    t = _owned(todo_id, db, user)
    for key, value in payload.model_dump(exclude_unset=True).items():
        setattr(t, key, value)
    db.commit()
    return t


@router.delete("/{todo_id}")
def delete_todo(todo_id: str, user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    db.delete(_owned(todo_id, db, user))
    db.commit()
    return {"ok": True}
