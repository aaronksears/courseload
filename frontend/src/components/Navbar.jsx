import { NavLink, useNavigate } from "react-router-dom";
import { LayoutDashboard, CalendarDays, CalendarClock, Settings, LogOut, AudioLines, Mic, NotebookPen } from "lucide-react";
import { useAuth } from "../context/AuthContext";
import { APP_NAME } from "../lib/constants";
import Logo from "./Logo";
import SemesterFilter from "./SemesterFilter";
import { QuickAddButton } from "./QuickAdd";
import SearchBox from "./SearchBox";
import RecordingIndicator from "./RecordingIndicator";
import { inMacApp } from "../lib/macApp";

const links = [
  { to: "/", label: "Dashboard", icon: LayoutDashboard, end: true },
  { to: "/week", label: "Weekly planner", icon: CalendarDays },
  { to: "/day", label: "Daily planner", icon: CalendarClock },
  { to: "/recordings", label: "Recordings", icon: AudioLines },
  { to: "/notes", label: "Notes", icon: NotebookPen },
];
// Only the Mac app can record.
const macLinks = [{ to: "/record", label: "Record", icon: Mic }];

// How wide the window has to be for the words and the app's name to fit. The Mac app has one more
// link, and a timer while it records.
const ROOM = {
  web: { label: "hidden min-[1180px]:inline", name: "min-[1440px]:inline", pad: "min-[1440px]:px-4" },
  mac: { label: "hidden min-[1360px]:inline", name: "min-[1560px]:inline", pad: "min-[1560px]:px-4" },
};

// Three equal columns so the nav pill is truly centered; the left and right
// groups sit flush with the page content edges.
export default function Navbar() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();
  const mac = inMacApp();
  const room = mac ? ROOM.mac : ROOM.web;

  const handleLogout = async () => {
    await logout();
    navigate("/login");
  };

  return (
    <header className="sticky top-0 z-40 border-b border-line/70 bg-paper/80 pt-[env(safe-area-inset-top)] backdrop-blur-md">
      <div className="page grid h-16 grid-cols-[1fr_auto_1fr] items-center gap-4">
        <NavLink to="/" className="flex items-center gap-2.5 justify-self-start text-ink">
          <Logo />
          <span className={`hidden font-display text-[1.35rem] leading-none ${room.name}`}>{APP_NAME}</span>
        </NavLink>

        <nav className="segmented text-sm">
          {(mac ? [...links, ...macLinks] : links).map(({ to, label, icon: Icon, end }) => (
            <NavLink
              key={to}
              to={to}
              title={label}
              end={end}
              className={({ isActive }) =>
                `inline-flex items-center gap-1.5 whitespace-nowrap rounded-full px-3 py-1.5 ${room.pad} font-semibold transition ${
                  isActive ? "bg-ink text-paper" : "text-ink/60 hover:text-ink"
                }`
              }
            >
              <Icon size={16} />
              <span className={room.label}>{label}</span>
            </NavLink>
          ))}
        </nav>

        <div className="inline-flex items-center gap-1 justify-self-end rounded-full border border-line bg-wash/70 p-1 text-sm">
          <RecordingIndicator />
          <SearchBox />
          <QuickAddButton />
          <SemesterFilter />
          <span className="hidden whitespace-nowrap px-3 font-semibold text-ink sm:inline">{user?.name}</span>
          <NavLink
            to={user?.account_requests ? "/settings#people" : "/settings"}
            aria-label={user?.account_requests ? "Settings, someone wants an account" : "Settings"}
            title={user?.account_requests ? "Someone wants an account" : "Settings"}
            className={({ isActive }) =>
              `relative inline-flex h-8 w-8 items-center justify-center rounded-full transition ${
                isActive ? "bg-ink text-paper" : "text-ink/60 hover:text-ink"
              }`
            }
          >
            <Settings size={16} />
            {user?.account_requests > 0 && <span className="absolute right-0.5 top-0.5 h-2 w-2 rounded-full bg-accent" />}
          </NavLink>
          <button
            onClick={handleLogout}
            aria-label="Log out"
            title="Log out"
            className="inline-flex h-8 w-8 items-center justify-center rounded-full text-ink/60 transition hover:bg-danger/10 hover:text-danger"
          >
            <LogOut size={16} />
          </button>
        </div>
      </div>
    </header>
  );
}
