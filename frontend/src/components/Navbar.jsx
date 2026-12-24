import { NavLink, useLocation, useNavigate } from "react-router-dom";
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

const isOn = ({ to, end }, path) => path === to || (!end && path.startsWith(`${to}/`));

/* The Mac app's tabs: the page you're on shows its name, and the tab you point at opens to show its own.
 * Tabs open to the right from a fixed left edge (an unseen copy holds the closed width), so the icon under
 * the cursor stays under it. `after:` closes the gaps between them, so a passing cursor is always on a tab. The room they open into is kept free by the padding. */
function MacTabs({ items }) {
  const { pathname } = useLocation();
  const tab = "inline-flex min-h-8 items-center whitespace-nowrap rounded-full px-3 py-1.5 font-semibold";
  const label = (text, open, hover) => (
    <span className={`grid transition-[grid-template-columns] duration-200 ease-out motion-reduce:transition-none ${open ? "grid-cols-[1fr]" : "grid-cols-[0fr]"} ${hover}`}>
      <span className="min-w-0 overflow-hidden"><span className="pl-1.5">{text}</span></span>
    </span>
  );
  return (
    <div className="min-[860px]:pr-28 min-[1540px]:pl-28">
      <div className="relative">
        <div aria-hidden="true" className="segmented invisible text-sm">
          {items.map((l) => (
            <span key={l.to} className={tab}><l.icon size={16} />{isOn(l, pathname) && label(l.label, true, "")}</span>
          ))}
        </div>
        <nav className="segmented absolute left-0 top-0 z-10 w-max !bg-wash text-sm">
          {items.map((l) => {
            const on = isOn(l, pathname);
            return (
              <NavLink key={l.to} to={l.to} end={l.end} aria-label={l.label}
                className={`group relative after:absolute after:-inset-x-[3px] after:-inset-y-1 ${tab} transition-colors ${on ? "bg-ink text-paper" : "text-ink/60 hover:bg-ink/10 hover:text-ink"}`}>
                <l.icon size={16} className="flex-shrink-0" />
                {label(l.label, on, "group-hover:grid-cols-[1fr] group-focus-visible:grid-cols-[1fr]")}
              </NavLink>
            );
          })}
        </nav>
      </div>
    </div>
  );
}

// Three equal columns so the nav pill is truly centered; the left and right
// groups sit flush with the page content edges.
export default function Navbar() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();
  const mac = inMacApp();

  const handleLogout = async () => {
    await logout();
    navigate("/login");
  };

  return (
    <header className="sticky top-0 z-40 border-b border-line/70 bg-paper/80 pt-[env(safe-area-inset-top)] backdrop-blur-md">
      <div className="page grid h-16 grid-cols-[1fr_auto_1fr] items-center gap-4">
        <NavLink to="/" className="flex items-center gap-2.5 justify-self-start text-ink">
          <Logo />
          <span className="hidden font-display text-[1.35rem] leading-none min-[1440px]:inline">{APP_NAME}</span>
        </NavLink>

        {mac ? <MacTabs items={[...links, ...macLinks]} /> : (
        <nav className="segmented text-sm">
          {links.map(({ to, label, icon: Icon, end }) => (
            <NavLink
              key={to}
              to={to}
              title={label}
              end={end}
              className={({ isActive }) =>
                `inline-flex items-center gap-1.5 whitespace-nowrap rounded-full px-3 py-1.5 min-[1440px]:px-4 font-semibold transition ${
                  isActive ? "bg-ink text-paper" : "text-ink/60 hover:text-ink"
                }`
              }
            >
              <Icon size={16} />
              <span className="hidden min-[1180px]:inline">{label}</span>
            </NavLink>
          ))}
        </nav>
        )}

        <div className="inline-flex items-center gap-1 justify-self-end rounded-full border border-line bg-wash/70 p-1 text-sm">
          <RecordingIndicator />
          <SearchBox />
          <QuickAddButton />
          <SemesterFilter />
          <span className={`hidden whitespace-nowrap px-3 font-semibold text-ink ${mac ? "min-[1100px]:inline" : "sm:inline"}`}>{user?.name}</span>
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
