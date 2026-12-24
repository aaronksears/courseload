import { forwardRef, useEffect, useImperativeHandle, useRef } from "react";
import { Annotation, EditorSelection, EditorState, Prec } from "@codemirror/state";
import { Decoration, EditorView, ViewPlugin, keymap, placeholder } from "@codemirror/view";
import { defaultKeymap, history, historyKeymap, indentLess, indentMore } from "@codemirror/commands";
import { continueList, format } from "../lib/notes";
import { activeFormats, deleteNearTags, difference, inlineSpans } from "../lib/noteText";

const fromOutside = Annotation.define();
const hide = Decoration.replace({});
const dim = Decoration.mark({ class: "cm-mark" });
const LOOK = { bold: "cm-bold", italic: "cm-italic", strike: "line-through", code: "cm-code", math: "cm-code", link: "cm-link", url: "cm-link", wiki: "cm-link", embed: "cm-mark", image: "cm-link", comment: "cm-mark" };
const LIST = /^\s*(?:>\s?)*(?:[-*+] \[[ xX]\] |[-*+] |\d+[.)] )/;

// Which lines are inside ``` fences: a Set of line numbers.
function fencedLines(doc) {
  const out = new Set();
  let open = null;
  let n = 0;
  for (const line of doc.iterLines()) {
    n++;
    const m = /^\s*(`{3,}|~{3,})/.exec(line);
    if (open) {
      out.add(n);
      if (m && line.trim().startsWith(open)) open = null;
    } else if (m) {
      open = m[1];
      out.add(n);
    }
  }
  return out;
}

/* Shows bold as bold, a highlight in its color and so on, right in the text. The Markdown marks
 * around them are hidden until the cursor is there. A colored highlight's tags stay hidden. */
function decorate(view, fenced) {
  const all = [];
  const tags = [];
  const { doc, selection } = view.state;
  const touched = (from, to) => view.hasFocus && selection.ranges.some((r) => r.from <= to && r.to >= from);
  for (const range of view.visibleRanges) {
    for (let at = range.from; at <= range.to;) {
      const line = doc.lineAt(at);
      at = line.to + 1;
      if (fenced.has(line.number)) {
        all.push(Decoration.line({ class: "cm-fenced" }).range(line.from));
        continue;
      }
      const here = touched(line.from, line.to);
      const heading = /^(#{1,6}) /.exec(line.text);
      const list = LIST.exec(line.text);
      if (heading) {
        all.push(Decoration.line({ class: `cm-h cm-h${Math.min(3, heading[1].length)}` }).range(line.from));
        all.push((here ? dim : hide).range(line.from, line.from + heading[0].length));
      } else if (/^\s*>/.test(line.text)) {
        all.push(Decoration.line({ class: "cm-quoted" }).range(line.from));
        if (!list) all.push(dim.range(line.from, line.from + /^[\s>]+(?:\[![\w-]+\][-+]?)?/.exec(line.text)[0].length));
      }
      if (list) all.push(dim.range(line.from, line.from + list[0].length));
      for (const x of inlineSpans(line.text)) {
        const [from, to, a, b] = [x.from, x.to, x.a, x.b].map((n) => n + line.from);
        const look = x.kind === "highlight" ? `hl hl-${x.color}` : LOOK[x.kind];
        if (b > a && look) all.push(Decoration.mark({ class: look }).range(a, b));
        const mark = x.tag || !touched(from, to) ? hide : dim;
        if (x.kind === "comment") continue;
        if (a > from) all.push(mark.range(from, a));
        if (to > b) all.push(mark.range(b, to));
        if (x.tag) tags.push(hide.range(from, a), hide.range(b, to));
      }
    }
  }
  return { all: Decoration.set(all, true), tags: Decoration.set(tags, true) };
}

const looks = ViewPlugin.fromClass(class {
  constructor(view) {
    this.fenced = fencedLines(view.state.doc);
    this.set(view);
  }
  set(view) { Object.assign(this, decorate(view, this.fenced)); }
  update(u) {
    if (u.docChanged) this.fenced = fencedLines(u.state.doc);
    if (u.docChanged || u.selectionSet || u.viewportChanged || u.focusChanged) this.set(u.view);
  }
}, {
  decorations: (p) => p.all,
  provide: (plugin) => EditorView.atomicRanges.of((view) => view.plugin(plugin)?.tags || Decoration.none),
});

// Puts new text in as one step you can undo, touching only what's different.
function put(view, text, start, end, event = "input") {
  view.dispatch({ changes: difference(view.state.doc.toString(), text), selection: EditorSelection.range(start, end), scrollIntoView: true, userEvent: event });
}

function apply(view, kind, color) {
  const { from, to } = view.state.selection.main;
  const r = format(view.state.doc.toString(), from, to, kind, color);
  put(view, r.text, r.start, r.end);
  view.focus();
  return true;
}

const erase = (back) => (view) => {
  const { from, empty } = view.state.selection.main;
  const r = empty && deleteNearTags(view.state.doc.toString(), from, back);
  if (!r) return false;
  view.dispatch({ changes: r, selection: { anchor: r.from }, userEvent: "delete" });
  return true;
};

const onList = (run) => (view) => LIST.test(view.state.doc.lineAt(view.state.selection.main.from).text) && run(view);

const keys = [
  { key: "Mod-b", run: (v) => apply(v, "bold") },
  { key: "Mod-i", run: (v) => apply(v, "italic") },
  { key: "Mod-Shift-h", run: (v) => apply(v, "highlight", "yellow") },
  { key: "Backspace", run: erase(true) },
  { key: "Delete", run: erase(false) },
  { key: "Tab", run: onList(indentMore), shift: onList(indentLess) },
  {
    key: "Enter",
    run: (view) => {
      const { from, empty } = view.state.selection.main;
      const r = empty && !view.composing && continueList(view.state.doc.toString(), from);
      if (r) put(view, r.text, r.at, r.at);
      return Boolean(r);
    },
  },
];

const plain = (s) => s.replace(/\r\n?/g, "\n");

/* The box a note is typed in. It holds plain Markdown and shows it formatted. `onActive` hears which
 * buttons the cursor is in. The ref has apply(kind, color) and focus(). */
export default forwardRef(function NoteText({ value, onChange, onActive, autoFocus = false, minHeight }, ref) {
  const box = useRef(null);
  const view = useRef(null);
  const tell = useRef({});
  tell.current = { onChange, onActive };

  useEffect(() => {
    const active = (state) => {
      const { from, to } = state.selection.main;
      const start = state.doc.lineAt(from).from;
      tell.current.onActive?.(activeFormats(state.sliceDoc(start, state.doc.lineAt(to).to), from - start, to - start));
    };
    const v = new EditorView({
      parent: box.current,
      state: EditorState.create({
        doc: plain(value),
        extensions: [
          Prec.high(keymap.of(keys)), history(), keymap.of([...defaultKeymap, ...historyKeymap]),
          EditorState.tabSize.of(4), EditorView.lineWrapping, placeholder("Start typing"), looks,
          EditorView.contentAttributes.of({ "aria-label": "Note", spellcheck: "true", autocorrect: "on", autocapitalize: "sentences" }),
          EditorView.updateListener.of((u) => {
            if (u.docChanged && !u.transactions.some((t) => t.annotation(fromOutside))) tell.current.onChange(u.state.doc.toString());
            if (u.docChanged || u.selectionSet) active(u.state);
          }),
        ],
      }),
    });
    view.current = v;
    if (autoFocus) v.focus();
    return () => { v.destroy(); view.current = null; };
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // Changed somewhere else (Obsidian, another device): the cursor stays with the words it was in.
  useEffect(() => {
    const v = view.current;
    const old = v.state.doc.toString();
    if (plain(value) !== old) v.dispatch({ changes: difference(old, plain(value)), annotations: fromOutside.of(true) });
  }, [value]);

  useImperativeHandle(ref, () => ({ apply: (kind, color) => apply(view.current, kind, color), focus: () => view.current?.focus() }), []);

  return <div ref={box} className="note-edit cursor-text [&_.cm-content]:min-h-[var(--note-min)]" style={{ "--note-min": minHeight }} />;
});
