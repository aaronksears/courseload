import { useState } from "react";
import api from "../lib/api";
import { loadPeople, usePeople } from "../lib/useSchedule";

const SWITCHES = [
  ["classes", "Class schedule", "Your classes with their days, times and rooms"],
  ["week", "Week", "Classes, calendar events, and the names of work planned or due each day"],
  ["day", "Day", "Classes, calendar events, planned times, and that day's work. This also shows when you're both free"],
];

// Settings > Family: what the others in the family see of your schedule.
export default function SharingSwitches() {
  const people = usePeople();
  const [error, setError] = useState("");
  const me = people.find((p) => p.me);
  const others = people.filter((p) => !p.me).map((p) => p.name);
  if (!me || !others.length) return null;
  const set = async (key, on) => {
    setError("");
    try {
      await api.put("/schedule/sharing", { [key]: on });
    } catch (err) {
      setError(err?.response?.data?.detail || "That didn't save. Check your connection.");
    }
    await loadPeople();
  };
  return (
    <div className="space-y-3 border-t border-line pt-4">
      <div>
        <h3 className="font-semibold text-ink">Share your schedule</h3>
        <p className="text-sm text-ink/60">
          {others.join(" and ")} can look but not change anything. Notes, points, files and recordings are never shared.
        </p>
      </div>
      {SWITCHES.map(([key, label, hint]) => (
        <label key={key} className="flex cursor-pointer items-start gap-3">
          <input type="checkbox" className="mt-1 h-4 w-4 flex-shrink-0 accent-current" checked={me[key]} onChange={(e) => set(key, e.target.checked)} />
          <span>
            <span className="block text-sm font-semibold text-ink">{label}</span>
            <span className="block text-xs text-ink/60">{hint}</span>
          </span>
        </label>
      ))}
      {error && <p className="alert-error">{error}</p>}
    </div>
  );
}
