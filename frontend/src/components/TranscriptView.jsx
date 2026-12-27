import { Fragment, useEffect, useMemo, useRef, useState } from "react";
import { Pencil, Play, Star, Undo2 } from "lucide-react";
import { activeLineIndex, flattenLines, formatTimestamp, speakerName } from "../lib/recordings";

// Colors for speaker names, so voices are easy to tell apart at a glance.
// Theme colors only, so every palette works.
const SPEAKER_TONES = ["text-accent", "text-success", "text-ink/75", "text-bloom"];
const MARK_WINDOW = 30; // a mark covers the 30 seconds before it

function SpeakerName({ id, names, tone, onRename }) {
  const [editing, setEditing] = useState(false);
  const [value, setValue] = useState("");
  const label = speakerName(names, id) || "Unknown speaker";
  if (editing) {
    const save = () => {
      setEditing(false);
      if (value.trim() !== label) onRename(id, value.trim());
    };
    return (
      <input
        autoFocus
        className="input !w-48 !py-1 text-sm"
        value={value}
        onChange={(e) => setValue(e.target.value)}
        onBlur={save}
        onKeyDown={(e) => {
          if (e.key === "Enter") save();
          if (e.key === "Escape") setEditing(false);
        }}
        placeholder="Professor, Me, Classmate…"
      />
    );
  }
  return (
    <button
      type="button"
      onClick={() => { setValue(names?.[id] || ""); setEditing(true); }}
      className={`group inline-flex items-center gap-1.5 text-sm font-bold ${tone}`}
      title="Rename this speaker everywhere in this recording"
      disabled={!id}
    >
      {label}
      {id && <Pencil size={12} className="opacity-0 transition group-hover:opacity-60" />}
    </button>
  );
}

// One line being corrected. Enter saves, Escape leaves it as it was.
function LineEditor({ line, onSave, onCancel, onPlay }) {
  const [text, setText] = useState(line.text);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const box = useRef(null);
  useEffect(() => {
    const el = box.current;
    el.focus();
    el.setSelectionRange(el.value.length, el.value.length);
  }, []);
  useEffect(() => {
    box.current.style.height = "auto";
    box.current.style.height = `${box.current.scrollHeight + 2}px`;
  }, [text]);
  const save = async (value = text) => {
    const clean = value.trim().replace(/\s+/g, " ");
    if (!clean || busy) return;
    if (clean === line.text) { onCancel(); return; }
    setBusy(true);
    setError("");
    const problem = await onSave(line, clean);
    if (problem) { setError(problem); setBusy(false); }
  };
  return (
    <div className="-mx-2 rounded-lg bg-wash/70 p-3">
      <textarea
        ref={box}
        rows={1}
        className="input resize-none overflow-hidden leading-relaxed"
        aria-label={`Transcript line at ${formatTimestamp(line.start)}`}
        value={text}
        maxLength={5000}
        onChange={(e) => setText(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === "Enter" && !e.nativeEvent.isComposing) { e.preventDefault(); save(); }
          if (e.key === "Escape") onCancel();
        }}
      />
      {error && <p role="alert" className="mt-2 text-sm text-danger">{error}</p>}
      <div className="mt-2 flex flex-wrap items-center gap-2">
        <button type="button" className="btn-primary !py-1.5" onClick={() => save()} disabled={busy || !text.trim()}>{busy ? "Saving…" : "Save"}</button>
        <button type="button" className="btn-ghost !py-1.5" onClick={onCancel}>Cancel</button>
        <button type="button" className="btn-ghost !py-1.5" onClick={() => onPlay(line.start)}><Play size={14} /> Listen</button>
        {line.original && (
          <button type="button" className="btn-ghost !py-1.5" onClick={() => save(line.original)} disabled={busy} title={line.original}>
            <Undo2 size={14} /> Put back the original
          </button>
        )}
      </div>
    </div>
  );
}

/* The full transcript. Lines are grouped by speaker; clicking a line plays from
 * there. While playing, the current line is highlighted and kept in view unless
 * you've scrolled in the last few seconds. With `fixing` on, clicking a line corrects
 * it instead; the pencil on each line does the same at any time. */
export default function TranscriptView({ recording, currentTime, playing, onSeek, onRenameSpeaker, fixing, onFixLine, onFixWords }) {
  const [editing, setEditing] = useState(null); // a line's id
  const [again, setAgain] = useState(null); // the same words elsewhere: {after, find, replace, lines}
  const [againBusy, setAgainBusy] = useState(false);
  const edit = (l) => { setAgain(null); setEditing(l.id); };
  const saveLine = async (l, text) => {
    const { problem, again: more } = await onFixLine(l, text);
    if (problem) return problem;
    setEditing(null);
    setAgain(more ? { ...more, after: l.id } : null);
    return "";
  };
  const fixRest = async () => {
    setAgainBusy(true);
    if (await onFixWords(again)) setAgain(null);
    setAgainBusy(false);
  };
  const lines = useMemo(() => flattenLines(recording), [recording]);
  const names = recording.speaker_names || {};
  const marks = recording.marks || [];
  const tones = useMemo(() => {
    const ids = [...new Set(lines.map((l) => l.speaker).filter(Boolean))].sort();
    return Object.fromEntries(ids.map((id, i) => [id, SPEAKER_TONES[i % SPEAKER_TONES.length]]));
  }, [lines]);
  const active = activeLineIndex(lines, currentTime + 0.05);
  const refs = useRef({});
  const userScrolledAt = useRef(0);

  useEffect(() => {
    const mark = () => (userScrolledAt.current = Date.now());
    window.addEventListener("wheel", mark, { passive: true });
    window.addEventListener("touchmove", mark, { passive: true });
    return () => {
      window.removeEventListener("wheel", mark);
      window.removeEventListener("touchmove", mark);
    };
  }, []);

  useEffect(() => {
    if (!playing || editing !== null || active < 0 || Date.now() - userScrolledAt.current < 5000) return;
    refs.current[active]?.scrollIntoView({ block: "center", behavior: "smooth" });
  }, [active, playing]);

  if (!lines.length) return null;

  const marked = (l) => marks.some((m) => l.start <= m && l.start >= m - MARK_WINDOW);
  const blocks = [];
  lines.forEach((l, i) => {
    const prev = lines[i - 1];
    const newPart = prev && prev.partIndex !== l.partIndex;
    if (!prev || prev.speaker !== l.speaker || newPart) blocks.push({ speaker: l.speaker, newPart, items: [] });
    blocks[blocks.length - 1].items.push({ l, i });
  });

  return (
    <div className="space-y-5">
      {blocks.map((b, bi) => (
        <div key={bi}>
          {b.newPart && (
            <div className="mb-4 flex items-center gap-3 text-xs font-semibold uppercase tracking-wide text-ink/40">
              <span className="h-px flex-1 bg-line" /> Recording resumed <span className="h-px flex-1 bg-line" />
            </div>
          )}
          <div className="mb-1 select-none">
            <SpeakerName id={b.speaker} names={names} tone={tones[b.speaker] || "text-ink/70"} onRename={onRenameSpeaker} />
          </div>
          <div className="space-y-0.5">
            {b.items.map(({ l, i }) => (
              <Fragment key={l.id}>
              {editing === l.id ? (
                <LineEditor line={l} onSave={saveLine} onCancel={() => setEditing(null)} onPlay={onSeek} />
              ) : (
              <div
                ref={(el) => (refs.current[i] = el)}
                data-active-line={i === active ? "true" : undefined}
                role="button"
                tabIndex={0}
                onClick={() => {
                  // Finishing a text selection (for Explain this) shouldn't also start playback.
                  if (!window.getSelection()?.isCollapsed) return;
                  if (fixing) edit(l);
                  else onSeek(l.start);
                }}
                onKeyDown={(e) => {
                  if (e.key !== "Enter" || e.target !== e.currentTarget) return;
                  e.preventDefault(); // or the same press would save the box that opens
                  if (fixing) edit(l);
                  else onSeek(l.start);
                }}
                className={`group -mx-2 grid cursor-pointer grid-cols-[3.25rem_1fr_1.5rem] gap-2 rounded-lg px-2 py-1 transition ${
                  i === active ? "bg-accent/15" : "row-link"
                }`}
              >
                <span className="select-none pt-0.5 text-right text-xs tabular-nums text-ink/45 group-hover:text-ink/70">
                  {formatTimestamp(l.start)}
                </span>
                <span className={`leading-relaxed ${i === active ? "text-ink" : "text-ink/85"}`}>
                  {marked(l) && <Star size={13} className="mr-1 inline -translate-y-px fill-current text-accent" aria-label="Marked important" />}
                  {l.text}
                </span>
                <button
                  type="button"
                  onClick={(e) => { e.stopPropagation(); edit(l); }}
                  className={`flex h-6 w-6 select-none items-center justify-center rounded-md text-ink/60 transition hover:text-accent focus-visible:opacity-100 ${
                    fixing ? "opacity-60" : "pointer-events-none opacity-0 group-hover:pointer-events-auto group-hover:opacity-60"
                  }`}
                  aria-label={`Fix the line at ${formatTimestamp(l.start)}`}
                >
                  <Pencil size={13} />
                </button>
              </div>
              )}
              {again?.after === l.id && (
                <div role="status" className="-mx-2 my-1 flex flex-wrap items-center gap-2 rounded-lg border border-accent/30 bg-accent/10 px-3 py-2 text-sm text-ink">
                  <span className="min-w-0 break-words">
                    “{again.find}” is in {again.lines} other {again.lines === 1 ? "line" : "lines"}. Change {again.lines === 1 ? "it" : "them"} to “{again.replace}” too?
                  </span>
                  <span className="ml-auto flex gap-2">
                    <button type="button" className="btn-primary !py-1" onClick={fixRest} disabled={againBusy}>{again.lines === 1 ? "Fix it" : `Fix all ${again.lines}`}</button>
                    <button type="button" className="btn-ghost !py-1" onClick={() => setAgain(null)}>No</button>
                  </span>
                </div>
              )}
              </Fragment>
            ))}
          </div>
        </div>
      ))}
    </div>
  );
}
