import { useState } from "react";
import { Link, useNavigate } from "react-router-dom";
import { KeyRound, Sparkles, ChevronRight, LogOut } from "lucide-react";
import { useAuth } from "../context/AuthContext";
import api from "../lib/api";
import SpreadsheetImport from "../components/SpreadsheetImport";
import SchoolSync from "../components/SchoolSync";
import AppearanceSettings from "../components/AppearanceSettings";
import UpdateCard from "../components/UpdateCard";
import AndroidAppCard from "../components/AndroidAppCard";
import { inAndroidApp } from "../lib/androidApp";
import InstallCard from "../components/InstallCard";
import TemplatesCard from "../components/TemplatesCard";
import LayoutCard from "../components/LayoutCard";
import RecordingStorageCard from "../components/RecordingStorageCard";
import ClaudeSettings from "../components/ClaudeSettings";
import TermsCard from "../components/TermsCard";
import PeopleCard from "../components/PeopleCard";
import DigestCard from "../components/DigestCard";
import ServerHealthCard from "../components/ServerHealthCard";
import SemesterExportCard from "../components/SemesterExportCard";

// Settings for touch screens: the same cards as the desktop page (minus
// keyboard shortcuts), plus the layout picker and sign out, which on the
// desktop live in the top bar.
export default function TouchSettings() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();
  const [current, setCurrent] = useState("");
  const [next, setNext] = useState("");
  const [confirmPw, setConfirmPw] = useState("");
  const [msg, setMsg] = useState(null);
  const [busy, setBusy] = useState(false);

  const submit = async (e) => {
    e.preventDefault();
    setMsg(null);
    if (next.length < 8) return setMsg({ ok: false, text: "New password must be at least 8 characters." });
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
    <div className="mx-auto max-w-3xl space-y-4 px-4 pt-6 md:px-6">
      <h1 className="font-display text-[2rem] leading-tight text-ink md:text-4xl">Settings</h1>

      <div className="card flex items-center gap-4 p-5">
        <span className="flex h-14 w-14 flex-shrink-0 items-center justify-center rounded-full bg-accent font-display text-2xl text-accent-ink">
          {user?.name?.[0]?.toUpperCase() || "?"}
        </span>
        <div className="min-w-0 flex-1">
          <p className="truncate font-display text-2xl text-ink">{user?.name}</p>
          <p className="text-sm text-ink/60">@{user?.username}</p>
        </div>
      </div>

      <Link to="/setup" className="card flex items-center gap-4 p-5 active:bg-wash/60">
        <span className="flex h-12 w-12 flex-shrink-0 items-center justify-center rounded-full bg-bloom/20 text-ink">
          <Sparkles size={20} />
        </span>
        <span className="min-w-0 flex-1">
          <span className="block font-display text-xl text-ink">Start a new semester</span>
          <span className="block text-sm text-ink/60">Archive last term and add your classes in one go.</span>
        </span>
        <ChevronRight size={18} className="flex-shrink-0 text-ink/45" />
      </Link>

      <PeopleCard />
      <TermsCard />
      <DigestCard />
      <AndroidAppCard />
      {!inAndroidApp() && <LayoutCard />}
      <AppearanceSettings />
      <TemplatesCard />
      {!inAndroidApp() && <InstallCard />}
      <SchoolSync />
      <SpreadsheetImport />
      <RecordingStorageCard />
      <ClaudeSettings />
      <SemesterExportCard />

      <div className="card p-5">
        <h2 className="mb-4 flex items-center gap-2 font-display text-xl text-ink">
          <KeyRound size={17} /> Change password
        </h2>
        <form onSubmit={submit} className="space-y-4">
          <div>
            <label className="label">Current password</label>
            <input type="password" autoComplete="current-password" className="input" value={current} onChange={(e) => setCurrent(e.target.value)} />
          </div>
          <div>
            <label className="label">New password</label>
            <input type="password" autoComplete="new-password" className="input" value={next} onChange={(e) => setNext(e.target.value)} />
          </div>
          <div>
            <label className="label">Confirm new password</label>
            <input type="password" autoComplete="new-password" className="input" value={confirmPw} onChange={(e) => setConfirmPw(e.target.value)} />
          </div>
          {msg && <p className={msg.ok ? "alert-success" : "alert-error"}>{msg.text}</p>}
          <button type="submit" disabled={busy} className="btn-primary h-12 w-full">
            {busy ? "Saving..." : "Update password"}
          </button>
        </form>
      </div>

      <UpdateCard />
      <ServerHealthCard />

      <button
        type="button"
        onClick={async () => {
          await logout();
          navigate("/login");
        }}
        className="btn-danger h-12 w-full"
      >
        <LogOut size={16} /> Sign out
      </button>
    </div>
  );
}
