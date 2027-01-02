import { useEffect, useState } from "react";
import { NavLink, useLocation } from "react-router-dom";
import { Home, CalendarDays, CalendarClock, Settings, Plus, AudioLines, NotebookPen } from "lucide-react";
import { APP_NAME } from "../lib/constants";
import Logo from "../components/Logo";
import SemesterFilter from "../components/SemesterFilter";
import SearchBox from "../components/SearchBox";
import { openQuickAdd } from "../components/QuickAdd";
import { useData } from "../context/DataContext";
import { useAuth } from "../context/AuthContext";
import { inAndroidApp, useAndroidState } from "../lib/androidApp";

const tabs = [
  { to: "/", label: "Home", icon: Home, end: true },
  { to: "/week", label: "Week", icon: CalendarDays },
  null, // the add button sits in the middle
  { to: "/day", label: "Day", icon: CalendarClock },
  { to: "/settings", label: "Settings", icon: Settings },
];

// Solid paper color that matches the page at the top (the line under it only
// shows once you scroll), with a strip of the same color above it so a
// bounce at the top of the page never shows a gap.
function TopBar() {
  const waiting = useAuth().user?.account_requests > 0; // someone wants an account
  const [scrolled, setScrolled] = useState(false);
  useEffect(() => {
    const on = () => setScrolled(window.scrollY > 4);
    on();
    window.addEventListener("scroll", on, { passive: true });
    return () => window.removeEventListener("scroll", on);
  }, []);
  return (
    <header
      className={`sticky top-0 z-40 border-b bg-paper pt-[env(safe-area-inset-top)] transition-[border-color,box-shadow] duration-200 ${
        scrolled ? "border-line/80 shadow-[0_8px_20px_-16px_rgb(var(--shadow)/0.5)]" : "border-transparent"
      }`}
    >
      <span aria-hidden="true" className="absolute inset-x-0 bottom-full h-[100vh] bg-paper" />
      <div className="flex h-14 items-center justify-between gap-3 px-4 md:px-6">
        <NavLink to="/" className="flex items-center gap-2 text-ink">
          <Logo />
          <span className="hidden font-display text-[1.25rem] leading-none min-[420px]:inline">{APP_NAME}</span>
        </NavLink>
        <div className="flex items-center gap-1 rounded-full border border-line bg-wash/70 p-0.5 text-sm">
          <SearchBox touch />
          <NavLink
            to="/recordings"
            aria-label="Recordings"
            className={({ isActive }) =>
              `inline-flex h-8 w-8 items-center justify-center rounded-full transition ${isActive ? "bg-ink text-paper" : "text-quiet"}`
            }
          >
            <AudioLines size={17} />
          </NavLink>
          <NavLink
            to="/notes"
            aria-label="Notes"
            className={({ isActive }) =>
              `inline-flex h-8 w-8 items-center justify-center rounded-full transition ${isActive ? "bg-ink text-paper" : "text-quiet"}`
            }
          >
            <NotebookPen size={17} />
          </NavLink>
          <SemesterFilter />
          {inAndroidApp() && ( // the app's own tab bar has Record where Settings would be
            <NavLink
              to="/settings"
              aria-label="Settings"
              className={({ isActive }) =>
                `relative inline-flex h-8 w-8 items-center justify-center rounded-full transition ${isActive ? "bg-ink text-paper" : "text-quiet"}`
              }
            >
              <Settings size={17} />
              {waiting && <span className="absolute right-1 top-1 h-2 w-2 rounded-full bg-accent" />}
            </NavLink>
          )}
        </div>
      </div>
    </header>
  );
}

function TabBar() {
  const { classes } = useData();
  const waiting = useAuth().user?.account_requests > 0; // someone wants an account
  return (
    <nav
      aria-label="Main"
      className="fixed inset-x-0 bottom-0 z-40 border-t border-line/70 bg-paper pb-[env(safe-area-inset-bottom)]"
    >
      <div className="mx-auto grid h-16 max-w-xl grid-cols-5 items-center px-2">
        {tabs.map((t) =>
          t ? (
            <NavLink
              key={t.to}
              to={t.to}
              end={t.end}
              className={({ isActive }) =>
                `flex h-full flex-col items-center justify-center gap-0.5 text-[11px] font-semibold transition ${isActive ? "text-ink" : "text-quiet"}`
              }
            >
              {({ isActive }) => (
                <>
                  <span className={`relative flex h-8 w-14 items-center justify-center rounded-full transition ${isActive ? "bg-ink text-paper" : ""}`}>
                    <t.icon size={19} strokeWidth={isActive ? 2.1 : 1.8} />
                    {waiting && t.to === "/settings" && <span className="absolute right-3 top-1 h-2 w-2 rounded-full bg-accent" />}
                  </span>
                  {t.label}
                </>
              )}
            </NavLink>
          ) : (
            <div key="add" className="flex justify-center">
              <button
                type="button"
                onClick={openQuickAdd}
                disabled={classes.length === 0}
                aria-label="Add an assignment"
                className="flex h-14 w-14 -translate-y-3 items-center justify-center rounded-full bg-accent text-accent-ink shadow-lift transition active:scale-95 disabled:opacity-50"
              >
                <Plus size={26} strokeWidth={2.2} />
              </button>
            </div>
          )
        )}
      </div>
    </nav>
  );
}

// Frame for every touch screen: a slim top bar, the page, and a bottom tab bar
// that stays in thumb reach. Pages leave room for the tab bar at the bottom.
export default function TouchShell({ children }) {
  const { pathname } = useLocation();
  const { state } = useAndroidState();
  return (
    <div className="min-h-[100dvh]">
      {!state?.frost && <TopBar />} {/* the app's new style has its own */}
      <main key={pathname} className={inAndroidApp() ? "pb-8" : "pb-[calc(6rem+env(safe-area-inset-bottom))]"}>
        {children}
      </main>
      {!inAndroidApp() && <TabBar />}
    </div>
  );
}
