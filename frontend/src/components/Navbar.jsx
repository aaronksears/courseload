import { NavLink, useNavigate } from "react-router-dom";
import { LayoutDashboard, CalendarDays, Settings, LogOut } from "lucide-react";
import { useAuth } from "../context/AuthContext";
import Logo from "./Logo";

const links = [
  { to: "/", label: "Dashboard", icon: LayoutDashboard, end: true },
  { to: "/week", label: "Weekly planner", icon: CalendarDays },
];

export default function Navbar() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();

  const handleLogout = async () => {
    await logout();
    navigate("/login");
  };

  return (
    <header className="sticky top-0 z-40 border-b border-line/70 bg-paper/80 backdrop-blur-md">
      <div className="mx-auto flex h-16 max-w-[88rem] items-center justify-between gap-4 px-4 sm:px-6">
        <NavLink to="/" className="flex items-center gap-2.5 text-ink">
          <Logo />
          <span className="hidden font-display text-[1.45rem] leading-none sm:inline">Coursework</span>
        </NavLink>

        <nav className="segmented text-sm">
          {links.map(({ to, label, icon: Icon, end }) => (
            <NavLink
              key={to}
              to={to}
              end={end}
              className={({ isActive }) =>
                `inline-flex items-center gap-1.5 rounded-full px-4 py-1.5 font-semibold transition ${
                  isActive ? "bg-ink text-paper" : "text-ink/60 hover:text-ink"
                }`
              }
            >
              <Icon size={16} />
              <span className="hidden md:inline">{label}</span>
            </NavLink>
          ))}
        </nav>

        <div className="flex items-center gap-1.5">
          <div className="mr-1 hidden text-right sm:block">
            <p className="text-sm font-semibold leading-tight text-ink">{user?.name}</p>
            <p className="text-xs leading-tight text-ink/50">@{user?.username}</p>
          </div>
          <NavLink
            to="/settings"
            aria-label="Settings"
            title="Settings"
            className={({ isActive }) => `icon-btn ${isActive ? "bg-wash text-ink" : ""}`}
          >
            <Settings size={18} />
          </NavLink>
          <button onClick={handleLogout} aria-label="Log out" title="Log out" className="icon-btn hover:!bg-danger/10 hover:!text-danger">
            <LogOut size={18} />
          </button>
        </div>
      </div>
    </header>
  );
}
