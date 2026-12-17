// Lecture topics: emphasis labels, the concept map's layout, and finding the
// lecture moments for a topic. Plain functions so `npm test` can check them.

export const EMPHASIS = {
  1: "Mentioned in passing",
  2: "Covered briefly",
  3: "Taught properly",
  4: "Stressed",
  5: "Stressed hard",
};

export function emphasisLabel(level) {
  return EMPHASIS[Math.max(1, Math.min(5, Math.round(level || 1)))];
}

// The meter's words for a topic's level (0–100, the most stressed topic is 100).
export function levelLabel(level) {
  if (level >= 75) return "Study first";
  if (level >= 45) return "Important";
  if (level >= 20) return "Good to know";
  return "Minor";
}

export function sortTopics(topics, by) {
  const list = [...topics];
  if (by === "az") return list.sort((a, b) => a.name.localeCompare(b.name));
  if (by === "first") return list.sort((a, b) => (a.first < b.first ? -1 : a.first > b.first ? 1 : b.score - a.score));
  return list.sort((a, b) => b.score - a.score || a.name.localeCompare(b.name));
}

export function filterTopics(topics, query) {
  const q = (query || "").trim().toLowerCase();
  if (!q) return topics;
  return topics.filter((t) => t.name.toLowerCase().includes(q) || (t.description || "").toLowerCase().includes(q));
}

// A small seeded random number generator, so a class's map comes out the same each time.
function seeded(seed) {
  let h = 2166136261;
  for (const ch of String(seed)) h = Math.imul(h ^ ch.charCodeAt(0), 16777619);
  return () => {
    h += 0x6d2b79f5;
    let t = h;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// Build the map's nodes and edges. Topics link where a lecture connected them; with
// `withLectures`, each lecture is a small node linked to its topics, like a note in Obsidian.
export function buildGraph(overview, { withLectures = false } = {}) {
  const nodes = overview.topics.map((t) => ({
    id: t.id, kind: "topic", label: t.name, level: t.level, exam: t.exam, degree: 0,
    r: 5 + Math.sqrt(Math.max(t.level, 4)) * 1.35,
  }));
  const ids = new Set(nodes.map((n) => n.id));
  const edges = overview.links
    .filter((l) => ids.has(l.a) && ids.has(l.b))
    .map((l) => ({ source: l.a, target: l.b, kind: "link", how: l.how, weight: l.count }));
  if (withLectures) {
    for (const lec of overview.lectures) {
      const topicIds = lec.topic_ids.filter((id) => ids.has(id));
      if (!topicIds.length) continue;
      nodes.push({ id: `lec:${lec.id}`, kind: "lecture", label: lec.title || "Lecture", date: lec.date, recordingId: lec.id, r: 3.5, degree: 0 });
      for (const tid of topicIds) edges.push({ source: `lec:${lec.id}`, target: tid, kind: "lecture", weight: 1 });
    }
  }
  const byId = Object.fromEntries(nodes.map((n) => [n.id, n]));
  for (const e of edges) {
    byId[e.source].degree += 1;
    byId[e.target].degree += 1;
  }
  return { nodes, edges };
}

// A force-directed layout like Obsidian's graph view: linked nodes pull together,
// every pair pushes apart, and a weak pull keeps loose topics near the middle.
// Positions are centered on (0, 0). Runs a fixed number of steps; no animation needed.
export function layoutGraph(graph, { seed = "map", steps = 320, width = 800, height = 560 } = {}) {
  const rand = seeded(seed);
  const nodes = graph.nodes.map((n, i) => {
    const a = (i / Math.max(1, graph.nodes.length)) * Math.PI * 2;
    const d = 60 + rand() * 160;
    return { ...n, x: n.x ?? Math.cos(a) * d, y: n.y ?? Math.sin(a) * d, vx: 0, vy: 0 };
  });
  const index = Object.fromEntries(nodes.map((n, i) => [n.id, i]));
  const edges = graph.edges.filter((e) => e.source in index && e.target in index);
  const aspect = width / height;
  for (let step = 0; step < steps; step += 1) {
    const cool = 1 - step / steps;
    // Repulsion between every pair (fine for the few hundred nodes a class has).
    for (let i = 0; i < nodes.length; i += 1) {
      for (let j = i + 1; j < nodes.length; j += 1) {
        const a = nodes[i];
        const b = nodes[j];
        let dx = a.x - b.x;
        let dy = a.y - b.y;
        let d2 = dx * dx + dy * dy;
        if (d2 < 0.01) {
          dx = rand() - 0.5;
          dy = rand() - 0.5;
          d2 = dx * dx + dy * dy;
        }
        const strength = (a.kind === "lecture" || b.kind === "lecture" ? 900 : 2600) / d2;
        const d = Math.sqrt(d2);
        const fx = (dx / d) * strength;
        const fy = (dy / d) * strength;
        a.vx += fx; a.vy += fy;
        b.vx -= fx; b.vy -= fy;
      }
    }
    // Springs along edges.
    for (const e of edges) {
      const a = nodes[index[e.source]];
      const b = nodes[index[e.target]];
      const dx = b.x - a.x;
      const dy = b.y - a.y;
      const d = Math.sqrt(dx * dx + dy * dy) || 1;
      const rest = e.kind === "lecture" ? 55 : 85;
      const k = 0.04 * Math.min(3, e.weight || 1);
      const f = (d - rest) * k;
      const fx = (dx / d) * f;
      const fy = (dy / d) * f;
      a.vx += fx; a.vy += fy;
      b.vx -= fx; b.vy -= fy;
    }
    // Gravity toward the middle, stretched to the box's shape.
    for (const n of nodes) {
      n.vx -= n.x * 0.012;
      n.vy -= n.y * 0.012 * aspect;
      const max = 30 * cool + 1;
      n.x += Math.max(-max, Math.min(max, n.vx * 0.5));
      n.y += Math.max(-max, Math.min(max, n.vy * 0.5));
      n.vx *= 0.55;
      n.vy *= 0.55;
    }
  }
  return { nodes, edges, index };
}

// The box that holds every node, with room for labels.
export function graphBounds(nodes, pad = 60) {
  if (!nodes.length) return { x: -100, y: -100, w: 200, h: 200 };
  const xs = nodes.map((n) => n.x);
  const ys = nodes.map((n) => n.y);
  const x = Math.min(...xs) - pad;
  const y = Math.min(...ys) - pad;
  return { x, y, w: Math.max(...xs) + pad - x, h: Math.max(...ys) + pad - y };
}

// Ids of a node and everything one link away, for highlighting on hover.
export function neighborhood(edges, id) {
  const out = new Set([id]);
  for (const e of edges) {
    if (e.source === id) out.add(e.target);
    if (e.target === id) out.add(e.source);
  }
  return out;
}

// The text you've selected inside an element, tidied, or "" if the selection is elsewhere.
export function selectedTextIn(container, selection) {
  if (!container || !selection || selection.isCollapsed || !selection.rangeCount) return "";
  const range = selection.getRangeAt(0);
  if (!container.contains(range.commonAncestorContainer)) return "";
  return selection.toString().replace(/\s+/g, " ").trim();
}
