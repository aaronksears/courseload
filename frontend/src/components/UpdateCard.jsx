import { useEffect, useRef, useState } from "react";
import { DownloadCloud, RefreshCw } from "lucide-react";
import api from "../lib/api";

const short = (sha) => (sha ? sha.slice(0, 7) : "unknown");

// Settings card that updates the app from GitHub. Only the app's owner sees it.
export default function UpdateCard() {
  const [info, setInfo] = useState(null);
  const [check, setCheck] = useState(null);
  const [msg, setMsg] = useState(null);
  const [busy, setBusy] = useState(null);
  const [updating, setUpdating] = useState(false);
  const [progress, setProgress] = useState("");
  const startVersion = useRef(null);

  const loadStatus = async () => {
    const { data } = await api.get("/update/status");
    setInfo(data);
    return data;
  };

  useEffect(() => {
    loadStatus()
      .then((d) => {
        if (d.can_update && (d.pending || d.status?.state === "running")) {
          startVersion.current = d.version;
          setUpdating(true);
        }
      })
      .catch(() => {});
  }, []);

  // While an update runs, follow it. The app goes offline while it restarts, so failed
  // requests are expected; a new version answering /health means it's done.
  useEffect(() => {
    if (!updating) return;
    const timer = setInterval(async () => {
      try {
        const { data: health } = await api.get("/health");
        if (health.version && health.version !== startVersion.current) {
          setProgress("Updated. Reloading…");
          clearInterval(timer);
          setTimeout(() => window.location.reload(), 1200);
          return;
        }
        const d = await loadStatus();
        const s = d.status || {};
        if (d.stalled) {
          setUpdating(false);
          setMsg({ ok: false, text: "The server didn't pick up the request. Check that the updater is installed (sudo bash scripts/install-updater.sh)." });
        } else if (s.state === "running" || d.pending) {
          setProgress(s.state === "running" ? s.message : "Waiting for the server to start…");
        } else if (["failed", "up_to_date", "success"].includes(s.state)) {
          setUpdating(false);
          setMsg({ ok: s.state !== "failed", text: s.message });
        }
      } catch {
        setProgress("Restarting the app…");
      }
    }, 3000);
    return () => clearInterval(timer);
  }, [updating]);

  if (!info?.can_update) return null;

  const runCheck = async () => {
    setBusy("check");
    setMsg(null);
    try {
      setCheck((await api.get("/update/check")).data);
    } catch (err) {
      setMsg({ ok: false, text: err?.response?.data?.detail || "Couldn't check for updates." });
    } finally {
      setBusy(null);
    }
  };

  const start = async () => {
    setBusy("start");
    setMsg(null);
    try {
      await api.post("/update/start");
      startVersion.current = info.version;
      setProgress("Waiting for the server to start…");
      setUpdating(true);
    } catch (err) {
      setMsg({ ok: false, text: err?.response?.data?.detail || "Couldn't start the update." });
    } finally {
      setBusy(null);
    }
  };

  const last = info.status || {};

  return (
    <div id="updates" className="card scroll-mt-24 p-6">
      <h2 className="mb-2 flex items-center gap-2 font-display text-xl text-ink">
        <DownloadCloud size={17} /> App updates
      </h2>
      <p className="mb-4 text-sm text-ink/60">
        Running version <span className="font-mono">{short(info.version)}</span>.
        {" "}Updating backs up your data first, then downloads the latest version from GitHub and restarts the app. It takes a few minutes.
      </p>

      {!info.updater_installed && (
        <p className="alert-error mb-4">
          One-time setup needed. On the server, in the app's folder, run{" "}
          <code className="font-mono">sudo bash scripts/install-updater.sh</code>
        </p>
      )}

      {check && !updating && (
        <div className="mb-4 text-sm text-ink/80">
          {check.up_to_date ? (
            <p>You're on the latest version.</p>
          ) : (
            <>
              <p className="font-semibold text-ink">
                {check.behind_by ? `${check.behind_by} update${check.behind_by === 1 ? "" : "s"} available` : "A newer version is available"}
              </p>
              <ul className="mt-1 list-disc space-y-0.5 pl-5">
                {(check.changes.length ? check.changes : [check.latest_message]).map((c, i) => (
                  <li key={i}>{c}</li>
                ))}
              </ul>
            </>
          )}
        </div>
      )}

      {updating && (
        <p className="mb-4 flex items-center gap-2 text-sm text-ink/80">
          <RefreshCw size={15} className="animate-spin" /> {progress || "Starting…"}
        </p>
      )}

      {msg && <p className={`mb-4 ${msg.ok ? "alert-success" : "alert-error"}`}>{msg.text}</p>}

      {!updating && !msg && last.state === "failed" && (
        <p className="alert-error mb-4">Last update failed: {last.message}</p>
      )}

      <div className="flex flex-wrap gap-2">
        <button onClick={runCheck} disabled={!!busy || updating} className="btn-ghost">
          {busy === "check" ? "Checking…" : "Check for updates"}
        </button>
        <button
          onClick={start}
          disabled={!!busy || updating || !info.updater_installed || check?.up_to_date}
          className="btn-primary"
        >
          {updating ? "Updating…" : "Update now"}
        </button>
      </div>
      {last.backup && (
        <p className="mt-3 text-xs text-ink/50">Latest backup: {last.backup}</p>
      )}
    </div>
  );
}
