import { useEffect, useRef, useState } from "react";
import { allPalettes, hexTriple, isDark, useAppearance } from "../lib/theme";
import { currentScene, onScene, tints } from "../lib/backdrop";

// Calm, interactive backdrop. Two styles (picked in Settings > Appearance):
//   field: a grid of small dots that swell, tint and part around the cursor,
//          with a slow breathing wave when idle.
//   drift: three large, very soft color clouds that wander slowly and lean
//          toward the cursor.
// Both fade to the colors of the classes a page is about (lib/backdrop.js).
// It also drives the card "sheen" (cards with .sheen glow where the cursor is).
// Everything stays still when the OS asks for reduced motion.

const readVar = (name) =>
  getComputedStyle(document.documentElement).getPropertyValue(name).trim().split(/\s+/).map(Number);

function useSheen(enabled) {
  useEffect(() => {
    if (!enabled) return;
    const onMove = (e) => {
      const el = e.target instanceof Element ? e.target.closest(".sheen") : null;
      if (!el) return;
      const r = el.getBoundingClientRect();
      el.style.setProperty("--mx", `${e.clientX - r.left}px`);
      el.style.setProperty("--my", `${e.clientY - r.top}px`);
    };
    window.addEventListener("pointermove", onMove, { passive: true });
    return () => window.removeEventListener("pointermove", onMove);
  }, [enabled]);
}

const SLOTS = 6; // colors the dots hold at once; fewer are repeated, so any scene can fade to any other

function DotField({ themeKey, reduced, dotColors, scene }) {
  const canvasRef = useRef(null);
  const colors = useRef(scene);
  const fade = useRef({ slots: null, amount: 0 }); // where the fade is, kept through a redraw
  const redraw = useRef(null);
  useEffect(() => {
    colors.current = scene;
    redraw.current?.();
  }, [scene]);

  useEffect(() => {
    const canvas = canvasRef.current;
    const ctx = canvas.getContext("2d");
    // Colors are read on the first frame, after the theme variables are applied.
    let ink, accent, bloom, dark;
    const GAP = 30;
    const RADIUS = 170;
    let w, h, dpr, cols, rows;
    let pointer = { x: -9999, y: -9999 };
    let eased = { ...pointer };
    let frame;
    let start = performance.now();

    const resize = () => {
      dpr = Math.min(window.devicePixelRatio || 1, 2);
      w = window.innerWidth;
      h = window.innerHeight;
      canvas.width = w * dpr;
      canvas.height = h * dpr;
      canvas.style.width = `${w}px`;
      canvas.style.height = `${h}px`;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      cols = Math.ceil(w / GAP) + 1;
      rows = Math.ceil(h / GAP) + 1;
    };

    let last = start;

    // Moves the colors toward the scene's, a little each frame.
    const step = (t) => {
      const f = fade.current;
      const target = colors.current;
      const k = reduced ? 1 : 1 - Math.exp(-Math.min(100, t - last) / 700);
      last = t;
      if (target.length) {
        const to = Array.from({ length: SLOTS }, (_, i) => target[Math.floor((i * target.length) / Math.min(SLOTS, Math.max(target.length, 3))) % target.length]);
        f.slots = f.slots && f.amount > 0.02 ? f.slots.map((c, i) => c.map((v, n) => v + (to[i][n] - v) * k)) : to;
      }
      f.amount += ((target.length ? 1 : 0) - f.amount) * k;
      return f.slots ? f.amount : 0;
    };

    const draw = (t) => {
      if (!ink) {
        ink = dotColors ? hexTriple(dotColors.base) : readVar("--ink");
        accent = dotColors ? hexTriple(dotColors.glow) : readVar("--accent");
        bloom = dotColors ? hexTriple(dotColors.glow) : readVar("--bloom");
        dark = document.documentElement.dataset.dark === "true";
      }
      ctx.clearRect(0, 0, w, h);
      eased.x += (pointer.x - eased.x) * 0.12;
      eased.y += (pointer.y - eased.y) * 0.12;
      const time = (t - start) / 1000;
      const amount = step(t);
      const { slots } = fade.current;
      for (let i = 0; i < cols; i++) {
        for (let j = 0; j < rows; j++) {
          let x = i * GAP + (j % 2 ? GAP / 2 : 0);
          let y = j * GAP;
          const dx = x - eased.x;
          const dy = y - eased.y;
          const dist = Math.hypot(dx, dy);
          const near = Math.max(0, 1 - dist / RADIUS); // 0..1
          const ease = near * near * (3 - 2 * near); // smoothstep
          // idle breathing wave, very subtle
          const wave = reduced ? 0 : Math.sin(time * 0.6 + i * 0.35 + j * 0.22) * 0.5 + 0.5;
          if (dist > 0) {
            x += (dx / dist) * ease * 10;
            y += (dy / dist) * ease * 10;
          }
          const r = 1.1 + wave * 0.35 + ease * 2.4 + amount * (0.6 + wave * 0.5) * (1 - ease);
          let c = ease > 0 ? mixRgb(ink, (i + j) % 3 === 0 ? bloom : accent, ease) : ink;
          let a = (dark ? 0.16 : 0.13) + wave * 0.04 + ease * 0.45;
          if (amount > 0.004) {
            // Wide patches of each color, wandering slowly into one another.
            const drift = reduced ? 0 : time;
            const at = (Math.sin(x * 0.0042 + y * 0.0018 + drift * 0.09) + Math.sin(y * 0.0051 - x * 0.0013 - drift * 0.07) + 2) * (SLOTS / 4);
            const n = Math.floor(at);
            c = mixRgb(c, mixRgb(slots[n % SLOTS], slots[(n + 1) % SLOTS], at - n), amount);
            a += amount * (0.34 + wave * 0.16) * (1 - ease);
          }
          ctx.fillStyle = `rgba(${c[0]},${c[1]},${c[2]},${a})`;
          ctx.beginPath();
          ctx.arc(x, y, r, 0, Math.PI * 2);
          ctx.fill();
        }
      }
      if (!reduced) frame = requestAnimationFrame(draw);
    };

    const onMove = (e) => {
      pointer = { x: e.clientX, y: e.clientY };
      if (reduced) draw(performance.now());
    };
    const onLeave = () => (pointer = { x: -9999, y: -9999 });

    redraw.current = () => { if (reduced) draw(performance.now()); };
    resize();
    window.addEventListener("resize", resize);
    window.addEventListener("pointermove", onMove, { passive: true });
    document.addEventListener("pointerleave", onLeave);
    frame = requestAnimationFrame(draw);
    return () => {
      redraw.current = null;
      cancelAnimationFrame(frame);
      window.removeEventListener("resize", resize);
      window.removeEventListener("pointermove", onMove);
      document.removeEventListener("pointerleave", onLeave);
    };
  }, [themeKey, reduced, dotColors?.base, dotColors?.glow]);

  return <canvas ref={canvasRef} className="absolute inset-0" />;
}

function mixRgb(a, b, t) {
  return [0, 1, 2].map((k) => Math.round(a[k] + (b[k] - a[k]) * t));
}

const CLOUDS = [
  { color: "--accent", size: 620, x: 0.18, y: 0.25, speed: 0.05, alpha: 0.16 },
  { color: "--bloom", size: 560, x: 0.78, y: 0.3, speed: 0.04, alpha: 0.2 },
  { color: "--bloom", size: 480, x: 0.45, y: 0.85, speed: 0.06, alpha: 0.14 },
  // Only when a page has this many classes to show.
  { size: 500, x: 0.92, y: 0.8, speed: 0.045, alpha: 0.18 },
  { size: 460, x: 0.08, y: 0.78, speed: 0.055, alpha: 0.18 },
];
const CLOUD = "radial-gradient(circle, black, transparent 68%)";

function Drift({ reduced, scene }) {
  const refs = useRef([]);

  useEffect(() => {
    let pointer = { x: 0.5, y: 0.5 };
    let eased = { ...pointer };
    let frame;
    const start = performance.now();
    const onMove = (e) => (pointer = { x: e.clientX / window.innerWidth, y: e.clientY / window.innerHeight });

    const tick = (t) => {
      const time = (t - start) / 1000;
      eased.x += (pointer.x - eased.x) * 0.03;
      eased.y += (pointer.y - eased.y) * 0.03;
      refs.current.forEach((el, i) => {
        if (!el) return;
        const c = CLOUDS[i];
        const wanderX = reduced ? 0 : Math.sin(time * c.speed * 2 + i * 2) * 90;
        const wanderY = reduced ? 0 : Math.cos(time * c.speed * 1.6 + i) * 70;
        const leanX = (eased.x - c.x) * 160;
        const leanY = (eased.y - c.y) * 120;
        const x = c.x * window.innerWidth - c.size / 2 + wanderX + leanX;
        const y = c.y * window.innerHeight - c.size / 2 + wanderY + leanY;
        el.style.transform = `translate3d(${x}px, ${y}px, 0)`;
      });
      frame = requestAnimationFrame(tick);
    };
    window.addEventListener("pointermove", onMove, { passive: true });
    frame = requestAnimationFrame(tick);
    return () => {
      cancelAnimationFrame(frame);
      window.removeEventListener("pointermove", onMove);
    };
  }, [reduced]);

  return (
    <>
      {CLOUDS.map((c, i) => {
        const tint = c.color ? scene[i % (scene.length || 1)] : scene[i];
        return (
        <div
          key={i}
          ref={(el) => (refs.current[i] = el)}
          className="absolute left-0 top-0 rounded-full"
          style={{
            width: c.size,
            height: c.size,
            backgroundColor: tint ? `rgb(${tint.join(" ")})` : c.color ? `rgb(var(${c.color}))` : "transparent",
            opacity: tint ? c.alpha + 0.12 : c.color ? c.alpha : 0,
            maskImage: CLOUD,
            WebkitMaskImage: CLOUD,
            transition: "background-color 1.8s ease, opacity 1.8s ease",
            willChange: "transform",
          }}
        />
        );
      })}
    </>
  );
}

export default function BohoBackground() {
  const { prefs } = useAppearance();
  const reduced = typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  useSheen(prefs.effects);
  const [colors, setColors] = useState(currentScene);
  useEffect(() => {
    setColors(currentScene());
    return onScene(setColors);
  }, []);
  // Redraw the dot field when colors change.
  const themeKey = `${prefs.theme}:${JSON.stringify(prefs.customPalettes)}`;

  if (prefs.background === "none") return null;
  const dark = isDark((allPalettes(prefs).find((p) => p.id === prefs.theme) || allPalettes(prefs)[0]).colors);
  const scene = prefs.classBackdrop ? tints(colors, dark) : [];
  return (
    <div aria-hidden="true" className="pointer-events-none fixed inset-0 -z-10 overflow-hidden">
      {prefs.background === "drift" ? <Drift reduced={reduced} scene={scene} /> : <DotField themeKey={themeKey} reduced={reduced} dotColors={prefs.dotColors} scene={scene} />}
    </div>
  );
}
