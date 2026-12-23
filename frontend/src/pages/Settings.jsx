import { useEffect, useState } from "react";
import { useLocation } from "react-router-dom";
import { KeyRound, Sparkles, ArrowRight, Palette, ClipboardList, AudioLines, UserRound, Server } from "lucide-react";
import { Link, useNavigate } from "react-router-dom";
import { useAuth } from "../context/AuthContext";
import api from "../lib/api";
import SpreadsheetImport from "../components/SpreadsheetImport";
import SchoolSync from "../components/SchoolSync";
import CalendarsCard from "../components/CalendarsCard";
import AppearanceSettings from "../components/AppearanceSettings";
import UpdateCard from "../components/UpdateCard";
import InstallCard from "../components/InstallCard";
import ShortcutSettings from "../components/ShortcutSettings";
import TemplatesCard from "../components/TemplatesCard";
import LayoutCard from "../components/LayoutCard";
import { useLayout } from "../lib/layout";
import Tabs from "../components/Tabs";
import RecordingStorageCard from "../components/RecordingStorageCard";
import MacAppCard, { MacUpdatesCard } from "../components/MacAppCard";
import TermsCard from "../components/TermsCard";
import ClaudeSettings from "../components/ClaudeSettings";
import ObsidianCard from "../components/ObsidianCard";
import PageHeader from "../components/PageHeader";
import PeopleCard from "../components/PeopleCard";
import DigestCard from "../components/DigestCard";
import ServerHealthCard from "../components/ServerHealthCard";
import SemesterExportCard from "../components/SemesterExportCard";

export const SETTINGS_TABS = [
  { id: "appearance", label: "Appearance", icon: Palette },
  { id: "assignments", label: "Assignments", icon: ClipboardList },
  { id: "recordings", label: "Recordings", icon: AudioLines },
  { id: "claude", label: "Claude", icon: Sparkles },
  { id: "account", label: "Account and app", icon: UserRound },
  { id: "server", label: "Server", icon: Server },
];
// Older links point at a card (/settings#shortcuts); open the tab that holds it.
const CARD_TAB = { shortcuts: "appearance", templates: "assignments", calendars: "assignments", storage: "recordings", "mac-app": "recordings", terms: "account", obsidian: "recordings", updates: "server", "mac-updates": "server", digest: "account", people: "account", "semester-export": "account", "claude-model": "claude", "claude-instructions": "claude" };
const tabFromHash = (hash) => {
  const id = (hash || "").slice(1);
  return SETTINGS_TABS.some((t) => t.id === id) ? id : CARD_TAB[id] || "appearance";
};

export default function Settings() {
  const { user } = useAuth();
  // Only touch-capable computers (a touchscreen laptop, an iPad with a trackpad)
  // see the layout picker; on a regular desktop this page is unchanged.
  const { hasTouch } = useLayout();
  const [current, setCurrent] = useState("");
  const [next, setNext] = useState("");
  const [confirmPw, setConfirmPw] = useState("");
  const [msg, setMsg] = useState(null);
  const [busy, setBusy] = useState(false);
  const { hash } = useLocation();
  const navigate = useNavigate();
  const tab = tabFromHash(hash);

  // Links like /settings#shortcuts open that card's tab and scroll to it.
  useEffect(() => {
    const id = (hash || "").slice(1);
    if (id && CARD_TAB[id]) setTimeout(() => document.getElementById(id)?.scrollIntoView({ behavior: "smooth" }), 50);
  }, [hash]);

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
    <div className="page page-narrow space-y-6 py-8">
      <PageHeader eyebrow="Your account" title="Settings" />

      <Tabs tabs={SETTINGS_TABS} value={tab} onChange={(id) => navigate(`/settings#${id}`, { replace: true })} />

      {tab === "appearance" && (
        <>
          {hasTouch && <LayoutCard />}
          <AppearanceSettings />
          <ShortcutSettings />
        </>
      )}

      {tab === "assignments" && (
        <>
          <TemplatesCard />
          <SchoolSync />
          <CalendarsCard />
          <SpreadsheetImport />
        </>
      )}

      {tab === "recordings" && (
        <>
          <MacAppCard />
          <ObsidianCard />
          <RecordingStorageCard />
        </>
      )}

      {tab === "claude" && <ClaudeSettings />}

      {tab === "server" && (
        <>
          <UpdateCard />
          <MacUpdatesCard />
          <ServerHealthCard />
        </>
      )}

      {tab === "account" && (
        <>
        <div className="card flex items-center gap-4 p-6">
          <span className="flex h-14 w-14 flex-shrink-0 items-center justify-center rounded-full bg-accent font-display text-2xl text-accent-ink">
            {user?.name?.[0]?.toUpperCase() || "?"}
          </span>
          <div>
            <p className="font-display text-2xl text-ink">{user?.name}</p>
            <p className="text-sm text-ink/60">@{user?.username}</p>
          </div>
        </div>
        <Link to="/setup" className="card sheen group flex items-center gap-4 p-6 transition hover:-translate-y-0.5 hover:shadow-lift">
          <span className="flex h-12 w-12 flex-shrink-0 items-center justify-center rounded-full bg-bloom/20 text-ink">
            <Sparkles size={20} />
          </span>
          <span className="min-w-0 flex-1">
            <span className="block font-display text-xl text-ink">Start a new semester</span>
            <span className="block text-sm text-ink/60">Archive last term and add your classes, course links, feeds and colors in one go.</span>
          </span>
          <ArrowRight size={18} className="flex-shrink-0 text-ink/45 transition group-hover:translate-x-0.5" />
        </Link>
          <PeopleCard />
          <TermsCard />
          <DigestCard />
          <SemesterExportCard />
          <InstallCard />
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
        </>
      )}
    </div>
  );
}
