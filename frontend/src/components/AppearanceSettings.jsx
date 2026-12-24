import { useEffect, useState } from "react";
import { Palette, RotateCcw, Pencil, Trash2, Plus, Check } from "lucide-react";
import {
  PALETTE_FIELDS,
  PRESET_PALETTES,
  DISPLAY_FONTS,
  BODY_FONTS,
  BACKGROUNDS,
  ALL_FONT_QUERIES,
  allPalettes,
  isDark,
  loadFonts,
  useAppearance,
} from "../lib/theme";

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
        aria-label={label}
        onClick={() => onChange(!checked)}
        className={`relative h-7 w-12 flex-shrink-0 rounded-full transition ${checked ? "bg-accent" : "bg-line"}`}
      >
        <span className={`absolute top-1 h-5 w-5 rounded-full bg-surface shadow transition-all ${checked ? "left-6" : "left-1"}`} />
      </button>
    </div>
  );
}

function Swatches({ colors, size = 22 }) {
  const order = ["paper", "accent", "bloom", "ink"];
  return (
    <span className="flex">
      {order.map((k, i) => (
        <span
          key={k}
          className="rounded-full border-2 border-surface"
          style={{ width: size, height: size, backgroundColor: colors[k], marginLeft: i ? -size / 3 : 0 }}
        />
      ))}
    </span>
  );
}

function Slider({ label, min, max, value, onChange }) {
  return (
    <label className="flex items-center gap-3">
      <span className="w-28 flex-shrink-0 text-sm font-semibold text-ink">{label}</span>
      <input type="range" min={min} max={max} step="10" value={value} onChange={(e) => onChange(Number(e.target.value))} className="min-w-0 flex-1 cursor-pointer accent-accent" />
      <span className="w-12 text-right text-sm tabular-nums text-ink/60">{value === 0 ? "Off" : `${value}%`}</span>
    </label>
  );
}

function Choice({ active, onClick, children, className = "" }) {
  return (
    <button
      type="button"
      aria-pressed={active}
      onClick={onClick}
      className={`lift rounded-2xl border text-left ${
        active ? "border-accent bg-accent/10" : "border-line"
      } ${className}`}
    >
      {active && (
        <span className="absolute right-2 top-2 flex h-5 w-5 items-center justify-center rounded-full bg-accent text-accent-ink">
          <Check size={12} strokeWidth={3} />
        </span>
      )}
      {children}
    </button>
  );
}

function PaletteEditor({ palette, onChange, onDelete, onDone }) {
  return (
    <div className="mt-3 rounded-2xl border border-line bg-wash/50 p-4">
      <div className="mb-3 flex flex-wrap items-end gap-3">
        <div className="min-w-[12rem] flex-1">
          <label className="label" htmlFor="palette-name">Palette name</label>
          <input
            id="palette-name"
            className="input"
            value={palette.name}
            onChange={(e) => onChange({ ...palette, name: e.target.value })}
          />
        </div>
        <button type="button" onClick={onDelete} className="btn-danger">
          <Trash2 size={15} /> Delete
        </button>
        <button type="button" onClick={onDone} className="btn-primary">
          Done
        </button>
      </div>
      <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
        {PALETTE_FIELDS.map(({ key, label }) => (
          <label key={key} className="flex items-center gap-2.5 rounded-xl border border-line bg-surface p-2">
            <input
              type="color"
              value={palette.colors[key]}
              onChange={(e) => onChange({ ...palette, colors: { ...palette.colors, [key]: e.target.value.toUpperCase() } })}
              className="h-9 w-9 flex-shrink-0 cursor-pointer rounded-lg border-0 bg-transparent p-0"
            />
            <span className="min-w-0">
              <span className="block text-xs font-semibold text-ink">{label}</span>
              <span className="block font-mono text-[11px] uppercase text-ink/60">{palette.colors[key]}</span>
            </span>
          </label>
        ))}
      </div>
      <p className="mt-3 text-xs text-ink/60">
        Changes apply as you pick. Borders and hover colors are worked out from these five. Your palettes are saved to your
        account, so they show up on every device you sign in on.
      </p>
    </div>
  );
}

export default function AppearanceSettings() {
  const { prefs, update, reset, savePalette, deletePalette } = useAppearance();
  const [editingId, setEditingId] = useState(null);
  const palettes = allPalettes(prefs);
  const current = palettes.find((p) => p.id === prefs.theme) || PRESET_PALETTES[0];
  const editing = prefs.customPalettes.find((p) => p.id === editingId);

  // Load every font family so each option previews in its own typeface.
  useEffect(() => loadFonts(ALL_FONT_QUERIES, "font-previews"), []);

  const customize = () => {
    if (prefs.customPalettes.some((p) => p.id === current.id)) {
      setEditingId(current.id);
      return;
    }
    const copy = { id: `custom-${Date.now()}`, name: `My ${current.name}`, colors: { ...current.colors } };
    savePalette(copy);
    setEditingId(copy.id);
  };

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

      {/* Palettes */}
      <div className="mb-2 flex items-center justify-between gap-3">
        <p className="label mb-0">Color palette</p>
        <button type="button" onClick={customize} className="inline-flex items-center gap-1.5 rounded-full px-3 py-1.5 text-xs font-semibold text-accent transition hover:bg-wash">
          {prefs.customPalettes.some((p) => p.id === current.id) ? <Pencil size={13} /> : <Plus size={13} />}
          {prefs.customPalettes.some((p) => p.id === current.id) ? "Edit this palette" : "Customize a copy"}
        </button>
      </div>
      {[
        { label: "Light", list: palettes.filter((p) => !isDark(p.colors)) },
        { label: "Dark", list: palettes.filter((p) => isDark(p.colors)) },
      ].map(({ label, list }) => (
        <div key={label} className={label === "Dark" ? "mt-4" : ""}>
          <p className="mb-1.5 text-[11px] font-semibold uppercase tracking-wide text-ink/50">{label}</p>
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
            {list.map((p) => (
              <Choice
                key={p.id}
                active={prefs.theme === p.id}
                onClick={() => {
                  update({ theme: p.id });
                  if (editingId && editingId !== p.id) setEditingId(null);
                }}
                className="flex flex-col items-start gap-2.5 p-3"
              >
                <Swatches colors={p.colors} />
                <span className="pr-5 text-xs font-semibold text-ink">{p.name}</span>
              </Choice>
            ))}
          </div>
        </div>
      ))}
      {editing && (
        <PaletteEditor
          palette={editing}
          onChange={savePalette}
          onDelete={() => {
            deletePalette(editing.id);
            setEditingId(null);
          }}
          onDone={() => setEditingId(null)}
        />
      )}

      {/* Fonts */}
      <p className="label mt-7">Heading font</p>
      <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
        {DISPLAY_FONTS.map((f) => (
          <Choice key={f.id} active={prefs.font === f.id} onClick={() => update({ font: f.id })} className="px-3 py-3">
            <span
              className="block truncate pr-5 text-xl leading-tight text-ink"
              style={{ fontFamily: `${f.family}, serif`, fontWeight: f.weight, letterSpacing: f.tracking }}
            >
              {f.label}
            </span>
            <span className="mt-1 block text-xs text-ink/60">{f.note}</span>
          </Choice>
        ))}
      </div>

      <p className="label mt-6">Body font</p>
      <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
        {BODY_FONTS.map((f) => (
          <Choice key={f.id} active={prefs.bodyFont === f.id} onClick={() => update({ bodyFont: f.id })} className="px-3 py-2.5">
            <span className="block truncate pr-5 text-sm font-semibold text-ink" style={{ fontFamily: `${f.family}, sans-serif` }}>
              {f.label}
            </span>
            <span className="block text-xs text-ink/60" style={{ fontFamily: `${f.family}, sans-serif` }}>
              Problem set 4
            </span>
          </Choice>
        ))}
      </div>

      {/* Background */}
      <p className="label mt-6">Background</p>
      <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
        {BACKGROUNDS.map((b) => (
          <Choice key={b.id} active={prefs.background === b.id} onClick={() => update({ background: b.id })} className="px-3 py-3">
            <span className="block pr-5 text-sm font-semibold text-ink">{b.label}</span>
            <span className="mt-0.5 block text-xs text-ink/60">{b.note}</span>
          </Choice>
        ))}
      </div>

      {prefs.background !== "none" && (
        <div className="mt-3 rounded-2xl border border-line bg-wash/50 p-3">
          <Slider label={`${prefs.background === "drift" ? "Light" : "Dot"} opacity`} min={20} max={250} value={prefs.backdropOpacity} onChange={(v) => update({ backdropOpacity: v })} />
        </div>
      )}

      {prefs.background === "field" && (
        <div className="mt-3 flex flex-wrap items-center gap-2 rounded-2xl border border-line bg-wash/50 p-3">
          <span className="mr-1 text-sm font-semibold text-ink">Dot colors</span>
          {[
            ["base", "Dots", current.colors.ink],
            ["glow", "Near cursor", current.colors.accent],
          ].map(([key, label, fallback]) => {
            const value = prefs.dotColors?.[key] || fallback;
            return (
              <label key={key} className="flex items-center gap-2 rounded-xl border border-line bg-surface py-1.5 pl-1.5 pr-3">
                <input
                  type="color"
                  value={value}
                  onChange={(e) =>
                    update((p) => ({
                      dotColors: {
                        base: p.dotColors?.base || current.colors.ink,
                        glow: p.dotColors?.glow || current.colors.accent,
                        [key]: e.target.value.toUpperCase(),
                      },
                    }))
                  }
                  className="h-7 w-7 cursor-pointer rounded-lg border-0 bg-transparent p-0"
                />
                <span className="text-xs font-semibold text-ink">{label}</span>
              </label>
            );
          })}
          {prefs.dotColors && (
            <button type="button" onClick={() => update({ dotColors: null })} className="ml-auto rounded-full px-3 py-1.5 text-xs font-semibold text-accent transition hover:bg-wash">
              Match palette
            </button>
          )}
        </div>
      )}

      <div className="mt-4 divide-y divide-line">
        {prefs.background !== "none" && (
          <Toggle checked={prefs.classBackdrop} onChange={(v) => update({ classBackdrop: v })} label="Class colors in the background" hint="Fades to a class's colors on its pages, and blends all your classes on Home, Week and other pages." />
        )}
        <div className="py-3">
          <Slider label="Card glow" min={0} max={300} value={prefs.glow} onChange={(v) => update({ glow: v })} />
          <span className="block text-xs text-ink/60">How brightly cards light up under your cursor. Move the cursor over this card to see it. 0% is off.</span>
        </div>
        <Toggle checked={prefs.grain} onChange={(v) => update({ grain: v })} label="Paper texture" hint="A faint grain over the page, like printed paper." />
        <Toggle checked={prefs.celebrations} onChange={(v) => update({ celebrations: v })} label="Celebrations" hint="A small flourish when you finish an exam or project, or clear a whole week." />
        <Toggle checked={prefs.showSunday} onChange={(v) => update({ showSunday: v })} label="Show Sunday in the planner" hint="Off: the week runs Monday to Saturday, and study plans skip Sundays." />
        <Toggle checked={prefs.showUpcomingTests} onChange={(v) => update({ showUpcomingTests: v })} label="Upcoming tests on the dashboard" hint="Countdowns and study progress for exams and quizzes in the next 14 days." />
      </div>
    </div>
  );
}
