import { useEffect, useMemo, useRef, useState } from "react";
import { Star, Pencil } from "lucide-react";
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

/* The full transcript. Lines are grouped by speaker; clicking a line plays from
 * there. While playing, the current line is highlighted and kept in view unless
 * you've scrolled in the last few seconds. */
export default function TranscriptView({ recording, currentTime, playing, onSeek, onRenameSpeaker }) {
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
    if (!playing || active < 0 || Date.now() - userScrolledAt.current < 5000) return;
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
              <div
                key={l.id}
                ref={(el) => (refs.current[i] = el)}
                data-active-line={i === active ? "true" : undefined}
                role="button"
                tabIndex={0}
                onClick={() => {
                  // Finishing a text selection (for Explain this) shouldn't also start playback.
                  if (!window.getSelection()?.isCollapsed) return;
                  onSeek(l.start);
                }}
                onKeyDown={(e) => e.key === "Enter" && onSeek(l.start)}
                className={`group -mx-2 grid cursor-pointer grid-cols-[3.25rem_1fr] gap-2 rounded-lg px-2 py-1 transition ${
                  i === active ? "bg-accent/15" : "hover:bg-wash"
                }`}
              >
                <span className="select-none pt-0.5 text-right text-xs tabular-nums text-ink/45 group-hover:text-ink/70">
                  {formatTimestamp(l.start)}
                </span>
                <span className={`leading-relaxed ${i === active ? "text-ink" : "text-ink/85"}`}>
                  {marked(l) && <Star size={13} className="mr-1 inline -translate-y-px fill-current text-accent" aria-label="Marked important" />}
                  {l.text}
                </span>
              </div>
            ))}
          </div>
        </div>
      ))}
    </div>
  );
}
