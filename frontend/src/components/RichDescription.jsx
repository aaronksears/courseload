import { useEffect, useRef, useState } from "react";
import { Bold, Italic, Link2, List, ListOrdered, Heading, Strikethrough, Pencil } from "lucide-react";
import { Markdown } from "../lib/markdown";

// Description with two modes: a clean published view, and an editor with a
// formatting toolbar. Formatting is stored as Markdown in the description field.
export default function RichDescription({ value, onSave, compact = false }) {
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState(value || "");
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState(false);
  const [link, setLink] = useState(null); // { start, end, url } while adding a link
  const ref = useRef(null);
  const linkInput = useRef(null);

  useEffect(() => {
    if (!editing) setDraft(value || "");
  }, [value, editing]);

  useEffect(() => {
    if (editing && ref.current) {
      ref.current.focus();
      const end = ref.current.value.length;
      ref.current.setSelectionRange(end, end);
    }
  }, [editing]);

  // Wrap the selection (or insert a placeholder) and keep the cursor sensible.
  const wrap = (before, after = before, placeholder = "text") => {
    const el = ref.current;
    const { selectionStart: s, selectionEnd: e } = el;
    const selected = draft.slice(s, e) || placeholder;
    const next = draft.slice(0, s) + before + selected + after + draft.slice(e);
    setDraft(next);
    requestAnimationFrame(() => {
      el.focus();
      el.setSelectionRange(s + before.length, s + before.length + selected.length);
    });
  };

  // Add a prefix to the start of every selected line (lists, headings).
  const prefixLines = (makePrefix) => {
    const el = ref.current;
    const { selectionStart: s, selectionEnd: e } = el;
    const lineStart = draft.lastIndexOf("\n", s - 1) + 1;
    const lineEnd = draft.indexOf("\n", e) === -1 ? draft.length : draft.indexOf("\n", e);
    const lines = draft.slice(lineStart, lineEnd).split("\n");
    const replaced = lines.map((l, i) => makePrefix(i) + l.replace(/^(\s*([-*]|\d+[.)]|#{1,3})\s+)/, "")).join("\n");
    setDraft(draft.slice(0, lineStart) + replaced + draft.slice(lineEnd));
    requestAnimationFrame(() => {
      el.focus();
      el.setSelectionRange(lineStart, lineStart + replaced.length);
    });
  };

  // Links: remember the selection, ask for the address in a small inline field,
  // then wrap the selected words (or use the address itself as the text).
  const addLink = () => {
    const el = ref.current;
    setLink({ start: el.selectionStart, end: el.selectionEnd, url: "" });
    requestAnimationFrame(() => linkInput.current?.focus());
  };
  const insertLink = () => {
    const raw = link.url.trim();
    if (!raw) return setLink(null);
    const url = /^(https?:\/\/|mailto:)/i.test(raw) ? raw : `https://${raw}`;
    const text = draft.slice(link.start, link.end) || raw.replace(/^https?:\/\//, "");
    const md = `[${text}](${url})`;
    setDraft(draft.slice(0, link.start) + md + draft.slice(link.end));
    setLink(null);
    requestAnimationFrame(() => {
      ref.current.focus();
      ref.current.setSelectionRange(link.start + md.length, link.start + md.length);
    });
  };

  const onKeyDown = (e) => {
    const mod = e.metaKey || e.ctrlKey;
    if (mod && e.key.toLowerCase() === "b") {
      e.preventDefault();
      wrap("**");
    } else if (mod && e.key.toLowerCase() === "i") {
      e.preventDefault();
      wrap("*");
    } else if (mod && e.key.toLowerCase() === "k") {
      e.preventDefault();
      addLink();
    } else if (mod && e.key === "Enter") {
      e.preventDefault();
      publish();
    }
  };

  const publish = async () => {
    setSaving(true);
    setError(false);
    try {
      if (draft !== (value || "")) await onSave(draft);
      setEditing(false);
    } catch {
      setError(true); // stays open, so nothing typed is lost
    } finally {
      setSaving(false);
    }
  };

  const tools = [
    { icon: Bold, label: "Bold (Ctrl/Cmd+B)", run: () => wrap("**") },
    { icon: Italic, label: "Italic (Ctrl/Cmd+I)", run: () => wrap("*") },
    { icon: Strikethrough, label: "Strikethrough", run: () => wrap("~~") },
    { icon: Link2, label: "Link (Ctrl/Cmd+K)", run: addLink },
    { icon: Heading, label: "Heading", run: () => prefixLines(() => "## ") },
    { icon: List, label: "Bulleted list", run: () => prefixLines(() => "- ") },
    { icon: ListOrdered, label: "Numbered list", run: () => prefixLines((i) => `${i + 1}. `) },
  ];

  if (!editing) {
    if (!value) {
      return (
        <button
          type="button"
          onClick={() => setEditing(true)}
          className="flex w-full items-center justify-center gap-2 rounded-xl border border-dashed border-line py-6 text-sm font-semibold row-link text-ink/55 hover:text-ink"
        >
          <Pencil size={15} /> Add a description
        </button>
      );
    }
    return (
      <div className="group relative">
        <Markdown source={value} className={`selectable ${compact ? "max-h-56 overflow-y-auto pr-1" : ""}`} />
        <button
          type="button"
          onClick={() => setEditing(true)}
          className="-ml-3 mt-2 inline-flex items-center gap-1.5 rounded-full px-3 py-1.5 text-xs font-semibold text-accent transition hover:bg-wash"
        >
          <Pencil size={13} /> Edit
        </button>
      </div>
    );
  }

  return (
    <div className="overflow-hidden rounded-xl border border-line bg-surface focus-within:border-accent/60 focus-within:shadow-focus">
      <div className="flex flex-wrap items-center gap-0.5 border-b border-line bg-wash/60 px-1.5 py-1">
        {tools.map(({ icon: Icon, label, run }) => (
          <button
            key={label}
            type="button"
            title={label}
            aria-label={label}
            onMouseDown={(e) => e.preventDefault()}
            onClick={run}
            className="inline-flex h-8 w-8 items-center justify-center rounded-lg text-ink/65 transition hover:bg-surface hover:text-ink"
          >
            <Icon size={15} />
          </button>
        ))}
      </div>
      {link && (
        <div className="flex items-center gap-2 border-b border-line bg-wash/30 px-2 py-1.5">
          <input
            ref={linkInput}
            type="url"
            value={link.url}
            onChange={(e) => setLink({ ...link, url: e.target.value })}
            onKeyDown={(e) => {
              if (e.key === "Enter") {
                e.preventDefault();
                insertLink();
              } else if (e.key === "Escape") {
                setLink(null);
                ref.current?.focus();
              }
            }}
            placeholder="Paste a link, then press Enter"
            aria-label="Link address"
            className="min-w-0 flex-1 rounded-lg border border-line bg-surface px-2.5 py-1.5 text-sm text-ink outline-none focus:border-accent/60"
          />
          <button type="button" onClick={insertLink} className="rounded-full px-3 py-1.5 text-xs font-semibold text-accent hover:bg-wash">
            Add link
          </button>
        </div>
      )}
      <textarea
        ref={ref}
        value={draft}
        onChange={(e) => setDraft(e.target.value)}
        onKeyDown={onKeyDown}
        rows={compact ? 6 : 10}
        placeholder="Instructions, links, chapters to read, what done looks like..."
        className="block w-full resize-y bg-transparent px-3.5 py-3 text-sm leading-relaxed text-ink outline-none placeholder:text-ink/40"
      />
      {error && <p role="alert" className="mx-3 mb-2 text-sm text-danger">Couldn't save that. Check your connection, then publish again.</p>}
      <div className="flex items-center justify-between gap-2 border-t border-line px-3 py-2">
        {!compact && <span className="hidden text-xs text-ink/55 sm:inline">Ctrl/Cmd+Enter to publish</span>}
        <div className="ml-auto flex gap-2">
          <button
            type="button"
            onClick={() => {
              setDraft(value || "");
              setEditing(false);
            }}
            className="btn-ghost !px-4 !py-2"
          >
            Cancel
          </button>
          <button type="button" onClick={publish} disabled={saving} className="btn-primary !px-4 !py-2">
            {saving ? "Saving..." : "Publish"}
          </button>
        </div>
      </div>
    </div>
  );
}
