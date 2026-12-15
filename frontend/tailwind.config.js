/** @type {import('tailwindcss').Config} */
export default {
  content: ["./index.html", "./src/**/*.{js,jsx}"],
  darkMode: "class",
  theme: {
    extend: {
      fontFamily: {
        display: ["'Outfit'", "sans-serif"],
        sans: ["'Plus Jakarta Sans'", "sans-serif"],
      },
      colors: {
        ink: "#1c1730",
        cloud: "#faf9fd",
      },
      boxShadow: {
        soft: "0 10px 30px -12px rgba(60, 40, 120, 0.25)",
        card: "0 4px 20px -4px rgba(40, 20, 90, 0.12)",
        glow: "0 0 0 3px rgba(139, 92, 246, 0.25)",
      },
      backgroundImage: {
        "grid-fade":
          "radial-gradient(circle at 1px 1px, rgba(120,90,220,0.10) 1px, transparent 0)",
      },
      keyframes: {
        pop: {
          "0%": { transform: "scale(0.9)", opacity: 0 },
          "100%": { transform: "scale(1)", opacity: 1 },
        },
        float: {
          "0%,100%": { transform: "translateY(0px)" },
          "50%": { transform: "translateY(-6px)" },
        },
      },
      animation: {
        pop: "pop 0.18s ease-out",
        float: "float 5s ease-in-out infinite",
      },
    },
  },
  plugins: [],
};
