import { NavLink, useLocation } from "react-router-dom";
import { Home, CalendarDays, CalendarClock, Settings, Plus } from "lucide-react";
import { APP_NAME } from "../lib/constants";
import Logo from "../components/Logo";
import SemesterFilter from "../components/SemesterFilter";
import { openQuickAdd } from "../components/QuickAdd";
import { useData } from "../context/DataContext";

const tabs = [
  { to: "/", label: "Home", icon: Home, end: true },
  { to: "/week", label: "Week", icon: CalendarDays },
  null, // the add button sits in the middle
  { to: "/day", label: "Day", icon: CalendarClock },
  { to: "/settings", label: "Settings", icon: Settings },
];

function TopBar() {
  return (
    <header className="sticky top-0 z-40 border-b border-line/70 bg-paper/85 pt-[env(safe-area-inset-top)] backdrop-blur-md">
      <div className="flex h-14 items-center justify-between gap-3 px-4 md:px-6">
        <NavLink to="/" className="flex items-center gap-2 text-ink">
          <Logo />
          <span className="font-display text-[1.25rem] leading-none">{APP_NAME}</span>
        </NavLink>
        <div className="rounded-full border border-line bg-wash/70 p-0.5 text-sm">
          <SemesterFilter />
        </div>
      </div>
    </header>
  );
}

function TabBar() {
  const { classes } = useData();
  return (
    <nav
      aria-label="Main"
      className="fixed inset-x-0 bottom-0 z-40 border-t border-line/70 bg-paper/90 pb-[env(safe-area-inset-bottom)] backdrop-blur-md"
    >
      <div className="mx-auto grid h-16 max-w-xl grid-cols-5 items-center px-2">
        {tabs.map((t) =>
          t ? (
            <NavLink
              key={t.to}
              to={t.to}
              end={t.end}
              className={({ isActive }) =>
                `flex h-full flex-col items-center justify-center gap-0.5 text-[11px] font-semibold transition ${isActive ? "text-ink" : "text-ink/45"}`
              }
            >
              {({ isActive }) => (
                <>
                  <span className={`flex h-8 w-14 items-center justify-center rounded-full transition ${isActive ? "bg-ink text-paper" : ""}`}>
                    <t.icon size={19} strokeWidth={isActive ? 2.1 : 1.8} />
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
  return (
    <div className="min-h-[100dvh]">
      <TopBar />
      <main key={pathname} className="pb-[calc(6rem+env(safe-area-inset-bottom))]">
        {children}
      </main>
      <TabBar />
    </div>
  );
}
