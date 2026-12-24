import { Check, Info } from "lucide-react";
import { inlineTree, noteBlocks } from "../lib/noteText";

// Pieces of a line as React elements (never innerHTML), so nothing in a note can run code.
function pieces(nodes, key) {
  return nodes.map((n, i) => {
    const k = `${key}-${i}`;
    if (typeof n === "string") return n;
    const inner = pieces(n.children, k);
    if (n.kind === "bold") return <strong key={k}>{inner}</strong>;
    if (n.kind === "italic") return <em key={k}>{inner}</em>;
    if (n.kind === "strike") return <s key={k}>{inner}</s>;
    if (n.kind === "highlight") return <mark key={k} className={`hl hl-${n.color}`}>{inner}</mark>;
    if (n.kind === "code" || n.kind === "math") return <code key={k}>{inner}</code>;
    if (n.kind === "wiki") return <span key={k} className="font-medium text-accent">{inner}</span>;
    if (n.kind === "embed") return <span key={k} className="rounded bg-wash px-1.5 py-0.5 text-[0.88em] text-ink/60">{inner} (in Obsidian)</span>;
    if (n.href) return <a key={k} href={n.href} target="_blank" rel="noopener noreferrer">{n.kind === "image" && !n.children[0] ? "Image" : inner}</a>;
    return <span key={k}>{inner}</span>;
  });
}

const Text = ({ children }) => children.split("\n").map((l, i) => <span key={i}>{i > 0 && <br />}{pieces(inlineTree(l), i)}</span>);

function Item({ item, onTask }) {
  const task = item.checked !== null;
  return (
    <li className="flex gap-2.5" style={{ marginLeft: `${item.depth * 1.6}em` }}>
      {task ? (
        <button type="button" role="checkbox" aria-checked={item.checked} aria-label={item.text} disabled={!onTask} onClick={() => onTask(item.line)}
          className="-m-2 flex h-[calc(1.7em+1rem)] flex-shrink-0 items-center p-2">
          <span className={`flex h-[1.15em] w-[1.15em] items-center justify-center rounded-[0.3em] border transition ${item.checked ? "border-accent bg-accent text-accent-ink" : "border-ink/35 bg-surface"}`}>
            {item.checked && <Check size={13} strokeWidth={3} />}
          </span>
        </button>
      ) : item.number !== null ? (
        <span className="min-w-[1.3em] flex-shrink-0 text-right tabular-nums text-ink/50">{item.number}.</span>
      ) : (
        <span aria-hidden="true" className={`ml-[0.35em] mr-[0.15em] mt-[0.68em] h-[0.36em] w-[0.36em] flex-shrink-0 rounded-full ${item.depth % 2 ? "border border-ink/50" : "bg-ink/45"}`} />
      )}
      <span className={`min-w-0 flex-1 ${item.checked ? "text-ink/45 line-through decoration-ink/30" : ""}`}><Text>{item.text}</Text></span>
    </li>
  );
}

function Block({ b, onTask }) {
  if (b.type === "heading") {
    const Tag = `h${Math.min(b.level, 3) + 1}`;
    return <Tag><Text>{b.text}</Text></Tag>;
  }
  if (b.type === "rule") return <hr />;
  if (b.type === "code") return <pre>{b.text}</pre>;
  if (b.type === "list") return <ul className="space-y-1.5">{b.items.map((it) => <Item key={it.line} item={it} onTask={onTask} />)}</ul>;
  if (b.type === "quote") {
    return (
      <blockquote className="note-quote">
        {b.title && <p className="flex items-center gap-1.5 font-semibold text-accent"><Info size={15} className="flex-shrink-0" /> <span><Text>{b.title}</Text></span></p>}
        <div className="space-y-2">{b.blocks.map((x, i) => <Block key={i} b={x} onTask={onTask} />)}</div>
      </blockquote>
    );
  }
  if (b.type === "table") {
    return (
      <div className="overflow-x-auto">
        <table>
          <thead><tr>{b.head.map((c, i) => <th key={i}><Text>{c}</Text></th>)}</tr></thead>
          <tbody>{b.rows.map((r, i) => <tr key={i}>{r.map((c, j) => <td key={j}><Text>{c}</Text></td>)}</tr>)}</tbody>
        </table>
      </div>
    );
  }
  return <p><Text>{b.text}</Text></p>;
}

// A note laid out for reading. `onTask(line)` ticks a checklist item.
export default function NoteView({ text, onTask }) {
  return <div className="note-view selectable">{noteBlocks(text).map((b, i) => <Block key={i} b={b} onTask={onTask} />)}</div>;
}
