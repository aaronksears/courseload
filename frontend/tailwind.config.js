/** @type {import('tailwindcss').Config} */
// Every color reads from a CSS variable so the theme switcher in Settings can
// swap the whole palette at runtime (see src/lib/theme.jsx and src/index.css).
const v = (name) => `rgb(var(--${name}) / <alpha-value>)`;

export default {
  content: ["./index.html", "./src/**/*.{js,jsx}"],
  // hover: styles only where there is a real pointer, so a tap on a phone or
  // tablet doesn't leave a card stuck in its hover state. Desktops are unaffected.
  future: { hoverOnlyWhenSupported: true },
  theme: {
    extend: {
      fontFamily: {
        display: ["var(--font-display)", "Georgia", "serif"],
        sans: ["var(--font-body)", "system-ui", "sans-serif"],
      },
      colors: {
        paper: v("paper"),
        surface: v("surface"),
        ink: v("ink"),
        quiet: v("quiet"), // secondary text, always readable (lib/palette.js)
        line: v("line"),
        wash: v("wash"),
        accent: v("accent"),
        "accent-ink": v("accent-ink"),
        bloom: v("bloom"),
        danger: v("danger"),
        success: v("success"),
      },
      borderRadius: {
        card: "1.25rem",
      },
      boxShadow: {
        card: "0 1px 0 rgb(var(--line) / 0.9), 0 12px 28px -18px rgb(var(--shadow) / 0.45)",
        lift: "0 2px 0 rgb(var(--line) / 0.9), 0 18px 36px -20px rgb(var(--shadow) / 0.6)",
        focus: "0 0 0 3px rgb(var(--accent) / 0.25)",
      },
      keyframes: {
        pop: {
          "0%": { transform: "scale(0.96)", opacity: 0 },
          "100%": { transform: "scale(1)", opacity: 1 },
        },
      },
      animation: {
        pop: "pop 0.18s ease-out",
      },
    },
  },
  plugins: [],
};
