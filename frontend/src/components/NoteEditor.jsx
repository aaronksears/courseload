import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { Link } from "react-router-dom";
import { Bold, BookOpen, Check, CloudOff, Heading, Italic, List, ListOrdered, ListTodo, Loader2, Pencil, RotateCcw } from "lucide-react";
import api from "../lib/api";
import { useAuth } from "../context/AuthContext";
import { useLayout } from "../lib/layout";
import { Markdown } from "../lib/markdown";
import { NoteSaver, continueList, forReading, format, moveCursor } from "../lib/notes";
import { holdNote, noteStorage, sendNote } from "../lib/noteApi";

const TOOLS = [
  { kind: "bold", icon: Bold, label: "Bold" },
  { kind: "italic", icon: Italic, label: "Italic" },
  { kind: "heading", icon: Heading, label: "Heading" },
  { kind: "bullet", icon: List, label: "Bulleted list" },
  { kind: "number", icon: ListOrdered, label: "Numbered list" },
  { kind: "task", icon: ListTodo, label: "Checklist" },
];
const CHECK_EVERY = 10000; // how often an open note looks for changes from Obsidian or another device

function Status({ state, info }) {
  if (state === "failed") {
    return (
      <span className="inline-flex items-center gap-1 text-danger" role="status">
        <CloudOff size={13} /> {info?.message || (info?.kept === false ? "Not saved. Keep this page open." : "Not saved yet. Kept on this device.")}
      </span>
    );
  }
  if (state === "typing" || state === "saving") return <span className="inline-flex items-center gap-1 text-ink/45"><Loader2 size={13} className="animate-spin" /> Saving</span>;
  return <span className="inline-flex items-center gap-1 text-ink/45"><Check size={13} /> Saved</span>;
}

/* One note's text: plain Markdown with buttons, saved as you type, with a reading view.
 * `note` is the whole note from the server. `onNote` hears about each newer version of it. */
export default function NoteEditor({ note: opened, onNote, minHeight = "16rem", autoFocus = false }) {
  // After a clash the page's note becomes the copy. This editor moves there by itself, so it keeps
  // the one it started with; a different note gets its own editor (give it a `key`).
  const note = useRef(opened).current;
  const userId = useAuth().user?.id;
  const { touch } = useLayout();
  const area = useRef(null);
  const saver = useRef(null);
  const cursor = useRef(null);
  const [text, setText] = useState(note.body);
  const [state, setState] = useState("saved");
  const [info, setInfo] = useState(null);
  const [other, setOther] = useState(null); // the version from somewhere else, after a clash
  const [deleted, setDeleted] = useState(Boolean(note.deleted_at));
  // A phone opens a note to read it; a blank one is there to be written in.
  const [reading, setReading] = useState(touch && Boolean(note.body.trim()) && !autoFocus);
  const tell = useRef(onNote);
  tell.current = onNote;

  useEffect(() => {
    let release = holdNote(note.id);
    let live = true;
    const s = new NoteSaver({
      userId,
      note,
      storage: noteStorage,
      send: sendNote,
      onState: (st, more) => {
        if (!live) return;
        setState(st);
        setInfo(more || null);
        if (more?.note) {
          setDeleted(Boolean(more.note.deleted_at));
          if (s.body !== area.current?.value) setText(s.body);
          tell.current?.(more.note);
        }
      },
      onSwitch: (copy, theirs) => {
        release();
        release = holdNote(copy.id);
        if (live) setOther({ theirs, copy });
      },
    });
    saver.current = s;
    setText(s.body);
    setOther(null);
    setDeleted(Boolean(note.deleted_at));

    const check = async () => {
      if (document.visibilityState !== "visible" || s.dirty) return;
      const r = await api.get(`/notes/${s.id}`).catch(() => null);
      if (!r || !live || r.headers?.["x-courseload-offline"]) return;
      setDeleted(Boolean(r.data.deleted_at));
      const before = s.body;
      if (!s.refresh(r.data)) return;
      const el = area.current;
      if (el && document.activeElement === el) {
        cursor.current = [moveCursor(before, s.body, el.selectionStart), moveCursor(before, s.body, el.selectionEnd)];
      }
      setText(s.body);
      tell.current?.(r.data);
    };
    const timer = setInterval(check, CHECK_EVERY);
    const leave = () => (document.visibilityState === "hidden" ? s.flush() : check());
    const online = () => s.flush();
    document.addEventListener("visibilitychange", leave);
    window.addEventListener("focus", check);
    window.addEventListener("online", online);
    return () => {
      live = false;
      clearInterval(timer);
      document.removeEventListener("visibilitychange", leave);
      window.removeEventListener("focus", check);
      window.removeEventListener("online", online);
      s.close().finally(() => release());
    };
  }, [note, userId]);

  // Grow with the text, and put the cursor back after a button or an outside change moved things.
  useLayoutEffect(() => {
    const el = area.current;
    if (!el) return;
    const y = window.scrollY;
    el.style.height = "auto";
    el.style.height = `${el.scrollHeight + 2}px`;
    if (window.scrollY !== y) window.scrollTo(0, y);
    if (cursor.current) {
      el.setSelectionRange(...cursor.current);
      cursor.current = null;
    }
  }, [text, reading]);

  const change = useCallback((next, sel) => {
    if (sel) cursor.current = sel;
    setText(next);
    saver.current?.change(next);
  }, []);

  const apply = (kind) => {
    const el = area.current;
    const r = format(el.value, el.selectionStart, el.selectionEnd, kind);
    el.focus();
    change(r.text, [r.start, r.end]);
  };

  const onKeyDown = (e) => {
    if ((e.metaKey || e.ctrlKey) && !e.altKey && !e.shiftKey && (e.key === "b" || e.key === "i")) {
      e.preventDefault();
      apply(e.key === "b" ? "bold" : "italic");
    } else if (e.key === "Enter" && !e.shiftKey && !e.nativeEvent.isComposing && e.target.selectionStart === e.target.selectionEnd) {
      const r = continueList(e.target.value, e.target.selectionStart);
      if (r) {
        e.preventDefault();
        change(r.text, [r.at, r.at]);
      }
    }
  };

  const restore = async () => {
    const r = await api.post(`/notes/${saver.current.id}/restore`).catch(() => null);
    if (r) {
      setDeleted(false);
      onNote?.(r.data.note);
    }
  };

  const button = "inline-flex items-center justify-center rounded-md transition text-ink/60 hover:bg-ink/5 hover:text-ink " + (touch ? "h-10 w-10" : "h-8 w-8");
  return (
    <div>
      {deleted && (
        <div className="mb-3 flex flex-wrap items-center gap-3 rounded-xl bg-danger/10 px-4 py-2.5 text-sm text-danger">
          This note was deleted. Writing in it brings it back.
          <button type="button" className="ml-auto inline-flex items-center gap-1 font-semibold underline" onClick={restore}><RotateCcw size={14} /> Restore</button>
        </div>
      )}
      {other && (
        <p className="mb-3 rounded-xl bg-accent/10 px-4 py-2.5 text-sm text-ink/80" role="status">
          This note was changed somewhere else at the same time, so both versions were kept. You're now writing in yours, "{other.copy.title}".{" "}
          <Link to={`/notes/${other.theirs.id}`} className="font-semibold text-accent underline">Open the other one</Link>
        </p>
      )}
      <div className="overflow-hidden rounded-xl border border-ink/15 bg-paper focus-within:border-accent/60">
        <div className="flex min-h-[2.75rem] flex-wrap items-center gap-0.5 border-b border-ink/10 bg-wash/60 px-2 py-1" role="toolbar" aria-label="Formatting">
          {!reading && TOOLS.map(({ kind, icon: Icon, label }) => (
            <button key={kind} type="button" title={label} aria-label={label} className={button}
              onMouseDown={(e) => e.preventDefault()} onClick={() => apply(kind)}>
              <Icon size={16} />
            </button>
          ))}
          <span className="ml-auto flex items-center gap-3 pl-2 text-xs font-semibold">
            <Status state={state} info={info} />
            <button type="button" className={`inline-flex items-center gap-1 rounded-full border border-line bg-surface px-3 text-ink/70 hover:text-ink ${touch ? "h-9" : "h-7"}`}
              onClick={() => { setReading((v) => !v); if (reading) setTimeout(() => area.current?.focus(), 0); }}>
              {reading ? <><Pencil size={13} /> Edit</> : <><BookOpen size={13} /> Read</>}
            </button>
          </span>
        </div>
        {reading ? (
          <div className="px-4 py-3" style={{ minHeight }}>
            {text.trim() ? <Markdown source={forReading(text)} /> : <p className="text-sm text-ink/45">Nothing written yet.</p>}
          </div>
        ) : (
          <textarea
            ref={area}
            autoFocus={autoFocus}
            aria-label="Note"
            className="block w-full resize-none bg-transparent px-4 py-3 text-[0.95rem] leading-relaxed text-ink/90 outline-none placeholder:text-ink/35 [[data-layout=touch]_&]:text-base"
            style={{ minHeight }}
            placeholder="Start typing"
            value={text}
            onChange={(e) => change(e.target.value)}
            onKeyDown={onKeyDown}
          />
        )}
      </div>
    </div>
  );
}
