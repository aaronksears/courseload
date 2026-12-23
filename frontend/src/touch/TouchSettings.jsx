import { useEffect, useState } from "react";
import { Link, useLocation, useNavigate } from "react-router-dom";
import { AudioLines, CalendarDays, CalendarRange, ChevronLeft, ChevronRight, ClipboardList, KeyRound, LogOut, Palette, Server, Smartphone, Sparkles, Sun, Users, WandSparkles } from "lucide-react";
import { useAuth } from "../context/AuthContext";
import api from "../lib/api";
import SpreadsheetImport from "../components/SpreadsheetImport";
import SchoolSync from "../components/SchoolSync";
import CalendarsCard from "../components/CalendarsCard";
import AppearanceSettings from "../components/AppearanceSettings";
import UpdateCard from "../components/UpdateCard";
import AndroidAppCard from "../components/AndroidAppCard";
import { inAndroidApp } from "../lib/androidApp";
import { settingsSection } from "../lib/settingsSections";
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

// Settings for touch screens: a short menu where each row opens a page with the
// same cards as the desktop. The page is in the address (/settings#claude), so the
// back button works and links to a single card still land on it.
// `titled` pages hold a card that already has the page's name on it.
const app = () => (inAndroidApp()
  ? { id: "app", label: "This app", hint: "Uploads, long recordings and updates", icon: Smartphone, titled: true, body: () => <AndroidAppCard /> }
  : { id: "app", label: "Install on your phone", hint: "Open CourseLoad like an app", icon: Smartphone, titled: true, body: () => <InstallCard /> });

const groups = (user) => [
  [
    { id: "semesters", label: "Semesters", hint: "Dates, days off, start or wrap up a term", icon: CalendarRange, body: () => <><SetupLink /><TermsCard /><SemesterExportCard /></> },
    { id: "assignments", label: "Assignments", hint: "School sync, templates and import", icon: ClipboardList, body: () => <><SchoolSync /><TemplatesCard /><SpreadsheetImport /></> },
    { id: "calendars", label: "Google Calendar", hint: "Show your events in the planner", icon: CalendarDays, titled: true, body: () => <CalendarsCard /> },
    { id: "recordings", label: "Recordings", hint: "Storage and cleanup", icon: AudioLines, body: () => <RecordingStorageCard /> },
    { id: "claude", label: "Claude", hint: "Summaries, instructions and cost", icon: Sparkles, body: () => <ClaudeSettings /> },
  ],
  [
    { id: "appearance", label: "Appearance", hint: "Colors, fonts and background", icon: Palette, titled: true, body: () => <>{!inAndroidApp() && <LayoutCard />}<AppearanceSettings /></> },
    { id: "digest", label: "Morning digest", hint: "One notification with today's plan", icon: Sun, titled: true, body: () => <DigestCard /> },
    app(),
  ],
  [
    { id: "people", label: "Family", hint: user?.is_admin ? "Account requests and sharing" : "Share schedules, a Claude key and a Mac", icon: Users, titled: true, dot: user?.account_requests > 0, body: () => <PeopleCard /> },
    { id: "account", label: "Password", hint: "Change your password", icon: KeyRound, body: () => <PasswordCard /> },
    user?.is_admin && { id: "server", label: "Server", hint: "Updates, backups and disk space", icon: Server, body: () => <><UpdateCard /><ServerHealthCard /></> },
  ].filter(Boolean),
];

export default function TouchSettings() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();
  const { hash, state } = useLocation();
  const menu = groups(user);
  const open = menu.flat().find((s) => s.id === settingsSection(hash));

  useEffect(() => {
    window.scrollTo(0, 0);
    // A link to one card (/settings#semester-export) opens its page, then scrolls to it.
    const id = hash.slice(1);
    if (!open || id === open.id) return undefined;
    const t = setTimeout(() => document.getElementById(id)?.scrollIntoView({ behavior: "smooth" }), 80);
    return () => clearTimeout(t);
  }, [hash, open?.id]);

  if (open) {
    return (
      <div className="mx-auto max-w-3xl space-y-4 px-4 pt-3 md:px-6">
        <div>
          <button
            type="button"
            onClick={() => (state?.fromMenu ? navigate(-1) : navigate("/settings", { replace: true }))}
            className="-ml-2 inline-flex h-11 items-center gap-1 rounded-full pl-1 pr-3 text-sm font-semibold text-ink/60 active:bg-wash"
          >
            <ChevronLeft size={18} /> Settings
          </button>
          <h1 className={open.titled ? "sr-only" : "font-display text-[2rem] leading-tight text-ink md:text-4xl"}>{open.label}</h1>
        </div>
        {open.body()}
      </div>
    );
  }

  return (
    <div className="mx-auto max-w-3xl space-y-3 px-4 pt-4 md:px-6">
      <h1 className="font-display text-[2rem] leading-tight text-ink md:text-4xl">Settings</h1>

      <div className="flex items-center gap-3">
        <span className="flex h-11 w-11 flex-shrink-0 items-center justify-center rounded-full bg-accent font-display text-xl text-accent-ink">
          {user?.name?.[0]?.toUpperCase() || "?"}
        </span>
        <div className="min-w-0 flex-1">
          <p className="truncate font-display text-xl leading-tight text-ink">{user?.name}</p>
          <p className="truncate text-sm text-ink/60">@{user?.username}</p>
        </div>
        <button
          type="button"
          onClick={async () => {
            await logout();
            navigate("/login");
          }}
          className="btn-ghost flex-shrink-0"
        >
          <LogOut size={16} /> Sign out
        </button>
      </div>

      {menu.map((rows) => (
        <nav key={rows[0].id} aria-label={`${rows[0].label} and more`} className="card divide-y divide-line/70 overflow-hidden">
          {rows.map((r) => (
            <Link key={r.id} to={`/settings#${r.id}`} state={{ fromMenu: true }} className="flex min-h-[3.4rem] items-center gap-3 px-4 py-1.5 active:bg-wash/60">
              <span className="relative flex h-9 w-9 flex-shrink-0 items-center justify-center rounded-full bg-wash text-ink/75">
                <r.icon size={17} />
                {r.dot && <span className="absolute -right-0.5 -top-0.5 h-2.5 w-2.5 rounded-full bg-accent" />}
              </span>
              <span className="min-w-0 flex-1">
                <span className="block text-[15px] font-semibold leading-snug text-ink">{r.label}</span>
                <span className="block truncate text-xs text-ink/60">{r.dot ? "Someone is waiting for your approval" : r.hint}</span>
              </span>
              <ChevronRight size={17} className="flex-shrink-0 text-ink/40" />
            </Link>
          ))}
        </nav>
      ))}
    </div>
  );
}

function SetupLink() {
  return (
    <Link to="/setup" className="card flex items-center gap-4 p-5 active:bg-wash/60">
      <span className="flex h-12 w-12 flex-shrink-0 items-center justify-center rounded-full bg-bloom/20 text-ink">
        <WandSparkles size={20} />
      </span>
      <span className="min-w-0 flex-1">
        <span className="block font-display text-xl text-ink">Start a new semester</span>
        <span className="block text-sm text-ink/60">Archive last term and add your classes in one go.</span>
      </span>
      <ChevronRight size={18} className="flex-shrink-0 text-ink/45" />
    </Link>
  );
}

function PasswordCard() {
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
    <form onSubmit={submit} className="card space-y-4 p-5">
      <div>
        <label className="label" htmlFor="pw-current">Current password</label>
        <input id="pw-current" type="password" autoComplete="current-password" className="input" value={current} onChange={(e) => setCurrent(e.target.value)} />
      </div>
      <div>
        <label className="label" htmlFor="pw-new">New password</label>
        <input id="pw-new" type="password" autoComplete="new-password" className="input" value={next} onChange={(e) => setNext(e.target.value)} />
      </div>
      <div>
        <label className="label" htmlFor="pw-confirm">Confirm new password</label>
        <input id="pw-confirm" type="password" autoComplete="new-password" className="input" value={confirmPw} onChange={(e) => setConfirmPw(e.target.value)} />
      </div>
      {msg && <p className={msg.ok ? "alert-success" : "alert-error"}>{msg.text}</p>}
      <button type="submit" disabled={busy} className="btn-primary h-12 w-full">
        {busy ? "Saving..." : "Update password"}
      </button>
    </form>
  );
}
