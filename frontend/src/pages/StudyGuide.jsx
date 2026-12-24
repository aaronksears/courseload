import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router-dom";
import { format, parseISO } from "date-fns";
import { AlertTriangle, ArrowLeft, Download, GraduationCap, Loader2, Pencil, Printer, RefreshCw, Share2, Sparkles } from "lucide-react";
import { androidSend, inAndroidApp } from "../lib/androidApp";
import api from "../lib/api";
import { useData } from "../context/DataContext";
import { Markdown } from "../lib/markdown";
import { formatEstimate, summaryCost } from "../lib/usage";
import { guideTokens, inRange, lectureWords } from "../lib/studyGuides";
import { noteTitle } from "../lib/notes";
import ModelPicker from "../components/ModelPicker";
import SummaryEditor from "../components/SummaryEditor";
import ShareLinks from "../components/ShareLinks";
import { useBackdrop } from "../lib/backdrop";

const day = (iso, f = "EEE MMM d") => (iso ? format(parseISO(iso), f) : "");

// One exam's study guide: pick the lectures, notes and materials, see the cost, have
// Claude write it, then read, edit, print or share it.
export default function StudyGuide() {
  const { examId } = useParams();
  const navigate = useNavigate();
  const { allClasses } = useData();
  const [guide, setGuide] = useState(null);
  const [study, setStudy] = useState(null); // the class's lectures and materials
  const [settings, setSettings] = useState(null);
  const [choice, setChoice] = useState(null);
  const [pick, setPick] = useState(null); // { recording_ids, note_ids, material_ids, source, instructions }
  const [building, setBuilding] = useState(false);
  const [editing, setEditing] = useState(false);
  const [sharing, setSharing] = useState(false);
  const [showOthers, setShowOthers] = useState(false);
  const [showOtherNotes, setShowOtherNotes] = useState(false);
  const [showInstructions, setShowInstructions] = useState(false);
  const [showPicker, setShowPicker] = useState(false);
  const [busy, setBusy] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState(null);
  const [lastJob, setLastJob] = useState(null);
  const saveTimer = useRef(null);

  const loadGuide = useCallback(async () => {
    try {
      const r = await api.get(`/exams/${examId}/guide`);
      setGuide(r.data);
      setPick((p) => p || {
        recording_ids: r.data.recording_ids, note_ids: r.data.note_ids || [], material_ids: r.data.material_ids,
        source: r.data.source, instructions: r.data.instructions || r.data.default_instructions,
      });
      const s = await api.get(`/classes/${r.data.class_id}/study`);
      setStudy(s.data);
      api.get(`/study-guides/${r.data.id}/jobs`).then((j) => setLastJob(j.data[0] || null)).catch(() => {});
    } catch (err) {
      setError(err?.response?.data?.detail || "Couldn't open this study guide.");
    }
  }, [examId]);

  useEffect(() => { loadGuide(); }, [loadGuide]);
  useEffect(() => {
    api.get("/claude/settings").then((r) => {
      setSettings(r.data);
      setChoice((c) => c || { model: r.data.model, mode: r.data.mode });
    }).catch(() => {});
  }, []);

  // While Claude writes, check now and then (the server also checks every minute).
  const status = guide?.status;
  useEffect(() => {
    if (status !== "queued" || !guide) return undefined;
    const t = setInterval(async () => {
      const r = await api.post(`/study-guides/${guide.id}/check`).catch(() => null);
      if (r && r.data.status !== "queued") {
        setGuide(r.data);
        setBuilding(false);
        api.get(`/study-guides/${guide.id}/jobs`).then((j) => setLastJob(j.data[0] || null)).catch(() => {});
      }
    }, lastJob?.mode === "standard" ? 10000 : 30000);
    return () => clearInterval(t);
  }, [status, guide?.id, lastJob?.mode]); // eslint-disable-line react-hooks/exhaustive-deps

  // Keep the picks on the server so they're there next time.
  // Notes go up only once you've changed which are picked: until then, new ones join in by themselves.
  const notesPicked = useRef(false);
  const update = (patch) => {
    if (patch.note_ids) notesPicked.current = true;
    setPick((p) => {
      const next = { ...p, ...patch };
      clearTimeout(saveTimer.current);
      saveTimer.current = setTimeout(() => {
        if (guide) api.patch(`/study-guides/${guide.id}`, notesPicked.current ? next : { ...next, note_ids: undefined }).catch(() => {});
      }, 700);
      return next;
    });
  };

  const klass = allClasses.find((c) => c.id === guide?.class_id);
  useBackdrop([klass]);
  const lectures = study?.lectures || [];
  const materials = (study?.materials || []).filter((m) => m.usable);
  const notes = study?.notes || [];
  const start = guide?.default_start;
  const end = guide?.default_end;
  const inside = lectures.filter((l) => inRange(l, start, end));
  const outside = lectures.filter((l) => !inRange(l, start, end));
  const notesInside = notes.filter((n) => inRange(n, start, end));
  const notesOutside = notes.filter((n) => !inRange(n, start, end));
  const picked = new Set(pick?.recording_ids || []);
  const noteCount = pick ? notes.filter((n) => pick.note_ids.includes(n.id)).length : 0;
  const tokens = useMemo(() => (pick && settings?.guide_estimate ? guideTokens({
    lectures, recordingIds: pick.recording_ids, source: pick.source, materials, materialIds: pick.material_ids,
    notes, noteIds: pick.note_ids, base: settings.guide_estimate,
  }) : null), [lectures, materials, notes, pick, settings]);

  const chosenModel = settings?.models?.find((m) => m.id === choice?.model);
  const chosenMode = settings?.modes?.find((m) => m.id === choice?.mode);
  const cost = tokens && chosenModel
    ? `${chosenModel.name}, ${chosenMode?.name.toLowerCase() || ""} · about ${formatEstimate(summaryCost(chosenModel, choice.mode, tokens.tokensIn, tokens.tokensOut))}`
    : "";

  const toggle = (key, id) => {
    const list = pick[key];
    update({ [key]: list.includes(id) ? list.filter((x) => x !== id) : [...list, id] });
  };

  const build = async () => {
    setBusy(true);
    setError(null);
    clearTimeout(saveTimer.current);
    try {
      await api.patch(`/study-guides/${guide.id}`, pick);
      const r = await api.post(`/study-guides/${guide.id}/build`, { model: choice?.model, mode: choice?.mode });
      setGuide(r.data);
      setBuilding(false);
      setLastJob({ mode: choice?.mode, status: "queued" });
    } catch (err) {
      setError(err?.response?.data?.detail || "Couldn't start the study guide.");
    } finally {
      setBusy(false);
    }
  };

  const saveText = async (md) => {
    setSaving(true);
    try {
      const r = await api.patch(`/study-guides/${guide.id}`, { content_md: md });
      setGuide(r.data);
      setEditing(false);
    } catch (err) {
      setError(err?.response?.data?.detail || "Couldn't save your changes.");
    } finally {
      setSaving(false);
    }
  };

  const openLecture = (id, seconds) => {
    const lec = guide?.lectures?.[id];
    if (lec) navigate(`/recordings/${lec.recording_id}${seconds ? `?t=${seconds}` : ""}`);
  };

  if (error && !guide) {
    return <div className="page page-narrow py-16 text-center text-ink/60">{error} <button onClick={() => navigate(-1)} className="text-accent underline">Go back</button></div>;
  }
  if (!guide || !pick) return <div className="page page-narrow py-16 text-center text-ink/50">Loading…</div>;

  const exam = guide.exam;
  const hasGuide = Boolean(guide.content_md) && status !== "queued";
  const showBuilder = (building || (!hasGuide && status !== "queued")) && !editing;
  const noKey = settings && !settings.has_key;

  return (
    <div className="page page-narrow space-y-6 py-8 print:py-0">
      <Link to={`/classes/${guide.class_id}?tab=study`} className="back-link print:hidden">
        <ArrowLeft size={16} /> {klass ? `${klass.name} study` : "Back"}
      </Link>

      <div className="card print:border-0 print:shadow-none">
        <div className="detail-strip print:hidden" style={{ backgroundColor: klass?.color }} />
        <div className="flex flex-wrap items-start justify-between gap-4 p-6">
          <div className="min-w-0">
            <div className="detail-eyebrow" style={{ color: klass?.color }}>{klass?.name}</div>
            <h1 className="detail-title">{exam ? exam.title : guide.title} study guide</h1>
            <div className="detail-meta">
              {exam && (
                <span className="flex items-center gap-1.5">
                  <GraduationCap size={14} /> {exam.type === "quiz" ? "Quiz" : "Exam"} {day(exam.date)}
                  {exam.window_start && ` – ${day(exam.due_date, "MMM d")}`}
                </span>
              )}
              <span>{pick.recording_ids.length === 1 ? "1 lecture" : `${pick.recording_ids.length} lectures`}{noteCount ? ` · ${noteCount} note${noteCount === 1 ? "" : "s"}` : ""}{pick.material_ids.length ? ` · ${pick.material_ids.length} material${pick.material_ids.length === 1 ? "" : "s"}` : ""}</span>
              {guide.built_at && <span>Written {day(guide.built_at.slice(0, 10), "MMM d")}{guide.edited ? ", edited by you" : ""}</span>}
            </div>
          </div>
          {hasGuide && !editing && (
            <div className="flex flex-wrap gap-2 print:hidden">
              <button className="btn-primary" onClick={() => setSharing((v) => !v)}>
                <Share2 size={15} /> Share{guide.share_count ? ` (${guide.share_count})` : ""}
              </button>
              <button className="btn-ghost" onClick={() => { setEditing(true); setBuilding(false); }}><Pencil size={15} /> Edit</button>
              <button className="btn-ghost" onClick={() => setBuilding((v) => !v)} disabled={noKey}><RefreshCw size={15} /> Rewrite</button>
              <a className="btn-ghost" href={`/api/study-guides/${guide.id}/download`}><Download size={15} /> .md</a>
              <button className="btn-ghost" onClick={() => (inAndroidApp() ? androidSend("print") : window.print())}><Printer size={15} /> Print</button>
            </div>
          )}
        </div>
      </div>

      {sharing && hasGuide && (
        <section className="card p-6 print:hidden">
          <h2 className="mb-3 flex items-center gap-2 font-display text-xl text-ink"><Share2 size={17} /> Share links</h2>
          <ShareLinks guideId={guide.id} onCount={(n) => setGuide((g) => ({ ...g, share_count: n }))} />
        </section>
      )}

      {status === "queued" && (
        <section className="card flex items-center gap-3 p-6 text-sm text-ink/70">
          <Loader2 size={18} className="animate-spin text-accent" />
          {lastJob?.mode === "standard"
            ? "Claude is writing the study guide. It usually takes a minute or two; you can leave this page."
            : "Claude is writing the study guide. Batch requests usually take a few minutes; you can leave this page."}
        </section>
      )}

      {showBuilder && (
        <section className="card space-y-6 p-6 print:hidden">
          <div>
            <h2 className="flex items-center gap-2 font-display text-xl text-ink">
              <Sparkles size={17} /> {hasGuide ? "Rewrite the study guide" : "Make the study guide"}
            </h2>
            <p className="mt-1 text-sm text-ink/60">
              {start ? `Starting with the lectures since the last exam (${day(start, "MMM d")}).` : "Starting with every lecture before the exam."} Change anything below; nothing is sent until you press the button.
            </p>
          </div>

          <div>
            <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
              <h3 className="label !mb-0">Lectures</h3>
              <div className="flex gap-3 text-sm font-semibold text-accent">
                <button type="button" className="hover:underline" onClick={() => update({ recording_ids: inside.map((l) => l.id) })}>Since last exam</button>
                <button type="button" className="hover:underline" onClick={() => update({ recording_ids: lectures.map((l) => l.id) })}>All</button>
                <button type="button" className="hover:underline" onClick={() => update({ recording_ids: [] })}>None</button>
              </div>
            </div>
            {lectures.length === 0 ? (
              <p className="rounded-xl bg-wash/60 px-4 py-3 text-sm text-ink/60">
                No lectures in {klass?.name || "this class"} have a transcript or summary yet. Record or upload lectures first.
              </p>
            ) : (
              <ul className="divide-y divide-line/70 overflow-hidden rounded-xl border border-line">
                {(inside.length ? inside : []).map((l) => (
                  <LectureRow key={l.id} lecture={l} source={pick.source} checked={picked.has(l.id)} onChange={() => toggle("recording_ids", l.id)} />
                ))}
                {inside.length === 0 && <li className="px-4 py-3 text-sm text-ink/55">No lectures recorded since the last exam.</li>}
                {outside.length > 0 && (
                  <li>
                    <button type="button" className="w-full px-4 py-2.5 text-left text-sm font-semibold text-accent hover:bg-wash/60" onClick={() => setShowOthers((v) => !v)}>
                      {showOthers ? "Hide" : "Show"} {outside.length} other lecture{outside.length === 1 ? "" : "s"} in this class
                    </button>
                  </li>
                )}
                {showOthers && outside.map((l) => (
                  <LectureRow key={l.id} lecture={l} source={pick.source} checked={picked.has(l.id)} onChange={() => toggle("recording_ids", l.id)} />
                ))}
              </ul>
            )}
          </div>

          <div>
            <h3 className="label">From each lecture, use</h3>
            <div className="segmented text-sm">
              <button type="button" aria-pressed={pick.source === "summaries"} onClick={() => update({ source: "summaries" })}>Summaries</button>
              <button type="button" aria-pressed={pick.source === "transcripts"} onClick={() => update({ source: "transcripts" })}>Full transcripts</button>
            </div>
            <p className="mt-1.5 text-xs text-ink/55">
              {pick.source === "summaries"
                ? "Cheaper and focused. Lectures without a summary use their transcript."
                : "Catches every detail and example, but costs several times more."}
            </p>
          </div>

          <div>
            <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
              <h3 className="label !mb-0">My notes</h3>
              {notes.length > 0 && (
                <div className="flex gap-3 text-sm font-semibold text-accent">
                  <button type="button" className="hover:underline" onClick={() => update({ note_ids: notesInside.map((n) => n.id) })}>Since last exam</button>
                  <button type="button" className="hover:underline" onClick={() => update({ note_ids: notes.map((n) => n.id) })}>All</button>
                  <button type="button" className="hover:underline" onClick={() => update({ note_ids: [] })}>None</button>
                </div>
              )}
            </div>
            {notes.length === 0 ? (
              <p className="rounded-xl bg-wash/60 px-4 py-3 text-sm text-ink/60">
                Notes you write for {klass?.name || "this class"}, here or in Obsidian, can go into the guide too. Blank ones are left out.
              </p>
            ) : (
              <ul className="divide-y divide-line/70 overflow-hidden rounded-xl border border-line">
                {notesInside.map((n) => <NoteRow key={n.id} note={n} checked={pick.note_ids.includes(n.id)} onChange={() => toggle("note_ids", n.id)} />)}
                {notesInside.length === 0 && <li className="px-4 py-3 text-sm text-ink/55">No notes written since the last exam.</li>}
                {notesOutside.length > 0 && (
                  <li>
                    <button type="button" className="w-full px-4 py-2.5 text-left text-sm font-semibold text-accent hover:bg-wash/60" onClick={() => setShowOtherNotes((v) => !v)}>
                      {showOtherNotes ? "Hide" : "Show"} {notesOutside.length} other note{notesOutside.length === 1 ? "" : "s"} in this class
                    </button>
                  </li>
                )}
                {showOtherNotes && notesOutside.map((n) => <NoteRow key={n.id} note={n} checked={pick.note_ids.includes(n.id)} onChange={() => toggle("note_ids", n.id)} />)}
              </ul>
            )}
          </div>

          <div>
            <div className="mb-2 flex items-center justify-between gap-2">
              <h3 className="label !mb-0">Class materials</h3>
              <Link to={`/classes/${guide.class_id}?tab=study#materials`} className="text-sm font-semibold text-accent hover:underline">Add materials</Link>
            </div>
            {materials.length === 0 ? (
              <p className="rounded-xl bg-wash/60 px-4 py-3 text-sm text-ink/60">
                Add slides, readings or old exams on the class's Study tab and they can go into the guide too. Old exams help Claude write practice questions in the same style.
              </p>
            ) : (
              <ul className="divide-y divide-line/70 overflow-hidden rounded-xl border border-line">
                {materials.map((m) => (
                  <li key={m.id}>
                    <label className="flex cursor-pointer items-center gap-3 px-4 py-2.5 hover:bg-wash/50">
                      <input type="checkbox" className="h-4 w-4 accent-accent" checked={pick.material_ids.includes(m.id)} onChange={() => toggle("material_ids", m.id)} />
                      <span className="min-w-0 flex-1">
                        <span className="block truncate text-sm font-semibold text-ink">{m.title}</span>
                        <span className="block text-xs text-ink/55">{m.kind_label} · {m.words.toLocaleString()} words</span>
                      </span>
                    </label>
                  </li>
                ))}
              </ul>
            )}
          </div>

          <div>
            <button type="button" className="text-sm font-semibold text-accent hover:underline" onClick={() => setShowInstructions((v) => !v)}>
              {showInstructions ? "Hide instructions" : "Change what the guide includes"}
            </button>
            {showInstructions && (
              <div className="mt-2 space-y-2">
                <textarea className="input min-h-[11rem] font-mono text-xs leading-relaxed" value={pick.instructions} onChange={(e) => update({ instructions: e.target.value })} />
                <button type="button" className="text-xs text-ink/55 underline" onClick={() => update({ instructions: guide.default_instructions })}>Back to the default</button>
              </div>
            )}
          </div>

          {guide.edited && hasGuide && (
            <p className="flex items-center gap-2 rounded-lg bg-danger/10 px-3 py-2 text-sm text-danger">
              <AlertTriangle size={15} /> You've edited this guide. Rewriting replaces your edits with Claude's new version.
            </p>
          )}

          {noKey ? (
            <p className="text-sm text-ink/65">
              To write study guides with Claude, add your Anthropic API key in{" "}
              <Link to="/settings#claude" className="font-semibold text-accent underline">Settings → Claude</Link>.
            </p>
          ) : (
            <div className="space-y-3">
              {showPicker && tokens && choice && (
                <ModelPicker
                  settings={settings}
                  model={choice.model}
                  mode={choice.mode}
                  onChange={(model, mode) => setChoice({ model, mode })}
                  tokensIn={tokens.tokensIn}
                  tokensOut={tokens.tokensOut}
                  note={`Estimates for about ${(tokens.lectureWords + tokens.materialWords + tokens.noteWords).toLocaleString()} words of lectures, notes and materials (about ${Math.round(tokens.tokensIn / 1000)}k tokens in, ${Math.round(tokens.tokensOut / 1000)}k out). The real cost shows under Settings → Claude afterwards.`}
                />
              )}
              <div className="flex flex-wrap items-center gap-3">
                <button className="btn-primary" onClick={build} disabled={busy || !study || (!pick.recording_ids.length && !noteCount) || !settings}>
                  {busy ? <Loader2 size={16} className="animate-spin" /> : <Sparkles size={16} />}
                  {hasGuide ? "Rewrite study guide" : "Write study guide"}
                </button>
                {hasGuide && <button className="btn-ghost" onClick={() => setBuilding(false)}>Cancel</button>}
                <span className="text-sm text-ink/55">{cost}</span>
                <button type="button" className="text-sm font-semibold text-accent hover:underline" onClick={() => setShowPicker((v) => !v)}>
                  {showPicker ? "Hide models" : "Change model"}
                </button>
              </div>
            </div>
          )}
          {status === "failed" && lastJob?.error && <p className="alert-error">{lastJob.error}</p>}
          {error && <p className="alert-error">{error}</p>}
        </section>
      )}

      {editing && (
        <section className="card p-6">
          <SummaryEditor source={guide.content_md} saving={saving} onSave={saveText} onCancel={() => setEditing(false)} />
        </section>
      )}

      {hasGuide && !editing && (
        <section className="card p-6 sm:p-8 print:border-0 print:p-0 print:shadow-none">
          <Markdown source={guide.content_md} lectures={guide.lectures} onLecture={openLecture} className="study-guide !text-[0.95rem]" />
          {lastJob?.status === "failed" && status === "done" && (
            <p className="mt-4 text-xs text-danger print:hidden">The last rewrite didn't work: {lastJob.error}</p>
          )}
        </section>
      )}
    </div>
  );
}

function NoteRow({ note, checked, onChange }) {
  return (
    <li>
      <label className="flex cursor-pointer items-center gap-3 px-4 py-2.5 hover:bg-wash/50">
        <input type="checkbox" className="h-4 w-4 accent-accent" checked={checked} onChange={onChange} />
        <span className="min-w-0 flex-1">
          <span className="block truncate text-sm font-semibold text-ink">{noteTitle(note)}</span>
          <span className="block text-xs text-ink/55">{day(note.date)} · {note.words.toLocaleString()} word{note.words === 1 ? "" : "s"}</span>
        </span>
      </label>
    </li>
  );
}

function LectureRow({ lecture, source, checked, onChange }) {
  const { words, kind } = lectureWords(lecture, source);
  return (
    <li>
      <label className="flex cursor-pointer items-center gap-3 px-4 py-2.5 hover:bg-wash/50">
        <input type="checkbox" className="h-4 w-4 accent-accent" checked={checked} onChange={onChange} />
        <span className="min-w-0 flex-1">
          <span className="block truncate text-sm font-semibold text-ink">{lecture.title}</span>
          <span className="block text-xs text-ink/55">{day(lecture.date)} · {words.toLocaleString()} words</span>
        </span>
        <span className={`rounded-full px-2 py-0.5 text-[0.7rem] font-semibold ${kind === "summary" ? "bg-success/15 text-success" : "bg-ink/5 text-ink/55"}`}>
          {kind === "summary" ? "Summary" : "Transcript"}
        </span>
      </label>
    </li>
  );
}
