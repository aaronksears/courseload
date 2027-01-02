package com.aaronksears.courseload.core

import com.aaronksears.courseload.core.NoteMarkdown.Tool
import com.aaronksears.courseload.core.NoteText.Highlight
import com.aaronksears.courseload.core.NoteText.Style
import org.junit.Assert.assertEquals
import org.junit.Test

/** The same cases as ios/tools/note-tests and frontend/tests/noteText.test.mjs. */
class NoteTextTest {
    private val green = "<mark style=\"background: #BBFABBA6;\">"
    private fun eq(got: Any?, want: Any?) = assertEquals(want, got)
    private fun reads(s: String) = NoteText.runs(s).joinToString("") { (t, inside) -> inside.reversed().fold(t) { a, x -> "${x.kind.name.lowercase()}${x.color?.let { ":${it.label}" } ?: ""}($a)" } }

    @Test fun reading() {
        eq(reads("a **b** c *d* e"), "a bold(b) c italic(d) e"); eq(reads("***both***"), "bold(italic(both))"); eq(reads("**a *b***"), "bold(a )bold(italic(b))")
        eq(reads("*it **b** x* y"), "italic(it )italic(bold(b))italic( x) y"); eq(reads("*it **b***"), "italic(it )italic(bold(b))"); eq(reads("__b__ _i_ snake_case_name"), "bold(b) italic(i) snake_case_name")
        eq(reads("==**y** z== ~~s~~"), "highlight:yellow(bold(y))highlight:yellow( z) strike(s)"); eq(reads("${green}a **b**</mark>c"), "highlight:green(a )highlight:green(bold(b))c")
        eq(reads("2 * 3 * 4 and a == b"), "2 * 3 * 4 and a == b"); eq(reads("** a ** *"), "** a ** *")
        eq(reads("`**a**` \\*b\\* \$x_1 * y_2$ $5 and $6"), "code(**a**) *b* math(x_1 * y_2) $5 and $6")
        eq(reads("[[Cells|the *cell*]] ![[pic.png|200]] %%hid%%"), "wiki(the *cell*) embed(pic.png)embed( (in Obsidian)) ")
        eq(NoteText.spans("[x](javascript:alert(1))")[0].href, null); eq(NoteText.spans("see https://a.com/b_c.")[0].href, "https://a.com/b_c"); eq(reads("🧬 **b** é *i*"), "🧬 bold(b) é italic(i)")
        eq(Highlight.from(" class=\"hltr-purple\""), Highlight.PURPLE); eq(Highlight.from(" style=\"background:#ABF7F7A6\""), Highlight.BLUE); eq(Highlight.from(""), Highlight.YELLOW)
    }
    private fun press(marked: String, style: Style): String { val a = marked.indexOf('['); val b = marked.indexOf(']') - 1; val r = NoteText.toggle(marked.replace("[", "").replace("]", ""), Sel(a, b), style); return r.text.substring(0, r.sel.start) + "[" + r.text.substring(r.sel.start, r.sel.end) + "]" + r.text.substring(r.sel.end) }
    @Test fun buttons() { val b = Style.Bold; val i = Style.Italic; val y = Style.Color(Highlight.YELLOW); val g = Style.Color(Highlight.GREEN)
        eq(press("a [word]", b), "a **[word]**"); eq(press("a [word ]b", b), "a **[word]** b"); eq(press("a w[]ord", b), "a **w[]ord**"); eq(press("a [] b", i), "a *[]* b"); eq(press("[- one\n- two]", b), "- **[one**\n- **two]**")
        eq(press("[a b] c", y), "==[a b]== c"); eq(press("[a b] c", g), "$green[a b]</mark> c"); eq(press("a [] b", g), "a [] b"); eq(press("🧬 [b🧬]", b), "🧬 **[b🧬]**")
        eq(press("a **[word]**", b), "a [word]"); eq(press("a **wo[]rd** b", b), "a wo[]rd b"); eq(press("***[a]***", b), "*[a]*"); eq(press("***[a]***", i), "**[a]**"); eq(press("**[a]**", i), "***[a]***")
        eq(press("==[a]==", y), "[a]"); eq(press("==[a]==", g), "$green[a]</mark>"); eq(press("$green[a]</mark>", g), "[a]"); eq(press("[**a**]", b), "[a]"); eq(press("- **[one**\n- **two]**", b), "- [one\n- two]")
        eq(press("a **word[]**", b), "a **word**[]"); eq(press("a **word**[]", b), "a **word[]**"); eq(press("a **[]**", b), "a []"); eq(press("a *[]*", i), "a []"); eq(press("a **[]**", i), "a ***[]***")
        eq(press("**a b[c** d]", i), "*[**a bc** d]*"); eq(press("[a **b** c]", b), "**[a b c]**"); eq(press("`co[de]`", b), "**[`code`]**"); eq(NoteText.active("a ==**b**==", Sel(6, 7)), NoteText.Active(true, false, Highlight.YELLOW))
        fun f(t: String, a: Int, n: Int, k: Tool) = NoteMarkdown.format(t, Sel(a, a + n), k).text
        eq(f("a\nb", 0, 3, Tool.NUMBER), "1. a\n2. b"); eq(f("- a\n- b", 0, 7, Tool.BULLET), "a\nb"); eq(f("🧬 cell", 3, 0, Tool.HEADING), "## 🧬 cell"); eq(f("- a", 3, 0, Tool.TASK), "- [ ] a"); eq(f("", 0, 0, Tool.BULLET), "- ")
    }
    @Test fun keys() {
        eq(NoteMarkdown.continueList("- a", 3)?.text, "- a\n- "); eq(NoteMarkdown.continueList("9. a", 4)?.text, "9. a\n10. "); eq(NoteMarkdown.continueList("- a\n- ", 6)?.text, "- a\n"); eq(NoteMarkdown.continueList("- [x] a", 7)?.text, "- [x] a\n- [ ] "); eq(NoteMarkdown.continueList("plain", 5), null)
        eq(NoteMarkdown.moveCursor("abc", "Xabc", 2), 3); eq(NoteMarkdown.moveCursor("abc", "abcd", 2), 2)
        fun cut(m: String): String? { val at = m.indexOf('|'); val t = m.replace("|", ""); return NoteText.deleteNearTags(t, at)?.let { t.removeRange(it.start, it.end) } }
        eq(cut("x${green}ab</mark>|c"), "x${green}a</mark>c"); eq(cut("xy$green|ab</mark>"), "x${green}ab</mark>"); eq(cut("x${green}a|</mark>c"), "xc"); eq(cut("one\n$green|a</mark>"), "one${green}a</mark>")
        eq(cut("x${green}ab|</mark>"), null); eq(cut("ab|"), null); eq(cut("x${green}a🧬</mark>|"), "x${green}a</mark>")
    }
    @Test fun codeAndFormulas() { val c = NoteText.Kind.CODE; val m = NoteText.Kind.MATH
        eq(NoteMarks.toggle("a x b", Sel(2, 3), m), Typed("a \$x$ b", Sel(2, 5))); eq(NoteMarks.toggle("a \$x$ b", Sel(3), m), Typed("a x b", Sel(2))); eq(NoteMarks.toggle("a ", Sel(2), c), Typed("a ``", Sel(3)))
        eq(NoteMarks.emptyPair("a ``", 3), Sel(2, 4)); eq(NoteMarks.stepsPast("a \$x$", 4, "$"), true); eq(NoteMarks.stepsPast("a \$x$", 3, "$"), false)
        val made = NoteMarks.toggle("one\ntwo", Sel(0, 7), c); eq(made.text, "```\none\ntwo\n```"); eq(NoteMarks.toggle(made.text, Sel(5), c).text, "one\ntwo"); eq(NoteMarks.newLine("```", 3), Typed("```\n\n```", Sel(4))); eq(NoteMarks.newLine("```\n  a\n```", 7)?.text, "```\n  a\n  \n```")
        eq(NoteMarks.closes("```\na\n``\n```", 8, "`"), Typed("```\na\n```", Sel(9))); eq(NoteMarks.around("\$\$x$$", Sel(2), m), NoteMarks.Pair(0, 2, 3, 5))
    }
    private fun types(s: String) = NoteText.blocks(s).joinToString(" ") { b -> when (b) { is NoteText.Block.Heading -> "h"; is NoteText.Block.Para -> "p"; is NoteText.Block.Listed -> "l" + b.items.joinToString(",") { "${it.depth}${it.number?.let { n -> "#$n" } ?: ""}${it.checked?.let { c -> if (c) "x" else "o" } ?: ""}@${it.line}=${it.text}" }
        is NoteText.Block.Code -> "c(${b.text})"; NoteText.Block.Rule -> "r"; is NoteText.Block.Quote -> "q[${b.title ?: ""}]${b.inside.size}"; is NoteText.Block.Table -> "t${b.head}${b.rows}" } }
    @Test fun lines() {
        eq(types("---\ntags: a\n---\n# Hi\ntext\nmore\n\n- a\n- b\n\n---\n> q\n```\n# no\n```"), "h p l0@7=a,0@8=b r q[]1 c(# no)"); eq(types("---\nnot closed"), "r p"); eq(types("a\n\n- x\n  - y\n    wrapped\n1. [x] z"), "p l0@2=x,1@3=y\nwrapped,0#1x@5=z")
        eq(types("> [!tip] On the exam\n> know *this*\n> - [ ] do"), "q[On the exam]2"); eq(types("> [!warning]\n> x"), "q[Warning]1"); eq(types("a | b\n--|--\n1 | 2\n3"), "t[a, b][[1, 2]] p"); eq(types("a\n%%hid\nden%%\nb"), "p p"); eq(types(""), "")
        eq(NoteText.toggleTask("a\n- [ ] b\n- [x] c", 1), "a\n- [x] b\n- [x] c"); eq(NoteText.toggleTask("> - [x] c\r\nz", 0), "> - [ ] c\r\nz")
    }
}
