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

const plural = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;

// In the Mac app: your notes, both ways, in a vault with a folder per semester and class.
function NotesVault() {
  const { available, state, refresh } = useMacState();
  const [error, setError] = useState(null);
  const v = state?.vaults;
  if (available && state && !v) {
    return (
      <div className="mb-5 rounded-xl border border-line bg-wash/40 p-4 text-sm text-ink/60">
        <p className="font-semibold text-ink">Your notes in Obsidian</p>
        Update the Mac app (Settings, Updates) to keep your notes in step with a vault.
      </div>
    );
  }
  if (!available) {
    return (
      <p className="mb-5 rounded-xl border border-line bg-wash/40 p-4 text-sm text-ink/60">
        <span className="font-semibold text-ink">Your notes in Obsidian: </span>
        open this page in the CourseLoad Mac app to pick a vault. Notes you write here or there then show up in both.
      </p>
    );
  }
  if (!v) return null;
  const call = (type, payload) => {
    setError(null);
    return macRequest(type, payload).then(refresh).catch((e) => setError(String(e?.message || e)));
  };
  const name = v.folder ? v.folder.split("/").filter(Boolean).pop() : "";
  const p = v.paused;
  return (
    <div className="mb-5 space-y-3 rounded-xl border border-line bg-wash/40 p-4">
      <p className="text-sm font-semibold text-ink">Your notes, both ways</p>
      <p className="text-sm text-ink/60">
        Pick a vault, and CourseLoad keeps a folder in it for each semester, with a folder for each class and a note for
        every lecture. Write in Obsidian or in CourseLoad and it shows up in both while the Mac app is open. Summaries and
        topics go in each class's CourseLoad folder. The rest of the vault is never read or changed.
      </p>
      {v.folder ? (
        <div className="flex flex-wrap items-center gap-3">
          <label className="flex items-center gap-2 text-sm font-semibold text-ink">
            <input type="checkbox" checked={v.enabled} onChange={(e) => call("vaults.set", { enabled: e.target.checked })} />
            Sync with <span className="font-mono text-xs font-normal text-ink/70" title={v.folder}>{name}</span>
          </label>
          <button className="btn-ghost !py-1.5 text-sm" onClick={() => call("vaults.reveal")}><FolderOpen size={14} /> Show in Finder</button>
          <button className="btn-ghost !py-1.5 text-sm" onClick={() => call("vaults.choose")}>Change</button>
          {v.enabled && (
            <button className="btn-ghost !py-1.5 text-sm" onClick={() => call("vaults.syncNow")} disabled={v.running}>
              {v.running ? <Loader2 size={14} className="animate-spin" /> : <RefreshCw size={14} />} Sync now
            </button>
          )}
        </div>
      ) : (
        <button className="btn-primary" onClick={() => call("vaults.choose")}><FolderOpen size={16} /> Choose your vault</button>
      )}
      {v.folder && (
        <label className="flex items-center gap-2 text-sm text-ink/70">
          <input type="checkbox" checked={v.transcripts} onChange={(e) => call("vaults.set", { transcripts: e.target.checked })} />
          Include full transcripts with the summaries
        </label>
      )}
      {v.enabled && p && (
        <div className="space-y-2 rounded-lg bg-danger/10 px-3 py-2.5 text-sm text-danger" role="alert">
          {p.kind === "vanished" && (
            <>
              <p>Syncing is paused: {plural(p.count, "note")} disappeared from the vault at once. Did you mean to delete {p.count === 1 ? "it" : "them"}?</p>
              <div className="flex flex-wrap gap-2">
                <button className="btn-ghost !py-1.5 text-sm" onClick={() => call("vaults.resume", { choice: "restore" })}>Put them back</button>
                <button className="btn-danger !py-1.5 text-sm" onClick={() => call("vaults.resume", { choice: "delete" })}>Delete them</button>
              </div>
            </>
          )}
          {p.kind === "existing" && (
            <>
              <p>Your vault already has {p.names.length === 1 ? "a folder called" : "folders called"} {p.names.join(", ")}. Use {p.names.length === 1 ? "it" : "them"}? The notes inside will be added to CourseLoad.</p>
              <div className="flex flex-wrap gap-2">
                <button className="btn-primary !py-1.5 text-sm" onClick={() => call("vaults.resume", { choice: "use" })}>Use {p.names.length === 1 ? "it" : "them"}</button>
                <button className="btn-ghost !py-1.5 text-sm" onClick={() => call("vaults.choose")}>Pick another vault</button>
              </div>
            </>
          )}
          {p.kind === "missing" && <p>{p.text}</p>}
        </div>
      )}
      {v.enabled && !p && (v.lastSync || v.lastError) && (
        <p className={`text-xs ${v.lastError ? "text-danger" : "text-ink/50"}`}>
          {v.lastError ? `Not synced: ${v.lastError}` : `In step ${timeAgo(v.lastSync)}: ${plural(v.notes, "note")}.`}
        </p>
      )}
      {v.enabled && v.skipped?.length > 0 && (
        <details className="text-xs text-ink/60">
          <summary className="cursor-pointer font-semibold">{plural(v.skipped.length, "file")} not synced</summary>
          <ul className="mt-1 list-disc space-y-0.5 pl-5">
            {v.skipped.map((s) => <li key={s.path}>{s.path}: {s.reason}</li>)}
          </ul>
        </details>
      )}
      {error && <p className="alert-error">{error}</p>}
    </div>
  );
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
      <p className="text-sm font-semibold text-ink">Lectures only, one way</p>
      <p className="text-sm text-ink/60">
        The Mac app writes your lecture summaries and topics into a CourseLoad folder in your vault and updates them every
        15 minutes while it's open. If you use the option above, you don't need this one too. Notes you edit in Obsidian are left alone; delete one to get CourseLoad's version back.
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

// Settings > Recordings and notes: download lectures as an Obsidian vault of linked notes.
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
      <NotesVault />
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
