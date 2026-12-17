import { useEffect, useMemo, useRef, useState } from "react";
import { useNavigate } from "react-router-dom";
import { Maximize2, Minus, Plus } from "lucide-react";
import { buildGraph, graphBounds, layoutGraph, neighborhood } from "../lib/topics";

// An Obsidian-style graph of a class's topics. Bigger dots were stressed more; lines are
// connections a lecture made. Hover to light up a topic's neighbors, drag to move things,
// scroll or pinch to zoom, click a topic to read about it.
export default function ConceptMap({ overview, color, selected, onSelect, withLectures, seed }) {
  const navigate = useNavigate();
  const graph = useMemo(() => buildGraph(overview, { withLectures }), [overview, withLectures]);
  const laid = useMemo(() => layoutGraph(graph, { seed }), [graph, seed]);
  const [pos, setPos] = useState({});
  const [hover, setHover] = useState(null);
  const [view, setView] = useState(null); // { x, y, w, h } viewBox
  const svg = useRef(null);
  const drag = useRef(null);

  useEffect(() => {
    setPos(Object.fromEntries(laid.nodes.map((n) => [n.id, { x: n.x, y: n.y }])));
    setView(graphBounds(laid.nodes));
  }, [laid]);

  const focus = hover || selected;
  const lit = useMemo(() => (focus ? neighborhood(laid.edges, focus) : null), [focus, laid.edges]);

  // Zoom around a point (in map coordinates), or the middle.
  const zoomBy = (f, cx, cy) => setView((v) => {
    const x0 = cx ?? v.x + v.w / 2;
    const y0 = cy ?? v.y + v.h / 2;
    const w = Math.min(4000, Math.max(160, v.w * f));
    const h = (w / v.w) * v.h;
    return { x: x0 - ((x0 - v.x) / v.w) * w, y: y0 - ((y0 - v.y) / v.h) * h, w, h };
  });
  const toWorldIn = (v, e) => {
    const r = svg.current.getBoundingClientRect();
    return { x: v.x + ((e.clientX - r.left) / r.width) * v.w, y: v.y + ((e.clientY - r.top) / r.height) * v.h };
  };

  // Scrolling zooms the map instead of the page (React's wheel events can't prevent that).
  const ready = !!view;
  useEffect(() => {
    const el = svg.current;
    if (!el) return undefined;
    const onWheel = (e) => {
      e.preventDefault();
      setView((v) => {
        const p = toWorldIn(v, e);
        const w = Math.min(4000, Math.max(160, v.w * Math.exp(e.deltaY * 0.0015)));
        const h = (w / v.w) * v.h;
        return { x: p.x - ((p.x - v.x) / v.w) * w, y: p.y - ((p.y - v.y) / v.h) * h, w, h };
      });
    };
    el.addEventListener("wheel", onWheel, { passive: false });
    return () => el.removeEventListener("wheel", onWheel);
  }, [ready]);

  if (!view || !Object.keys(pos).length) return null;

  const zoom = 800 / view.w;
  // Positions you've dragged, else the layout's (the layout can be newer for one render).
  const at = (id) => pos[id] || laid.nodes[laid.index[id]];
  const toWorld = (e) => toWorldIn(view, e);
  const onDown = (e, id = null) => {
    e.stopPropagation();
    svg.current.setPointerCapture?.(e.pointerId);
    drag.current = { id, start: toWorld(e), view, moved: false, client: { x: e.clientX, y: e.clientY } };
  };
  const onMove = (e) => {
    const d = drag.current;
    if (!d) return;
    if (Math.hypot(e.clientX - d.client.x, e.clientY - d.client.y) > 3) d.moved = true;
    if (d.id) {
      const p = toWorld(e);
      setPos((ps) => ({ ...ps, [d.id]: p }));
    } else {
      const r = svg.current.getBoundingClientRect();
      const dx = ((e.clientX - d.client.x) / r.width) * d.view.w;
      const dy = ((e.clientY - d.client.y) / r.height) * d.view.h;
      setView({ ...d.view, x: d.view.x - dx, y: d.view.y - dy });
    }
  };
  const onUp = () => {
    const d = drag.current;
    drag.current = null;
    if (!d || d.moved) return;
    if (!d.id) return onSelect(null);
    const node = laid.nodes[laid.index[d.id]];
    if (node.kind === "lecture") navigate(`/recordings/${node.recordingId}`);
    else onSelect(d.id);
  };

  const showLabel = (n) =>
    (lit && lit.has(n.id)) || (!lit && (n.kind === "topic" && (n.level >= 30 || zoom > 1.25 || laid.nodes.length < 14)));

  return (
    <div className="relative overflow-hidden rounded-xl border border-line bg-surface" style={{ height: "min(70vh, 620px)" }}>
      <svg
        ref={svg}
        className="h-full w-full touch-none select-none"
        viewBox={`${view.x} ${view.y} ${view.w} ${view.h}`}
        preserveAspectRatio="xMidYMid meet"
        onPointerDown={(e) => onDown(e)}
        onPointerMove={onMove}
        onPointerUp={onUp}
        onPointerLeave={() => { drag.current = null; setHover(null); }}
        role="img"
        aria-label="Concept map of this class's topics"
      >
        <g>
          {laid.edges.map((e, i) => {
            const a = at(e.source);
            const b = at(e.target);
            const on = lit && lit.has(e.source) && lit.has(e.target) && (e.source === focus || e.target === focus);
            return (
              <line
                key={i}
                x1={a.x} y1={a.y} x2={b.x} y2={b.y}
                stroke={on ? color : "rgb(var(--ink))"}
                strokeOpacity={on ? 0.85 : lit ? 0.05 : e.kind === "lecture" ? 0.1 : 0.22}
                strokeWidth={(on ? 1.6 : 1) * (e.kind === "lecture" ? 0.8 : Math.min(2.4, 0.9 + (e.weight - 1) * 0.5)) / Math.max(0.6, zoom)}
                strokeDasharray={e.kind === "lecture" ? `${3 / zoom} ${3 / zoom}` : undefined}
              />
            );
          })}
        </g>
        <g>
          {laid.nodes.map((n) => {
            const p = at(n.id);
            const dim = lit && !lit.has(n.id);
            const isSel = n.id === selected;
            const r = n.r / Math.max(0.75, Math.sqrt(zoom));
            return (
              <g
                key={n.id}
                transform={`translate(${p.x} ${p.y})`}
                style={{ cursor: "pointer", opacity: dim ? 0.18 : 1, transition: "opacity 150ms" }}
                onPointerDown={(e) => onDown(e, n.id)}
                onPointerEnter={() => setHover(n.id)}
                onPointerLeave={() => setHover((h) => (h === n.id ? null : h))}
              >
                {n.kind === "topic" ? (
                  <>
                    {n.exam && <circle r={r + 3.2 / zoom} fill="none" stroke="rgb(var(--danger))" strokeOpacity={0.6} strokeWidth={1.3 / zoom} />}
                    <circle r={r} fill={color} fillOpacity={0.35 + (n.level / 100) * 0.65} stroke={isSel ? "rgb(var(--ink))" : "rgb(var(--surface))"} strokeWidth={(isSel ? 2 : 1) / zoom} />
                  </>
                ) : (
                  <circle r={r} fill="rgb(var(--ink))" fillOpacity={0.35} />
                )}
                {showLabel(n) && (
                  <text
                    y={r + 12 / zoom}
                    textAnchor="middle"
                    fontSize={(n.kind === "topic" ? 11.5 : 9.5) / zoom}
                    fontWeight={n.kind === "topic" && (n.level >= 60 || n.id === focus) ? 650 : 450}
                    fill="rgb(var(--ink))"
                    fillOpacity={n.kind === "topic" ? 0.85 : 0.55}
                    paintOrder="stroke"
                    stroke="rgb(var(--surface))"
                    strokeWidth={3 / zoom}
                    strokeLinejoin="round"
                  >
                    {n.label.length > 34 ? `${n.label.slice(0, 32)}…` : n.label}
                  </text>
                )}
              </g>
            );
          })}
        </g>
      </svg>
      <div className="absolute bottom-3 right-3 flex flex-col overflow-hidden rounded-lg border border-line bg-surface shadow-card">
        <button className="p-2 text-ink/65 hover:bg-wash hover:text-ink" onClick={() => zoomBy(0.75)} aria-label="Zoom in"><Plus size={15} /></button>
        <button className="border-t border-line p-2 text-ink/65 hover:bg-wash hover:text-ink" onClick={() => zoomBy(1.33)} aria-label="Zoom out"><Minus size={15} /></button>
        <button className="border-t border-line p-2 text-ink/65 hover:bg-wash hover:text-ink" onClick={() => setView(graphBounds(Object.entries(pos).map(([, v]) => v)))} aria-label="Fit everything"><Maximize2 size={14} /></button>
      </div>
      <div className="pointer-events-none absolute left-3 top-3 rounded-lg bg-surface/85 px-2.5 py-1.5 text-[11px] leading-relaxed text-ink/55 backdrop-blur">
        Bigger, darker dots were stressed more{laid.nodes.some((n) => n.exam) ? "; red rings came up for a test" : ""}.
        {withLectures ? " Small gray dots are lectures." : ""}
      </div>
    </div>
  );
}
