import { useCallback, useEffect, useRef, useState } from "react";
import { Lightbulb, Loader2, Trash2, Wand2, X } from "lucide-react";
import api from "../lib/api";
import { Markdown } from "../lib/markdown";
import { selectedTextIn } from "../lib/topics";
import { formatCost, formatEstimate, summaryCost } from "../lib/usage";

const STYLES = [
  { id: "simpler", label: "Simpler", blurb: "Plain words, step by step" },
  { id: "analogy", label: "Analogy", blurb: "Compare it to everyday life" },
  { id: "example", label: "Example", blurb: "A small worked example" },
];
const STYLE_LABEL = Object.fromEntries(STYLES.map((s) => [s.id, s.label]));

// Select any text inside `children` (a lecture summary) and press "Explain" for a plainer
// explanation, an analogy or an example. Answers are saved and listed below.
// `source` says where the text comes from (summary or transcript). Only one instance per page
// should list the saved answers (`showSaved`); the others tell it to reload.
export default function ExplainSelection({ recording, settings, children, source = "summary", showSaved = true }) {
  const box = useRef(null);
  const [anchor, setAnchor] = useState(null); // { x, y, text } where the button shows
  const [popover, setPopover] = useState(null); // { x, y, text }
  const [style, setStyle] = useState("simpler");
  const [model, setModel] = useState(null);
  const [busy, setBusy] = useState(false);
  const [answer, setAnswer] = useState(null);
  const [error, setError] = useState(null);
  const [saved, setSaved] = useState(null);

  const loadSaved = useCallback(() => {
    api.get(`/recordings/${recording.id}/explanations`).then((r) => {
      setSaved(r.data);
      setModel((m) => m || r.data.model);
    }).catch(() => {});
  }, [recording.id]);
  useEffect(() => {
    loadSaved();
    window.addEventListener("courseload-explained", loadSaved);
    return () => window.removeEventListener("courseload-explained", loadSaved);
  }, [loadSaved]);

  // Follow the selection (mouse, keyboard or touch) and put the button under it.
  useEffect(() => {
    let t;
    const update = () => {
      clearTimeout(t);
      t = setTimeout(() => {
        const sel = window.getSelection();
        const text = selectedTextIn(box.current, sel);
        if (!text || text.length < 3) return setAnchor(null);
        const r = sel.getRangeAt(0).getBoundingClientRect();
        const b = box.current.getBoundingClientRect();
        setAnchor({ x: r.left + r.width / 2 - b.left, y: r.bottom - b.top + 8, text });
      }, 180);
    };
    document.addEventListener("selectionchange", update);
    return () => { clearTimeout(t); document.removeEventListener("selectionchange", update); };
  }, []);

  const open = () => {
    setPopover(anchor);
    setAnswer(null);
    setError(null);
    setAnchor(null);
  };

  const ask = async () => {
    setBusy(true);
    setError(null);
    try {
      const r = await api.post(`/recordings/${recording.id}/explain`, { passage: popover.text, style, model, source });
      setAnswer(r.data);
      window.dispatchEvent(new Event("courseload-explained"));
    } catch (err) {
      setError(err?.response?.data?.detail || "Couldn't get an explanation.");
    } finally {
      setBusy(false);
    }
  };

  const remove = async (id) => {
    await api.delete(`/explanations/${id}`).catch(() => {});
    loadSaved();
  };

  const est = source === "transcript" ? saved?.estimate_transcript : saved?.estimate;
  const costFor = (m) => (est && m ? summaryCost(m, "standard", est.input_tokens + Math.round((popover?.text.length || 0) / 3.6), est.output_tokens) : null);
  const chosen = settings?.models?.find((m) => m.id === model);
  const width = box.current ? Math.min(352, box.current.clientWidth) : 352;
  const left = (x) => Math.max(0, Math.min(x - width / 2, (box.current?.clientWidth || width) - width));

  return (
    <>
      <div ref={box} className="relative">
        {children}
        {anchor && !popover && settings?.has_key && (
          <button
            type="button"
            className="absolute z-20 inline-flex -translate-x-1/2 items-center gap-1.5 rounded-full bg-ink px-3 py-1.5 text-xs font-semibold text-surface shadow-lift transition hover:bg-ink/85"
            style={{ left: anchor.x, top: anchor.y }}
            onMouseDown={(e) => e.preventDefault()}
            onClick={open}
          >
            <Wand2 size={13} /> Explain this
          </button>
        )}
        {popover && (
          <div
            className="absolute z-30 rounded-xl border border-line bg-surface p-4 shadow-lift"
            style={{ left: left(popover.x), top: popover.y, width }}
            role="dialog"
            aria-label="Explain the selected text"
          >
            <div className="mb-2 flex items-start justify-between gap-2">
              <p className="line-clamp-3 border-l-2 border-accent/40 pl-2.5 text-xs italic text-ink/60">{popover.text}</p>
              <button className="icon-btn -mr-1 -mt-1 !h-7 !w-7 flex-shrink-0" onClick={() => setPopover(null)} aria-label="Close"><X size={14} /></button>
            </div>
            {answer ? (
              <div className="space-y-2">
                <div className="text-sm"><Markdown source={answer.answer_md} /></div>
                <p className="text-xs text-ink/45">{formatCost(answer.cost_usd)} · saved under the {recording.summary_md ? "summary" : "transcript"}</p>
                <div className="flex gap-2">
                  <button className="btn-ghost !py-1 text-xs" onClick={() => setAnswer(null)}>Try another way</button>
                </div>
              </div>
            ) : (
              <div className="space-y-3">
                <div className="segmented w-full text-xs">
                  {STYLES.map((s) => (
                    <button key={s.id} aria-pressed={style === s.id} onClick={() => setStyle(s.id)} title={s.blurb} className="flex-1 justify-center">
                      {s.label}
                    </button>
                  ))}
                </div>
                <div className="flex items-center gap-2">
                  <select className="input !w-auto flex-1 !py-1.5 text-xs" value={model || ""} onChange={(e) => setModel(e.target.value)} aria-label="Model">
                    {settings?.models?.map((m) => (
                      <option key={m.id} value={m.id}>{m.name} · about {formatEstimate(costFor(m))}</option>
                    ))}
                  </select>
                  <button className="btn-primary !py-1.5 text-sm" onClick={ask} disabled={busy}>
                    {busy ? <Loader2 size={14} className="animate-spin" /> : <Lightbulb size={14} />} Explain
                  </button>
                </div>
                <p className="text-[11px] text-ink/45">
                  Sends {source === "transcript" ? "the transcript around it" : "this summary"} and your selection to {chosen?.name || "Claude"} (standard, so it answers in seconds).
                </p>
                {error && <p className="alert-error text-xs">{error}</p>}
              </div>
            )}
          </div>
        )}
      </div>

      {showSaved && saved?.items?.length > 0 && (
        <div className="mt-6 border-t border-line/70 pt-4">
          <p className="mb-3 flex items-center gap-2 text-sm font-semibold text-ink"><Lightbulb size={15} /> Your explanations</p>
          <ul className="space-y-4">
            {saved.items.map((e) => (
              <li key={e.id} className="group rounded-xl bg-wash/50 p-4">
                <div className="mb-2 flex items-start justify-between gap-3">
                  <p className="line-clamp-2 border-l-2 border-accent/40 pl-2.5 text-xs italic text-ink/60">{e.passage}</p>
                  <span className="flex flex-shrink-0 items-center gap-1">
                    <span className="rounded-full bg-accent/10 px-2 py-0.5 text-[11px] font-semibold text-accent">
                      {STYLE_LABEL[e.style] || e.style}{e.source === "transcript" ? " · transcript" : ""}
                    </span>
                    <button className="icon-btn !h-7 !w-7 opacity-0 transition group-hover:opacity-100 focus:opacity-100" onClick={() => remove(e.id)} aria-label="Delete explanation"><Trash2 size={13} /></button>
                  </span>
                </div>
                <div className="text-sm"><Markdown source={e.answer_md} /></div>
              </li>
            ))}
          </ul>
        </div>
      )}
    </>
  );
}
