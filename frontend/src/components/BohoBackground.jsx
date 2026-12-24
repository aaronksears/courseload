import { useEffect, useRef, useState } from "react";
import { allPalettes, hexTriple, isDark, useAppearance } from "../lib/theme";
import { currentScene, onScene, tints } from "../lib/backdrop";

// Calm, interactive backdrop. Two styles (picked in Settings > Appearance):
//   field: a grid of small dots that swell, tint and part around the cursor,
//          with a slow breathing wave when idle. Every dot reacts its own way.
//   drift: three large, very soft color clouds that wander slowly. Each answers the
//          cursor its own way: one follows, one backs off, one slides past.
// Both fade to the colors of the classes a page is about (lib/backdrop.js).
// It also tells cards where the cursor is, for their glow (.card and .lift in index.css).
// Everything stays still when the OS asks for reduced motion.

const readVar = (name) =>
  getComputedStyle(document.documentElement).getPropertyValue(name).trim().split(/\s+/).map(Number);

function useGlow(enabled) {
  useEffect(() => {
    if (!enabled) return;
    const onMove = (e) => {
      // The one under the cursor, and any card it sits in.
      let el = e.target instanceof Element ? e.target.closest(".card, .lift") : null;
      while (el) {
        const r = el.getBoundingClientRect();
        el.style.setProperty("--mx", `${e.clientX - r.left}px`);
        el.style.setProperty("--my", `${e.clientY - r.top}px`);
        el = el.parentElement?.closest(".card, .lift");
      }
    };
    window.addEventListener("pointermove", onMove, { passive: true });
    return () => window.removeEventListener("pointermove", onMove);
  }, [enabled]);
}

const SLOTS = 6; // colors the dots hold at once; fewer are repeated, so any scene can fade to any other

// A steady pseudo-random number from 0 to 1 for a dot, so it keeps its character.
const chance = (i, j, n) => {
  const v = Math.sin(i * 127.1 + j * 311.7 + n * 74.7) * 43758.5453;
  return v - Math.floor(v);
};

function DotField({ themeKey, reduced, dotColors, scene, opacity }) {
  const canvasRef = useRef(null);
  const colors = useRef(scene);
  const fade = useRef({ slots: null, amount: 0 }); // where the fade is, kept through a redraw
  const redraw = useRef(null);
  const strength = useRef(opacity);
  useEffect(() => {
    colors.current = scene;
    strength.current = opacity;
    redraw.current?.();
  }, [scene, opacity]);

  useEffect(() => {
    const canvas = canvasRef.current;
    const ctx = canvas.getContext("2d");
    // Colors are read on the first frame, after the theme variables are applied.
    let ink, accent, bloom, dark;
    const GAP = 30;
    let w, h, dpr, cols, rows, dots;
    let pointer = { x: -9999, y: -9999 };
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
      dots = [];
      for (let i = 0; i < cols; i++) {
        for (let j = 0; j < rows; j++) {
          const turn = (chance(i, j, 1) - 0.5) * 2.4;
          dots.push({
            i, j,
            x: i * GAP + (j % 2 ? GAP / 2 : 0), y: j * GAP,
            reach: 110 + chance(i, j, 2) * 130, // how near the cursor has to be
            push: chance(i, j, 3) < 0.22 ? -7 : 5 + chance(i, j, 3) * 13, // most step aside, some lean in
            cos: Math.cos(turn), sin: Math.sin(turn), // and not straight away from it
            rate: 1.6 + chance(i, j, 4) * 7, // how quickly it answers, and settles after
            grow: 1.2 + chance(i, j, 5) * 2.2,
            beat: 0.4 + chance(i, j, 6) * 0.45, phase: chance(i, j, 7) * 2.5,
            near: 0, ox: 0, oy: 0, // where it is now
          });
        }
      }
    };

    let last = start;

    // Moves the colors toward the scene's, a little each frame.
    const step = (ms) => {
      const f = fade.current;
      const target = colors.current;
      const k = reduced ? 1 : 1 - Math.exp(-ms / 700);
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
      const ms = Math.max(0, Math.min(100, t - last));
      last = t;
      const time = (t - start) / 1000;
      const amount = step(ms);
      const { slots } = fade.current;
      for (const d of dots) {
          const { i, j } = d;
          const dx = d.x - pointer.x;
          const dy = d.y - pointer.y;
          const dist = Math.hypot(dx, dy) || 1;
          const close = Math.max(0, 1 - dist / d.reach); // 0..1
          const want = close * close * (3 - 2 * close); // smoothstep
          const k = reduced ? 1 : 1 - Math.exp((-ms / 1000) * d.rate);
          d.near += (want - d.near) * k;
          d.ox += (((dx * d.cos - dy * d.sin) / dist) * want * d.push - d.ox) * k;
          d.oy += (((dx * d.sin + dy * d.cos) / dist) * want * d.push - d.oy) * k;
          const ease = d.near;
          const x = d.x + d.ox;
          const y = d.y + d.oy;
          // idle breathing wave, very subtle
          const wave = reduced ? 0 : Math.sin(time * d.beat + i * 0.35 + j * 0.22 + d.phase) * 0.5 + 0.5;
          const r = 1.1 + wave * 0.35 + ease * d.grow + amount * (0.6 + wave * 0.5) * (1 - ease);
          let c = ease > 0.002 ? mixRgb(ink, (i + j) % 3 === 0 ? bloom : accent, ease) : ink;
          let a = (dark ? 0.16 : 0.13) + wave * 0.04 + ease * 0.45;
          if (amount > 0.004) {
            // Wide patches of each color, wandering slowly into one another.
            const drift = reduced ? 0 : time;
            const at = (Math.sin(x * 0.0042 + y * 0.0018 + drift * 0.055) + Math.sin(y * 0.0051 - x * 0.0013 - drift * 0.045) + 2) * (SLOTS / 4);
            const n = Math.floor(at);
            c = mixRgb(c, mixRgb(slots[n % SLOTS], slots[(n + 1) % SLOTS], at - n), amount);
            a += amount * (0.34 + wave * 0.16) * (1 - ease);
          }
          ctx.fillStyle = `rgba(${c[0]},${c[1]},${c[2]},${Math.min(1, a * strength.current)})`;
          ctx.beginPath();
          ctx.arc(x, y, r, 0, Math.PI * 2);
          ctx.fill();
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

// How each cloud moves. sway: how far it wanders by itself; pace: how fast, across and up. lean: how far
// the cursor moves it; turn: which way (0 follows, 180 backs off, 90 slides across); rate: how soon.
const CLOUDS = [
  { color: "--accent", size: 620, x: 0.18, y: 0.25, alpha: 0.16, sway: [58, 40], pace: [0.06, 0.043], lean: 125, turn: 8, rate: 1.2 },
  { color: "--bloom", size: 560, x: 0.78, y: 0.3, alpha: 0.2, sway: [44, 56], pace: [0.041, 0.057], lean: 85, turn: 165, rate: 0.5 },
  { color: "--bloom", size: 480, x: 0.45, y: 0.85, alpha: 0.14, sway: [66, 32], pace: [0.05, 0.071], lean: 105, turn: -80, rate: 0.8 },
  // Only when a page has this many classes to show.
  { size: 500, x: 0.92, y: 0.8, alpha: 0.18, sway: [40, 48], pace: [0.067, 0.037], lean: 70, turn: 50, rate: 0.4 },
  { size: 460, x: 0.08, y: 0.78, alpha: 0.18, sway: [50, 44], pace: [0.036, 0.064], lean: 95, turn: 115, rate: 1.6 },
];
const CLOUD = "radial-gradient(circle, black, transparent 68%)";

function Drift({ reduced, scene, opacity }) {
  const refs = useRef([]);

  useEffect(() => {
    let pointer = { x: 0.5, y: 0.5 };
    const at = CLOUDS.map(() => ({ x: 0.5, y: 0.5 })); // where each cloud thinks the cursor is
    let frame;
    const start = performance.now();
    let last = start;
    const onMove = (e) => (pointer = { x: e.clientX / window.innerWidth, y: e.clientY / window.innerHeight });

    const tick = (t) => {
      const time = (t - start) / 1000;
      const dt = Math.max(0, Math.min(0.1, (t - last) / 1000));
      last = t;
      refs.current.forEach((el, i) => {
        if (!el) return;
        const c = CLOUDS[i];
        const p = at[i];
        const k = 1 - Math.exp(-dt * c.rate);
        p.x += (pointer.x - p.x) * k;
        p.y += (pointer.y - p.y) * k;
        const a = (c.turn * Math.PI) / 180;
        const dx = (p.x - c.x) * c.lean;
        const dy = (p.y - c.y) * c.lean * 0.75;
        const swayX = reduced ? 0 : Math.sin(time * c.pace[0] + i * 2) * c.sway[0];
        const swayY = reduced ? 0 : Math.cos(time * c.pace[1] + i) * c.sway[1];
        const x = c.x * window.innerWidth - c.size / 2 + swayX + dx * Math.cos(a) - dy * Math.sin(a);
        const y = c.y * window.innerHeight - c.size / 2 + swayY + dx * Math.sin(a) + dy * Math.cos(a);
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
            opacity: Math.min(1, (tint ? c.alpha + 0.12 : c.color ? c.alpha : 0) * opacity),
            maskImage: CLOUD,
            WebkitMaskImage: CLOUD,
            transition: "background-color 1.8s ease, opacity 0.6s ease",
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
  useGlow(prefs.glow > 0);
  const [colors, setColors] = useState(currentScene);
  useEffect(() => {
    setColors(currentScene());
    return onScene(setColors);
  }, []);
  // Redraw the dot field when colors change.
  const themeKey = `${prefs.theme}:${JSON.stringify(prefs.customPalettes)}`;

  if (prefs.background === "none") return null;
  const dark = isDark((allPalettes(prefs).find((p) => p.id === prefs.theme) || allPalettes(prefs)[0]).colors);
  const opacity = prefs.backdropOpacity / 100;
  const scene = prefs.classBackdrop ? tints(colors, dark) : [];
  return (
    <div aria-hidden="true" className="pointer-events-none fixed inset-0 -z-10 overflow-hidden">
      {prefs.background === "drift" ? <Drift reduced={reduced} scene={scene} opacity={opacity} /> : <DotField themeKey={themeKey} reduced={reduced} dotColors={prefs.dotColors} scene={scene} opacity={opacity} />}
    </div>
  );
}
