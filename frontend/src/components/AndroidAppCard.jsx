import { useState } from "react";
import { BatteryCharging, Check, Download, Loader2, Smartphone } from "lucide-react";
import { androidRequest, useAndroidState } from "../lib/androidApp";

// Settings, in the Android app only: uploads, staying awake to record, and updates.
export default function AndroidAppCard() {
  const { available, state, refresh, set } = useAndroidState();
  const [busy, setBusy] = useState(null);
  const [error, setError] = useState(null);
  if (!available || !state) return null;

  const run = async (key, type) => {
    setBusy(key);
    setError(null);
    try {
      await androidRequest(type);
      await refresh();
    } catch (e) {
      setError(e.message);
    } finally {
      setBusy(null);
    }
  };

  return (
    <div id="android-app" className="card scroll-mt-24 space-y-5 p-6">
      <div>
        <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink"><Smartphone size={17} /> This app</h2>
        <p className="text-sm text-quiet">Build {state.build}. Recordings are saved on this phone first, then uploaded.</p>
      </div>

      {state.frost !== undefined && ( // an app from before the new style doesn't say
        <div role="radiogroup" aria-label="Style" className="flex w-full max-w-xs rounded-full border border-line bg-wash/70 p-1 text-sm font-semibold">
          {[["Classic", false], ["New", true]].map(([label, frost]) => (
            <button key={label} type="button" role="radio" aria-checked={state.frost === frost} onClick={() => state.frost !== frost && set({ frost })}
              className={`h-10 flex-1 rounded-full transition ${state.frost === frost ? "bg-ink text-paper" : "text-quiet"}`}>{label}</button>
          ))}
        </div>
      )}

      <div className="space-y-3">
        <label className="flex items-center gap-2 text-sm font-semibold text-ink">
          <input type="checkbox" checked={state.allowMobileData} onChange={(e) => set({ allowMobileData: e.target.checked })} />
          Upload recordings over mobile data
        </label>
        <label className="flex items-center gap-2 text-sm font-semibold text-ink">
          <input type="checkbox" checked={state.uploadDuringClass} onChange={(e) => set({ uploadDuringClass: e.target.checked })} />
          Upload while recording
        </label>
      </div>

      {state.batteryOk ? (
        <p className="flex items-center gap-2 text-sm text-quiet"><Check size={15} /> Android won't stop long recordings to save battery.</p>
      ) : (
        <div className="space-y-2">
          <p className="text-sm text-quiet">Android may stop a long recording to save battery. Let CourseLoad run without limits.</p>
          <button className="btn-ghost" onClick={() => run("battery", "battery")} disabled={!!busy}>
            <BatteryCharging size={15} /> Allow long recordings
          </button>
        </div>
      )}

      <div className="space-y-2">
        {state.update ? (
          <>
            <p className="text-sm text-quiet">Build {state.update.build} is ready.{state.update.notes ? ` ${state.update.notes}` : ""}</p>
            <button className="btn-primary" onClick={() => run("update", "update.install")} disabled={!!busy}>
              {busy === "update" ? <Loader2 size={15} className="animate-spin" /> : <Download size={15} />}
              {busy === "update" ? "Downloading…" : "Update the app"}
            </button>
          </>
        ) : (
          <button className="btn-ghost" onClick={() => run("check", "update.check")} disabled={!!busy}>
            {busy === "check" ? <Loader2 size={15} className="animate-spin" /> : <Download size={15} />} Check for an update
          </button>
        )}
      </div>
      {error && <p className="alert-error">{error}</p>}
    </div>
  );
}
