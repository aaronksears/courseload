import { useEffect, useRef } from "react";
import { useAppearance } from "../lib/theme";

// Decorative backdrop: a few hand-placed boho shapes that drift slightly with the
// cursor (parallax), a soft glow that trails the pointer, and the card "sheen"
// (cards with the .sheen class light up where the cursor is). Everything turns
// off with the "Moving background" switch in Settings or the OS reduced-motion setting.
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

  const layer = (i, depth) => ({
    ref: (el) => (layerRefs.current[i] = el),
    "data-depth": depth,
    style: { willChange: "transform", transition: prefs.effects ? "none" : "transform 0.4s ease" },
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

      {/* Rainbow arch, bottom left */}
      <div className="absolute -bottom-24 -left-24" {...layer(0, 28)}>
        <svg width="460" height="260" viewBox="0 0 460 260" fill="none">
          <path d="M30 260a200 200 0 0 1 400 0" stroke="rgb(var(--accent) / 0.10)" strokeWidth="38" />
          <path d="M84 260a146 146 0 0 1 292 0" stroke="rgb(var(--bloom) / 0.16)" strokeWidth="34" />
          <path d="M134 260a96 96 0 0 1 192 0" stroke="rgb(var(--accent) / 0.07)" strokeWidth="30" />
        </svg>
      </div>

      {/* Sun with dashed rays, top right */}
      <div className="absolute right-[6%] top-24" {...layer(1, 46)}>
        <svg width="220" height="220" viewBox="0 0 220 220" fill="none">
          <circle cx="110" cy="110" r="44" fill="rgb(var(--bloom) / 0.16)" />
          <circle cx="110" cy="110" r="74" stroke="rgb(var(--accent) / 0.10)" strokeWidth="2" strokeDasharray="2 12" strokeLinecap="round" />
          <circle cx="110" cy="110" r="100" stroke="rgb(var(--bloom) / 0.14)" strokeWidth="2" strokeDasharray="18 14" strokeLinecap="round" />
        </svg>
      </div>

      {/* Leaf sprig, right side */}
      <div className="absolute -right-10 bottom-[12%]" {...layer(2, 18)}>
        <svg width="200" height="320" viewBox="0 0 200 320" fill="none">
          <path d="M150 310C130 220 110 140 60 20" stroke="rgb(var(--accent) / 0.14)" strokeWidth="3" strokeLinecap="round" />
          {[60, 110, 160, 210, 255].map((y, i) => (
            <g key={y}>
              <path
                d={`M${150 - (310 - y) * 0.3} ${y}c-34 -8 -52 -30 -54 -52c26 2 48 20 54 52z`}
                fill={`rgb(var(--${i % 2 ? "bloom" : "accent"}) / 0.12)`}
              />
              <path
                d={`M${152 - (310 - y) * 0.3} ${y + 6}c30 -14 52 -10 66 6c-24 12 -48 10 -66 -6z`}
                fill={`rgb(var(--${i % 2 ? "accent" : "bloom"}) / 0.10)`}
              />
            </g>
          ))}
        </svg>
      </div>

      {/* Scattered dots, top left */}
      <div className="absolute bottom-[18%] left-[46%]" {...layer(3, 60)}>
        <svg width="140" height="90" viewBox="0 0 140 90" fill="rgb(var(--accent) / 0.16)">
          {[[10, 10], [40, 24], [74, 8], [104, 30], [20, 52], [60, 64], [96, 76], [128, 58]].map(([x, y]) => (
            <circle key={`${x}-${y}`} cx={x} cy={y} r="3" />
          ))}
        </svg>
      </div>
    </div>
  );
}
