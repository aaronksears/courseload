import test from "node:test";
import assert from "node:assert/strict";
import { markdownToHtml } from "../src/lib/richtext.js";

test("summary Markdown opens in the editor as formatted HTML", () => {
  const html = markdownToHtml("## Key points\n- **2 ATP** [03:12]\n- *why* <b>\n\n1. one\n2. two\n\nPlain text");
  assert.equal(
    html,
    "<h2>Key points</h2><ul><li><strong>2 ATP</strong> [03:12]</li><li><em>why</em> &lt;b&gt;</li></ul><ol><li>one</li><li>two</li></ol><p>Plain text</p>",
  );
  assert.equal(markdownToHtml(""), "<p><br></p>");
});
