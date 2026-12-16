import { Link, useLocation } from "react-router-dom";
import { useMacState } from "../lib/macApp";
import { formatTimestamp } from "../lib/recordings";

// "● 12:34" in the top bar while the Mac app is recording, on every page but Record.
export default function RecordingIndicator() {
  const { state } = useMacState();
  const { pathname } = useLocation();
  const r = state?.recorder;
  if (!r || r.state === "idle" || pathname === "/record") return null;
  const paused = r.state === "paused";
  return (
    <Link
      to="/record"
      className="inline-flex items-center gap-1.5 rounded-full px-3 py-1.5 text-sm font-semibold tabular-nums text-danger hover:bg-surface"
      title={paused ? "Recording paused" : "Recording"}
    >
      <span className={`h-2 w-2 rounded-full ${paused ? "bg-ink/40" : "animate-pulse bg-danger"}`} />
      {formatTimestamp(r.elapsed)}
    </Link>
  );
}
