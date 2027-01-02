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
    def __init__(self, base_url: str, transcripts: bool, roots: dict[str, str] | None = None):
        self.base = base_url.rstrip("/")
        self.roots = roots  # {class id: folder}, for notes that go inside a class's own folder
        self.meetings: dict[str, list[dict]] = {}  # {class id: its lecture notes}, with roots
        self.transcripts = transcripts
        self.files: dict[str, str] = {}

    def link_time(self, rec_id: str, sec: float) -> str:
        return f"[{clock(sec)}]({self.base}/recordings/{rec_id}?t={int(sec)})" if self.base else f"[{clock(sec)}]"

    def add_class(self, db: Session, owner_id: str, klass: models.ClassModel | None) -> None:
        folder = self.roots[klass.id] if self.roots else f"{ROOT}/{safe(klass.name) if klass else NO_CLASS}"
        cname = safe(klass.name) if klass else NO_CLASS
        q = db.query(models.Recording).filter(models.Recording.owner_id == owner_id,
                                              models.Recording.class_id == (klass.id if klass else None))
        recs = sorted(q.all(), key=lambda r: (r.date, r.created_at))
        recs = [r for r in recs if (r.summary_md or "").strip() or r.topic_tags or any(p.lines for p in r.parts)]
        mine = self.meetings.get(klass.id, []) if klass else []
        if not recs and not mine:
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
            my_note = next((m for m in mine if m["date"] == r.date), None)
            body = [f"# {r.title or 'Untitled'}", "", f"Class: [[{folder}/{cname}|{cname}]] · {r.date:%A, %B} {r.date.day}, {r.date.year}", ""]
            if my_note:
                body += [f"My notes: [[{my_note['link']}|{my_note['title']}]]", ""]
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
        if recs or not self.roots:
            body += ["## Lectures", ""] + [f"- {llink(r.id)}" for r in recs] + [""]
        if mine:
            body += ["## My lecture notes", ""]
            body += [f"- {'Lecture ' + str(m['number']) if m['number'] else 'Not on the schedule'}: [[{m['link']}|{m['title']}]]"
                     for m in mine] + [""]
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


def build_folders(db: Session, user: models.User, folders: list[dict], base_url: str, transcripts: bool) -> Vault:
    """The same notes, but inside each class's own folder (notes.layout), next to the notes you write."""
    from . import notes

    v = Vault(base_url, transcripts, {f["class_id"]: f"{f['path']}/{ROOT}" for f in folders})
    paths = {f["id"]: f["path"] for f in folders}
    numbered = notes.numbers(db, user.id)
    for n in db.query(models.Note).filter(models.Note.owner_id == user.id, models.Note.kind == "lecture",
                                          models.Note.deleted_at.is_(None)).order_by(models.Note.date, models.Note.path):
        if n.folder_id in paths and n.class_id:
            v.meetings.setdefault(n.class_id, []).append({
                "date": n.date, "number": numbered.get((n.class_id, n.date)), "title": notes.title_of(n.path),
                "link": f"{paths[n.folder_id]}/{n.path[:-3]}"})
    for f in folders:
        klass = db.get(models.ClassModel, f["class_id"])
        if klass:
            v.add_class(db, user.id, klass)
    return v


def _as_text(s: str) -> str:
    """Read handwriting, kept from turning into links or headings."""
    s = s.replace("[[", "[ [").replace("```", "` ` `")
    return re.sub(r"^(\s*)(#|>|---)", r"\1\\\2", s, flags=re.M).strip()


def add_handwriting(db: Session, user: models.User, v: Vault, folders: list[dict]) -> dict[str, dict[str, dict]]:
    """A note for each handwritten page, in its class's (or semester's) CourseLoad/Handwriting folder.
    Returns {folder id: {path: {id, rev}}}: the PDF each one shows, which the Mac fetches itself. Those have a
    folder of their own, so each page is listed once. The note is the one with the links and the words."""
    from . import drawings

    classes = {f["class_id"]: f for f in folders if f["kind"] == "class"}
    terms = {f["term"]: f for f in folders if f["kind"] == "term"}
    pdfs: dict[str, dict[str, dict]] = {}
    listed: dict[str, list[str]] = {}
    taken: set[str] = set()
    for d in drawings.pages(db, user.id):
        f = classes.get(d.class_id) if d.class_id else terms.get(d.term or "")
        if f is None:
            continue
        name = safe(drawings.name_of(db, d))
        base, n = f"{ROOT}/Handwriting/{name}", 2
        where = f"{f['path']}/{base}"
        while where.casefold() in taken:
            base = f"{ROOT}/Handwriting/{name} ({n})"
            where, n = f"{f['path']}/{base}", n + 1
        taken.add(where.casefold())
        klass = db.get(models.ClassModel, d.class_id) if d.class_id else None
        cname = safe(klass.name) if klass else ""
        index = f"{f['path']}/{ROOT}/{cname}"
        about = f"{d.date:%A, %B} {d.date.day}, {d.date.year}"
        if klass:
            about = (f"[[{index}|{cname}]]" if f"{index}.md" in v.files else cname) + " · " + about
        body = ["---"] + ([f"class: {_yaml(klass.name)}"] if klass else []) + [f"date: {d.date.isoformat()}", "type: handwriting", "---", "",
                f"# {base.rsplit('/', 1)[-1]}", "", about, ""]
        typed = next((m for m in v.meetings.get(d.class_id, []) if m["date"] == d.date), None) if d.kind == "lecture" else None
        if typed:
            body += [f"My notes: [[{typed['link']}|{typed['title']}]]", ""]
        pdf = f"{ROOT}/Handwriting/PDFs/{base.rsplit('/', 1)[-1]}.pdf"
        body += [f"![[{f['path']}/{pdf}]]", ""]
        if (d.text or "").strip():
            body += ["## Text", "", _as_text(d.text), ""]
        v.files[f"{where}.md"] = "\n".join(body)
        pdfs.setdefault(f["id"], {})[pdf] = {"id": d.id, "rev": d.ink_rev}
        if klass and f"{index}.md" in v.files:
            listed.setdefault(f"{index}.md", []).append(f"- [[{where}|{base.rsplit('/', 1)[-1]}]]")
    for path, lines in listed.items():
        v.files[path] += "\n".join(["", "## Handwriting", ""] + lines + [""])
    return pdfs
