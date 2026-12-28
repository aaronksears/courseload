"""Progress that fills in by itself from an assignment's checklist.

An assignment with at least one checklist item (or study session) gets its progress from the share of items
ticked, and its status follows the same rules as the progress slider: above 0% is in
progress, 100% is done, and dropping below 100% from done goes back to in progress.
"""
from . import models


def progress_items(a: models.Assignment) -> list[bool]:
    """Done flags of everything that counts toward this assignment's progress:
    its checklist items plus, for an exam with a study plan, its review sessions."""
    return [s.done for s in a.subtasks] + [s.status == "done" for s in a.study_sessions]


def recompute_progress(a: models.Assignment) -> None:
    items = progress_items(a)
    if not items:
        return
    pct = round(100 * sum(items) / len(items))
    a.progress = pct
    if pct == 100:
        a.status = "done"
    elif pct > 0 or a.status == "done":
        a.status = "in_progress"


def apply_status_to_items(a: models.Assignment, status: str) -> None:
    """Marking the whole assignment done ticks every item; back to not started unticks them."""
    if status == "done":
        for s in a.subtasks:
            s.done = True
        if a.subtasks:
            a.progress = 100
    elif status == "not_started":
        for s in a.subtasks:
            s.done = False
        if a.subtasks:
            a.progress = 0


def restore_items(a: models.Assignment, done_ids: list[str]) -> None:
    """Undoing a status change puts the checklist back exactly as it was."""
    for s in a.subtasks:
        s.done = s.id in done_ids
    items = progress_items(a)
    if items:
        a.progress = round(100 * sum(items) / len(items))
