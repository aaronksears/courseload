import { useEffect, useRef } from "react";
import { useAppearance } from "../lib/theme";

// Decorative backdrop: a few hand-placed boho shapes that drift slightly with the
// cursor (parallax), a soft glow that trails the pointer, and the card "sheen"
// (cards with the .sheen class light up where the cursor is). Everything turns
// off with the "Moving background" switch in Settings or the OS reduced-motion setting.
// Each band cycles through the theme's accent and bloom colors at low opacity.
const BAND_COLORS = ["rgb(var(--accent) / 0.10)", "rgb(var(--bloom) / 0.16)", "rgb(var(--accent) / 0.06)", "rgb(var(--bloom) / 0.10)"];

function Rainbow({ size, bands = 3, rotate = 0 }) {
  const r = size / 2;
  const band = (r * 0.62) / bands; // thickness of each stripe
  const gap = band * 0.22;
  return (
    <svg width={size} height={r} viewBox={`0 0 ${size} ${r}`} fill="none" style={{ transform: `rotate(${rotate}deg)` }}>
      {Array.from({ length: bands }, (_, i) => {
        const radius = r - band / 2 - i * (band + gap);
        return (
          <path
            key={i}
            d={`M${r - radius} ${r}a${radius} ${radius} 0 0 1 ${radius * 2} 0`}
            stroke={BAND_COLORS[i % BAND_COLORS.length]}
            strokeWidth={band}
          />
        );
      })}
    </svg>
  );
}

// Placement of the arches: big ones anchored to edges, a few small ones floating.
// depth = how far (px) each drifts with the cursor; nearer-looking ones move more.
const ARCHES = [
  { pos: { bottom: -6, left: -90 }, size: 520, bands: 3, depth: 26 },
  { pos: { top: 0, right: -110 }, size: 380, bands: 3, rotate: 180, depth: 34 },
  { pos: { bottom: "22%", right: "4%" }, size: 150, bands: 2, depth: 58 },
  { pos: { top: "42%", left: "3%" }, size: 120, bands: 2, depth: 64 },
  { pos: { bottom: -4, left: "48%" }, size: 200, bands: 3, depth: 40 },
];

export default function BohoBackground() {
  const { prefs } = useAppearance();
  const glowRef = useRef(null);
  const layerRefs = useRef([]);

  useEffect(() => {
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (!prefs.effects || reduced) {
      layerRefs.current.forEach((el) => el && (el.style.transform = ""));
      return;
    }

    let target = { x: window.innerWidth / 2, y: window.innerHeight / 3 };
    let pos = { ...target };
    let sheenEl = null;
    let sheenPoint = null;
    let frame;

    const onMove = (e) => {
      target = { x: e.clientX, y: e.clientY };
      sheenEl = e.target instanceof Element ? e.target.closest(".sheen") : null;
      sheenPoint = { x: e.clientX, y: e.clientY };
    };

    const tick = () => {
      pos.x += (target.x - pos.x) * 0.08;
      pos.y += (target.y - pos.y) * 0.08;
      if (glowRef.current) {
        glowRef.current.style.transform = `translate3d(${pos.x - 320}px, ${pos.y - 320}px, 0)`;
      }
      const nx = pos.x / window.innerWidth - 0.5;
      const ny = pos.y / window.innerHeight - 0.5;
      layerRefs.current.forEach((el) => {
        if (!el) return;
        const depth = Number(el.dataset.depth || 10);
        el.style.transform = `translate3d(${-nx * depth}px, ${-ny * depth}px, 0)`;
      });
      if (sheenEl && sheenPoint) {
        const r = sheenEl.getBoundingClientRect();
        sheenEl.style.setProperty("--mx", `${sheenPoint.x - r.left}px`);
        sheenEl.style.setProperty("--my", `${sheenPoint.y - r.top}px`);
      }
      frame = requestAnimationFrame(tick);
    };

    window.addEventListener("pointermove", onMove, { passive: true });
    frame = requestAnimationFrame(tick);
    return () => {
      window.removeEventListener("pointermove", onMove);
      cancelAnimationFrame(frame);
    };
  }, [prefs.effects]);

  const layer = (i, depth, pos) => ({
    ref: (el) => (layerRefs.current[i] = el),
    "data-depth": depth,
    style: { ...pos, willChange: "transform", transition: prefs.effects ? "none" : "transform 0.4s ease" },
  });

  return (
    <div aria-hidden="true" className="pointer-events-none fixed inset-0 -z-10 overflow-hidden">
      {prefs.effects && (
        <div
          ref={glowRef}
          className="absolute left-0 top-0 h-[640px] w-[640px] rounded-full"
          style={{ background: "radial-gradient(circle, rgb(var(--bloom) / 0.22), transparent 65%)", willChange: "transform" }}
        />
      )}

      {ARCHES.map((a, i) => (
        <div key={i} className="absolute" {...layer(i, a.depth, a.pos)}>
          <Rainbow size={a.size} bands={a.bands} rotate={a.rotate} />
        </div>
      ))}
    </div>
  );
}
