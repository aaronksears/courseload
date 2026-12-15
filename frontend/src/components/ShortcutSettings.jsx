import { useEffect, useRef, useState } from "react";
import { Keyboard, RotateCcw } from "lucide-react";
import Kbd from "./Kbd";
import { ACTIONS, GROUPS, stepFromEvent, useShortcuts } from "../lib/shortcuts";

function Recorder({ onDone, onCancel }) {
  const [steps, setSteps] = useState([]);
  const timer = useRef(null);
  useEffect(() => {
    const onKey = (e) => {
      e.preventDefault();
      e.stopPropagation();
      if (e.key === "Escape") return onCancel();
      const step = stepFromEvent(e);
      if (!step) return;
      clearTimeout(timer.current);
      setSteps((prev) => {
        const next = [...prev, step];
        // A second key within a moment makes a two-step shortcut, like "g d".
        if (next.length >= 2) {
          onDone(next.join(" "));
          return next;
        }
        timer.current = setTimeout(() => onDone(next.join(" ")), 900);
        return next;
      });
    };
    window.addEventListener("keydown", onKey, true);
    return () => {
      window.removeEventListener("keydown", onKey, true);
      clearTimeout(timer.current);
    };
  }, [onDone, onCancel]);
  return (
    <span className="inline-flex items-center gap-2 rounded-full bg-accent/10 px-3 py-1 text-xs font-semibold text-accent">
      {steps.length ? <Kbd keys={steps.join(" ")} /> : "Press a key, or two in a row"}
    </span>
  );
}

// Settings card: the shortcut guide, with each one changeable.
export default function ShortcutSettings() {
  const { enabled, setEnabled, keysFor, setKeys, resetKeys, conflictFor, setRecording, custom } = useShortcuts();
  const [editing, setEditing] = useState(null);
  const [note, setNote] = useState(null);

  const startEdit = (id) => {
    setNote(null);
    setEditing(id);
    setRecording(true);
  };
  const stop = () => {
    setEditing(null);
    setRecording(false);
  };
  const save = (id, keys) => {
    const clash = conflictFor(id, keys);
    setKeys(id, keys);
    if (clash) setNote(`Moved from "${clash.label}", which now has no shortcut.`);
    stop();
  };

  return (
    <div id="shortcuts" className="card scroll-mt-24 p-6">
      <div className="mb-1 flex flex-wrap items-center justify-between gap-3">
        <h2 className="flex items-center gap-2 font-display text-xl text-ink">
          <Keyboard size={17} /> Keyboard shortcuts
        </h2>
        <button
          type="button"
          role="switch"
          aria-checked={enabled}
          aria-label="Keyboard shortcuts on"
          onClick={() => setEnabled(!enabled)}
          className={`relative h-7 w-12 flex-shrink-0 rounded-full transition ${enabled ? "bg-accent" : "bg-line"}`}
        >
          <span className={`absolute top-1 h-5 w-5 rounded-full bg-surface shadow transition-all ${enabled ? "left-6" : "left-1"}`} />
        </button>
      </div>
      <p className="mb-5 text-sm text-ink/60">
        Press <Kbd keys="?" className="mx-0.5 align-middle" /> anywhere to see these. Click Change, then press the new key
        (or two keys in a row, like G then D). Shortcuts never fire while you're typing in a box.
      </p>

      {note && <p className="alert-success mb-4">{note}</p>}

      <div className={`space-y-5 ${enabled ? "" : "pointer-events-none opacity-50"}`}>
        {GROUPS.map((g) => (
          <div key={g}>
            <p className="eyebrow mb-1">{g}</p>
            <ul className="divide-y divide-line/70">
              {ACTIONS.filter((a) => a.group === g).map((a) => (
                <li key={a.id} className="flex min-h-[3rem] flex-wrap items-center justify-between gap-3 py-2">
                  <span className="text-sm font-semibold text-ink">{a.label}</span>
                  <span className="flex items-center gap-2">
                    {editing === a.id ? (
                      <>
                        <Recorder onDone={(keys) => save(a.id, keys)} onCancel={stop} />
                        <button className="text-xs font-semibold text-ink/60 hover:text-ink" onClick={stop}>
                          Cancel
                        </button>
                      </>
                    ) : (
                      <>
                        <Kbd keys={keysFor(a.id)} />
                        <button
                          className="rounded-full border border-line px-3 py-1 text-xs font-semibold text-ink/70 transition hover:border-ink/30 hover:text-ink"
                          onClick={() => startEdit(a.id)}
                        >
                          Change
                        </button>
                        {a.id in custom && (
                          <button className="icon-btn !h-7 !w-7" title="Back to default" aria-label={`Reset ${a.label}`} onClick={() => resetKeys(a.id)}>
                            <RotateCcw size={13} />
                          </button>
                        )}
                        {keysFor(a.id) && (
                          <button className="text-xs font-semibold text-ink/50 hover:text-danger" onClick={() => setKeys(a.id, "")}>
                            Clear
                          </button>
                        )}
                      </>
                    )}
                  </span>
                </li>
              ))}
            </ul>
          </div>
        ))}
      </div>

      {Object.keys(custom).length > 0 && (
        <button className="btn-ghost mt-5" onClick={() => resetKeys()}>
          <RotateCcw size={15} /> Reset all to defaults
        </button>
      )}
    </div>
  );
}
