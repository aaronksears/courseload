import { createContext, useContext, useEffect, useState } from "react";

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

export const PRESET_PALETTES = [
  { id: "sage", name: "Sage & rose", colors: { paper: "#F1EEE6", surface: "#FBFAF6", ink: "#2C3328", accent: "#56633A", bloom: "#C98E82" } },
  { id: "terracotta", name: "Terracotta", colors: { paper: "#F6EFE4", surface: "#FFFBF5", ink: "#3A2E28", accent: "#A84F2E", bloom: "#7E8F6E" } },
  { id: "lagoon", name: "Lagoon", colors: { paper: "#ECEFEA", surface: "#F9FAF7", ink: "#22302F", accent: "#2D6E6A", bloom: "#D08A4E" } },
  { id: "marigold", name: "Marigold", colors: { paper: "#F7F0DE", surface: "#FFFAEE", ink: "#3B3022", accent: "#B7791F", bloom: "#8C5A7A" } },
  { id: "lavender", name: "Lavender field", colors: { paper: "#EFEDF3", surface: "#FAF9FC", ink: "#2E2A38", accent: "#6B5B95", bloom: "#C9A66B" } },
  { id: "rose", name: "Rose quartz", colors: { paper: "#F6ECEB", surface: "#FFF9F8", ink: "#3A2A2C", accent: "#A44C66", bloom: "#5F877C" } },
  { id: "sky", name: "Clear sky", colors: { paper: "#EAF0F5", surface: "#F8FBFD", ink: "#23303D", accent: "#2D6296", bloom: "#C97B4E" } },
  { id: "mint", name: "Fresh mint", colors: { paper: "#E8F1EB", surface: "#F7FBF8", ink: "#21312A", accent: "#2B7450", bloom: "#C06684" } },
  { id: "citrus", name: "Citrus grove", colors: { paper: "#F4F2E2", surface: "#FDFCF3", ink: "#2F3122", accent: "#677719", bloom: "#C9692F" } },
  { id: "paperink", name: "Paper & ink", colors: { paper: "#F2F0EC", surface: "#FCFBF9", ink: "#26272A", accent: "#33507A", bloom: "#B8864A" } },
  { id: "dusk", name: "Plum dusk", colors: { paper: "#231C22", surface: "#2E252C", ink: "#F1E7E3", accent: "#D9A07E", bloom: "#9FB08A" } },
  { id: "forest", name: "Night forest", colors: { paper: "#1B221E", surface: "#242D28", ink: "#E8ECE3", accent: "#A8C58A", bloom: "#D98F6B" } },
  { id: "midnight", name: "Midnight blue", colors: { paper: "#161B26", surface: "#1F2533", ink: "#E6E9F1", accent: "#8FB4EA", bloom: "#E5B06A" } },
  { id: "espresso", name: "Espresso", colors: { paper: "#1E1814", surface: "#29211C", ink: "#F1E7DB", accent: "#DDA85E", bloom: "#93B3A5" } },
  { id: "deepsea", name: "Deep sea", colors: { paper: "#122020", surface: "#1A2B2A", ink: "#DCEBE7", accent: "#6CC6B5", bloom: "#E5937D" } },
  { id: "ember", name: "Ember", colors: { paper: "#1B1A19", surface: "#262423", ink: "#EEE9E4", accent: "#F5A47C", bloom: "#B5A7DC" } },
  { id: "twilight", name: "Violet hour", colors: { paper: "#1B1926", surface: "#252232", ink: "#ECE8F5", accent: "#B9A4EC", bloom: "#E8B57C" } },
  { id: "graphite", name: "Graphite", colors: { paper: "#17181A", surface: "#212225", ink: "#E8E9EB", accent: "#9DC3DC", bloom: "#DDA3B6" } },
];

const hexToRgb = (hex) => {
  const h = hex.replace("#", "");
  const n = parseInt(h.length === 3 ? h.split("").map((c) => c + c).join("") : h, 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
};
const mix = (a, b, t) => a.map((v, i) => Math.round(v + (b[i] - v) * t));
const luminance = ([r, g, b]) => {
  const f = (c) => {
    c /= 255;
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  };
  return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b);
};
const triple = (rgb) => rgb.join(" ");

export function isDark(colors) {
  return luminance(hexToRgb(colors.paper)) < 0.2;
}

// Turn five palette colors into the full set of CSS variables the app uses.
export function paletteVars(colors) {
  const paper = hexToRgb(colors.paper);
  const surface = hexToRgb(colors.surface);
  const ink = hexToRgb(colors.ink);
  const accent = hexToRgb(colors.accent);
  const bloom = hexToRgb(colors.bloom);
  const dark = luminance(paper) < 0.2;
  // Text on the accent color: whichever of surface or ink reads better.
  const accentInk = Math.abs(luminance(accent) - luminance(surface)) > Math.abs(luminance(accent) - luminance(ink)) ? surface : ink;
  return {
    "--paper": triple(paper),
    "--surface": triple(surface),
    "--ink": triple(ink),
    "--line": triple(mix(paper, ink, dark ? 0.2 : 0.13)),
    "--wash": triple(mix(paper, ink, dark ? 0.1 : 0.05)),
    "--accent": triple(accent),
    "--accent-ink": triple(accentInk),
    "--bloom": triple(bloom),
    "--danger": dark ? "232 128 112" : "169 74 60",
    "--success": dark ? "159 190 128" : "86 112 58",
    "--shadow": dark ? "0 0 0" : triple(mix(ink, paper, 0.25)),
  };
}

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
