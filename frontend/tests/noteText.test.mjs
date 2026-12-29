import test from "node:test";
import assert from "node:assert/strict";
import { activeFormats, deleteNearTags, difference, highlightColor, inlineSpans, inlineTree, noteBlocks, toggleInline, toggleTask } from "../src/lib/noteText.js";

const GREEN = '<mark style="background: #BBFABBA6;">';
const show = (t) => t.map((x) => (typeof x === "string" ? x : `${x.kind}${x.color ? `:${x.color}` : ""}(${show(x.children)})`)).join("");
const reads = (s) => show(inlineTree(s));

test("bold, italic and highlights are read, alone and together", () => {
  assert.equal(reads("a **b** c *d* e"), "a bold(b) c italic(d) e");
  assert.equal(reads("***both***"), "bold(italic(both))");
  assert.equal(reads("**a *b***"), "bold(a italic(b))");
  assert.equal(reads("*it **b** x* y"), "italic(it bold(b) x) y");
  assert.equal(reads("*it **b***"), "italic(it bold(b))");
  assert.equal(reads("__b__ _i_ snake_case_name"), "bold(b) italic(i) snake_case_name");
  assert.equal(reads("==**y** z== ~~s~~"), "highlight:yellow(bold(y) z) strike(s)");
  assert.equal(reads(`${GREEN}a **b**</mark>c`), "highlight:green(a bold(b))c");
});

test("what isn't formatting is left alone", () => {
  assert.equal(reads("2 * 3 * 4 and a == b"), "2 * 3 * 4 and a == b");
  assert.equal(reads("** a ** *"), "** a ** *");
  assert.equal(reads("`**a**` \\*b\\* $x_1 * y_2$ $5 and $6"), "code(**a**) *b* math(x_1 * y_2) $5 and $6");
  assert.equal(reads("[[Cells|the *cell*]] ![[pic.png|200]] %%hid%%"), "wiki(the *cell*) embed(pic.png) ");
  assert.equal(inlineSpans("[x](javascript:alert(1))")[0].href, null);
  assert.equal(inlineSpans("see https://a.com/b_c.")[0].href, "https://a.com/b_c");
  assert.equal(reads('<mark onclick="x">a</mark><script>'), "highlight:yellow(a)<script>");
});

test("someone else's highlight colors become the nearest of ours", () => {
  assert.equal(highlightColor(' style="background: #BBFABBA6;"'), "green");
  assert.equal(highlightColor(' class="hltr-purple"'), "purple");
  assert.equal(highlightColor(' style="background:#ABF7F7A6"'), "blue");
  assert.equal(highlightColor(""), "yellow");
});

const press = (marked, kind, color) => {
  const start = marked.indexOf("[");
  const end = marked.replace("[", "").indexOf("]");
  const r = toggleInline(marked.replace("[", "").replace("]", ""), start, end, kind, color);
  return `${r.text.slice(0, r.start)}[${r.text.slice(r.start, r.end)}]${r.text.slice(r.end)}`;
};

test("the buttons put marks where Obsidian reads them", () => {
  assert.equal(press("a [word]", "bold"), "a **[word]**");
  assert.equal(press("a [word ]b", "bold"), "a **[word]** b");
  assert.equal(press("a w[]ord", "bold"), "a **w[]ord**");
  assert.equal(press("a [] b", "italic"), "a *[]* b");
  assert.equal(press("[- one\n- two]", "bold"), "- **[one**\n- **two]**");
  assert.equal(press("[a b] c", "highlight", "yellow"), "==[a b]== c");
  assert.equal(press("[a b] c", "highlight", "green"), `${GREEN}[a b]</mark> c`);
  assert.equal(press("a [] b", "highlight", "green"), "a [] b");
});

test("pressing again takes it off, and a new color replaces the old", () => {
  assert.equal(press("a **[word]**", "bold"), "a [word]");
  assert.equal(press("a **wo[]rd** b", "bold"), "a wo[]rd b");
  assert.equal(press("***[a]***", "bold"), "*[a]*");
  assert.equal(press("***[a]***", "italic"), "**[a]**");
  assert.equal(press("**[a]**", "italic"), "***[a]***");
  assert.equal(press("==[a]==", "highlight", "yellow"), "[a]");
  assert.equal(press("==[a]==", "highlight", "green"), `${GREEN}[a]</mark>`);
  assert.equal(press(`${GREEN}[a]</mark>`, "highlight", "green"), "[a]");
  assert.equal(press("[**a**]", "bold"), "[a]");
  assert.equal(press("- **[one**\n- **two]**", "bold"), "- [one\n- two]");
});

test("at the end of bold words the button stops the bold, and starts it again", () => {
  assert.equal(press("a **word[]**", "bold"), "a **word**[]");
  assert.equal(press("a **word**[]", "bold"), "a **word[]**");
  assert.equal(press(`${GREEN}a[]</mark> b`, "highlight", "green"), `${GREEN}a</mark>[] b`);
  assert.equal(press("a **[]**", "bold"), "a []");
  assert.equal(press("a *[]*", "italic"), "a []");
  assert.equal(press("a **[]**", "italic"), "a ***[]***");
});

test("a selection that cuts through other formatting takes all of it", () => {
  assert.equal(press("**a b[c** d]", "italic"), "*[**a bc** d]*");
  assert.equal(press("[a **b** c]", "bold"), "**[a b c]**");
  assert.equal(press("`co[de]`", "bold"), "**[`code`]**");
});

test("the buttons know what the cursor is in", () => {
  assert.deepEqual(activeFormats("a ==**b**==", 6, 7), { bold: true, italic: false, highlight: "yellow" });
  assert.deepEqual(activeFormats("a b", 1, 1), { bold: false, italic: false, highlight: null });
});

test("lines become blocks", () => {
  const types = (s) => noteBlocks(s).map((b) => b.type);
  assert.deepEqual(types("---\ntags: a\n---\n# Hi\ntext\nmore\n\n- a\n- b\n\n---\n> q\n```\n# no\n```"), ["heading", "para", "list", "rule", "quote", "code"]);
  assert.deepEqual(types("---\nnot closed"), ["rule", "para"]);
  const items = noteBlocks("a\n\n- x\n  - y\n    wrapped\n1. [x] z")[1].items;
  assert.deepEqual(items.map((i) => [i.depth, i.number, i.checked, i.text, i.line]), [[0, null, null, "x", 2], [1, null, null, "y\nwrapped", 3], [0, 1, true, "z", 5]]);
  const call = noteBlocks("> [!tip] On the exam\n> know *this*\n> - [ ] do")[0];
  assert.deepEqual([call.kind, call.title, call.blocks.map((b) => b.type)], ["tip", "On the exam", ["para", "list"]]);
  assert.equal(noteBlocks("> [!warning]\n> x")[0].title, "Warning");
  assert.deepEqual(noteBlocks("a | b\n--|--\n1 | 2\n3"), [{ type: "table", head: ["a", "b"], rows: [["1", "2"]] }, { type: "para", text: "3" }]);
  assert.equal(noteBlocks("a\n%%hid\nden%%\nb").length, 2);
  assert.deepEqual(noteBlocks(""), []);
});

test("ticking a checkbox changes only that line", () => {
  assert.equal(toggleTask("a\n- [ ] b\n- [x] c", 1), "a\n- [x] b\n- [x] c");
  assert.equal(toggleTask("> - [x] c\r\nz", 0), "> - [ ] c\r\nz");
  assert.equal(toggleTask("a", 0), "a");
});

test("difference finds the stretch that changed", () => {
  assert.deepEqual(difference("one two", "one **two**"), { from: 4, to: 7, insert: "**two**" });
  assert.deepEqual(difference("aa", "a"), { from: 1, to: 2, insert: "" });
  assert.deepEqual(difference("a", "a"), { from: 1, to: 1, insert: "" });
});

test("deleting beside a colored highlight never leaves half a tag", () => {
  const cut = (marked, back) => {
    const at = marked.indexOf("|");
    const t = marked.replace("|", "");
    const r = deleteNearTags(t, at, back);
    return r && t.slice(0, r.from) + t.slice(r.to);
  };
  assert.equal(cut(`x${GREEN}ab</mark>|c`, true), `x${GREEN}a</mark>c`);
  assert.equal(cut(`xy${GREEN}|ab</mark>`, true), `x${GREEN}ab</mark>`);
  assert.equal(cut(`x${GREEN}a|</mark>c`, true), "xc");
  assert.equal(cut(`x${GREEN}ab|</mark>cd`, false), `x${GREEN}ab</mark>d`);
  assert.equal(cut(`x|${GREEN}a</mark>`, false), "x");
  assert.equal(cut(`one\n${GREEN}|a</mark>`, true), `one${GREEN}a</mark>`);
  assert.equal(cut(`x${GREEN}ab|</mark>`, true), null);
  assert.equal(cut("ab|", true), null);
});

test("``` that opens and closes on one line isn't a block", () => {
  const out = noteBlocks("```x = 1```\nafter");
  assert.equal(out.some((b) => b.type === "code"), false);
});
