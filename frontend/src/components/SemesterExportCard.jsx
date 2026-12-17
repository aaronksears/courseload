import { useEffect, useState } from "react";
import { Archive, Download, Trash2, Image } from "lucide-react";
import api from "../lib/api";
import { formatBytes } from "../lib/recordings";

const plural = (n, word) => `${n} ${word}${n === 1 ? "" : word.endsWith("s") ? "es" : "s"}`;

// Settings > Account and app: download everything from a semester, then free
// up space by deleting its photos. Lecture audio is deleted from Settings > Recordings.
export default function SemesterExportCard() {
  const [terms, setTerms] = useState(null);
  const [audio, setAudio] = useState(true);
  const [confirming, setConfirming] = useState(null);
  const [msg, setMsg] = useState(null);

  const load = () => api.get("/semester/terms").then((r) => setTerms(r.data)).catch(() => setTerms([]));
  useEffect(() => { load(); }, []);

  const removePhotos = async (term) => {
    setConfirming(null);
    try {
      const { data } = await api.delete("/semester/photos", { params: { term } });
      setMsg({ ok: true, text: `Deleted ${plural(data.deleted, "photo")} from ${term} and freed ${formatBytes(data.bytes)}.` });
      load();
    } catch (e) {
      setMsg({ ok: false, text: e?.response?.data?.detail || "Couldn't delete the photos." });
    }
  };

  return (
    <div id="semester-export" className="card scroll-mt-24 p-6">
      <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink">
        <Archive size={17} /> Wrap up a semester
      </h2>
      <p className="mb-4 text-sm text-ink/60">
        Download everything from a term as one zip, with a folder for each class: assignments as a spreadsheet, attached
        files, and each lecture's summary, transcript, audio and photos. Then delete the photos to free up space.
      </p>
      {terms === null ? (
        <p className="text-sm text-ink/50">Loading…</p>
      ) : terms.length === 0 ? (
        <p className="text-sm text-ink/50">No classes yet.</p>
      ) : (
        <>
          <label className="mb-3 flex items-center gap-2 text-sm text-ink/75">
            <input type="checkbox" checked={audio} onChange={(e) => setAudio(e.target.checked)} />
            Include lecture audio (the biggest part)
          </label>
          <div className="divide-y divide-line rounded-xl border border-line">
            {terms.map((t) => {
              const size = t.file_bytes + t.photo_bytes + (audio ? t.audio_bytes : 0);
              return (
                <div key={t.term} className="flex flex-wrap items-center gap-3 px-4 py-3">
                  <div className="min-w-0 flex-1">
                    <p className="font-semibold text-ink">
                      {t.term}
                      {t.archived && <span className="ml-2 text-xs font-normal text-ink/50">archived</span>}
                    </p>
                    <p className="text-xs text-ink/55">
                      {plural(t.classes, "class")} · {plural(t.assignments, "assignment")} · {plural(t.lectures, "lecture")}
                      {t.photos ? ` · ${plural(t.photos, "photo")} (${formatBytes(t.photo_bytes)})` : ""}
                      {size ? ` · about ${formatBytes(size)}` : ""}
                    </p>
                  </div>
                  {confirming === t.term ? (
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="text-xs text-danger">Delete {plural(t.photos, "photo")} from {t.term}? This can't be undone.</span>
                      <button className="btn-danger !py-1.5" onClick={() => removePhotos(t.term)}>Delete</button>
                      <button className="btn-ghost !py-1.5" onClick={() => setConfirming(null)}>Cancel</button>
                    </div>
                  ) : (
                    <div className="flex items-center gap-2">
                      <a className="btn-ghost !py-1.5" href={`/api/semester/export.zip?term=${encodeURIComponent(t.term)}&audio=${audio}`}>
                        <Download size={15} /> Download all
                      </a>
                      <button className="btn-danger !py-1.5" disabled={!t.photos} onClick={() => setConfirming(t.term)}>
                        <Trash2 size={15} /> Delete photos
                      </button>
                    </div>
                  )}
                </div>
              );
            })}
          </div>
          <p className="mt-3 flex items-start gap-1.5 text-xs text-ink/50">
            <Image size={13} className="mt-0.5 flex-shrink-0" />
            Photos are lecture photos and images attached to assignments. Notes, transcripts, summaries and other files are kept.
            To delete a term's audio, use Recording storage in the Recordings tab.
          </p>
        </>
      )}
      {msg && <p className={`mt-3 ${msg.ok ? "alert-success" : "alert-error"}`}>{msg.text}</p>}
    </div>
  );
}
