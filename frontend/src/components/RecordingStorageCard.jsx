import { useEffect, useState } from "react";
import { HardDrive, Download, Trash2 } from "lucide-react";
import api from "../lib/api";
import { formatBytes } from "../lib/recordings";

// Settings > Recordings and notes: audio space by term, download a term's audio, then delete it.
export default function RecordingStorageCard() {
  const [rows, setRows] = useState(null);
  const [confirming, setConfirming] = useState(null);
  const [msg, setMsg] = useState(null);

  const load = () => api.get("/recordings/storage").then((r) => setRows(r.data)).catch(() => setRows([]));
  useEffect(() => { load(); }, []);

  const remove = async (term) => {
    setConfirming(null);
    try {
      const r = await api.delete("/recordings/storage/audio", { params: { term } });
      setMsg({ ok: true, text: `Deleted ${r.data.deleted} audio file${r.data.deleted === 1 ? "" : "s"} from ${term} and freed ${formatBytes(r.data.bytes)}. Transcripts and summaries are kept.` });
      load();
    } catch (err) {
      setMsg({ ok: false, text: err?.response?.data?.detail || "Couldn't delete the audio." });
    }
  };

  const total = (rows || []).reduce((s, r) => s + r.bytes, 0);

  return (
    <div id="storage" className="card scroll-mt-24 p-6">
      <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink">
        <HardDrive size={17} /> Recording storage
      </h2>
      <p className="mb-4 text-sm text-ink/60">
        Audio is kept on your server for the semester. At the end, download a term's audio for your backup, then delete it here. Transcripts and summaries stay.
        {rows?.length ? ` Using ${formatBytes(total)} in total.` : ""}
      </p>
      {rows === null ? (
        <p className="text-sm text-ink/50">Loading…</p>
      ) : rows.length === 0 ? (
        <p className="text-sm text-ink/50">No recordings yet.</p>
      ) : (
        <div className="divide-y divide-line rounded-xl border border-line">
          {rows.map((r) => (
            <div key={r.term} className="flex flex-wrap items-center gap-3 px-4 py-3">
              <div className="min-w-0 flex-1">
                <p className="font-semibold text-ink">{r.term}</p>
                <p className="text-xs text-ink/55">
                  {formatBytes(r.bytes)} · {r.parts} audio file{r.parts === 1 ? "" : "s"}
                  {r.deleted_parts ? ` · ${r.deleted_parts} already deleted` : ""}
                </p>
              </div>
              {confirming === r.term ? (
                <div className="flex flex-wrap items-center gap-2">
                  <span className="text-xs text-danger">Delete all {r.term} audio? This can't be undone.</span>
                  <button className="btn-danger !py-1.5" onClick={() => remove(r.term)}>Delete</button>
                  <button className="btn-ghost !py-1.5" onClick={() => setConfirming(null)}>Cancel</button>
                </div>
              ) : (
                <div className="flex items-center gap-2">
                  <a
                    className={`btn-ghost !py-1.5 ${r.parts ? "" : "pointer-events-none opacity-40"}`}
                    href={`/api/recordings/storage/audio.zip?term=${encodeURIComponent(r.term)}`}
                  >
                    <Download size={15} /> Download audio
                  </a>
                  <button className="btn-danger !py-1.5" disabled={!r.parts} onClick={() => setConfirming(r.term)}>
                    <Trash2 size={15} /> Delete audio
                  </button>
                </div>
              )}
            </div>
          ))}
        </div>
      )}
      {msg && <p className={`mt-3 ${msg.ok ? "alert-success" : "alert-error"}`}>{msg.text}</p>}
    </div>
  );
}
