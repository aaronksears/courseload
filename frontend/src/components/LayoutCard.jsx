import { Smartphone, Monitor, Wand2 } from "lucide-react";
import { useLayout } from "../lib/layout";

const OPTIONS = [
  ["auto", "Automatic", Wand2, "Touch layout on phones and tablets, desktop layout with a mouse."],
  ["touch", "Touch", Smartphone, "Bigger buttons, a bottom tab bar and sheets instead of popups."],
  ["desktop", "Desktop", Monitor, "The full layout with drag and drop and hover controls."],
];

// Picks the layout for this device only (other devices keep their own choice).
export default function LayoutCard() {
  const { choice, setChoice, autoTouch } = useLayout();
  return (
    <div className="card p-6">
      <h2 className="font-display text-xl text-ink">Layout on this device</h2>
      <p className="mb-4 text-sm text-ink/60">
        Automatic is using the {autoTouch ? "touch" : "desktop"} layout here.
      </p>
      <div className="grid gap-2 sm:grid-cols-3">
        {OPTIONS.map(([v, label, Icon, hint]) => (
          <button
            key={v}
            type="button"
            aria-pressed={choice === v}
            onClick={() => setChoice(v)}
            className={`flex flex-col items-start gap-1 rounded-2xl border p-4 text-left transition ${
              choice === v ? "border-accent bg-accent/10" : "border-line bg-surface"
            }`}
          >
            <span className="flex items-center gap-2 text-sm font-semibold text-ink">
              <Icon size={16} /> {label}
            </span>
            <span className="text-xs text-ink/60">{hint}</span>
          </button>
        ))}
      </div>
    </div>
  );
}
