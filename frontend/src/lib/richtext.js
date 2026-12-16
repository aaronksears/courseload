// Converts between the summary's Markdown and the HTML shown in the rich
// text editor, so you can edit with Bold / Italic / Heading / List buttons
// without seeing Markdown symbols. Covers what summaries use: headings,
// paragraphs, bullet and numbered lists, bold, italic, strikethrough, code
// and links. Lecture times like [12:34] stay plain text.

const esc = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

export function inlineToHtml(text) {
  let s = esc(text);
  s = s.replace(/`([^`]+)`/g, "<code>$1</code>");
  s = s.replace(/\[([^\]]+)\]\(((?:https?:\/\/|mailto:)[^)\s]+)\)/g, '<a href="$2">$1</a>');
  s = s.replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>");
  s = s.replace(/~~([^~]+)~~/g, "<s>$1</s>");
  s = s.replace(/(^|[^*\w])\*([^*\n]+)\*(?!\*)/g, "$1<em>$2</em>");
  s = s.replace(/(^|[^\w(])_([^_\n]+)_(?!\w)/g, "$1<em>$2</em>");
  return s;
}

export function markdownToHtml(source) {
  const lines = (source || "").replace(/\r\n/g, "\n").split("\n");
  const out = [];
  let para = [];
  let list = null;
  const flushPara = () => {
    if (para.length) out.push(`<p>${para.map(inlineToHtml).join("<br>")}</p>`);
    para = [];
  };
  const flushList = () => {
    if (list) {
      const tag = list.ordered ? "ol" : "ul";
      out.push(`<${tag}>${list.items.map((it) => `<li>${inlineToHtml(it)}</li>`).join("")}</${tag}>`);
    }
    list = null;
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
      const tag = heading[1].length === 3 ? "h3" : "h2";
      out.push(`<${tag}>${inlineToHtml(heading[2])}</${tag}>`);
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
  return out.join("") || "<p><br></p>";
}

// ---- HTML (from the editor) back to Markdown --------------------------------

function inlineMd(node) {
  let s = "";
  for (const n of node.childNodes) {
    if (n.nodeType === 3) {
      s += n.nodeValue.replace(/\u00a0/g, " ");
      continue;
    }
    if (n.nodeType !== 1) continue;
    const tag = n.tagName.toLowerCase();
    const inner = inlineMd(n);
    const wrap = (mark) => {
      // Keep spaces outside the markers, or Markdown won't read them.
      const m = /^(\s*)([\s\S]*?)(\s*)$/.exec(inner);
      return m[2] ? `${m[1]}${mark}${m[2]}${mark}${m[3]}` : inner;
    };
    if (tag === "br") s += "\n";
    else if (tag === "strong" || tag === "b") s += wrap("**");
    else if (tag === "em" || tag === "i") s += wrap("*");
    else if (tag === "s" || tag === "strike" || tag === "del") s += wrap("~~");
    else if (tag === "code") s += inner ? `\`${inner}\`` : "";
    else if (tag === "a" && /^(https?:|mailto:)/i.test(n.getAttribute("href") || "")) s += `[${inner}](${n.getAttribute("href")})`;
    else if (tag === "span" && /font-weight:\s*(bold|[6-9]00)/.test(n.getAttribute("style") || "")) s += wrap("**");
    else if (tag === "span" && /font-style:\s*italic/.test(n.getAttribute("style") || "")) s += wrap("*");
    else s += inner;
  }
  return s;
}

const oneLine = (s) => s.split("\n").map((l) => l.trim()).filter(Boolean).join(" ");

function listMd(el, ordered) {
  const items = [];
  let i = 1;
  for (const li of el.children) {
    if (li.tagName.toLowerCase() !== "li") continue;
    const text = oneLine(inlineMd(li));
    if (text) items.push(`${ordered ? `${i++}.` : "-"} ${text}`);
  }
  return items.join("\n");
}

export function htmlToMarkdown(root) {
  const blocks = [];
  let loose = "";
  const flushLoose = () => {
    const t = loose.split("\n").map((l) => l.trim()).filter(Boolean).join("\n");
    if (t) blocks.push(t);
    loose = "";
  };
  for (const n of root.childNodes) {
    const tag = n.nodeType === 1 ? n.tagName.toLowerCase() : "";
    if (!tag || ["strong", "b", "em", "i", "s", "a", "code", "span", "br"].includes(tag)) {
      // Text typed straight into the editor, outside any paragraph.
      const wrapper = document.createElement("div");
      wrapper.appendChild(n.cloneNode(true));
      loose += inlineMd(wrapper);
      continue;
    }
    flushLoose();
    if (/^h[1-6]$/.test(tag)) {
      const text = oneLine(inlineMd(n));
      if (text) blocks.push(`${tag === "h3" || tag > "h3" ? "###" : "##"} ${text}`);
    } else if (tag === "ul" || tag === "ol") {
      const md = listMd(n, tag === "ol");
      if (md) blocks.push(md);
    } else {
      const text = inlineMd(n).split("\n").map((l) => l.trim()).filter(Boolean).join("\n");
      if (text) blocks.push(text);
    }
  }
  flushLoose();
  return blocks.join("\n\n");
}
