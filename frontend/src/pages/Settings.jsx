import { useEffect, useState } from "react";
import { useLocation } from "react-router-dom";
import { KeyRound } from "lucide-react";
import { useAuth } from "../context/AuthContext";
import api from "../lib/api";
import SpreadsheetImport from "../components/SpreadsheetImport";
import SchoolSync from "../components/SchoolSync";
import AppearanceSettings from "../components/AppearanceSettings";
import UpdateCard from "../components/UpdateCard";
import InstallCard from "../components/InstallCard";
import ShortcutSettings from "../components/ShortcutSettings";
import TemplatesCard from "../components/TemplatesCard";

export default function Settings() {
  const { user } = useAuth();
  const [current, setCurrent] = useState("");
  const [next, setNext] = useState("");
  const [confirmPw, setConfirmPw] = useState("");
  const [msg, setMsg] = useState(null);
  const [busy, setBusy] = useState(false);
  const { hash } = useLocation();

  // Links like /settings#shortcuts scroll to that card.
  useEffect(() => {
    if (hash) setTimeout(() => document.getElementById(hash.slice(1))?.scrollIntoView({ behavior: "smooth" }), 50);
  }, [hash]);

  const submit = async (e) => {
    e.preventDefault();
    setMsg(null);
    if (next.length < 6) return setMsg({ ok: false, text: "New password must be at least 6 characters." });
    if (next !== confirmPw) return setMsg({ ok: false, text: "New passwords don't match." });
    setBusy(true);
    try {
      await api.post("/auth/change-password", { current_password: current, new_password: next });
      setMsg({ ok: true, text: "Password updated." });
      setCurrent("");
      setNext("");
      setConfirmPw("");
    } catch (err) {
      setMsg({ ok: false, text: err?.response?.data?.detail || "Could not change password." });
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="mx-auto max-w-3xl space-y-6 px-4 py-10 sm:px-6">
      <h1 className="font-display text-4xl leading-tight text-ink">Settings</h1>

      <div className="card flex items-center gap-4 p-6">
        <span className="flex h-14 w-14 flex-shrink-0 items-center justify-center rounded-full bg-accent font-display text-2xl text-accent-ink">
          {user?.name?.[0]?.toUpperCase() || "?"}
        </span>
        <div>
          <p className="font-display text-2xl text-ink">{user?.name}</p>
          <p className="text-sm text-ink/60">@{user?.username}</p>
        </div>
      </div>

      <AppearanceSettings />

      <TemplatesCard />

      <InstallCard />

      <ShortcutSettings />

      <SchoolSync />

      <SpreadsheetImport />

      <div className="card p-6">
        <h2 className="mb-4 flex items-center gap-2 font-display text-xl text-ink">
          <KeyRound size={17} /> Change password
        </h2>
        <form onSubmit={submit} className="space-y-4">
          <div>
            <label className="label">Current password</label>
            <input type="password" className="input" value={current} onChange={(e) => setCurrent(e.target.value)} />
          </div>
          <div>
            <label className="label">New password</label>
            <input type="password" className="input" value={next} onChange={(e) => setNext(e.target.value)} />
          </div>
          <div>
            <label className="label">Confirm new password</label>
            <input type="password" className="input" value={confirmPw} onChange={(e) => setConfirmPw(e.target.value)} />
          </div>
          {msg && (
            <p className={msg.ok ? "alert-success" : "alert-error"}>{msg.text}</p>
          )}
          <button type="submit" disabled={busy} className="btn-primary">
            {busy ? "Saving…" : "Update password"}
          </button>
        </form>
      </div>

      <UpdateCard />
    </div>
  );
}
