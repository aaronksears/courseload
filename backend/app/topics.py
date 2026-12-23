"""Lecture topics: Claude tags each lecture with the concepts it taught, how long
each took and how strongly the professor stressed it. From those tags CourseLoad
builds a class's topic list, the emphasis meter, the concept map, the links from
assignments back to lecture moments, and the Obsidian vault.

Tagging sends the transcript (never the audio) with the class's existing topic
names, so the same concept keeps one name across the semester. It runs with the
summary when "Tag topics too" is on, or on its own from a lecture or class page.
"""
from __future__ import annotations

import json
import re
from collections import defaultdict

from sqlalchemy.orm import Session

from . import estimates, models

MAX_TOKENS = 16000
TOKENS_OUT = 4000  # the JSON plus Claude's thinking, for estimates

SYSTEM = """You tag university lecture transcripts with the concepts they teach, for the student who recorded them.
The transcript was made automatically, so expect some misheard words; fix obvious ones from context and never invent content.
The speaker who talks most is usually the professor. Times in the transcript are [m:ss] or [h:mm:ss] from the start of the recording."""

INSTRUCTIONS = """Tag this lecture with the concepts it taught, so I can browse the class by concept and see what the professor stressed most.
- List 3 to 12 topics: the specific concepts taught (like "Krebs cycle" or "Bayes' theorem"), not broad subjects, and not class logistics, announcements or small talk.
- If a concept is already in <existing_topics>, use that exact name. Otherwise give it a short name in title case.
- description: one plain sentence saying what the concept is.
- minutes: about how many minutes the lecture spent on it.
- emphasis, from 1 to 5: 1 mentioned in passing; 2 covered briefly; 3 taught properly; 4 stressed, repeated or come back to; 5 the professor said it's important or will be tested, or it took up much of the lecture.
- exam: true if the professor tied it to an exam, quiz or assignment.
- why: a few words on what made it stand out, such as "said it will be on the midterm" or "worked three examples". Leave it empty when emphasis is below 3.
- moments: 1 to 4 times where it's taught, copied from the transcript as m:ss or h:mm:ss, each with a short note on what's said there.
- connections: pairs of topics the lecture connected (from this lecture or <existing_topics>), with how in a few words, like "is a stage of" or "is used to compute"."""

SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "required": ["topics", "connections"],
    "properties": {
        "topics": {
            "type": "array",
            "items": {
                "type": "object",
                "additionalProperties": False,
                "required": ["name", "description", "minutes", "emphasis", "exam", "why", "moments"],
                "properties": {
                    "name": {"type": "string"},
                    "description": {"type": "string"},
                    "minutes": {"type": "number"},
                    "emphasis": {"type": "integer"},
                    "exam": {"type": "boolean"},
                    "why": {"type": "string"},
                    "moments": {
                        "type": "array",
                        "items": {
                            "type": "object",
                            "additionalProperties": False,
                            "required": ["time", "note"],
                            "properties": {"time": {"type": "string"}, "note": {"type": "string"}},
                        },
                    },
                },
            },
        },
        "connections": {
            "type": "array",
            "items": {
                "type": "object",
                "additionalProperties": False,
                "required": ["a", "b", "how"],
                "properties": {"a": {"type": "string"}, "b": {"type": "string"}, "how": {"type": "string"}},
            },
        },
    },
}

# How much each emphasis level counts on the meter.
EMPHASIS_WEIGHT = {1: 0.5, 2: 1.0, 3: 2.0, 4: 3.5, 5: 5.0}


# ---------- names ----------

def key_for(name: str) -> str:
    """"Cells' Membranes" and "cell membrane" are the same topic."""
    words = re.sub(r"[^\w\s]", " ", (name or "").lower().replace("'s", "")).split()
    out = []
    for w in words:
        if len(w) > 4 and w.endswith("ies"):
            w = w[:-3] + "y"
        elif len(w) > 3 and w.endswith("s") and not w.endswith("ss") and not w.endswith("us") and not w.endswith("is"):
            w = w[:-1]
        out.append(w)
    return " ".join(out)


def clean_name(name: str) -> str:
    return re.sub(r"\s+", " ", (name or "").strip().strip(".:;,"))[:80]


def parse_time(s) -> float | None:
    """"12:34", "[1:02:03]" or a number of seconds -> seconds."""
    if isinstance(s, (int, float)):
        return float(s) if s >= 0 else None
    m = re.search(r"(\d+):(\d{1,2})(?::(\d{1,2}))?", str(s or ""))
    if not m:
        return None
    a, b, c = m.group(1), m.group(2), m.group(3)
    return float(int(a) * 3600 + int(b) * 60 + int(c)) if c is not None else float(int(a) * 60 + int(b))


# ---------- prompts ----------

def class_topics(db: Session, owner_id: str, class_id: str | None) -> list[models.Topic]:
    return db.query(models.Topic).filter(models.Topic.owner_id == owner_id, models.Topic.class_id == class_id) \
        .order_by(models.Topic.created_at).all()


def build_prompt(rec: models.Recording, db: Session) -> str:
    from .summaries import transcript_text

    klass = db.get(models.ClassModel, rec.class_id) if rec.class_id else None
    about = [f"Title: {rec.title or 'Untitled'}", f"Date: {rec.date.isoformat()}"]
    if klass:
        about.insert(0, f"Class: {klass.name}")
    existing = [t for t in class_topics(db, rec.owner_id, rec.class_id)
                if any(tag.recording_id != rec.id for tag in t.tags)]
    listed = "\n".join(f"- {t.name}: {t.description}" if t.description else f"- {t.name}" for t in existing)
    return (
        "<lecture>\n" + "\n".join(about) + "\n</lecture>\n\n"
        "<existing_topics>\n" + (listed or "(none yet)") + "\n</existing_topics>\n\n"
        "<transcript>\n" + transcript_text(rec) + "\n</transcript>\n\n"
        "<instructions>\n" + INSTRUCTIONS + "\n</instructions>"
    )


def params(rec: models.Recording, db: Session, model: str) -> dict:
    return {
        "model": model,
        "max_tokens": MAX_TOKENS,
        "system": SYSTEM,
        "messages": [{"role": "user", "content": build_prompt(rec, db)}],
        "output_config": {"format": {"type": "json_schema", "schema": SCHEMA}},
    }


def estimate_tokens(rec: models.Recording, est: estimates.Estimator) -> tuple[int, int]:
    return est.tokens(estimates.chars(params(rec, est.db, ""))), est.output("topics", TOKENS_OUT)


# ---------- saving a result ----------

def _find_or_make(db: Session, owner_id: str, class_id: str | None, name: str, description: str,
                  cache: dict) -> models.Topic:
    k = key_for(name)
    if k in cache:
        return cache[k]
    t = db.query(models.Topic).filter(models.Topic.owner_id == owner_id, models.Topic.class_id == class_id,
                                      models.Topic.key == k).first()
    if not t:
        t = models.Topic(owner_id=owner_id, class_id=class_id, name=name, key=k, description=description[:400])
        db.add(t)
        db.flush()
    elif description and not t.description:
        t.description = description[:400]
    cache[k] = t
    return t


def prune(db: Session, owner_id: str) -> None:
    """Drop topics no lecture uses any more."""
    db.flush()
    used = {r[0] for r in db.query(models.RecordingTopic.topic_id)}
    for t in db.query(models.Topic).filter(models.Topic.owner_id == owner_id):
        if t.id not in used:
            db.query(models.AssignmentTopic).filter(models.AssignmentTopic.topic_id == t.id).delete()
            db.query(models.TopicPair).filter((models.TopicPair.a_id == t.id) | (models.TopicPair.b_id == t.id)).delete()
            db.delete(t)


def apply(rec: models.Recording, data: dict, db: Session) -> int:
    """Replace the lecture's tags with Claude's. Returns how many topics it has."""
    duration = sum(p.duration_sec or 0 for p in rec.parts) or None
    rec.topic_tags.clear()
    rec.topic_pairs.clear()
    db.flush()
    cache: dict = {}
    seen = set()
    for i, item in enumerate((data or {}).get("topics") or []):
        name = clean_name(item.get("name"))
        if not name or key_for(name) in seen:
            continue
        seen.add(key_for(name))
        topic = _find_or_make(db, rec.owner_id, rec.class_id, name, (item.get("description") or "").strip(), cache)
        moments = []
        for m in item.get("moments") or []:
            t = parse_time(m.get("time"))
            if t is None or (duration and t > duration + 5):
                continue
            moments.append({"t": t, "note": (m.get("note") or "").strip()[:200]})
        moments.sort(key=lambda m: m["t"])
        rec.topic_tags.append(models.RecordingTopic(
            topic=topic, position=i,
            emphasis=max(1, min(5, int(item.get("emphasis") or 2))),
            minutes=max(0.0, min(300.0, float(item.get("minutes") or 0))),
            exam=bool(item.get("exam")), why=(item.get("why") or "").strip()[:200],
            moments=json.dumps(moments[:6]),
        ))
    pairs = set()
    for c in (data or {}).get("connections") or []:
        a, b = key_for(c.get("a")), key_for(c.get("b"))
        ta = cache.get(a) or _existing(db, rec, a)
        tb = cache.get(b) or _existing(db, rec, b)
        if not ta or not tb or ta.id == tb.id:
            continue
        pair = tuple(sorted((ta.id, tb.id)))
        if pair in pairs:
            continue
        pairs.add(pair)
        rec.topic_pairs.append(models.TopicPair(a_id=pair[0], b_id=pair[1], how=(c.get("how") or "").strip()[:80]))
    rec.topics_status = "done"
    prune(db, rec.owner_id)
    return len(rec.topic_tags)


def _existing(db: Session, rec: models.Recording, key: str):
    return db.query(models.Topic).filter(models.Topic.owner_id == rec.owner_id, models.Topic.class_id == rec.class_id,
                                         models.Topic.key == key).first()


def rehome(rec: models.Recording, db: Session) -> None:
    """A recording moved to another class: move its tags to that class's topics."""
    cache: dict = {}
    for tag in rec.topic_tags:
        old = tag.topic
        if old.class_id == rec.class_id:
            continue
        tag.topic = _find_or_make(db, rec.owner_id, rec.class_id, old.name, old.description or "", cache)
    for p in rec.topic_pairs:
        for side in ("a_id", "b_id"):
            old = db.get(models.Topic, getattr(p, side))
            if old and old.class_id != rec.class_id:
                setattr(p, side, _find_or_make(db, rec.owner_id, rec.class_id, old.name, old.description or "", cache).id)
    prune(db, rec.owner_id)


# ---------- reading ----------

def moments_of(tag: models.RecordingTopic) -> list[dict]:
    try:
        return json.loads(tag.moments or "[]")
    except ValueError:
        return []


def tag_out(tag: models.RecordingTopic) -> dict:
    return {
        "topic_id": tag.topic_id, "name": tag.topic.name, "description": tag.topic.description or "",
        "emphasis": tag.emphasis, "minutes": round(tag.minutes or 0, 1), "exam": bool(tag.exam), "why": tag.why or "",
        "moments": moments_of(tag),
    }


def score(tags: list[models.RecordingTopic]) -> float:
    """How much a topic matters for studying: how strongly it was stressed, for how long,
    in how many lectures, and whether it was tied to a test."""
    s = 0.0
    for t in tags:
        s += EMPHASIS_WEIGHT.get(t.emphasis or 2, 1.0) * (1 + min(t.minutes or 0, 40) / 15)
        if t.exam:
            s += 3
    return round(s, 2)


def overview(db: Session, owner_id: str, class_id: str | None) -> dict:
    """Everything the class page's Topics tab shows: the topics ranked by emphasis, each
    with the lectures and moments that cover it, and the links for the concept map."""
    topics = class_topics(db, owner_id, class_id)
    recs = {}
    out = []
    for t in topics:
        tags = [tag for tag in t.tags if tag.recording and tag.recording.owner_id == owner_id]
        if not tags:
            continue
        lectures = []
        for tag in sorted(tags, key=lambda g: (g.recording.date, g.recording.created_at)):
            r = tag.recording
            recs[r.id] = r
            lectures.append({
                "recording_id": r.id, "title": r.title, "date": r.date, "emphasis": tag.emphasis,
                "minutes": round(tag.minutes or 0, 1), "exam": bool(tag.exam), "why": tag.why or "",
                "moments": moments_of(tag),
            })
        out.append({
            "id": t.id, "name": t.name, "description": t.description or "", "score": score(tags),
            "lectures": lectures, "minutes": round(sum(tag.minutes or 0 for tag in tags), 1),
            "exam": any(tag.exam for tag in tags), "peak": max(tag.emphasis or 0 for tag in tags),
            "first": lectures[0]["date"],
        })
    top = max((t["score"] for t in out), default=0) or 1
    for t in out:
        t["level"] = round(100 * t["score"] / top)
    out.sort(key=lambda t: (-t["score"], t["name"].lower()))
    ids = {t["id"] for t in out}
    links = defaultdict(lambda: {"count": 0, "how": ""})
    q = db.query(models.TopicPair).join(models.Recording).filter(models.Recording.owner_id == owner_id)
    for p in q:
        if p.a_id in ids and p.b_id in ids:
            ln = links[(p.a_id, p.b_id)]
            ln["count"] += 1
            ln["how"] = ln["how"] or p.how
    lectures = sorted(recs.values(), key=lambda r: (r.date, r.created_at))
    return {
        "topics": out,
        "links": [{"a": a, "b": b, **v} for (a, b), v in links.items()],
        "lectures": [{"id": r.id, "title": r.title, "date": r.date,
                      "topic_ids": [tag.topic_id for tag in r.topic_tags]} for r in lectures],
    }


# ---------- matching assignments to topics ----------

STOP = set("""a an and are as at be by for from has have how in into is it its of on or that the this to was were
what when where which who why will with you your use using each all any can do does not no yes than then there these
those their them they we our out up so if but about over under after before between both more most other some such
only own same very just also hw homework assignment assignments quiz exam test lab project reading read due chapter
chapters section sections problem problems question questions part parts week weeks submit points point page pages
complete finish write work set please note see following below above class lecture lectures""".split())


def words(text: str) -> list[str]:
    text = re.sub(r"<[^>]+>", " ", text or "")
    out = []
    for w in re.findall(r"[a-zA-Z][a-zA-Z'\-]+", text.lower()):
        w = key_for(w)
        if len(w) > 2 and w not in STOP:
            out.append(w)
    return out


def match_scores(assignment: models.Assignment, topics: list[models.Topic]) -> dict[str, float]:
    """Topic id -> how well the assignment's words match it. Words in a topic's name count
    most; a whole multi-word name found in the assignment counts most of all."""
    subtasks = " ".join(s.title for s in getattr(assignment, "subtasks", []) or [])
    text = f"{assignment.title} {assignment.description or ''} {subtasks}"
    have = set(words(text))
    flat = " " + " ".join(words(text)) + " "
    scores = {}
    for t in topics:
        name = words(t.name)
        if not name:
            continue
        s = 0.0
        hit = [w for w in name if w in have]
        s += 2.0 * len(hit) / len(name)
        if len(name) > 1 and f" {' '.join(name)} " in flat:
            s += 2.0
        desc = set(words(t.description or "")) - set(name)
        if desc:
            s += 0.6 * min(1.0, len(desc & have) / 3)
        if s >= 1.2:
            scores[t.id] = round(s, 2)
    return scores


def lecture_links(db: Session, assignment: models.Assignment) -> dict:
    """The lecture moments for an assignment: topics you or Claude picked, topics whose
    names match its words, and the lectures just before it's due."""
    import datetime

    topics = class_topics(db, assignment.owner_id, assignment.class_id)
    by_id = {t.id: t for t in topics}
    chosen = db.query(models.AssignmentTopic).filter(models.AssignmentTopic.assignment_id == assignment.id).all()
    hidden = {c.topic_id for c in chosen if c.source == "hidden"}
    picked = {c.topic_id: c.source for c in chosen if c.source != "hidden" and c.topic_id in by_id}
    auto = {k: v for k, v in match_scores(assignment, topics).items() if k not in hidden and k not in picked}
    rows = []
    for tid, src in list(picked.items()) + [(k, "match") for k in sorted(auto, key=lambda k: -auto[k])[:6]]:
        t = by_id[tid]
        tags = sorted(t.tags, key=lambda g: (g.recording.date, g.recording.created_at))
        rows.append({
            "id": t.id, "name": t.name, "description": t.description or "", "source": src,
            "score": score(t.tags),
            "lectures": [{"recording_id": g.recording_id, "title": g.recording.title, "date": g.recording.date,
                          "emphasis": g.emphasis, "exam": bool(g.exam), "moments": moments_of(g)} for g in tags],
        })
    due = assignment.due_date
    recent = db.query(models.Recording).filter(
        models.Recording.owner_id == assignment.owner_id, models.Recording.class_id == assignment.class_id,
        models.Recording.date <= due, models.Recording.date >= due - datetime.timedelta(days=14),
    ).order_by(models.Recording.date.desc()).limit(6).all()
    return {
        "topics": rows,
        "recent": [{"recording_id": r.id, "title": r.title, "date": r.date,
                    "topics": [g.topic.name for g in sorted(r.topic_tags, key=lambda g: -(g.emphasis or 0))[:4]]}
                   for r in recent],
        "all_topics": [{"id": t.id, "name": t.name} for t in sorted(topics, key=lambda t: t.name.lower()) if t.tags],
        "hidden": sorted(hidden),
    }


MATCH_SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "required": ["topics"],
    "properties": {"topics": {"type": "array", "items": {"type": "string"}}},
}


def match_prompt(assignment: models.Assignment, topics: list[models.Topic]) -> str:
    desc = re.sub(r"<[^>]+>", " ", assignment.description or "")
    desc = re.sub(r"\s+", " ", desc).strip()[:6000]
    subtasks = "\n".join(f"- {s.title}" for s in getattr(assignment, "subtasks", []) or [])
    listed = "\n".join(f"- {t.name}: {t.description}" for t in topics)
    return (
        f"<assignment>\nTitle: {assignment.title}\nType: {assignment.type}\nDue: {assignment.due_date.isoformat()}\n"
        f"Description: {desc or '(none)'}\n" + (f"Checklist:\n{subtasks}\n" if subtasks else "") + "</assignment>\n\n"
        f"<topics>\n{listed}\n</topics>\n\n"
        "Which of these lecture topics would help most with this assignment? Return their names exactly as listed, "
        "most useful first, at most 6. Return an empty list if none clearly fit."
    )


def match_tokens(assignment: models.Assignment, topics: list[models.Topic], est: estimates.Estimator) -> tuple[int, int]:
    size = len(match_prompt(assignment, topics)) + len(json.dumps(MATCH_SCHEMA))
    return est.tokens(size), est.output("match", 1200)
