import { useCallback, useEffect, useRef, useState } from "react";
import { Link } from "react-router-dom";
import { format, parseISO } from "date-fns";
import { BookOpen, ChevronRight, ClipboardPaste, Download, FileText, GraduationCap, Loader2, Presentation, Trash2, Upload } from "lucide-react";
import api from "../lib/api";
import { MATERIAL_ACCEPT, guideStatusLabel } from "../lib/studyGuides";

const KIND_ICON = { slides: Presentation, reading: BookOpen, old_exam: GraduationCap, notes: FileText, other: FileText };

// The Study tab on a class page: a study guide for each exam, and the class's
// materials (slides, readings, old exams, notes) that guides can draw on.
export default function ClassStudy({ klass }) {
  const [data, setData] = useState(null);
  const [error, setError] = useState(null);
  const [kind, setKind] = useState("slides");
  const [uploading, setUploading] = useState(false);
  const [pasting, setPasting] = useState(false);
  const [paste, setPaste] = useState({ title: "", text: "", kind: "notes" });
  const fileInput = useRef(null);

  const load = useCallback(() => {
    api.get(`/classes/${klass.id}/study`).then((r) => setData(r.data)).catch(() => setError("Couldn't load study guides."));
  }, [klass.id]);
  useEffect(load, [load]);

  const upload = async (e) => {
    const files = [...(e.target.files || [])];
    if (!files.length) return;
    setUploading(true);
    setError(null);
    const form = new FormData();
    files.forEach((f) => form.append("files", f));
    form.append("kind", kind);
    try {
      await api.post(`/classes/${klass.id}/materials`, form);
      load();
    } catch (err) {
      setError(err?.response?.data?.detail || "Upload failed.");
    } finally {
      setUploading(false);
      if (fileInput.current) fileInput.current.value = "";
    }
  };

  const savePaste = async (e) => {
    e.preventDefault();
    setError(null);
    try {
      await api.post(`/classes/${klass.id}/materials/text`, paste);
      setPaste({ title: "", text: "", kind: "notes" });
      setPasting(false);
      load();
    } catch (err) {
      setError(err?.response?.data?.detail?.[0]?.msg || err?.response?.data?.detail || "Couldn't save that.");
    }
  };

  const remove = async (m) => {
    if (!confirm(`Remove "${m.title}" from ${klass.name}?`)) return;
    await api.delete(`/materials/${m.id}`).catch(() => {});
    load();
  };

  const changeKind = async (m, k) => {
    await api.patch(`/materials/${m.id}`, { kind: k }).catch(() => {});
    load();
  };

  if (!data) {
    return error ? <p className="alert-error">{error}</p> : <p className="py-8 text-center text-sm text-ink/50">Loading…</p>;
  }
  const kinds = data.kinds || {};

  return (
    <div className="space-y-6">
      <section className="card p-6">
        <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink">
          <GraduationCap size={18} /> Exam study guides
        </h2>
        <p className="mb-4 text-sm text-ink/60">
          Claude writes each guide from your lectures since the exam before it, plus any materials you pick. You see the cost before anything is sent.
        </p>
        {data.exams.length === 0 ? (
          <p className="rounded-xl bg-wash/60 px-4 py-3 text-sm text-ink/60">
            No exams or quizzes in {klass.name} yet. Add one as an assignment with the type Exam or Quiz and it shows up here.
          </p>
        ) : (
          <ul className="divide-y divide-line/70 overflow-hidden rounded-xl border border-line">
            {data.exams.map((e) => (
              <li key={e.id}>
                <Link to={`/exams/${e.id}/guide`} className="flex items-center gap-3 px-4 py-3 transition hover:bg-wash/60">
                  <span className="min-w-0 flex-1">
                    <span className="block truncate font-semibold text-ink">{e.title}</span>
                    <span className="block text-xs text-ink/55">
                      {e.type === "quiz" ? "Quiz" : "Exam"} {format(parseISO(e.date), "EEE MMM d")}
                      {" · "}
                      {e.lectures_in_range === 1 ? "1 lecture" : `${e.lectures_in_range} lectures`}
                      {e.default_start ? ` since ${format(parseISO(e.default_start), "MMM d")}` : " from the start of term"}
                    </span>
                  </span>
                  <GuideBadge guide={e.guide} />
                  <ChevronRight size={16} className="flex-shrink-0 text-ink/35" />
                </Link>
              </li>
            ))}
          </ul>
        )}
      </section>

      <section className="card p-6" id="materials">
        <div className="mb-1 flex flex-wrap items-center justify-between gap-3">
          <h2 className="flex items-center gap-2 font-display text-xl text-ink">
            <BookOpen size={18} /> Class materials
          </h2>
          <div className="flex flex-wrap items-center gap-2">
            <select className="input !w-auto !py-2 text-sm" value={kind} onChange={(e) => setKind(e.target.value)} aria-label="What you're adding">
              {Object.entries(kinds).map(([id, label]) => <option key={id} value={id}>{label}</option>)}
            </select>
            <input ref={fileInput} type="file" multiple accept={MATERIAL_ACCEPT} className="hidden" onChange={upload} />
            <button className="btn-primary" onClick={() => fileInput.current?.click()} disabled={uploading}>
              {uploading ? <Loader2 size={16} className="animate-spin" /> : <Upload size={16} />} {uploading ? "Reading…" : "Add files"}
            </button>
            <button className="btn-ghost" onClick={() => setPasting((v) => !v)}>
              <ClipboardPaste size={16} /> Paste text
            </button>
          </div>
        </div>
        <p className="mb-4 text-sm text-ink/60">
          Slides, readings, old exams and notes. PDFs, PowerPoint (.pptx), Word (.docx) and text files are read for study guides.
        </p>

        {pasting && (
          <form onSubmit={savePaste} className="mb-4 space-y-3 rounded-xl border border-line bg-wash/40 p-4">
            <div className="flex flex-wrap gap-3">
              <input className="input min-w-[12rem] flex-1" placeholder="Name, like Chapter 4 reading" value={paste.title} onChange={(e) => setPaste({ ...paste, title: e.target.value })} required />
              <select className="input !w-auto" value={paste.kind} onChange={(e) => setPaste({ ...paste, kind: e.target.value })} aria-label="Kind">
                {Object.entries(kinds).map(([id, label]) => <option key={id} value={id}>{label}</option>)}
              </select>
            </div>
            <textarea className="input min-h-[8rem] text-sm" placeholder="Paste the text here" value={paste.text} onChange={(e) => setPaste({ ...paste, text: e.target.value })} required />
            <div className="flex gap-2">
              <button className="btn-primary" type="submit">Save</button>
              <button className="btn-ghost" type="button" onClick={() => setPasting(false)}>Cancel</button>
            </div>
          </form>
        )}

        {error && <p className="alert-error mb-3">{error}</p>}

        {data.materials.length === 0 ? (
          <p className="rounded-xl bg-wash/60 px-4 py-3 text-sm text-ink/60">Nothing added yet.</p>
        ) : (
          <ul className="divide-y divide-line/70 overflow-hidden rounded-xl border border-line">
            {data.materials.map((m) => {
              const Icon = KIND_ICON[m.kind] || FileText;
              return (
                <li key={m.id} className="flex items-center gap-3 px-4 py-3">
                  <Icon size={18} className="flex-shrink-0 text-ink/45" />
                  <span className="min-w-0 flex-1">
                    <span className="block truncate font-semibold text-ink">{m.title}</span>
                    <span className={`block text-xs ${m.usable ? "text-ink/55" : "text-danger"}`}>
                      {m.usable ? `${m.words.toLocaleString()} words` : m.note}
                      {m.filename && m.filename !== m.title ? ` · ${m.filename}` : ""}
                    </span>
                  </span>
                  <select className="input !w-auto !py-1 !text-xs" value={m.kind} onChange={(e) => changeKind(m, e.target.value)} aria-label={`Kind of ${m.title}`}>
                    {Object.entries(kinds).map(([id, label]) => <option key={id} value={id}>{label}</option>)}
                  </select>
                  <a href={`/api/materials/${m.id}/file`} className="icon-btn" title="Open" aria-label={`Open ${m.title}`} target="_blank" rel="noreferrer">
                    <Download size={15} />
                  </a>
                  <button className="icon-btn" onClick={() => remove(m)} title="Remove" aria-label={`Remove ${m.title}`}>
                    <Trash2 size={15} />
                  </button>
                </li>
              );
            })}
          </ul>
        )}
      </section>
    </div>
  );
}

export function GuideBadge({ guide }) {
  const s = guideStatusLabel(guide);
  if (!s) return <span className="rounded-full bg-ink/5 px-2.5 py-1 text-xs font-semibold text-ink/50">No guide yet</span>;
  return <span className={`rounded-full px-2.5 py-1 text-xs font-semibold ${s.tone}`}>{s.label}</span>;
}
