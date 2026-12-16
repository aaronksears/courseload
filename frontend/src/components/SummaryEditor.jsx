import { useEffect, useRef, useState } from "react";
import { Bold, Heading, Italic, List, ListOrdered, Loader2, Check } from "lucide-react";
import { htmlToMarkdown, markdownToHtml } from "../lib/richtext";

// Edit a summary the way it looks on the page. Toolbar buttons (and Cmd+B / Cmd+I)
// do the formatting; it's saved as Markdown, so downloads and search still work.
export default function SummaryEditor({ source, onSave, onCancel, saving }) {
  const box = useRef(null);
  const [active, setActive] = useState({});

  useEffect(() => {
    box.current.innerHTML = markdownToHtml(source);
    try {
      document.execCommand("defaultParagraphSeparator", false, "p");
    } catch {
      /* older browsers: fine either way */
    }
    box.current.focus();
  }, [source]);

  useEffect(() => {
    const update = () => {
      if (!box.current || !box.current.contains(document.getSelection()?.anchorNode)) return;
      const block = String(document.queryCommandValue("formatBlock") || "").toLowerCase();
      setActive({
        bold: document.queryCommandState("bold"),
        italic: document.queryCommandState("italic"),
        ul: document.queryCommandState("insertUnorderedList"),
        ol: document.queryCommandState("insertOrderedList"),
        heading: block === "h2" || block === "h3",
      });
    };
    document.addEventListener("selectionchange", update);
    return () => document.removeEventListener("selectionchange", update);
  }, []);

  const run = (cmd) => {
    box.current.focus();
    if (cmd === "heading") {
      document.execCommand("formatBlock", false, active.heading ? "p" : "h2");
    } else {
      document.execCommand(cmd, false, null);
    }
    document.dispatchEvent(new Event("selectionchange"));
  };

  // Paste as plain text so styles from other apps don't come along.
  const onPaste = (e) => {
    e.preventDefault();
    document.execCommand("insertText", false, e.clipboardData.getData("text/plain"));
  };

  const tools = [
    { id: "bold", cmd: "bold", icon: Bold, label: "Bold (⌘B)" },
    { id: "italic", cmd: "italic", icon: Italic, label: "Italic (⌘I)" },
    { id: "heading", cmd: "heading", icon: Heading, label: "Heading" },
    { id: "ul", cmd: "insertUnorderedList", icon: List, label: "Bulleted list" },
    { id: "ol", cmd: "insertOrderedList", icon: ListOrdered, label: "Numbered list" },
  ];

  return (
    <div className="space-y-3">
      <div className="overflow-hidden rounded-xl border border-ink/15 bg-paper focus-within:border-accent/60">
        <div className="flex items-center gap-1 border-b border-ink/10 bg-wash/60 px-2 py-1.5" role="toolbar" aria-label="Formatting">
          {tools.map(({ id, cmd, icon: Icon, label }) => (
            <button
              key={id}
              type="button"
              title={label}
              aria-label={label}
              aria-pressed={Boolean(active[id])}
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => run(cmd)}
              className={`rounded-md p-1.5 transition ${active[id] ? "bg-accent/15 text-accent" : "text-ink/60 hover:bg-ink/5 hover:text-ink"}`}
            >
              <Icon size={16} />
            </button>
          ))}
        </div>
        <div
          ref={box}
          className="rich-edit max-h-[32rem] min-h-[12rem] overflow-y-auto px-4 py-3 text-sm text-ink/85 outline-none"
          contentEditable
          suppressContentEditableWarning
          role="textbox"
          aria-multiline="true"
          aria-label="Summary"
          onPaste={onPaste}
        />
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <button className="btn-primary" disabled={saving} onClick={() => onSave(htmlToMarkdown(box.current))}>
          {saving ? <Loader2 size={16} className="animate-spin" /> : <Check size={16} />} Save
        </button>
        <button className="btn-ghost" onClick={onCancel} disabled={saving}>Cancel</button>
        <span className="text-xs text-ink/50">Times like [12:34] stay clickable if you keep the brackets.</span>
      </div>
    </div>
  );
}
