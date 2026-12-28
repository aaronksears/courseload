// The colors every palette is worked out from. Plain JS, tested in tests/palette.test.mjs.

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

// One color per assignment type (lib/constants.js), for dots, bars and tints. As text they're
// darkened or lightened to suit the palette: --type-homework and so on, below.
export const TYPE_COLORS = {
  homework: "#6B7F3A", reading: "#4F7088", exam: "#B04A3C", quiz: "#B47F1C", project: "#85608F", study: "#2D6E6A", other: "#7A746A",
};
export const SOFT = 0x24 / 255; // how strong a type's tint is behind its label
export const READABLE = 4.6; // small text needs 4.5 to 1; a little over allows for the paper grain

export const hexToRgb = (hex) => {
  const h = hex.replace("#", "");
  const n = parseInt(h.length === 3 ? h.split("").map((c) => c + c).join("") : h, 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
};
export const mix = (a, b, t) => a.map((v, i) => Math.round(v + (b[i] - v) * t));
const luminance = ([r, g, b]) => {
  const f = (c) => {
    c /= 255;
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  };
  return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b);
};
export const contrast = (a, b) => {
  const [x, y] = [luminance(a), luminance(b)].sort((m, n) => n - m);
  return (x + 0.05) / (y + 0.05);
};
// `color` moved toward `ink` only as far as it takes to read on every one of `grounds`.
export function readable(color, ink, grounds) {
  for (let t = 0; t < 1; t += 0.04) {
    const c = mix(color, ink, t);
    if (grounds.every((g) => contrast(c, g) >= READABLE)) return c;
  }
  return ink;
}
// White or near-black, whichever reads better on a color.
export const textOn = (hex) => (contrast([255, 255, 255], hexToRgb(hex)) >= contrast([28, 28, 28], hexToRgb(hex)) ? "#FFFFFF" : "#1C1C1C");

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
  const wash = mix(paper, ink, dark ? 0.1 : 0.05);
  // Text in a color, on a card and on its own tint.
  const asText = (rgb, tint = SOFT) => readable(rgb, ink, [surface, mix(surface, rgb, tint)]);
  const types = Object.entries(TYPE_COLORS).map(([type, hex]) => [`--type-${type}`, triple(asText(hexToRgb(hex)))]);
  return {
    "--paper": triple(paper),
    "--surface": triple(surface),
    "--ink": triple(ink),
    "--quiet": triple(readable(mix(surface, ink, 0.7), ink, [paper, surface, wash])), // secondary text
    "--line": triple(mix(paper, ink, dark ? 0.2 : 0.13)),
    "--wash": triple(wash),
    "--accent": triple(accent),
    "--accent-ink": triple(accentInk),
    "--bloom": triple(bloom),
    "--danger": triple(asText(dark ? [232, 128, 112] : [169, 74, 60], 0.12)),
    "--success": dark ? "159 190 128" : "86 112 58",
    "--shadow": dark ? "0 0 0" : triple(mix(ink, paper, 0.25)),
    ...Object.fromEntries(types),
  };
}
