"""Export lectures as an Obsidian vault: a zip of linked Markdown notes.

    CourseLoad/
      Biology 210/
        Biology 210.md                     the class: topics by emphasis, every lecture
        Lectures/2027-01-06 Cell structure.md   summary, topic links, optional transcript
        Topics/Mitosis.md                  what it is, related topics, every lecture moment

Notes link to each other with [[wikilinks]], so Obsidian's graph view draws the
class's concept map. Times link back to the lecture in CourseLoad.
"""
from __future__ import annotations

import io
import re
import zipfile

from sqlalchemy.orm import Session

from . import models, topics
from .transcript_export import clock, to_text

ROOT = "CourseLoad"
NO_CLASS = "Other sessions"


def safe(name: str) -> str:
    """A file name Obsidian can link to: no [ ] # ^ | \\ / : and friends."""
    s = re.sub(r'[\[\]#^|\\/:*?"<>\r\n]+', " ", name or "")
    s = re.sub(r"\s+", " ", s).strip().strip(".")
    return s[:120] or "Untitled"


def lecture_name(r: models.Recording) -> str:
    return safe(f"{r.date.isoformat()} {r.title or 'Untitled'}")


def _yaml(v: str) -> str:
    return '"' + str(v).replace("\\", "\\\\").replace('"', '\\"') + '"'


def _tag(name: str) -> str:
    return re.sub(r"[^\w/-]+", "-", name.lower()).strip("-") or "topic"


class Vault:
    def __init__(self, base_url: str, transcripts: bool):
        self.base = base_url.rstrip("/")
        self.transcripts = transcripts
        self.files: dict[str, str] = {}

    def link_time(self, rec_id: str, sec: float) -> str:
        return f"[{clock(sec)}]({self.base}/recordings/{rec_id}?t={int(sec)})" if self.base else f"[{clock(sec)}]"

    def add_class(self, db: Session, owner_id: str, klass: models.ClassModel | None) -> None:
        folder = f"{ROOT}/{safe(klass.name) if klass else NO_CLASS}"
        cname = safe(klass.name) if klass else NO_CLASS
        q = db.query(models.Recording).filter(models.Recording.owner_id == owner_id,
                                              models.Recording.class_id == (klass.id if klass else None))
        recs = sorted(q.all(), key=lambda r: (r.date, r.created_at))
        recs = [r for r in recs if (r.summary_md or "").strip() or r.topic_tags or any(p.lines for p in r.parts)]
        if not recs:
            return
        ov = topics.overview(db, owner_id, klass.id if klass else None)
        tnames = {t["id"]: safe(t["name"]) for t in ov["topics"]}
        used_names: dict[str, str] = {}
        for r in recs:
            n = lecture_name(r)
            if n in used_names.values():
                n = f"{n} ({r.id[:4]})"
            used_names[r.id] = n

        def tlink(tid: str) -> str:
            return f"[[{folder}/Topics/{tnames[tid]}|{tnames[tid]}]]"

        def llink(rid: str) -> str:
            return f"[[{folder}/Lectures/{used_names[rid]}|{used_names[rid]}]]"

        # Lectures
        for r in recs:
            tags = sorted(r.topic_tags, key=lambda g: (-(g.emphasis or 0), g.position or 0))
            fm = ["---", f"class: {_yaml(klass.name if klass else '')}", f"date: {r.date.isoformat()}",
                  f"type: {r.kind}", f"courseload: {_yaml(self.base + '/recordings/' + r.id if self.base else r.id)}"]
            if tags:
                fm.append("tags: [" + ", ".join(_tag(g.topic.name) for g in tags) + "]")
            fm.append("---")
            body = [f"# {r.title or 'Untitled'}", "", f"Class: [[{folder}/{cname}|{cname}]] · {r.date.strftime('%A, %B %-d, %Y')}", ""]
            if tags:
                body += ["## Topics", ""]
                for g in tags:
                    if g.topic_id not in tnames:
                        continue
                    first = topics.moments_of(g)
                    when = " · " + self.link_time(r.id, first[0]["t"]) if first else ""
                    body.append(f"- {tlink(g.topic_id)} {'★' * (g.emphasis or 0)}{when}" + (f" · {g.why}" if g.why else ""))
                body.append("")
            if (r.summary_md or "").strip():
                summary = re.sub(r"\[(\d+:\d{2}(?::\d{2})?)\](?!\()",
                                 lambda m: self.link_time(r.id, topics.parse_time(m.group(1)) or 0), r.summary_md.strip())
                body += ["## Summary", "", summary, ""]
            if self.transcripts and any(p.lines for p in r.parts):
                import json
                text = to_text(r, json.loads(r.speaker_names or "{}"))
                body += ["## Transcript", "", "> [!note]- Full transcript", ""]
                body += ["> " + line if line else ">" for line in text.splitlines()]
                body.append("")
            self.files[f"{folder}/Lectures/{used_names[r.id]}.md"] = "\n".join(fm + [""] + body)

        # Topics
        neighbors: dict[str, list] = {}
        for ln in ov["links"]:
            neighbors.setdefault(ln["a"], []).append((ln["b"], ln["how"]))
            neighbors.setdefault(ln["b"], []).append((ln["a"], ln["how"]))
        for t in ov["topics"]:
            fm = ["---", f"class: {_yaml(klass.name if klass else '')}", f"emphasis: {t['level']}",
                  f"minutes: {t['minutes']}", f"lectures: {len(t['lectures'])}", f"tags: [topic, {_tag(cname)}]", "---"]
            body = [f"# {t['name']}", ""]
            if t["description"]:
                body += [t["description"], ""]
            meter = "▰" * round(t["level"] / 10) + "▱" * (10 - round(t["level"] / 10))
            body += [f"Emphasis: {meter} {t['level']}/100 · about {round(t['minutes'])} min over {len(t['lectures'])} "
                     f"lecture{'s' if len(t['lectures']) != 1 else ''}" + (" · tied to a test" if t["exam"] else ""), ""]
            rel = [(o, how) for o, how in neighbors.get(t["id"], []) if o in tnames]
            if rel:
                body += ["## Related", ""] + [f"- {tlink(o)}" + (f" ({how})" if how else "") for o, how in rel] + [""]
            body += ["## In lectures", ""]
            for lec in t["lectures"]:
                if lec["recording_id"] not in used_names:
                    continue
                body.append(f"- {llink(lec['recording_id'])} {'★' * lec['emphasis']}" + (f" · {lec['why']}" if lec["why"] else ""))
                for m in lec["moments"]:
                    body.append(f"    - {self.link_time(lec['recording_id'], m['t'])} {m['note']}")
            body.append("")
            self.files[f"{folder}/Topics/{tnames[t['id']]}.md"] = "\n".join(fm + [""] + body)

        # Class index
        body = [f"# {cname}", ""]
        if klass and klass.professor:
            body += [f"Professor: {klass.professor}", ""]
        if ov["topics"]:
            body += ["## Topics, most stressed first", ""]
            for t in ov["topics"]:
                body.append(f"- {tlink(t['id'])} · {t['level']}/100" + (" · on a test" if t["exam"] else ""))
            body.append("")
        body += ["## Lectures", ""] + [f"- {llink(r.id)}" for r in recs] + [""]
        self.files[f"{folder}/{cname}.md"] = "\n".join(body)

    def zip_bytes(self) -> bytes:
        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as z:
            for path, text in sorted(self.files.items()):
                z.writestr(path, text)
        return buf.getvalue()


def build(db: Session, user: models.User, class_ids: list[str | None], base_url: str, transcripts: bool) -> Vault:
    v = Vault(base_url, transcripts)
    for cid in class_ids:
        klass = db.get(models.ClassModel, cid) if cid else None
        v.add_class(db, user.id, klass)
    return v
