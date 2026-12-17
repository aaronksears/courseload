import { useMemo, useState } from "react";
import { Download, FolderOpen, Loader2, NotebookPen, RefreshCw } from "lucide-react";
import { useData } from "../context/DataContext";
import { macRequest, useMacState } from "../lib/macApp";

function timeAgo(iso) {
  if (!iso) return "";
  const mins = Math.round((Date.now() - new Date(iso).getTime()) / 60000);
  if (mins < 1) return "just now";
  if (mins < 60) return `${mins} min ago`;
  return new Date(iso).toLocaleString([], { weekday: "short", hour: "numeric", minute: "2-digit" });
}

// In the Mac app: keep a vault folder up to date automatically.
function VaultSync() {
  const { available, state, refresh } = useMacState();
  const [error, setError] = useState(null);
  const o = state?.obsidian;
  if (!available || !o) return null;
  const call = (type, payload) => {
    setError(null);
    return macRequest(type, payload).then(refresh).catch((e) => setError(String(e?.message || e)));
  };
  const folderName = o.folder ? o.folder.split("/").filter(Boolean).pop() : "";
  return (
    <div className="mb-5 space-y-3 rounded-xl border border-line bg-wash/40 p-4">
      <p className="text-sm font-semibold text-ink">Keep a vault up to date</p>
      <p className="text-sm text-ink/60">
        The Mac app writes your notes into a CourseLoad folder in your vault and updates them every 15 minutes while
        it's open. Notes you edit in Obsidian are left alone; delete one to get CourseLoad's version back.
      </p>
      {o.folder ? (
        <div className="flex flex-wrap items-center gap-3">
          <label className="flex items-center gap-2 text-sm font-semibold text-ink">
            <input type="checkbox" checked={o.enabled} onChange={(e) => call("obsidian.set", { enabled: e.target.checked })} />
            Sync to <span className="font-mono text-xs font-normal text-ink/70" title={o.folder}>{folderName}/CourseLoad</span>
          </label>
          <button className="btn-ghost !py-1.5 text-sm" onClick={() => call("obsidian.choose")}><FolderOpen size={14} /> Change</button>
          {o.enabled && (
            <button className="btn-ghost !py-1.5 text-sm" onClick={() => call("obsidian.syncNow")} disabled={o.running}>
              {o.running ? <Loader2 size={14} className="animate-spin" /> : <RefreshCw size={14} />} Sync now
            </button>
          )}
        </div>
      ) : (
        <button className="btn-primary" onClick={() => call("obsidian.choose")}><FolderOpen size={16} /> Choose your vault</button>
      )}
      {o.folder && (
        <label className="flex items-center gap-2 text-sm text-ink/70">
          <input type="checkbox" checked={o.transcripts} onChange={(e) => call("obsidian.set", { transcripts: e.target.checked })} />
          Include full transcripts
        </label>
      )}
      {o.enabled && (o.lastSync || o.lastError) && (
        <p className={`text-xs ${o.lastError ? "text-danger" : "text-ink/50"}`}>
          {o.lastError
            ? `Last sync didn't work: ${o.lastError}`
            : `Synced ${timeAgo(o.lastSync)}: ${o.notes} notes${o.written ? `, ${o.written} updated` : ", nothing new"}.`}
          {!o.lastError && o.keptEdits?.length > 0 && ` Kept your edits to ${o.keptEdits.length} note${o.keptEdits.length === 1 ? "" : "s"}.`}
        </p>
      )}
      {error && <p className="alert-error">{error}</p>}
    </div>
  );
}

// Settings > Recordings: download lectures as an Obsidian vault of linked notes.
export default function ObsidianCard() {
  const { allClasses } = useData();
  const terms = useMemo(() => [...new Set(allClasses.map((c) => c.term).filter(Boolean))].sort().reverse(), [allClasses]);
  const [term, setTerm] = useState("");
  const [transcripts, setTranscripts] = useState(false);
  const params = new URLSearchParams();
  if (term) params.set("term", term);
  if (transcripts) params.set("transcripts", "true");
  const qs = params.toString();

  return (
    <div id="obsidian" className="card scroll-mt-24 p-6">
      <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink">
        <NotebookPen size={17} /> Obsidian
      </h2>
      <p className="mb-4 text-sm text-ink/60">
        Download your lectures as linked Markdown notes: one note per lecture with its summary, one per topic with every
        moment it came up, and one per class. Unzip it into your vault (or open the folder as a new vault) and Obsidian's
        graph view shows how each class's topics connect. Times in the notes open the lecture in CourseLoad.
      </p>
      <VaultSync />
      <div className="flex flex-wrap items-center gap-3">
        <select className="input !w-auto" value={term} onChange={(e) => setTerm(e.target.value)} aria-label="Which classes">
          <option value="">Every class</option>
          {terms.map((t) => <option key={t} value={t}>{t}</option>)}
        </select>
        <label className="flex items-center gap-2 text-sm text-ink/70">
          <input type="checkbox" checked={transcripts} onChange={(e) => setTranscripts(e.target.checked)} /> Include full transcripts
        </label>
        <a className="btn-primary" href={`/api/obsidian.zip${qs ? `?${qs}` : ""}`}>
          <Download size={16} /> Download vault
        </a>
      </div>
      <p className="mt-3 text-xs text-ink/45">Downloading again later replaces the same notes, so re-export after new lectures to keep the vault current.</p>
    </div>
  );
}
