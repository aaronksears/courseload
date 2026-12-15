import { useState } from "react";
import { KeyRound, UserCircle } from "lucide-react";
import { useAuth } from "../context/AuthContext";
import api from "../lib/api";
import SpreadsheetImport from "../components/SpreadsheetImport";
import SchoolSync from "../components/SchoolSync";

export default function Settings() {
  const { user } = useAuth();
  const [current, setCurrent] = useState("");
  const [next, setNext] = useState("");
  const [confirmPw, setConfirmPw] = useState("");
  const [msg, setMsg] = useState(null);
  const [busy, setBusy] = useState(false);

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
    <div className="mx-auto max-w-xl space-y-6 px-4 py-8 sm:px-6">
      <h1 className="font-display text-2xl font-extrabold text-ink">Settings</h1>

      <div className="card flex items-center gap-4 p-6">
        <span className="flex h-14 w-14 items-center justify-center rounded-2xl bg-gradient-to-br from-violet-600 to-fuchsia-500 text-white">
          <UserCircle size={28} />
        </span>
        <div>
          <p className="font-display text-lg font-bold text-ink">{user?.name}</p>
          <p className="text-sm text-ink/45">@{user?.username}</p>
        </div>
      </div>

      <SchoolSync />

      <SpreadsheetImport />

      <div className="card p-6">
        <h2 className="mb-4 flex items-center gap-2 font-display text-base font-bold text-ink">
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
            <p className={`rounded-xl px-3 py-2 text-sm ${msg.ok ? "bg-emerald-50 text-emerald-700" : "bg-red-50 text-red-600"}`}>{msg.text}</p>
          )}
          <button type="submit" disabled={busy} className="btn-primary">
            {busy ? "Saving…" : "Update password"}
          </button>
        </form>
      </div>
    </div>
  );
}
