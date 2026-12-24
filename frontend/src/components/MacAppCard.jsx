import { useEffect, useState } from "react";
import { Bell, Laptop, Loader2, RefreshCw } from "lucide-react";
import { macRequest, useMacState } from "../lib/macApp";
import TranscriptionPanel from "./TranscriptionPanel";

// Settings > Recordings and notes, in the Mac app only: transcription and class reminders.
export default function MacAppCard() {
  const { available, state, refresh } = useMacState();
  if (!available) return null;
  return (
    <>
      <TranscriptionPanel state={state} />
      <div id="mac-app" className="card scroll-mt-24 space-y-5 p-6">
        <h2 className="flex items-center gap-2 font-display text-xl text-ink">
          <Laptop size={17} /> Mac app
        </h2>
        <Reminders reminders={state?.reminders} onSaved={refresh} />
      </div>
    </>
  );
}

function Reminders({ reminders, onSaved }) {
  if (!reminders) return null;
  const save = (patch) => macRequest("settings.set", patch).then(onSaved);
  return (
    <div className="space-y-2">
      <label className="flex items-center gap-2 text-sm font-semibold text-ink">
        <input type="checkbox" checked={reminders.enabled} onChange={(e) => save({ reminders: e.target.checked })} />
        <Bell size={15} /> Remind me to record when a class starts
      </label>
      {reminders.enabled && (
        <label className="ml-6 flex items-center gap-2 text-sm text-ink/70">
          <select
            className="input !w-auto !py-1"
            value={reminders.minutesBefore}
            onChange={(e) => save({ reminderMinutes: Number(e.target.value) })}
          >
            {[0, 1, 2, 5, 10].map((m) => <option key={m} value={m}>{m === 0 ? "At" : `${m} min before`}</option>)}
          </select>
          the start time, with a Record button.
        </label>
      )}
    </div>
  );
}

// Settings > Server, in the Mac app only: rebuild the Mac app from the CourseLoad folder.
export function MacUpdatesCard() {
  const { available, state } = useMacState();
  if (!available) return null;
  return (
    <div id="mac-updates" className="card scroll-mt-24 p-6">
      <h2 className="mb-4 flex items-center gap-2 font-display text-xl text-ink">
        <Laptop size={17} /> Mac app updates
      </h2>
      <Updates updater={state?.updater} />
    </div>
  );
}

function Updates({ updater: live }) {
  const [info, setInfo] = useState(null);
  const [repo, setRepo] = useState("");
  const [error, setError] = useState(null);
  const u = live || info;

  const check = () => macRequest("update.check").then((r) => { setInfo(r); setRepo(r.repoPath || ""); }).catch((e) => setError(String(e?.message || e)));
  useEffect(() => { check(); }, []);

  const saveRepo = async () => {
    await macRequest("settings.set", { repoPath: repo.trim() });
    check();
  };
  const run = () => { setError(null); macRequest("update.run").catch((e) => setError(String(e?.message || e))); };

  if (!u) return null;
  return (
    <div className="space-y-2">
      <p className="text-sm text-ink/65">
        This copy is version <span className="font-mono">{u.current}</span>.
        {u.latest && (u.available
          ? <> Your CourseLoad folder has <span className="font-mono">{u.latest}</span>.</>
          : " It's up to date with your CourseLoad folder.")}
      </p>
      <div className="flex flex-wrap items-center gap-2">
        {u.available && (
          <button className="btn-primary" onClick={run} disabled={u.building || !!u.blockedBy}>
            {u.building ? <Loader2 size={15} className="animate-spin" /> : <RefreshCw size={15} />}
            {u.building ? "Building…" : "Update and restart"}
          </button>
        )}
        <button className="btn-ghost" onClick={check} disabled={u.building}>Check again</button>
        {u.available && u.blockedBy && <span className="text-xs text-ink/55">{u.blockedBy}</span>}
      </div>
      {u.building && u.log && <pre className="max-h-40 overflow-auto rounded-lg bg-wash p-3 text-[11px] leading-snug text-ink/60">{u.log}</pre>}
      {(u.error || error) && <p className="text-sm text-danger">{u.error || error}</p>}
      {!u.building && u.log && u.error && <pre className="max-h-40 overflow-auto rounded-lg bg-wash p-3 text-[11px] leading-snug text-ink/60">{u.log}</pre>}
      <details className="text-sm text-ink/60">
        <summary className="cursor-pointer">CourseLoad folder</summary>
        <div className="mt-2 flex gap-2">
          <input className="input flex-1 font-mono text-xs" value={repo} onChange={(e) => setRepo(e.target.value)} />
          <button className="btn-ghost" onClick={saveRepo}>Save</button>
        </div>
        <p className="mt-1 text-xs">The app rebuilds itself from the mac folder here, after you pull or merge changes.</p>
      </details>
    </div>
  );
}
