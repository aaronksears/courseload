import { createContext, useContext, useEffect, useState } from "react";
import { PRESET_PALETTES, hexToRgb, isDark, paletteVars } from "./palette";

// Everything about how the app looks is saved in this browser under STORAGE_KEY.
// The computed CSS variables are also cached under VARS_KEY so index.html can
// apply them before React loads (no flash of the default colors).
const STORAGE_KEY = "coursework-appearance";
const VARS_KEY = "coursework-appearance-vars";

/* ---------------- Colors ---------------- */

// The five colors a palette is made of. Everything else is derived from them.
export const PALETTE_FIELDS = [
  { key: "paper", label: "Background" },
  { key: "surface", label: "Cards" },
  { key: "ink", label: "Text" },
  { key: "accent", label: "Accent" },
  { key: "bloom", label: "Second accent" },
];

export { PRESET_PALETTES, isDark, paletteVars };

/* ---------------- Fonts ---------------- */

// Google Fonts families; `query` is the css2 family parameter.
export const DISPLAY_FONTS = [
  { id: "fraunces", label: "Fraunces", note: "Chunky, warm serif", family: "'Fraunces'", weight: 650, tracking: "-0.01em", query: "Fraunces:opsz,wght@9..144,500;9..144,650" },
  { id: "caprasimo", label: "Caprasimo", note: "Round and retro", family: "'Caprasimo'", weight: 400, tracking: "0", query: "Caprasimo" },
  { id: "youngserif", label: "Young Serif", note: "Bookish and sturdy", family: "'Young Serif'", weight: 400, tracking: "-0.01em", query: "Young+Serif" },
  { id: "dmserif", label: "DM Serif", note: "High-contrast classic", family: "'DM Serif Display'", weight: 400, tracking: "0", query: "DM+Serif+Display" },
  { id: "gloock", label: "Gloock", note: "Editorial, sharp", family: "'Gloock'", weight: 400, tracking: "0", query: "Gloock" },
  { id: "instrument", label: "Instrument Serif", note: "Slim and elegant", family: "'Instrument Serif'", weight: 400, tracking: "0", query: "Instrument+Serif" },
  { id: "bricolage", label: "Bricolage", note: "Quirky sans", family: "'Bricolage Grotesque'", weight: 700, tracking: "-0.02em", query: "Bricolage+Grotesque:opsz,wght@12..96,700" },
  { id: "grotesk", label: "Space Grotesk", note: "Clean and modern", family: "'Space Grotesk'", weight: 700, tracking: "-0.02em", query: "Space+Grotesk:wght@700" },
  { id: "syne", label: "Syne", note: "Wide and artsy", family: "'Syne'", weight: 700, tracking: "-0.01em", query: "Syne:wght@700" },
];

export const BODY_FONTS = [
  { id: "worksans", label: "Work Sans", family: "'Work Sans'", query: "Work+Sans:wght@400;500;600;700" },
  { id: "dmsans", label: "DM Sans", family: "'DM Sans'", query: "DM+Sans:wght@400;500;600;700" },
  { id: "nunito", label: "Nunito", family: "'Nunito'", query: "Nunito:wght@400;500;600;700" },
  { id: "karla", label: "Karla", family: "'Karla'", query: "Karla:wght@400;500;600;700" },
  { id: "manrope", label: "Manrope", family: "'Manrope'", query: "Manrope:wght@400;500;600;700" },
  { id: "plex", label: "Plex Sans", family: "'IBM Plex Sans'", query: "IBM+Plex+Sans:wght@400;500;600;700" },
  { id: "lora", label: "Lora (serif)", family: "'Lora'", query: "Lora:wght@400;500;600;700" },
];

const fontUrl = (queries) =>
  `https://fonts.googleapis.com/css2?${queries.map((q) => `family=${q}`).join("&")}&display=swap`;

// Load a set of font families once (adds a <link> to <head>).
export function loadFonts(queries, id) {
  const href = fontUrl(queries);
  let link = document.getElementById(id);
  if (!link) {
    link = document.createElement("link");
    link.rel = "stylesheet";
    link.id = id;
    document.head.appendChild(link);
  }
  if (link.href !== href) link.href = href;
}
export const ALL_FONT_QUERIES = [...DISPLAY_FONTS, ...BODY_FONTS].map((f) => f.query);

function fontVars(prefs) {
  const d = DISPLAY_FONTS.find((f) => f.id === prefs.font) || DISPLAY_FONTS[0];
  const b = BODY_FONTS.find((f) => f.id === prefs.bodyFont) || BODY_FONTS[0];
  return {
    vars: {
      "--font-display": d.family,
      "--display-weight": String(d.weight),
      "--display-tracking": d.tracking,
      "--font-body": b.family,
    },
    queries: [d.query, b.query],
  };
}

/* ---------------- Preferences ---------------- */

export const BACKGROUNDS = [
  { id: "field", label: "Dot field", note: "A calm grid of dots, each stirring in its own way around your cursor." },
  { id: "drift", label: "Drifting light", note: "Soft blurred colors that slowly wander, each answering your cursor its own way." },
  { id: "none", label: "Plain", note: "Just the paper color." },
];

const DEFAULTS = {
  theme: "sage",
  customPalettes: [], // [{ id, name, colors }]
  font: "fraunces",
  bodyFont: "worksans",
  background: "field",
  dotColors: null, // null = follow the palette; else { base, glow } hex colors
  classBackdrop: true, // the background fades to the colors of the class you're in
  backdropOpacity: 100, // percent of the usual strength of the dots or lights
  glow: 100, // percent of the usual brightness of cards under the cursor; 0 = off
  grain: true,
  showSunday: false,
  celebrations: true,
  showUpcomingTests: true, // countdown strip on the dashboard
};

function load() {
  try {
    const saved = JSON.parse(localStorage.getItem(STORAGE_KEY) || "{}");
    // Older saves used ids that no longer exist; fall back gracefully.
    if (saved.font && !DISPLAY_FONTS.some((f) => f.id === saved.font)) saved.font = DEFAULTS.font;
    // The glow was once a switch.
    if (saved.glow === undefined && saved.effects === false) saved.glow = 0;
    delete saved.effects;
    return { ...DEFAULTS, ...saved };
  } catch {
    return DEFAULTS;
  }
}

export const hexTriple = (hex) => hexToRgb(hex);

export function allPalettes(prefs) {
  return [...PRESET_PALETTES, ...(prefs.customPalettes || [])];
}

const AppearanceContext = createContext(null);

export function AppearanceProvider({ children }) {
  const [prefs, setPrefs] = useState(load);

  useEffect(() => {
    const root = document.documentElement;
    const palette = allPalettes(prefs).find((p) => p.id === prefs.theme) || PRESET_PALETTES[0];
    const fonts = fontVars(prefs);
    const vars = { ...paletteVars(palette.colors), ...fonts.vars, "--glow": String(prefs.glow / 100) };
    for (const [k, v] of Object.entries(vars)) root.style.setProperty(k, v);
    root.dataset.dark = isDark(palette.colors) ? "true" : "false";
    root.style.colorScheme = isDark(palette.colors) ? "dark" : "light"; // the browser's own controls
    // Phone status bar and installed-app title bar follow the background color.
    document.querySelector('meta[name="theme-color"]')?.setAttribute("content", palette.colors.paper);
    root.dataset.grain = prefs.grain ? "on" : "off";
    loadFonts(fonts.queries, "app-fonts");
    localStorage.setItem(STORAGE_KEY, JSON.stringify(prefs));
    localStorage.setItem(VARS_KEY, JSON.stringify({ vars, fonts: fonts.queries, dark: root.dataset.dark }));
  }, [prefs]);

  const update = (patch) => setPrefs((p) => ({ ...p, ...(typeof patch === "function" ? patch(p) : patch) }));
  const reset = () => setPrefs((p) => ({ ...DEFAULTS, customPalettes: p.customPalettes }));

  // Custom palettes
  const savePalette = (palette) =>
    update((p) => {
      const exists = p.customPalettes.some((c) => c.id === palette.id);
      return {
        customPalettes: exists ? p.customPalettes.map((c) => (c.id === palette.id ? palette : c)) : [...p.customPalettes, palette],
        theme: palette.id,
      };
    });
  const deletePalette = (id) =>
    update((p) => ({
      customPalettes: p.customPalettes.filter((c) => c.id !== id),
      theme: p.theme === id ? DEFAULTS.theme : p.theme,
    }));

  return (
    <AppearanceContext.Provider value={{ prefs, update, reset, savePalette, deletePalette }}>
      {children}
    </AppearanceContext.Provider>
  );
}

export function useAppearance() {
  return useContext(AppearanceContext);
}
