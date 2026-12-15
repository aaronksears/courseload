import { useEffect, useRef } from "react";
import { useAppearance, hexTriple } from "../lib/theme";

// Calm, interactive backdrop. Two styles (picked in Settings > Appearance):
//   field: a grid of small dots that swell, tint and part around the cursor,
//          with a slow breathing wave when idle.
//   drift: three large, very soft color clouds that wander slowly and lean
//          toward the cursor.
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

function DotField({ themeKey, reduced, dotColors }) {
  const canvasRef = useRef(null);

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
          const r = 1.1 + wave * 0.35 + ease * 2.4;
          const c = ease > 0 ? mixRgb(ink, (i + j) % 3 === 0 ? bloom : accent, ease) : ink;
          const a = (dark ? 0.16 : 0.13) + wave * 0.04 + ease * 0.45;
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

    resize();
    window.addEventListener("resize", resize);
    window.addEventListener("pointermove", onMove, { passive: true });
    document.addEventListener("pointerleave", onLeave);
    frame = requestAnimationFrame(draw);
    return () => {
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
];

function Drift({ reduced }) {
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
      {CLOUDS.map((c, i) => (
        <div
          key={i}
          ref={(el) => (refs.current[i] = el)}
          className="absolute left-0 top-0 rounded-full"
          style={{
            width: c.size,
            height: c.size,
            background: `radial-gradient(circle, rgb(var(${c.color}) / ${c.alpha}), transparent 68%)`,
            filter: "blur(20px)",
            willChange: "transform",
          }}
        />
      ))}
    </>
  );
}

export default function BohoBackground() {
  const { prefs } = useAppearance();
  const reduced = typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  useSheen(prefs.effects);
  // Redraw the dot field when colors change.
  const themeKey = `${prefs.theme}:${JSON.stringify(prefs.customPalettes)}`;

  if (prefs.background === "none") return null;
  return (
    <div aria-hidden="true" className="pointer-events-none fixed inset-0 -z-10 overflow-hidden">
      {prefs.background === "drift" ? <Drift reduced={reduced} /> : <DotField themeKey={themeKey} reduced={reduced} dotColors={prefs.dotColors} />}
    </div>
  );
}
