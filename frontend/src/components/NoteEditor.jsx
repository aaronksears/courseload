import { useEffect, useRef, useState } from "react";
import { Link } from "react-router-dom";
import { Bold, Check, CloudOff, Heading, Highlighter, Italic, List, ListOrdered, ListTodo, Loader2, Pencil, RotateCcw } from "lucide-react";
import api from "../lib/api";
import { useAuth } from "../context/AuthContext";
import { useLayout } from "../lib/layout";
import { NoteSaver } from "../lib/notes";
import { HIGHLIGHTS, toggleTask } from "../lib/noteText";
import { holdNote, noteStorage, sendNote } from "../lib/noteApi";
import NoteText from "./NoteText";
import NoteView from "./NoteView";

const TOOLS = [
  { kind: "bold", icon: Bold, label: "Bold", keys: "B" },
  { kind: "italic", icon: Italic, label: "Italic", keys: "I" },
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

/* One note's text. It opens to read, with an Edit button; a blank note opens ready to type in.
 * It's plain Markdown underneath, saved as you type. `stick` keeps the buttons in view while a long
 * note scrolls. `note` is the whole note from the server. `onNote` hears about each newer version of it. */
export default function NoteEditor({ note: opened, onNote, minHeight = "16rem", autoFocus = false, stick = false }) {
  // After a clash the page's note becomes the copy. This editor moves there by itself, so it keeps
  // the one it started with; a different note gets its own editor (give it a `key`).
  const note = useRef(opened).current;
  const userId = useAuth().user?.id;
  const { touch } = useLayout();
  const area = useRef(null);
  const saver = useRef(null);
  const [text, setText] = useState(note.body);
  const [state, setState] = useState("saved");
  const [info, setInfo] = useState(null);
  const [other, setOther] = useState(null); // the version from somewhere else, after a clash
  const [deleted, setDeleted] = useState(Boolean(note.deleted_at));
  const [reading, setReading] = useState(Boolean(note.body.trim()) && !autoFocus);
  const [focus, setFocus] = useState(autoFocus);
  const [active, setActive] = useState({});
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
          setText(s.body);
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
      if (!s.refresh(r.data)) return;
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

  const change = (next) => {
    setText(next);
    saver.current?.change(next);
  };
  const edit = () => { setFocus(true); setReading(false); };

  const restore = async () => {
    const r = await api.post(`/notes/${saver.current.id}/restore`).catch(() => null);
    if (r) {
      setDeleted(false);
      onNote?.(r.data.note);
    }
  };

  const size = touch ? "h-10 w-10" : "h-8 w-8";
  const button = (on) => `inline-flex items-center justify-center rounded-lg transition ${size} ${on ? "bg-accent/15 text-accent" : "text-ink/65 hover:bg-ink/10 hover:text-ink"}`;
  const pill = `inline-flex items-center gap-1.5 rounded-full px-4 text-sm font-semibold transition ${touch ? "h-10" : "h-8"}`;
  const cmd = /Mac|iPhone|iPad/.test(navigator.platform) ? "⌘" : "Ctrl+";
  const keep = (e) => e.preventDefault(); // the text keeps its selection while a button is pressed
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
      {reading ? (
        <>
          <div className="mb-3 flex items-center justify-end gap-3 text-xs font-semibold">
            {state !== "saved" && <Status state={state} info={info} />}
            <button type="button" className={`${pill} border border-line bg-surface text-ink/75 hover:border-ink/25 hover:text-ink`} onClick={edit}><Pencil size={14} /> Edit</button>
          </div>
          {text.trim() ? <NoteView text={text} onTask={(line) => change(toggleTask(text, line))} /> : <p className="text-sm text-ink/45">Nothing written yet.</p>}
        </>
      ) : (
        <>
          <div className={`mb-4 flex flex-wrap items-center gap-x-1 gap-y-1 rounded-2xl border border-line bg-wash px-2 py-1.5 ${stick ? "sticky top-[calc(4.5rem+env(safe-area-inset-top))] z-20" : ""}`} role="toolbar" aria-label="Formatting">
            {TOOLS.map(({ kind, icon: Icon, label, keys }) => (
              <button key={kind} type="button" title={keys ? `${label} (${cmd}${keys})` : label} aria-label={label} aria-pressed={kind in active ? Boolean(active[kind]) : undefined}
                className={button(active[kind])} onMouseDown={keep} onClick={() => area.current.apply(kind)}>
                <Icon size={17} strokeWidth={kind === "bold" ? 3 : 2} />
              </button>
            ))}
            <span className="flex items-center" role="group" aria-label="Highlight">
              <Highlighter size={17} className="mx-1 flex-shrink-0 text-ink/65" aria-hidden="true" />
              {HIGHLIGHTS.map(({ id, label }) => (
                <button key={id} type="button" title={`${label} highlight`} aria-label={`${label} highlight`} aria-pressed={active.highlight === id}
                  className={`flex items-center justify-center ${touch ? "h-10 w-8" : "h-8 w-7"}`} onMouseDown={keep} onClick={() => area.current.apply("highlight", id)}>
                  <span className={`hl-${id} h-[1.15rem] w-[1.15rem] rounded-full border border-black/15 transition hover:scale-110 ${active.highlight === id ? "ring-2 ring-accent ring-offset-2 ring-offset-wash" : ""}`} style={{ background: "rgb(var(--hl))" }} />
                </button>
              ))}
            </span>
            <span className="ml-auto flex items-center gap-3 pl-2 text-xs font-semibold">
              {(!touch || state === "failed") && <Status state={state} info={info} />}
              <button type="button" className={`${pill} bg-accent text-accent-ink hover:opacity-90`} onClick={() => setReading(true)}>Done</button>
            </span>
          </div>
          <NoteText ref={area} value={text} onChange={change} onActive={setActive} autoFocus={focus} minHeight={minHeight} />
        </>
      )}
    </div>
  );
}
