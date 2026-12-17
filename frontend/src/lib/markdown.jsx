// A small, safe Markdown renderer for assignment descriptions. It builds React
// elements directly (never innerHTML), so nothing in a description can run code.
// Supports: # / ## headings, **bold**, *italic*, ~~strike~~, `code`, [text](url),
// bare https:// links, - or * bullet lists, 1. numbered lists, and paragraphs.
// With `onTime`, lecture times like [12:34] become buttons that call onTime(seconds).

const SAFE_URL = /^(https?:\/\/|mailto:)/i;

function linkProps(href) {
  return { href, target: "_blank", rel: "noopener noreferrer", className: "font-semibold text-accent underline decoration-accent/40 underline-offset-2 hover:decoration-accent" };
}

// Inline formatting. Order matters: code first (its contents aren't formatted).
const toSeconds = (t) => t.split(":").map(Number).reduce((a, b) => a * 60 + b, 0);

const INLINE = [
  {
    // A study guide's lecture citation: [L3 12:34] or [L3]. With `lectures` ({ L3: { title } })
    // it shows the lecture's name, and with `onLecture` it opens the lecture at that moment.
    re: /\[L(\d+)(?:\s+(\d{1,2}:\d{2}(?::\d{2})?))?\](?!\()/,
    render: (m, k, opts) => {
      const id = `L${m[1]}`;
      const lec = opts.lectures?.[id];
      const label = `${lec?.title || id}${m[2] ? ` · ${m[2]}` : ""}`;
      return opts.onLecture && lec ? (
        <button key={k} type="button" onClick={() => opts.onLecture(id, m[2] ? toSeconds(m[2]) : 0)} className="whitespace-nowrap rounded bg-accent/10 px-1 font-semibold tabular-nums text-accent hover:bg-accent/20" title={`Open ${lec.title}${m[2] ? ` at ${m[2]}` : ""}`}>
          {label}
        </button>
      ) : (
        <span key={k} className="whitespace-nowrap rounded bg-ink/5 px-1 text-ink/65">{label}</span>
      );
    },
  },
  {
    re: /\[(\d{1,2}:\d{2}(?::\d{2})?)\](?!\()/,
    render: (m, k, opts) =>
      opts.onTime ? (
        <button key={k} type="button" onClick={() => opts.onTime(toSeconds(m[1]))} className="rounded bg-accent/10 px-1 font-semibold tabular-nums text-accent hover:bg-accent/20" title="Play from here">
          {m[1]}
        </button>
      ) : (
        <span key={k}>{m[0]}</span>
      ),
  },
  { re: /`([^`]+)`/, render: (m, k) => <code key={k} className="rounded bg-wash px-1.5 py-0.5 font-mono text-[0.85em]">{m[1]}</code> },
  {
    re: /\[([^\]]+)\]\(([^)\s]+)\)/,
    render: (m, k, opts) =>
      SAFE_URL.test(m[2]) ? <a key={k} {...linkProps(m[2])}>{inline(m[1], k, opts)}</a> : <span key={k}>{m[1]}</span>,
  },
  { re: /\*\*([^*]+)\*\*/, render: (m, k, opts) => <strong key={k} className="font-semibold text-ink">{inline(m[1], k, opts)}</strong> },
  { re: /~~([^~]+)~~/, render: (m, k, opts) => <s key={k}>{inline(m[1], k, opts)}</s> },
  { re: /(?<![*\w])\*([^*\n]+)\*(?!\*)/, render: (m, k, opts) => <em key={k}>{inline(m[1], k, opts)}</em> },
  { re: /(?<![\w(])_([^_\n]+)_(?!\w)/, render: (m, k, opts) => <em key={k}>{inline(m[1], k, opts)}</em> },
  { re: /(https?:\/\/[^\s<)]+[^\s<).,;:!?])/, render: (m, k) => <a key={k} {...linkProps(m[1])}>{m[1]}</a> },
];

function inline(text, keyBase = "i", opts = {}) {
  const out = [];
  let rest = text;
  let n = 0;
  while (rest) {
    let best = null;
    for (const rule of INLINE) {
      const m = rule.re.exec(rest);
      if (m && (best === null || m.index < best.m.index)) best = { m, rule };
    }
    if (!best) {
      out.push(rest);
      break;
    }
    if (best.m.index > 0) out.push(rest.slice(0, best.m.index));
    out.push(best.rule.render(best.m, `${keyBase}-${n++}`, opts));
    rest = rest.slice(best.m.index + best.m[0].length);
  }
  return out;
}

export function renderMarkdown(source, opts = {}) {
  const lines = (source || "").replace(/\r\n/g, "\n").split("\n");
  const blocks = [];
  let para = [];
  let list = null; // { ordered, items: [] }

  const flushPara = () => {
    if (para.length) {
      const k = `p${blocks.length}`;
      blocks.push(
        <p key={k} className="leading-relaxed">
          {para.flatMap((l, i) => (i ? [<br key={`${k}-br${i}`} />, ...inline(l, `${k}-${i}`, opts)] : inline(l, `${k}-${i}`, opts)))}
        </p>
      );
      para = [];
    }
  };
  const flushList = () => {
    if (list) {
      const k = `l${blocks.length}`;
      const Tag = list.ordered ? "ol" : "ul";
      blocks.push(
        <Tag key={k} className={`space-y-1 pl-5 ${list.ordered ? "list-decimal" : "list-disc"} marker:text-ink/45`}>
          {list.items.map((it, i) => (
            <li key={i} className="leading-relaxed">{inline(it, `${k}-${i}`, opts)}</li>
          ))}
        </Tag>
      );
      list = null;
    }
  };

  for (const line of lines) {
    const bullet = /^\s*[-*]\s+(.*)$/.exec(line);
    const numbered = /^\s*\d+[.)]\s+(.*)$/.exec(line);
    const heading = /^(#{1,3})\s+(.*)$/.exec(line);
    if (bullet || numbered) {
      flushPara();
      const ordered = Boolean(numbered);
      if (list && list.ordered !== ordered) flushList();
      if (!list) list = { ordered, items: [] };
      list.items.push((bullet || numbered)[1]);
    } else if (heading) {
      flushPara();
      flushList();
      const k = `h${blocks.length}`;
      blocks.push(
        <p key={k} className={`font-display text-ink ${heading[1].length === 1 ? "text-xl" : heading[1].length === 2 ? "text-lg" : "text-base"}`}>
          {inline(heading[2], k, opts)}
        </p>
      );
    } else if (!line.trim()) {
      flushPara();
      flushList();
    } else {
      flushList();
      para.push(line);
    }
  }
  flushPara();
  flushList();
  return blocks;
}

export function Markdown({ source, className = "", onTime, lectures, onLecture }) {
  return <div className={`space-y-3 text-sm text-ink/85 ${className}`}>{renderMarkdown(source, { onTime, lectures, onLecture })}</div>;
}
