package com.aaronksears.courseload.core

import com.aaronksears.courseload.core.MathText.Op
import org.junit.Assert.*
import org.junit.Test

class MathTextTest {
    /** Every character half as wide as it is tall. */
    private val ruler = MathText.Ruler { t, size, _ -> MathText.Ink(t.codePointCount(0, t.length) * size / 2, size * .7f, 0f) }
    private fun draw(s: String) = MathText.draw(s, 20f, ruler)
    private fun words(s: String) = draw(s)?.ops?.filterIsInstance<Op.Glyphs>()?.joinToString("") { it.text }
    @Test fun `what it says`() {
        assertEquals("𝑥2", words("x^2")); assertEquals("12", words("\\frac{1}{2}")); assertEquals("𝛼≤∞", words("\\alpha \\le \\infty")); assertEquals("ℝ", words("\\mathbb{R}")); assertEquals("𝑎→𝑏", words("a->b")); assertEquals("sin𝑥", words("\\sin x")); assertEquals("3.14", words("3.14")); assertEquals("(12)", words("\\binom 1 2"))
        assertEquals("[1234]", words("\\begin{bmatrix}1&2\\\\3&4\\end{bmatrix}")); assertEquals("\\nope𝑥", words("\\nope x")); assertEquals("🧬", words("🧬"))
    }
    @Test fun `where it goes`() {
        val p = draw("x^2")!!.ops.map { it as Op.Glyphs }; assertTrue(p[1].y > p[0].y && p[1].size < p[0].size && p[1].x > p[0].x)
        val f = draw("\\frac{1}{2}")!!.ops; val bar = f.filterIsInstance<Op.Bar>().single(); val (a, b) = f.filterIsInstance<Op.Glyphs>(); assertTrue(a.y > bar.y && b.y < bar.y)
        val s = draw("\\sum_{i=1}^n")!!.ops.map { it as Op.Glyphs }; assertTrue(s.first { it.text == "𝑛" }.y > s[0].y + 14); assertTrue(s.first { it.text == "1" }.y < s[0].y)
        assertTrue("brackets stretch", draw("\\left(\\frac{\\frac12}{3}\\right)")!!.ops.filterIsInstance<Op.Glyphs>().first { it.text == "(" }.sy > 1.2f); assertEquals(1, draw("\\sqrt[3]{x}")!!.ops.count { it is Op.Path })
        assertEquals(.5f, MathText.draw("aaaa", 20f, ruler, 20f)!!.scale, .001f)
    }
    @Test fun `half-typed and hostile formulas never fail`() {
        assertNull(draw("")); assertNull(draw("{}")); for (s in listOf("\\", "^", "_", "\\frac", "\\frac{1", "}", "\\left(", "\\right)", "\\begin{", "\\begin{matrix}", "\\sqrt[", "x^{", "'", "&", "\\\\", "{".repeat(5000), "\\frac".repeat(3000), "^".repeat(3000), "\\left(".repeat(2000), "\\begin{pmatrix}".repeat(500))) draw(s)
    }
}
