// The colors the moving background fades to. A page says which classes it's about with
// useBackdrop; BohoBackground does the fading. The color math is plain, so `npm test` can check it.
import { useEffect } from "react";

const STAY = 500; // ms a page's colors stay after it closes, so the next page can take over without a flash

let scene = []; // class colors, as hex
let timer = null;
const listeners = new Set();

const set = (colors) => {
  clearTimeout(timer);
  if (colors.join() === scene.join()) return;
  scene = colors;
  listeners.forEach((f) => f(scene));
};

export const currentScene = () => scene;
export function onScene(f) {
  listeners.add(f);
  return () => listeners.delete(f);
}

// Fades the background to these classes' colors while the page is open. Empty = the palette's own.
export function useBackdrop(classes) {
  const key = [...new Set((classes || []).map((c) => c?.color).filter((c) => /^#[0-9a-f]{6}$/i.test(c || "")))].join();
  useEffect(() => {
    if (!key) return undefined;
    set(key.split(","));
    return () => { clearTimeout(timer); timer = setTimeout(() => set([]), STAY); };
  }, [key]);
}

// ---------- colors ----------

export function toHsl(hex) {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255);
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const l = (max + min) / 2;
  const d = max - min;
  if (!d) return [0, 0, l];
  const s = d / (1 - Math.abs(2 * l - 1));
  const h = max === r ? ((g - b) / d + 6) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return [h * 60, s, l];
}

export function toRgb([h, s, l]) {
  const f = (n) => {
    const k = (n + (((h % 360) + 360) % 360) / 30) % 12;
    return Math.round(255 * (l - s * Math.min(l, 1 - l) * Math.max(-1, Math.min(k - 3, 9 - k, 1))));
  };
  return [f(0), f(8), f(4)];
}

/* What to paint for some class colors: [[r, g, b], ...]. One class gives its color and the two beside
 * it on the color wheel; several give one each. Very dark or pale ones are pulled in, so they show on
 * the page. */
export function tints(colors, dark) {
  const fit = ([h, s, l]) => toRgb([h, s, dark ? Math.min(0.78, Math.max(0.6, l)) : Math.min(0.55, Math.max(0.36, l))]);
  const all = colors.map(toHsl);
  if (all.length !== 1) return all.map(fit);
  const [h, s, l] = all[0];
  return [[h, s, l], [h + 38, s, l + 0.05], [h - 38, s, l + 0.05]].map(fit);
}
