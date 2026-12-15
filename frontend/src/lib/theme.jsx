import { createContext, useContext, useEffect, useState } from "react";

const STORAGE_KEY = "coursework-appearance";

export const THEMES = [
  { id: "sage", label: "Sage & rose", swatches: ["#F1EEE6", "#56633A", "#C98E82"] },
  { id: "terracotta", label: "Terracotta", swatches: ["#F6EFE4", "#A84F2E", "#7E8F6E"] },
  { id: "lagoon", label: "Lagoon", swatches: ["#ECEFEA", "#2D6E6A", "#D08A4E"] },
  { id: "dusk", label: "Plum dusk", swatches: ["#231C22", "#D9A07E", "#9FB08A"] },
];

export const FONTS = [
  { id: "fraunces", label: "Fraunces", family: "'Fraunces', serif", note: "Chunky, warm serif" },
  { id: "instrument", label: "Instrument", family: "'Instrument Serif', serif", note: "Slim and elegant" },
  { id: "grotesk", label: "Grotesk", family: "'Space Grotesk', sans-serif", note: "Clean and modern" },
];

const DEFAULTS = { theme: "sage", font: "fraunces", effects: true, grain: true };

function load() {
  try {
    return { ...DEFAULTS, ...JSON.parse(localStorage.getItem(STORAGE_KEY) || "{}") };
  } catch {
    return DEFAULTS;
  }
}

const AppearanceContext = createContext(null);

export function AppearanceProvider({ children }) {
  const [prefs, setPrefs] = useState(load);

  useEffect(() => {
    const root = document.documentElement;
    root.dataset.theme = prefs.theme;
    root.dataset.font = prefs.font;
    root.dataset.effects = prefs.effects ? "on" : "off";
    root.dataset.grain = prefs.grain ? "on" : "off";
    localStorage.setItem(STORAGE_KEY, JSON.stringify(prefs));
  }, [prefs]);

  const update = (patch) => setPrefs((p) => ({ ...p, ...patch }));
  const reset = () => setPrefs(DEFAULTS);

  return <AppearanceContext.Provider value={{ prefs, update, reset }}>{children}</AppearanceContext.Provider>;
}

export function useAppearance() {
  return useContext(AppearanceContext);
}
