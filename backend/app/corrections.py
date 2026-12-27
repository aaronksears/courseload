"""Fixing typos in a transcript, one line at a time or the same words everywhere in a lecture.

The machine's own words are kept in TranscriptLine.original the first time a line changes, so any
line can be put back. Search follows edits by itself (the triggers in database.py).
"""
import re

from . import models

MAX_WORDS = 6  # a longer change is a rewrite, not a word to look for elsewhere
EDGES = ".,;:!?\"'()[]…“”‘’"


def tidy(text: str) -> str:
    return " ".join((text or "").split())


def set_text(line: models.TranscriptLine, text: str) -> None:
    """Change a line, remembering what the machine heard. Going back to that forgets the change."""
    if text == line.text:
        return
    if line.original is None:
        line.original = line.text
    line.text = text
    if line.text == line.original:
        line.original = None


def changed_words(before: str, after: str) -> tuple[str, str] | None:
    """What was replaced with what ("mitosus", "mitosis"), when an edit changed one short stretch."""
    a, b = before.split(), after.split()
    while a and b and a[0] == b[0]:
        a, b = a[1:], b[1:]
    while a and b and a[-1] == b[-1]:
        a, b = a[:-1], b[:-1]
    # Punctuation around the words belongs to this one sentence.
    find, replace = " ".join(a).strip(EDGES), " ".join(b).strip(EDGES)
    # Very short words ("a", "is") are right in most other places.
    if len(find) < 3 or not replace or find == replace or max(len(a), len(b)) > MAX_WORDS:
        return None
    return find, replace


def _pattern(find: str, replace: str) -> re.Pattern:
    # Whole words only. When only the capitals changed, the capitals are the typo.
    flags = 0 if find.lower() == replace.lower() else re.IGNORECASE
    return re.compile(r"(?<!\w)" + r"\s+".join(map(re.escape, find.split())) + r"(?!\w)", flags)


def _swap(find: str, replace: str, text: str) -> str:
    def put(m: re.Match) -> str:
        # Keep the capital at the start of a sentence.
        up = m.group(0)[:1].isupper() and not find[:1].isupper()
        return replace[:1].upper() + replace[1:] if up else replace
    return _pattern(find, replace).sub(put, text)


def lines_with(rec: models.Recording, find: str, replace: str) -> list[models.TranscriptLine]:
    """The lines a replacement would change."""
    return [l for p in rec.parts if p.status == "transcribed" for l in p.lines
            if _swap(find, replace, l.text) != l.text]


def replace_all(rec: models.Recording, find: str, replace: str) -> int:
    lines = lines_with(rec, find, replace)
    for l in lines:
        set_text(l, _swap(find, replace, l.text))
    return len(lines)


def count_words(rec: models.Recording) -> None:
    for p in rec.parts:
        if p.status == "transcribed":
            p.words = sum(len(l.text.split()) for l in p.lines)
