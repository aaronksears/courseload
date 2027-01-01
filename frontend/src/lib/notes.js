// Notes: saving as you type without losing anything, the formatting buttons, and how
// lists are grouped. No JSX and no app imports here, so `npm test` can check it.
import { toggleInline } from "./noteText.js";

const PREFIX = "courseload.note.";

// This browser's name for its saves, so the server can tell a save sent twice from a clash.
export function clientId(storage) {
  try {
    let id = storage.getItem("courseload.noteClient");
    if (!id) {
      id = `web-${Math.random().toString(36).slice(2, 12)}`;
      storage.setItem("courseload.noteClient", id);
    }
    return id;
  } catch {
    return "";
  }
}

export const draftKey = (userId, noteId) => `${PREFIX}${userId}.${noteId}`;

export function readDraft(storage, key) {
  try {
    const d = JSON.parse(storage.getItem(key) || "null");
    return d && typeof d.body === "string" ? d : null;
  } catch {
    return null;
  }
}

export function writeDraft(storage, key, draft) {
  try {
    if (draft) storage.setItem(key, JSON.stringify(draft));
    else storage.removeItem(key);
    return true;
  } catch {
    return false; // storage is full or turned off
  }
}

// [{ key, id, body, base }] for typing that never reached the server.
export function listDrafts(storage, userId) {
  const out = [];
  const start = `${PREFIX}${userId}.`;
  for (let i = 0; i < (storage?.length || 0); i++) {
    const key = storage.key(i);
    if (!key?.startsWith(start)) continue;
    const d = readDraft(storage, key);
    if (d) out.push({ key, id: key.slice(start.length), ...d });
  }
  return out;
}

const RETRY = [3000, 10000, 30000];

/* Saves one note as it's typed. Every change is kept in `storage` first, and stays there until the
 * server has it. One save is in flight at a time. `send(id, { body, base_rev })` returns the server's
 * { note, copy }. When the note was changed somewhere else too, the server keeps this text as a
 * separate copy, and typing carries on in that copy. */
export class NoteSaver {
  constructor({ userId, note, storage, send, onState, onSwitch, delay = 800, timers = globalThis }) {
    Object.assign(this, { userId, storage, send, onState, onSwitch, delay });
    this.setTimer = (fn, ms) => timers.setTimeout(fn, ms);
    this.clearTimer = (t) => timers.clearTimeout(t);
    this.fails = 0;
    this.use(note);
    const draft = readDraft(storage, this.key);
    if (draft && draft.body !== note.body) {
      this.body = draft.body;
      this.base = draft.base;
      this.schedule(0);
    } else {
      writeDraft(storage, this.key, null);
    }
  }

  use(note) {
    this.id = note.id;
    this.key = draftKey(this.userId, note.id);
    this.saved = note.body;
    this.body = note.body;
    this.base = note.body_rev;
  }

  get dirty() {
    return this.body !== this.saved;
  }

  change(body) {
    this.body = body;
    if (!this.dirty && !this.sending) {
      this.clearTimer(this.timer);
      writeDraft(this.storage, this.key, null);
      this.onState("saved");
      return;
    }
    this.kept = writeDraft(this.storage, this.key, { body, base: this.base });
    this.onState("typing");
    this.schedule(this.delay);
  }

  schedule(ms) {
    this.clearTimer(this.timer);
    this.timer = this.setTimer(() => this.flush(), ms);
  }

  async flush() {
    this.clearTimer(this.timer);
    if (this.sending) return this.sending;
    if (!this.dirty) return undefined;
    this.sending = this.push();
    try {
      await this.sending;
    } finally {
      this.sending = null;
    }
    if (this.dirty && !this.blocked && !this.fails) this.schedule(this.closed ? 0 : this.delay);
    return undefined;
  }

  async push() {
    const body = this.body;
    this.onState("saving");
    let r;
    try {
      r = await this.send(this.id, { body, base_rev: this.base });
    } catch (err) {
      const status = err?.response?.status;
      this.blocked = status >= 400 && status < 500 && status !== 401 && status !== 408 && status !== 429;
      this.onState("failed", { kept: this.kept !== false, message: this.blocked ? err.response.data?.detail : null });
      if (!this.blocked) this.schedule(RETRY[Math.min(this.fails++, RETRY.length - 1)]);
      return;
    }
    this.fails = 0;
    this.blocked = false;
    const typedSince = this.body !== body ? this.body : null;
    const note = r.copy || r.note;
    if (r.copy) {
      writeDraft(this.storage, this.key, null);
      this.use(note);
      this.onSwitch?.(r.copy, r.note);
    } else {
      this.saved = note.body;
      this.base = note.body_rev;
      if (typedSince === null) this.body = note.body;
    }
    if (typedSince !== null) this.body = typedSince;
    this.kept = writeDraft(this.storage, this.key, this.dirty ? { body: this.body, base: this.base } : null);
    this.onState(this.dirty ? "typing" : "saved", { note });
  }

  // The note as the server has it now. Taken only when nothing here is unsaved.
  refresh(note) {
    if (note.id !== this.id || this.dirty || this.sending || note.body_rev <= this.base) return false;
    this.use(note);
    return true;
  }

  close() {
    this.closed = true;
    return this.flush();
  }
}

// ---------- formatting ----------

const LINE = { heading: "## ", bullet: "- ", number: "1. ", task: "- [ ] " };
const ANY_LINE = /^(\s*)(?:#{1,6} |- \[[ xX]\] |[-*+] |\d+[.)] )/;

// What a formatting button does to the text: { text, start, end } with the new selection.
export function format(text, start, end, kind, color) {
  if (kind === "bold" || kind === "italic" || kind === "highlight") return toggleInline(text, start, end, kind, color);
  const from = text.lastIndexOf("\n", start - 1) + 1;
  const to = text.indexOf("\n", end) === -1 ? text.length : text.indexOf("\n", end);
  const lines = text.slice(from, to).split("\n");
  const has = (l) => (kind === "number" ? /^\s*\d+[.)] /.test(l) : kind === "task" ? /^\s*- \[[ xX]\] /.test(l)
    : kind === "heading" ? /^#{1,6} /.test(l) : /^\s*[-*+] (?!\[[ xX]\] )/.test(l));
  const used = lines.filter((l) => l.trim());
  const off = used.length > 0 && used.every(has);
  let n = 0;
  const next = lines.map((l) => {
    if (!l.trim() && lines.length > 1) return l;
    const bare = l.replace(ANY_LINE, "$1");
    if (off) return bare;
    const indent = kind === "heading" ? "" : /^\s*/.exec(bare)[0];
    n += 1;
    return indent + (kind === "number" ? `${n}. ` : LINE[kind]) + bare.trimStart();
  });
  const body = next.join("\n");
  const out = text.slice(0, from) + body + text.slice(to);
  if (start === end) {
    const at = Math.max(from, start + body.length - (to - from));
    return { text: out, start: at, end: at };
  }
  return { text: out, start: from, end: from + body.length };
}

// Enter at the end of a list line starts the next item; on an empty item it ends the list. Null = a plain Enter.
export function continueList(text, at) {
  const from = text.lastIndexOf("\n", at - 1) + 1;
  const line = text.slice(from, at);
  const m = /^(\s*)(- \[[ xX]\] |[-*+] |(\d+)([.)]) )(.*)$/.exec(line);
  if (!m) return null;
  if (!m[5].trim()) return { text: text.slice(0, from) + text.slice(at), at: from };
  const mark = m[3] ? `${Number(m[3]) + 1}${m[4]} ` : m[2].startsWith("- [") ? "- [ ] " : m[2];
  const add = `\n${m[1]}${mark}`;
  return { text: text.slice(0, at) + add + text.slice(at), at: at + add.length };
}

// ---------- lists ----------

// A lecture note you renamed shows its own name; one named by CourseLoad shows its lecture number.
export function noteTitle(n) {
  if (n.kind !== "lecture" || !n.title.startsWith(n.date)) return n.title;
  return n.number ? `Lecture ${n.number}` : "Lecture notes";
}

/* A class's notes in two lists: { own, lectures, blank }. `lectures` has the ones worth showing first:
 * with writing in them, or for today or the next class. `blank` counts the rest. Handwriting counts as writing. */
export function splitNotes(notes, today, showAll = false, drawings = []) {
  const drawn = new Set(drawings.filter((d) => d.kind === "lecture" && !d.blank).map((d) => d.date));
  const byDate = (a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : a.title.localeCompare(b.title));
  const lectures = notes.filter((n) => n.kind === "lecture").sort(byDate);
  const next = lectures.find((n) => n.date >= today)?.date;
  const keep = (n) => n.written || drawn.has(n.date) || n.date === next;
  const shown = lectures.filter((n) => showAll || keep(n));
  return {
    own: notes.filter((n) => n.kind !== "lecture").sort((a, b) => (a.updated_at < b.updated_at ? 1 : -1)),
    lectures: shown,
    blank: lectures.length - lectures.filter(keep).length,
    next,
  };
}

// The notes of one semester: [{ classId, notes, drawings }] by class name, then General (classId null).
export function groupByClass(notes, classes, term, drawings = []) {
  const mine = notes.filter((n) => n.term === term);
  const drawn = drawings.filter((d) => d.term === term && d.kind !== "file");
  const ids = [...new Set([...mine, ...drawn].map((n) => n.class_id).filter(Boolean))];
  const name = (id) => classes.find((c) => c.id === id)?.name || "";
  return [...ids.sort((a, b) => name(a).localeCompare(name(b))), null]
    .map((classId) => ({ classId, notes: mine.filter((n) => (n.class_id || null) === classId), drawings: drawn.filter((d) => (d.class_id || null) === classId) }))
    .filter((g) => g.classId || g.notes.length || g.drawings.length);
}
