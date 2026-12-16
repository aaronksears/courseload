import { useEffect, useState } from "react";
import { Minus, Plus, Trash2, Maximize2 } from "lucide-react";
import Sheet from "./Sheet";
import { StatusPicker } from "./ui";
import { formatDuration, formatRange, snap, toHHMM, toMinutes } from "../lib/blocks";

const LENGTHS = [15, 30, 45, 60, 90, 120, 180];

function Stepper({ label, value, onMinus, onPlus, children }) {
  return (
    <div>
      <p className="label">{label}</p>
      <div className="flex items-center gap-2">
        <button type="button" onClick={onMinus} aria-label={`${label}: 15 minutes less`} className="inline-flex h-12 w-12 flex-shrink-0 items-center justify-center rounded-full border border-line bg-surface active:bg-wash">
          <Minus size={18} />
        </button>
        <div className="flex h-12 min-w-0 flex-1 items-center justify-center rounded-2xl border border-line bg-wash/50 text-base font-semibold tabular-nums text-ink">
          {children || value}
        </div>
        <button type="button" onClick={onPlus} aria-label={`${label}: 15 minutes more`} className="inline-flex h-12 w-12 flex-shrink-0 items-center justify-center rounded-full border border-line bg-surface active:bg-wash">
          <Plus size={18} />
        </button>
      </div>
    </div>
  );
}

// Add, schedule or change one block of time on the daily planner. This is the
// touch stand-in for clicking a time slot, dragging a block's bottom edge and
// hovering for the remove button: start and length have big +/- steppers.
//  - target.kind "new":      a block that isn't an assignment (asks for a title)
//  - target.kind "schedule": time for an assignment from the list
//  - target.kind "edit":     an existing block
export default function BlockSheet({ target, live, onClose, onSave, onRemove, onStatus, onOpenAssignment }) {
  const [title, setTitle] = useState("");
  const [start, setStart] = useState(9 * 60);
  const [minutes, setMinutes] = useState(60);

  useEffect(() => {
    if (!target) return;
    setTitle(target.block?.title || "");
    setStart(target.start);
    setMinutes(target.minutes);
  }, [target]);

  const a = live || target?.assignment; // live: the latest copy, so status taps show
  const kind = target?.kind;
  const sheetTitle = kind === "new" ? "Add a block" : kind === "schedule" ? "Set aside time" : a?.title || target?.block?.title || "Block";
  const canSave = kind !== "new" || title.trim();
  const clampStart = (m) => Math.max(0, Math.min(24 * 60 - minutes, m));

  const save = () => {
    if (!canSave) return;
    const patch = { start: toHHMM(start), minutes };
    if (kind === "new") patch.title = title.trim();
    onSave(patch);
  };

  return (
    <Sheet
      open={!!target}
      onClose={onClose}
      title={sheetTitle}
      footer={
        <button type="button" onClick={save} disabled={!canSave} className="btn-primary h-12 w-full text-base">
          {kind === "edit" ? "Save" : kind === "schedule" ? `Add ${formatRange(start, minutes)}` : "Add block"}
        </button>
      }
    >
      {target && (
        <div className="space-y-5">
          {kind === "schedule" && a && <p className="-mt-1 text-sm font-semibold text-ink/70">{a.title}</p>}
          {kind === "new" && (
            <input className="input h-12" autoFocus value={title} onChange={(e) => setTitle(e.target.value)} placeholder="What's this time for? Study group, gym..." />
          )}

          {kind === "edit" && (
            <StatusPicker
              status={a ? a.status : target.block.done ? "done" : "not_started"}
              onChange={(s) => onStatus(target.block, a, s)}
            />
          )}

          <Stepper label="Starts" onMinus={() => setStart((s) => clampStart(snap(s) - 15))} onPlus={() => setStart((s) => clampStart(snap(s) + 15))}>
            <input
              type="time"
              step={900}
              aria-label="Start time"
              value={toHHMM(start)}
              onChange={(e) => e.target.value && setStart(clampStart(toMinutes(e.target.value)))}
              className="w-full bg-transparent text-center outline-none"
            />
          </Stepper>

          <div>
            <Stepper
              label="Length"
              value={formatDuration(minutes)}
              onMinus={() => setMinutes((m) => Math.max(15, m - 15))}
              onPlus={() => setMinutes((m) => Math.min(24 * 60 - start, m + 15))}
            />
            <div className="mt-2.5 flex flex-wrap gap-1.5">
              {LENGTHS.map((m) => (
                <button
                  key={m}
                  type="button"
                  onClick={() => setMinutes(m)}
                  className={`h-10 rounded-full border px-3.5 text-sm font-semibold transition ${minutes === m ? "border-ink bg-ink text-paper" : "border-line bg-surface text-ink/70"}`}
                >
                  {formatDuration(m)}
                </button>
              ))}
            </div>
          </div>

          <p className="text-center text-sm text-ink/60">{formatRange(start, minutes)}</p>

          {kind === "edit" && (
            <div className="grid grid-cols-2 gap-2 border-t border-line pt-4">
              {a ? (
                <button type="button" onClick={() => onOpenAssignment(a.id)} className="btn-ghost h-12 !px-3">
                  <Maximize2 size={16} /> Details
                </button>
              ) : (
                <span />
              )}
              <button type="button" onClick={() => onRemove(target.block.id)} className="btn-danger h-12 !px-3">
                <Trash2 size={16} /> Take off
              </button>
            </div>
          )}
        </div>
      )}
    </Sheet>
  );
}
