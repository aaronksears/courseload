import { NavLink, useNavigate } from "react-router-dom";
import { LayoutDashboard, CalendarDays, Settings, LogOut, GraduationCap } from "lucide-react";
import { useAuth } from "../context/AuthContext";

const links = [
  { to: "/", label: "Dashboard", icon: LayoutDashboard, end: true },
  { to: "/week", label: "Weekly Planner", icon: CalendarDays },
];

export default function Navbar() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();

  const handleLogout = async () => {
    await logout();
    navigate("/login");
  };

  return (
    <header className="sticky top-0 z-40 glass border-b border-purple-100/70">
      <div className="mx-auto flex max-w-7xl items-center justify-between px-4 py-3 sm:px-6">
        <NavLink to="/" className="flex items-center gap-2 font-display text-lg font-bold text-ink">
          <span className="flex h-9 w-9 items-center justify-center rounded-2xl bg-gradient-to-br from-violet-600 to-fuchsia-500 text-white shadow-soft">
            <GraduationCap size={20} />
          </span>
          <span className="hidden sm:inline">Coursework</span>
        </NavLink>

        <nav className="flex items-center gap-1 rounded-2xl bg-white/70 p-1 shadow-card">
          {links.map(({ to, label, icon: Icon, end }) => (
            <NavLink
              key={to}
              to={to}
              end={end}
              className={({ isActive }) =>
                `flex items-center gap-1.5 rounded-xl px-3 py-1.5 text-sm font-semibold transition ${
                  isActive
                    ? "bg-gradient-to-br from-violet-600 to-fuchsia-500 text-white shadow-soft"
                    : "text-ink/60 hover:bg-purple-50"
                }`
              }
            >
              <Icon size={16} />
              <span className="hidden md:inline">{label}</span>
            </NavLink>
          ))}
        </nav>

        <div className="flex items-center gap-2">
          <NavLink
            to="/settings"
            className={({ isActive }) =>
              `flex h-9 w-9 items-center justify-center rounded-xl transition ${
                isActive ? "bg-purple-100 text-violet-700" : "text-ink/50 hover:bg-purple-50"
              }`
            }
            title="Settings"
          >
            <Settings size={18} />
          </NavLink>
          <div className="hidden text-right sm:block">
            <p className="text-sm font-semibold leading-tight text-ink">{user?.name}</p>
            <p className="text-xs leading-tight text-ink/40">@{user?.username}</p>
          </div>
          <button
            onClick={handleLogout}
            title="Log out"
            className="flex h-9 w-9 items-center justify-center rounded-xl text-ink/50 transition hover:bg-red-50 hover:text-red-500"
          >
            <LogOut size={18} />
          </button>
        </div>
      </div>
    </header>
  );
}
