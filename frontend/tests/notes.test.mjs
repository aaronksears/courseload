import test from "node:test";
import assert from "node:assert/strict";
import { NoteSaver, continueList, draftKey, forReading, format, groupByClass, listDrafts, moveCursor, noteTitle, readDraft, splitNotes } from "../src/lib/notes.js";

function memory() {
  const m = new Map();
  return { getItem: (k) => m.get(k) ?? null, setItem: (k, v) => m.set(k, v), removeItem: (k) => m.delete(k), key: (i) => [...m.keys()][i], get length() { return m.size; } };
}

// A server with one note, and an outside editor.
function server(body = "") {
  const s = { notes: { n: { id: "n", body, body_rev: 1 } }, rev: 1, down: false, lose: false, sent: 0 };
  s.edit = (text) => { s.notes.n = { ...s.notes.n, body: text, body_rev: ++s.rev, by: "obsidian" }; };
  s.send = async (id, { body: text, base_rev }) => {
    s.sent += 1;
    await null;
    if (s.down) throw new Error("no network");
    const n = s.notes[id];
    let copy = null;
    if (n.body_rev > base_rev && !(n.by === "web" && n.from === base_rev) && n.body !== text) {
      copy = s.notes.copy = { id: "copy", body: text, body_rev: ++s.rev };
    } else if (n.body !== text) {
      s.notes[id] = { id, body: text, body_rev: ++s.rev, by: "web", from: base_rev };
    }
    if (s.lose) { s.lose = false; throw new Error("answer lost"); }
    return { note: s.notes[id], copy };
  };
  return s;
}

function saver(s, storage = memory()) {
  const states = [];
  const v = new NoteSaver({ userId: "u", note: s.notes.n, storage, send: s.send, onState: (x) => states.push(x), onSwitch: (c) => { v.switched = c.id; }, delay: 1e6 });
  return Object.assign(v, { states, storage });
}
const stop = (v) => clearTimeout(v.timer);

test("typing is kept here first, then saved", async () => {
  const s = server();
  const v = saver(s);
  v.change("hello");
  assert.equal(readDraft(v.storage, draftKey("u", "n")).body, "hello");
  await v.flush();
  assert.equal(s.notes.n.body, "hello");
  assert.equal(v.storage.length, 0);
  assert.equal(v.states.at(-1), "saved");
});

test("typing with no signal survives closing the page", async () => {
  const s = server();
  const v = saver(s);
  s.down = true;
  v.change("in a basement classroom");
  await v.flush();
  stop(v);
  assert.equal(v.states.at(-1), "failed");
  assert.deepEqual(listDrafts(v.storage, "u").map((d) => d.body), ["in a basement classroom"]);
  assert.deepEqual(listDrafts(v.storage, "someone else"), []);
  s.down = false;
  const again = saver(s, v.storage);
  assert.equal(again.body, "in a basement classroom");
  await again.flush();
  assert.equal(s.notes.n.body, "in a basement classroom");
  assert.equal(v.storage.length, 0);
});

test("an answer that got lost isn't a clash", async () => {
  const s = server();
  const v = saver(s);
  s.lose = true;
  v.change("abc");
  await v.flush();
  stop(v);
  v.change("abcd");
  await v.flush();
  assert.equal(s.notes.n.body, "abcd");
  assert.equal(s.notes.copy, undefined);
});

test("changed in Obsidian too: both are kept, and typing goes on in the copy", async () => {
  const s = server("start");
  const v = saver(s);
  v.change("start, from the phone");
  s.edit("start, from Obsidian");
  const saving = v.flush();
  v.change("start, from the phone and more");
  await saving;
  await v.flush();
  assert.equal(v.switched, "copy");
  assert.equal(s.notes.n.body, "start, from Obsidian");
  assert.equal(s.notes.copy.body, "start, from the phone and more");
  assert.equal(v.storage.length, 0);
});

test("typing during a save isn't dropped", async () => {
  const s = server();
  const v = saver(s);
  v.change("a");
  const saving = v.flush();
  v.change("ab");
  await saving;
  assert.equal(v.body, "ab");
  assert.ok(v.dirty);
  await v.flush();
  assert.equal(s.notes.n.body, "ab");
});

test("Obsidian's changes appear only when nothing here is unsaved", () => {
  const s = server("one");
  const v = saver(s);
  s.edit("two");
  v.change("one!");
  assert.equal(v.refresh(s.notes.n), false);
  v.change("one");
  assert.equal(v.refresh(s.notes.n), true);
  assert.equal(v.body, "two");
  stop(v);
});

test("a save the server refuses isn't sent over and over", async () => {
  const s = server();
  const v = saver(s);
  v.send = async () => { s.sent += 1; throw { response: { status: 400, data: { detail: "too big" } } }; };
  v.change("x");
  await v.flush();
  assert.equal(s.sent, 1);
  assert.equal(readDraft(v.storage, draftKey("u", "n")).body, "x");
});

test("the cursor stays in place when text changes around it", () => {
  assert.equal(moveCursor("hello world", "hello brave world", 5), 5);
  assert.equal(moveCursor("hello world", "Oh, hello world", 11), 15);
  assert.equal(moveCursor("hello", "", 5), 0);
});

test("formatting buttons", () => {
  assert.deepEqual(format("a word", 2, 6, "bold"), { text: "a **word**", start: 4, end: 8 });
  assert.deepEqual(format("a **word**", 4, 8, "bold"), { text: "a word", start: 2, end: 6 });
  assert.deepEqual(format("a **word**", 4, 8, "italic"), { text: "a ***word***", start: 5, end: 9 });
  assert.equal(format("one\ntwo", 0, 7, "number").text, "1. one\n2. two");
  assert.equal(format("1. one\n2. two", 0, 13, "bullet").text, "- one\n- two");
  assert.equal(format("- one\n- two", 0, 11, "bullet").text, "one\ntwo");
  assert.deepEqual(format("", 0, 0, "bullet"), { text: "- ", start: 2, end: 2 });
  assert.deepEqual(format("- x", 3, 3, "heading"), { text: "## x", start: 4, end: 4 });
});

test("Enter carries a list on", () => {
  assert.deepEqual(continueList("- one", 5), { text: "- one\n- ", at: 8 });
  assert.deepEqual(continueList("9. one", 6), { text: "9. one\n10. ", at: 11 });
  assert.equal(continueList("- [x] done", 10).text, "- [x] done\n- [ ] ");
  assert.deepEqual(continueList("- one\n- ", 8), { text: "- one\n", at: 6 });
  assert.equal(continueList("plain", 5), null);
});

test("Obsidian markup reads well", () => {
  assert.equal(forReading("---\ntags: [a]\n---\n# Hi"), "# Hi");
  assert.equal(forReading("---\nnot closed"), "---\nnot closed");
  assert.equal(forReading("see [[Topics/Mitosis|Mitosis]] and ![[cell.png]]"), "see **Mitosis** and *cell.png (in Obsidian)*");
  assert.equal(forReading("- [ ] a\n- [x] b\n> [!tip] Exam\n> read"), "- ☐ a\n- ☑ b\n**Exam**\nread");
});

const N = (date, more = {}) => ({ id: date, kind: "lecture", date, title: `${date} Bio`, number: 1, written: false, class_id: "c", term: "W", ...more });

test("a class's list shows what's written and the next class", () => {
  const notes = [N("2027-01-06", { written: true }), N("2027-01-08"), N("2027-01-11"), N("2027-01-13"), N("x", { kind: "note", title: "Ideas", updated_at: "1" })];
  const r = splitNotes(notes, "2027-01-09");
  assert.deepEqual(r.lectures.map((n) => n.date), ["2027-01-06", "2027-01-11"]);
  assert.equal(r.blank, 2);
  assert.equal(r.own.length, 1);
  assert.equal(splitNotes(notes, "2027-01-09", true).lectures.length, 4);
});

test("names and groups", () => {
  assert.equal(noteTitle(N("2027-01-06", { number: 3 })), "Lecture 3");
  assert.equal(noteTitle(N("2027-01-06", { title: "Lab day" })), "Lab day");
  assert.equal(noteTitle(N("2027-01-06", { number: null })), "Lecture notes");
  const g = groupByClass([N("a"), N("b", { class_id: null }), N("c", { term: "F" })], [{ id: "c", name: "Bio" }], "W");
  assert.deepEqual(g.map((x) => [x.classId, x.notes.length]), [["c", 1], [null, 1]]);
});
