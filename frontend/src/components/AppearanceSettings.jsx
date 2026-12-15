import { Palette, RotateCcw } from "lucide-react";
import { THEMES, FONTS, useAppearance } from "../lib/theme";

function Toggle({ checked, onChange, label, hint }) {
  return (
    <div className="flex items-center justify-between gap-4 py-3">
      <span>
        <span className="block text-sm font-semibold text-ink">{label}</span>
        <span className="block text-xs text-ink/60">{hint}</span>
      </span>
      <button
        type="button"
        role="switch"
        aria-checked={checked}
        onClick={() => onChange(!checked)}
        className={`relative h-7 w-12 flex-shrink-0 rounded-full transition ${checked ? "bg-accent" : "bg-line"}`}
      >
        <span
          className={`absolute top-1 h-5 w-5 rounded-full bg-surface shadow transition-all ${checked ? "left-6" : "left-1"}`}
        />
      </button>
    </div>
  );
}

export default function AppearanceSettings() {
  const { prefs, update, reset } = useAppearance();

  return (
    <div className="card p-6">
      <div className="mb-5 flex items-center justify-between gap-3">
        <h2 className="flex items-center gap-2 font-display text-xl text-ink">
          <Palette size={18} /> Appearance
        </h2>
        <button onClick={reset} className="inline-flex items-center gap-1.5 rounded-full px-3 py-1.5 text-xs font-semibold text-ink/60 transition hover:bg-wash hover:text-ink">
          <RotateCcw size={13} /> Reset
        </button>
      </div>

      <p className="label">Color theme</p>
      <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
        {THEMES.map((t) => {
          const active = prefs.theme === t.id;
          return (
            <button
              key={t.id}
              type="button"
              aria-pressed={active}
              onClick={() => update({ theme: t.id })}
              className={`flex flex-col items-start gap-2.5 rounded-2xl border p-3 text-left transition ${
                active ? "border-accent bg-accent/10" : "border-line hover:border-ink/30"
              }`}
            >
              <span className="flex">
                {t.swatches.map((c, i) => (
                  <span
                    key={c}
                    className="h-6 w-6 rounded-full border-2 border-surface"
                    style={{ backgroundColor: c, marginLeft: i ? -8 : 0 }}
                  />
                ))}
              </span>
              <span className="text-xs font-semibold text-ink">{t.label}</span>
            </button>
          );
        })}
      </div>

      <p className="label mt-6">Heading font</p>
      <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
        {FONTS.map((f) => {
          const active = prefs.font === f.id;
          return (
            <button
              key={f.id}
              type="button"
              aria-pressed={active}
              onClick={() => update({ font: f.id })}
              className={`rounded-2xl border px-3 py-3 text-left transition ${
                active ? "border-accent bg-accent/10" : "border-line hover:border-ink/30"
              }`}
            >
              <span className="block text-2xl leading-tight text-ink" style={{ fontFamily: f.family }}>
                {f.label}
              </span>
              <span className="mt-1 block text-xs text-ink/60">{f.note}</span>
            </button>
          );
        })}
      </div>

      <div className="mt-4 divide-y divide-line">
        <Toggle
          checked={prefs.effects}
          onChange={(v) => update({ effects: v })}
          label="Moving background"
          hint="Shapes drift and cards glow softly as your cursor moves."
        />
        <Toggle
          checked={prefs.grain}
          onChange={(v) => update({ grain: v })}
          label="Paper texture"
          hint="A faint grain over the page, like printed paper."
        />
      </div>
    </div>
  );
}
