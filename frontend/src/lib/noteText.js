// What a note's Markdown means: which words are bold, italic or highlighted, and what each line is.
// The reading view, the editor and the formatting buttons all use this, so they always agree.
// No JSX and no app imports here, so `npm test` can check it. The iPhone's copy is NoteText.swift.

/* Yellow is Obsidian's own ==highlight==. Obsidian has no other colors, so those are saved as
 * <mark style="background: ...">, which it shows in color too. */
export const HIGHLIGHTS = [
  { id: "yellow", label: "Yellow", hex: "#FFF3A3A6" },
  { id: "green", label: "Green", hex: "#BBFABBA6" },
  { id: "blue", label: "Blue", hex: "#ADCCFFA6" },
  { id: "pink", label: "Pink", hex: "#FFB8EBA6" },
  { id: "orange", label: "Orange", hex: "#FFB86CA6" },
  { id: "purple", label: "Purple", hex: "#D2B3FFA6" },
];

const rgb = (hex) => [0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16));

// The closest of our colors to a <mark> tag's own, whoever wrote it. Never the tag's raw style.
export function highlightColor(attrs) {
  const s = (attrs || "").toLowerCase();
  const named = HIGHLIGHTS.find((h) => s.includes(h.id));
  if (named) return named.id;
  if (s.includes("cyan")) return "blue";
  if (s.includes("red")) return "pink";
  const m = /#([0-9a-f]{6}|[0-9a-f]{3})/.exec(s);
  if (!m) return "yellow";
  const c = rgb(m[1].length === 3 ? [...m[1]].map((x) => x + x).join("") : m[1]);
  const far = (h) => rgb(h.hex.slice(1)).reduce((n, v, i) => n + (v - c[i]) ** 2, 0);
  return HIGHLIGHTS.reduce((a, b) => (far(b) < far(a) ? b : a)).id;
}

const marks = (kind, color) => {
  if (kind === "bold") return ["**", "**"];
  if (kind === "italic") return ["*", "*"];
  if (color === "yellow") return ["==", "=="];
  return [`<mark style="background: ${HIGHLIGHTS.find((h) => h.id === color).hex};">`, "</mark>"];
};

const SAFE_URL = /^(https?:\/\/|mailto:)/i;
const WHOLE = new Set(["code", "math", "wiki", "embed", "image", "url", "esc", "comment"]); // nothing inside is formatted

const RULES = {
  "\\": [["esc", /\\([!-/:-@[-`{-~])/y, 1, 0]],
  "`": [["code", /(`+)([^`\n]+)\1(?!`)/y]],
  $: [["math", /\$(?=\S)([^$\n]*[^\s$])\$(?!\d)/y, 1, 1]],
  "%": [["comment", /%%[^\n]*?%%/y, 0, 0]],
  "<": [["highlight", /<mark((?:\s[^>\n]*)?)>([^\n]*?)<\/mark>/iy]],
  "=": [["highlight", /==(?=[^\s=])([^\n]*?[^\s=])==/y, 2, 2]],
  "~": [["strike", /~~(?=[^\s~])([^\n]*?[^\s~])~~/y, 2, 2]],
  h: [["url", /https?:\/\/[^\s<>)\]]*[^\s<>)\].,;:!?'"*=~_]/y, 0, 0]],
};

// The end of *italic* that starts at i, stepping over any **bold** inside it. -1 = it isn't italic.
function italicEnd(s, i) {
  if (!s[i + 1] || /[\s*]/.test(s[i + 1])) return -1;
  for (let j = i + 1; j < s.length; j++) {
    if (s[j] === "\n") return -1;
    if (s[j] === "\\") j++;
    else if (s.startsWith("**", j)) {
      const k = s.indexOf("**", j + 2);
      j = (k < 0 ? j : k) + 1;
    } else if (s[j] === "*" && !/\s/.test(s[j - 1])) return j;
  }
  return -1;
}

function spanAt(s, i) {
  const ch = s[i];
  const at = (re) => { re.lastIndex = i; return re.exec(s); };
  const span = (kind, m, open, close, more) => ({ kind, from: i, to: i + m[0].length, a: i + open, b: i + m[0].length - close, ...more });
  if (ch === "*") {
    const m = at(/\*\*(?=[^\s*]|\*[^\s*])([^\n]*?\S)\*\*(?!\*)/y);
    if (m) return span("bold", m, 2, 2);
    if (s[i + 1] === "*") return null;
    const end = italicEnd(s, i);
    return end < 0 ? null : { kind: "italic", from: i, to: end + 1, a: i + 1, b: end };
  }
  if (ch === "_") {
    if (/\w/.test(s[i - 1] || "")) return null;
    const m = at(/__(?=[^\s_])([^\n]*?\S)__(?!\w)/y);
    if (m) return span("bold", m, 2, 2);
    const n = at(/_(?=[^\s_])([^_\n]*[^\s_])_(?!\w)/y);
    return n ? span("italic", n, 1, 1) : null;
  }
  if (ch === "[" || ch === "!") {
    const w = at(/(!?)\[\[([^\]|\n]+)(\|[^\]\n]*)?\]\]/y);
    if (w) {
      const label = !w[1] && w[3]?.length > 1;
      return span(w[1] ? "embed" : "wiki", w, w[1].length + 2 + (label ? w[2].length + 1 : 0), 2 + (label ? 0 : (w[3] || "").length));
    }
    const m = at(/(!?)\[([^\]\n]*)\]\(([^)\s]+)\)/y);
    if (!m || (!m[1] && !m[2])) return null;
    return span(m[1] ? "image" : "link", m, m[1].length + 1, m[3].length + 3, { href: SAFE_URL.test(m[3]) ? m[3] : null });
  }
  if (ch === "h" && /\w/.test(s[i - 1] || "")) return null;
  for (const [kind, re, open, close] of RULES[ch] || []) {
    const m = at(re);
    if (!m) continue;
    if (kind === "code") return span(kind, m, m[1].length, m[1].length);
    if (kind === "url") return span(kind, m, 0, 0, { href: m[0] });
    if (kind === "highlight") return ch === "=" ? span(kind, m, 2, 2, { color: "yellow" }) : span(kind, m, m[1].length + 6, 7, { color: highlightColor(m[1]), tag: true });
    return span(kind, m, open, close);
  }
  return null;
}

/* The formatting in one line, outermost first: [{ kind, from, to, a, b, color, href }]. `from` to `to`
 * is all of it with its marks; `a` to `b` is only the words. */
export function inlineSpans(s, from = 0, out = []) {
  for (let i = from; i < s.length; i++) {
    const x = spanAt(s, i);
    if (!x) continue;
    out.push(x);
    if (!WHOLE.has(x.kind)) inlineSpans(s.slice(0, x.b), x.a, out);
    i = x.to - 1;
  }
  return out;
}

// The same as nested pieces for showing: strings, and { kind, color, href, children }.
export function inlineTree(s) {
  const spans = inlineSpans(s);
  let n = 0;
  const walk = (from, to) => {
    const out = [];
    let at = from;
    while (n < spans.length && spans[n].from < to) {
      const x = spans[n++];
      if (x.from > at) out.push(s.slice(at, x.from));
      const children = WHOLE.has(x.kind) ? [s.slice(x.a, x.b)] : walk(x.a, x.b);
      if (x.kind === "esc") out.push(children[0]);
      else if (x.kind !== "comment") out.push({ kind: x.kind, color: x.color, href: x.href, children });
      at = x.to;
    }
    if (at < to) out.push(s.slice(at, to));
    return out;
  };
  return walk(0, s.length);
}

// ---------- the formatting buttons ----------

const PREFIX = /^\s*(?:>\s?)*(?:#{1,6} |[-*+] \[[ xX]\] |[-*+] |\d+[.)] )?/;
const LETTER = /[\p{L}\p{N}'’]/u;

const inside = (x, s, e) => x.a <= s && e <= x.b;
const same = (x, kind) => x.kind === kind;

// The parts of a selection to format: one per line, without list marks or the spaces at each end.
function pieces(text, start, end) {
  const out = [];
  let from = text.lastIndexOf("\n", start - 1) + 1;
  while (from <= end) {
    const nl = text.indexOf("\n", from);
    const to = nl === -1 ? text.length : nl;
    const line = text.slice(from, to);
    let s = Math.max(start - from, PREFIX.exec(line)[0].length);
    let e = Math.min(end - from, line.length);
    while (s < e && /\s/.test(line[s])) s++;
    while (e > s && /\s/.test(line[e - 1])) e--;
    const spans = inlineSpans(line);
    // Selecting **word** with its marks is selecting the word.
    for (const x of spans) if (s < e && !WHOLE.has(x.kind) && x.from <= s && e <= x.to) { s = Math.max(s, x.a); e = Math.min(e, x.b); }
    out.push({ from, line, s, e, spans });
    from = to + 1;
  }
  return out;
}

// Which formatting the cursor or selection is in, to show the buttons pressed: { bold, italic, highlight }.
export function activeFormats(text, start, end) {
  const all = pieces(text, start, end);
  const list = start === end ? all.slice(0, 1).map((p) => ({ ...p, s: start - p.from, e: start - p.from })) : all.filter((p) => p.s < p.e);
  const on = (kind) => list.length > 0 && list.every((p) => p.spans.some((x) => same(x, kind) && inside(x, p.s, p.e)));
  const color = list[0]?.spans.findLast((x) => same(x, "highlight") && inside(x, list[0].s, list[0].e))?.color;
  return { bold: on("bold"), italic: on("italic"), highlight: on("highlight") ? color : null };
}

/* Bold, italic or a highlight color on or off for a selection, or for the word the cursor is in.
 * Pressing a highlight's own color takes it off; another color replaces it. */
export function toggleInline(text, start, end, kind, color) {
  const edits = []; // [from, to, insert]
  const [open, close] = marks(kind, color);
  const caret = start === end;
  let list = pieces(text, start, end);
  if (caret) {
    const p = list[0];
    const at = start - p.from;
    const first = PREFIX.exec(p.line)[0].length;
    p.s = at;
    p.e = at;
    // Pressed twice with nothing typed between: take the empty marks away.
    const before = text.slice(0, start);
    const stars = /\**$/.exec(before)[0].length;
    if (before.endsWith(open) && text.startsWith(close, start) && (color || (kind === "bold" ? stars !== 1 : stars % 2 === 1))) {
      return { text: before.slice(0, -open.length) + text.slice(start + close.length), start: start - open.length, end: start - open.length };
    }
    // At the end of bold words, Bold means "stop here": step past the marks. Again steps back in.
    for (const x of p.spans) {
      if (!same(x, kind) || x.a === x.b || (kind === "highlight" && x.color !== color)) continue;
      const to = at === x.b ? x.to : at === x.to && !LETTER.test(p.line[at] || "") ? x.b : null;
      if (to !== null) return { text, start: p.from + to, end: p.from + to };
    }
    if (!p.spans.some((x) => same(x, kind) && inside(x, at, at))) {
      while (p.s > first && LETTER.test(p.line[p.s - 1])) p.s--;
      while (p.e < p.line.length && LETTER.test(p.line[p.e])) p.e++;
      if (p.s === p.e) {
        if (kind === "highlight") return { text, start, end };
        return { text: text.slice(0, start) + open + close + text.slice(start), start: start + open.length, end: start + open.length };
      }
    }
  } else {
    list = list.filter((p) => p.s < p.e);
  }
  if (!list.length) return { text, start, end };

  const holder = (p) => p.spans.find((x) => same(x, kind) && inside(x, p.s, p.e));
  const off = list.every((p) => { const x = holder(p); return x && (kind !== "highlight" || x.color === color); });
  for (const p of list) {
    const edit = (a, b, s) => edits.push([p.from + a, p.from + b, s]);
    const h = holder(p);
    if (h) {
      if (off || (kind === "highlight" && h.color !== color)) {
        edit(h.from, h.a, off ? "" : open);
        edit(h.b, h.to, off ? "" : close);
      }
      continue;
    }
    // Half of something else can't be formatted: take all of it.
    for (let moved = true; moved;) {
      moved = false;
      for (const x of p.spans) {
        const apart = x.to <= p.s || p.e <= x.from;
        if (apart || (p.s <= x.from && x.to <= p.e) || (inside(x, p.s, p.e) && !WHOLE.has(x.kind))) continue;
        p.s = Math.min(p.s, x.from);
        p.e = Math.max(p.e, x.to);
        moved = true;
      }
    }
    edit(p.s, p.s, open);
    for (const x of p.spans) {
      if (!same(x, kind) || x.from < p.s || x.to > p.e) continue;
      edit(x.from, x.a, "");
      edit(x.b, x.to, "");
    }
    edit(p.e, p.e, close);
  }
  // In order; where two meet, the opening mark goes first and the closing one last.
  const order = edits.map((e, i) => [e, i]).sort(([x, i], [y, j]) => x[0] - y[0] || i - j).map(([e]) => e);
  let out = "";
  let at = 0;
  for (const [a, b, s] of order) { out += text.slice(at, a) + s; at = Math.max(at, b); }
  out += text.slice(at);
  // `after`: a mark added right here ends up before the cursor.
  const move = (pos, after) => {
    let shift = 0;
    for (const [a, b, s] of order) {
      if (a > pos || (a === pos && a === b && !after)) continue;
      if (a === pos && a !== b && !after) continue;
      shift += s.length - (Math.min(b, pos) - a);
    }
    return pos + shift;
  };
  if (caret) {
    const at = move(start, start === list[0].from + list[0].s);
    return { text: out, start: at, end: at };
  }
  const last = list[list.length - 1];
  return { text: out, start: move(list[0].from + list[0].s, true), end: move(last.from + last.e, false) };
}

/* A colored highlight's tags are hidden while you type, so deleting has to step over them, and has to
 * take them along with the last letter. The range to delete, or null when plain deleting is right. */
export function deleteNearTags(text, at, back) {
  const from = text.lastIndexOf("\n", at - 1) + 1;
  const nl = text.indexOf("\n", at);
  const line = text.slice(from, nl === -1 ? text.length : nl);
  const tags = inlineSpans(line).filter((x) => x.tag);
  let p = at - from;
  for (let moved = true; moved;) {
    moved = false;
    for (const x of tags) {
      const to = back ? (p > x.from && p <= x.a ? x.from : p > x.b && p <= x.to ? x.b : p)
        : (p >= x.b && p < x.to ? x.to : p >= x.from && p < x.a ? x.a : p);
      if (to !== p) { p = to; moved = true; }
      if (x.a === x.b && p === (back ? x.b : x.a)) return { from: from + x.from, to: from + x.to };
    }
  }
  const size = back ? (/[\uDC00-\uDFFF]/.test(line[p - 1] || "") ? 2 : 1) : (/[\uD800-\uDBFF]/.test(line[p] || "") ? 2 : 1);
  let a = back ? p - size : p;
  let b = back ? p : p + size;
  let emptied = false;
  for (const x of [...tags].reverse()) if (x.a === a && x.b === b) { a = x.from; b = x.to; emptied = true; }
  if (p === at - from && !emptied) return null;
  return { from: Math.max(0, from + a), to: Math.min(text.length, from + b) };
}

// The one stretch that differs between two texts: { from, to, insert }.
export function difference(a, b) {
  let from = 0;
  while (from < a.length && from < b.length && a[from] === b[from]) from++;
  let end = 0;
  while (end < a.length - from && end < b.length - from && a[a.length - 1 - end] === b[b.length - 1 - end]) end++;
  return { from, to: a.length - end, insert: b.slice(from, b.length - end) };
}

// ---------- lines ----------

const ITEM = /^(\s*)(?:[-*+]|(\d+)[.)])\s+(?:\[([ xX])\]\s+)?(.*)$/;
const RULE = /^\s*([-*_])(?:\s*\1){2,}\s*$/;
const FENCE = /^\s*(`{3,}(?!.*`)|~{3,})/;
const DIVIDER = /^\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*$/;
const width = (s) => [...s].reduce((n, c) => n + (c === "\t" ? 4 : 1), 0);
const cells = (l) => l.trim().replace(/^\||\|$/g, "").split(/(?<!\\)\|/).map((c) => c.trim().replace(/\\\|/g, "|"));

/* A note as blocks to show: heading, para, list, quote, code, table and rule. List items know their
 * `line` in the note, so a checkbox can be ticked while reading. */
export function noteBlocks(md) {
  const blank = (s) => s.replace(/[^\n]/g, "");
  const text = (md || "").replace(/\r\n/g, "\n")
    .replace(/^\uFEFF?---[ \t]*\n[\s\S]*?\n---[ \t]*(?=\n|$)/, blank)
    .replace(/%%[\s\S]*?%%/g, (s) => (s.includes("\n") ? blank(s) : s));
  return blocksOf(text.split("\n").map((t, line) => ({ t, line })));
}

function blocksOf(rows) {
  const out = [];
  let para = null;
  let list = null;
  const close = () => { para = null; list = null; };
  for (let i = 0; i < rows.length; i++) {
    const { t, line } = rows[i];
    const fence = FENCE.exec(t);
    const heading = /^\s{0,3}(#{1,6})\s+(.*?)\s*#*$/.exec(t);
    const item = ITEM.exec(t);
    if (fence) {
      close();
      const body = [];
      while (++i < rows.length && !rows[i].t.trim().startsWith(fence[1])) body.push(rows[i].t);
      out.push({ type: "code", text: body.join("\n") });
    } else if (!t.trim()) {
      para = null;
      if (list) list.gap = true;
    } else if (heading) {
      close();
      out.push({ type: "heading", level: heading[1].length, text: heading[2] });
    } else if (RULE.test(t)) {
      close();
      out.push({ type: "rule" });
    } else if (/^\s*>/.test(t)) {
      close();
      const inner = [];
      for (; i < rows.length && /^\s*>/.test(rows[i].t); i++) inner.push({ t: rows[i].t.replace(/^\s*> ?/, ""), line: rows[i].line });
      i--;
      const call = /^\[!([\w-]+)\][-+]?\s*(.*)$/.exec(inner[0].t);
      const kind = call ? call[1].toLowerCase() : null;
      out.push({ type: "quote", kind, title: call ? call[2] || kind[0].toUpperCase() + kind.slice(1) : null, blocks: blocksOf(call ? inner.slice(1) : inner) });
    } else if (item) {
      para = null;
      const w = width(item[1]);
      if (!list) {
        list = { indents: [] };
        list.block = { type: "list", items: [] };
        out.push(list.block);
      }
      while (list.indents.length && w < list.indents[list.indents.length - 1]) list.indents.pop();
      if (!list.indents.length || w > list.indents[list.indents.length - 1]) list.indents.push(w);
      list.gap = false;
      list.block.items.push({ depth: list.indents.length - 1, number: item[2] ? Number(item[2]) : null, checked: item[3] === undefined ? null : item[3] !== " ", text: item[4], line });
    } else if (t.includes("|") && rows[i + 1]?.t.includes("|") && DIVIDER.test(rows[i + 1].t)) {
      close();
      const head = cells(t);
      const body = [];
      for (i += 2; i < rows.length && rows[i].t.includes("|"); i++) body.push(cells(rows[i].t));
      i--;
      out.push({ type: "table", head, rows: body.map((r) => head.map((_, n) => r[n] || "")) });
    } else if (list && (!list.gap || /^\s{2,}|^\t/.test(t))) {
      list.block.items[list.block.items.length - 1].text += `\n${t.trim()}`;
    } else {
      list = null;
      if (!para) out.push(para = { type: "para", text: t.trim() });
      else para.text += `\n${t.trim()}`;
    }
  }
  return out;
}

// Ticks or unticks the checklist item on a line of the note.
export function toggleTask(text, line) {
  const lines = text.split("\n");
  if (lines[line] === undefined) return text;
  lines[line] = lines[line].replace(/^([\s>]*(?:[-*+]|\d+[.)])\s+\[)([ xX])\]/, (_, a, x) => `${a}${x === " " ? "x" : " "}]`);
  return lines.join("\n");
}
