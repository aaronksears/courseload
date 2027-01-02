package com.aaronksears.courseload.core

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Lays out a formula written the usual way (LaTeX, as in Obsidian): `\frac{1}{2}`, `x^2`, `\sqrt{x}`. The same as ios/Core/MathText.swift.
 * It covers what class notes need. Anything it doesn't know is shown as typed, so nothing is ever lost.
 */
object MathText {
    /** How big some letters are once drawn, measured from their baseline. */
    class Ink(val w: Float, val up: Float, val down: Float)
    fun interface Ruler { fun measure(text: String, size: Float, bold: Boolean): Ink }
    /** Something to draw. y goes up from the baseline. */
    sealed interface Op {
        /** `x`, `y`: where its baseline starts, after stretching by `sx` and `sy` around (`x`, `cy`). */
        data class Glyphs(val text: String, val size: Float, val bold: Boolean, val x: Float, val y: Float, val sx: Float = 1f, val sy: Float = 1f) : Op
        data class Bar(val x: Float, val y: Float, val w: Float, val h: Float) : Op
        data class Path(val points: List<Pair<Float, Float>>, val thick: Float) : Op
    }
    class Drawing(val w: Float, val up: Float, val down: Float, val scale: Float, val ops: List<Op>)

    /** Null when there's nothing to draw. `widest`: shrinks a long formula to fit its column. */
    fun draw(source: String, size: Float, ruler: Ruler, widest: Float = Float.MAX_VALUE): Drawing? { val b = Layout(ruler).row(Parser(source).all(), size, false); if (b.w <= .5f) return null; return Drawing(b.w, b.up, b.down, min(1f, max(.4f, widest / b.w)), buildList { b.put(this, 0f, 0f) }) }

    enum class Kind { ORD, BIN, REL, OPEN, CLOSE, PUNCT, FN }
    sealed interface Node {
        data class Sym(val t: String, val k: Kind) : Node; data class Row(val l: List<Node>) : Node; data class Frac(val a: Node, val b: Node, val line: Boolean) : Node; data class Root(val a: Node, val n: Node?) : Node
        data class Script(val base: Node, val sub: Node?, val sup: Node?) : Node; data class Big(val t: String, val scale: Float, /** They go above and below. */ val limits: Boolean) : Node; data class Accent(val t: String, val a: Node) : Node
        data class Line(val a: Node, val over: Boolean) : Node; data class Fence(val l: String, val a: Node, val r: String) : Node; data class Grid(val rows: List<List<Node>>, val open: String, val close: String, val left: Boolean) : Node
        data class Text(val t: String, val bold: Boolean) : Node; data class Space(val w: Float) : Node
    }
    private val none = Node.Row(emptyList())

    private val symbols = buildMap<String, Pair<String, Kind>> { fun add(k: Kind, s: String) { for (p in s.split(' ')) { val i = p.indexOf('='); put(p.substring(0, i), p.substring(i + 1) to k) } }
        add(Kind.ORD, "alpha=𝛼 beta=𝛽 gamma=𝛾 delta=𝛿 epsilon=𝜖 varepsilon=𝜀 zeta=𝜁 eta=𝜂 theta=𝜃 vartheta=𝜗 iota=𝜄 kappa=𝜅 lambda=𝜆 mu=𝜇 nu=𝜈 xi=𝜉 pi=𝜋 rho=𝜌 sigma=𝜎 tau=𝜏 upsilon=𝜐 phi=𝜙 varphi=𝜑 chi=𝜒 psi=𝜓 omega=𝜔")
        add(Kind.ORD, "Gamma=Γ Delta=Δ Theta=Θ Lambda=Λ Xi=Ξ Pi=Π Sigma=Σ Upsilon=Υ Phi=Φ Psi=Ψ Omega=Ω infty=∞ partial=∂ nabla=∇ hbar=ℏ ell=ℓ Re=ℜ Im=ℑ aleph=ℵ emptyset=∅ varnothing=∅ forall=∀ exists=∃ nexists=∄ neg=¬ lnot=¬ angle=∠ degree=° circ=∘ prime=′ dots=… ldots=… cdots=⋯ vdots=⋮ ddots=⋱ top=⊤ bot=⊥ triangle=△ square=□ checkmark=✓ dagger=†")
        add(Kind.BIN, "times=× cdot=⋅ div=÷ pm=± mp=∓ ast=∗ star=⋆ cap=∩ cup=∪ setminus=∖ wedge=∧ land=∧ vee=∨ lor=∨ oplus=⊕ otimes=⊗ bullet=∙")
        add(Kind.REL, "le=≤ leq=≤ ge=≥ geq=≥ ne=≠ neq=≠ approx=≈ equiv=≡ sim=∼ simeq=≃ cong=≅ propto=∝ ll=≪ gg=≫ in=∈ notin=∉ ni=∋ subset=⊂ supset=⊃ subseteq=⊆ supseteq=⊇ parallel=∥ perp=⊥ mid=∣ to=→ rightarrow=→ leftarrow=← gets=← leftrightarrow=↔ Rightarrow=⇒ implies=⇒ Leftarrow=⇐ Leftrightarrow=⇔ iff=⇔ mapsto=↦ uparrow=↑ downarrow=↓ longrightarrow=⟶ rightleftharpoons=⇌ therefore=∴ because=∵ vdash=⊢ models=⊨")
        add(Kind.OPEN, "langle=⟨ lfloor=⌊ lceil=⌈ lbrace={"); add(Kind.CLOSE, "rangle=⟩ rfloor=⌋ rceil=⌉ rbrace=}") }
    private val words = "sin cos tan cot sec csc arcsin arccos arctan sinh cosh tanh ln log exp det dim ker gcd deg arg Pr hom".split(' ').toSet()
    private val limits = "lim max min sup inf limsup liminf".split(' ').toSet()
    private val bigs = mapOf("sum" to Node.Big("∑", 1.45f, true), "prod" to Node.Big("∏", 1.45f, true), "coprod" to Node.Big("∐", 1.45f, true), "bigcup" to Node.Big("⋃", 1.4f, true), "bigcap" to Node.Big("⋂", 1.4f, true), "int" to Node.Big("∫", 1.7f, false), "iint" to Node.Big("∬", 1.7f, false), "iiint" to Node.Big("∭", 1.7f, false), "oint" to Node.Big("∮", 1.7f, false))
    private val accents = mapOf("hat" to "ˆ", "widehat" to "ˆ", "tilde" to "˜", "widetilde" to "˜", "dot" to "˙", "ddot" to "¨", "vec" to "→", "check" to "ˇ", "breve" to "˘")
    private val doubled = mapOf('C' to "ℂ", 'H' to "ℍ", 'N' to "ℕ", 'P' to "ℙ", 'Q' to "ℚ", 'R' to "ℝ", 'Z' to "ℤ")
    /** Every character a formula can need that isn't on the keyboard. For trimming the font. */
    val characters get() = (symbols.values.map { it.first } + bigs.values.map { it.t } + accents.values + doubled.values + (('a'..'z') + ('A'..'Z')).map { slanted(it.toString()) } + listOf("−", "∗", "·", "′", "‖", "|", "→", "⇒")).joinToString("")

    /** Letters are slanted in formulas. */
    private fun slanted(c: String): String = if (c == "h") "ℎ" else when (c.singleOrNull()) { in 'A'..'Z' -> String(Character.toChars(0x1D434 + (c[0] - 'A'))); in 'a'..'z' -> String(Character.toChars(0x1D44E + (c[0] - 'a'))); else -> c }

    class Parser(t: String) {
        /** One character each, so an emoji stays whole. */
        private val s: List<String> = buildList { var i = 0; while (i < t.length) { val n = Character.charCount(t.codePointAt(i)); add(t.substring(i, i + n)); i += n } }
        private var i = 0; private var depth = 0
        private val now get() = s.getOrNull(i)
        private fun letter(c: String?) = c != null && c.length == 1 && (c[0] in 'a'..'z' || c[0] in 'A'..'Z')
        private fun digit(c: String?) = c != null && c.length == 1 && c[0].isDigit()
        private fun blanks() { while (now?.isBlank() == true) i++ }
        fun all(): List<Node> = buildList { while (i < s.size) { addAll(row { false }); if (i < s.size) i++ } } // a stray } or \right
        private fun ahead(w: String): Boolean = i + w.length <= s.size && w.indices.all { s[i + it] == w[it].toString() } && !(letter(w.last().toString()) && letter(s.getOrNull(i + w.length)))
        private fun row(stop: () -> Boolean): List<Node> { val out = mutableListOf<Node>()
            while (true) { val c = now ?: break; if (stop() || c == "}") break; if (c.isBlank()) { i++; continue }; if (ahead("\\right") || ahead("\\end")) break
                if (c == "^" || c == "_" || c == "'") { var n = when (val l = out.removeLastOrNull()) { null -> Node.Script(none, null, null); is Node.Script -> l; else -> Node.Script(l, null, null) }; i++
                    n = if (c == "'") n.copy(sup = more(n.sup, Node.Sym("′", Kind.ORD))) else argument().let { a -> if (c == "^") n.copy(sup = more(n.sup, a)) else n.copy(sub = more(n.sub, a)) }
                    out += n; continue }
                out += one() }
            return out }
        private fun more(a: Node?, b: Node) = if (a == null) Node.Row(listOf(b)) else if (b == none) a else Node.Row((a as? Node.Row)?.l.orEmpty() + b)
        /** What a command or ^ applies to: a group in braces, or the next thing. */
        private fun argument(): Node { blanks(); val c = now; return if (c == null || c == "}" || c == "^" || c == "_") none else one() }
        private fun plain(): String { blanks(); val c = now; if (c != "{") { if (c != null && c != "}") { i++; return c }; return "" }
            i++; val out = StringBuilder(); var open = 1; while (i < s.size) { val x = s[i++]; if (x == "{") open++ else if (x == "}" && --open == 0) break; out.append(x) }; return out.toString() }
        private fun one(): Node { if (now == null) return none; if (depth > 60) { i = s.size; return none }; depth++; try { val c = s[i++]
            return when (c) {
                "{" -> { val r = row { false }; if (now == "}") i++; Node.Row(r) }
                "\\" -> command()
                "+", "∗", "×", "·", "÷", "±" -> Node.Sym(c, Kind.BIN); "*" -> Node.Sym("∗", Kind.BIN)
                "-" -> if (now == ">") { i++; Node.Sym("→", Kind.REL) } else Node.Sym("−", Kind.BIN)
                "<", ">" -> if (now == "=") { i++; Node.Sym(if (c == "<") "≤" else "≥", Kind.REL) } else Node.Sym(c, Kind.REL)
                "=" -> if (now == ">") { i++; Node.Sym("⇒", Kind.REL) } else Node.Sym("=", Kind.REL)
                "!" -> if (now == "=") { i++; Node.Sym("≠", Kind.REL) } else Node.Sym("!", Kind.CLOSE)
                ":", "≤", "≥", "≠", "≈", "→" -> Node.Sym(c, Kind.REL); "(", "[" -> Node.Sym(c, Kind.OPEN); ")", "]" -> Node.Sym(c, Kind.CLOSE); ",", ";" -> Node.Sym(c, Kind.PUNCT); "&", "~" -> Node.Space(.3f)
                else -> if (digit(c)) { val n = StringBuilder(c); while (digit(now) || (now == "." || now == ",") && digit(s.getOrNull(i + 1))) n.append(s[i++]); Node.Sym(n.toString(), Kind.ORD) } else Node.Sym(slanted(c), Kind.ORD)
            } } finally { depth-- } }
        private fun fence(): String { blanks(); val c = now ?: return ""; i++; if (c == ".") return ""; if (c != "\\") return if (c == "<") "⟨" else if (c == ">") "⟩" else c
            val n = now; if (n != null && !letter(n)) { i++; return if (n == "|") "‖" else n }; val w = name(); return symbols[w]?.first ?: if (w == "lvert" || w == "rvert") "|" else "" }
        private fun name() = buildString { while (letter(now)) append(s[i++]) }
        private fun command(): Node { val c = now ?: return Node.Sym("\\", Kind.ORD)
            if (!letter(c)) { i++; return when (c) { "," -> Node.Space(.17f); ":", ">" -> Node.Space(.22f); ";", " " -> Node.Space(.28f); "!" -> Node.Space(-.17f); "\\" -> Node.Space(.8f); "|" -> Node.Sym("‖", Kind.ORD); "{" -> Node.Sym("{", Kind.OPEN); "}" -> Node.Sym("}", Kind.CLOSE); else -> Node.Sym(c, Kind.ORD) } }
            val w = name(); symbols[w]?.let { return Node.Sym(it.first, it.second) }; bigs[w]?.let { return it }; if (w in words) return Node.Sym(w, Kind.FN); if (w in limits) return Node.Big(w, 1f, true); accents[w]?.let { return Node.Accent(it, argument()) }
            return when (w) {
                "frac", "dfrac", "tfrac", "cfrac" -> { val a = argument(); Node.Frac(a, argument(), true) }
                "binom" -> { val a = argument(); Node.Fence("(", Node.Frac(a, argument(), false), ")") }
                "sqrt" -> { blanks(); var n: Node? = null; if (now == "[") { i++; n = Node.Row(row { now == "]" }); if (now == "]") i++ }; Node.Root(argument(), n) }
                "text", "mathrm", "textrm", "operatorname", "mbox" -> Node.Text(plain(), false); "mathbf", "textbf", "boldsymbol", "bm" -> Node.Text(plain(), true)
                "mathbb" -> Node.Sym(plain().map { doubled[it] ?: it.toString() }.joinToString(""), Kind.ORD)
                "bar", "overline" -> Node.Line(argument(), true); "underline" -> Node.Line(argument(), false); "quad" -> Node.Space(1f); "qquad" -> Node.Space(2f)
                "displaystyle", "textstyle", "limits", "nolimits", "big", "Big", "bigg", "Bigg" -> none
                "left" -> { val a = fence(); val r = row { false }; var z = ""; if (ahead("\\right")) { i += 6; z = fence() }; Node.Fence(a, Node.Row(r), z) }
                "begin" -> { val kind = plain(); val rows = mutableListOf(mutableListOf<Node>())
                    while (i < s.size) { rows.last() += Node.Row(row { now == "&" || ahead("\\\\") }); if (now == "&") i++ else if (ahead("\\\\")) { i += 2; rows += mutableListOf<Node>() } else break }
                    if (ahead("\\end")) { i += 4; plain() }; if (rows.size > 1 && rows.last().all { it == none }) rows.removeAt(rows.lastIndex)
                    val (a, z) = when (kind) { "pmatrix" -> "(" to ")"; "bmatrix" -> "[" to "]"; "vmatrix" -> "|" to "|"; "Bmatrix" -> "{" to "}"; "cases" -> "{" to ""; else -> "" to "" }; Node.Grid(rows, a, z, kind in listOf("cases", "aligned", "align", "align*")) }
                else -> Node.Text("\\$w", false)
            } }
    }

    /** A placed piece, measured from its baseline. */
    private class Box(val w: Float = 0f, val up: Float = 0f, val down: Float = 0f, val put: MutableList<Op>.(Float, Float) -> Unit = { _, _ -> })
    private class Layout(private val ruler: Ruler) {
        fun glyphs(t: String, size: Float, bold: Boolean = false): Box { if (t.isEmpty()) return Box(); val m = ruler.measure(t, size, bold); return Box(m.w, max(0f, m.up), max(0f, m.down)) { x, y -> add(Op.Glyphs(t, size, bold, x, y)) } }
        fun row(nodes: List<Node>, size: Float, small: Boolean): Box { val parts = mutableListOf<Pair<Box, Float>>(); var x = 0f; var last: Kind? = null; var up = 0f; var down = 0f
            for (n in nodes) { var k = kind(n); if (k == Kind.BIN && (last == null || last in listOf(Kind.BIN, Kind.REL, Kind.OPEN, Kind.PUNCT, Kind.FN))) k = Kind.ORD // a minus sign, not a subtraction
                val l = last; if (l != null && k != null) { val gap = if (l == Kind.REL || k == Kind.REL) (if (l == k) 0f else .28f) else if (l == Kind.BIN || k == Kind.BIN) .22f else if (l == Kind.PUNCT || l == Kind.FN && k != Kind.OPEN && k != Kind.CLOSE && k != Kind.PUNCT || k == Kind.FN && l != Kind.OPEN) .17f else 0f; if (!small || gap == .17f) x += gap * size }
                val b = node(n, size, small); parts += b to x; x += b.w; if (k != null) last = k; up = max(up, b.up); down = max(down, b.down) }
            return Box(max(0f, x), up, down) { px, py -> for ((b, dx) in parts) b.put(this, px + dx, py) } }
        private fun row(n: Node, size: Float, small: Boolean) = row(listOf(n), size, small)
        private fun kind(n: Node): Kind? = when (n) { is Node.Sym -> n.k; is Node.Script -> kind(n.base) ?: Kind.ORD; is Node.Big -> Kind.FN; is Node.Space -> null; none -> null; else -> Kind.ORD }
        private fun node(n: Node, size: Float, small: Boolean): Box { val axis = size * .26f; val thick = max(.8f, size * .052f); val little = max(7f, size * .7f)
            return when (n) {
                is Node.Sym -> glyphs(n.t, size); is Node.Text -> glyphs(n.t, size, n.bold); is Node.Space -> Box(n.w * size); is Node.Row -> row(n.l, size, small)
                is Node.Big -> if (n.t.length > 1) glyphs(n.t, size) else { val g = glyphs(n.t, size * if (small) 1.1f else n.scale); val shift = axis - (g.up - g.down) / 2; Box(g.w, g.up + shift, max(0f, g.down - shift)) { x, y -> g.put(this, x, y + shift) } }
                is Node.Frac -> { val s = if (small) little else size * .86f; val a = row(n.a, s, small); val b = row(n.b, s, small); val gap = size * .16f; val w = max(a.w, b.w) + size * .24f; val top = axis + thick / 2 + gap + a.down; val low = axis - thick / 2 - gap - b.up
                    Box(w + size * .1f, top + a.up, max(0f, b.down - low)) { x, y -> a.put(this, x + size * .05f + (w - a.w) / 2, y + top); b.put(this, x + size * .05f + (w - b.w) / 2, y + low); if (n.line) add(Op.Bar(x + size * .05f, y + axis, w, thick)) } }
                is Node.Root -> { val b = row(n.a, size, small); val up = max(b.up, size * .5f) + size * .16f; val down = b.down + size * .06f; val hook = size * .52f; val i = n.n?.let { row(it, max(6f, size * .55f), true) }; val lead = max(0f, (i?.w ?: 0f) - hook * .55f)
                    Box(lead + hook + b.w + size * .1f, max(up + thick, i?.let { it.up + up * .55f } ?: 0f), down) { px, y -> val x = px + lead
                        add(Op.Path(listOf(x + hook * .06f to y + (up - down) * .42f, x + hook * .24f to y + (up - down) * .5f, x + hook * .52f to y - down + thick, x + hook * .92f to y + up, x + hook + b.w + size * .08f to y + up), thick)); b.put(this, x + hook, y); i?.put?.invoke(this, px, y + up * .55f) } }
                is Node.Script -> { val b = node(n.base, size, small); val lower = n.sub?.let { row(it, little, true) }; val upper = n.sup?.let { row(it, little, true) }; val big = n.base as? Node.Big
                    if (big?.limits == true && !small) { val gap = size * .14f; val w = maxOf(b.w, lower?.w ?: 0f, upper?.w ?: 0f); val hi = b.up + gap + (upper?.down ?: 0f); val lo = b.down + gap + (lower?.up ?: 0f)
                        return Box(w, upper?.let { hi + it.up } ?: b.up, lower?.let { lo + it.down } ?: b.down) { x, y -> b.put(this, x + (w - b.w) / 2, y); upper?.let { it.put(this, x + (w - it.w) / 2, y + hi) }; lower?.let { it.put(this, x + (w - it.w) / 2, y - lo) } } }
                    var hi = max(size * .38f, b.up - little * .42f); var lo = max(size * .18f, b.down + little * .12f); if (upper != null) hi = max(hi, upper.down + size * .22f)
                    if (upper != null && lower != null) { val short = size * .16f - ((hi - upper.down) - (lower.up - lo)); if (short > 0) { hi += short / 2; lo += short / 2 } }
                    val dx = b.w + size * .04f; val tuck = if (big != null && !big.limits) size * .28f else 0f // under an integral's slant
                    Box(dx + max(upper?.w ?: 0f, (lower?.w ?: 0f) - tuck) + size * .03f, max(b.up, upper?.let { hi + it.up } ?: 0f), max(b.down, lower?.let { lo + it.down } ?: 0f)) { x, y -> b.put(this, x, y); upper?.put?.invoke(this, x + dx, y + hi); lower?.put?.invoke(this, x + dx - tuck, y - lo) } }
                is Node.Accent -> { val b = row(n.a, size, small); val vec = n.t == "→"; val g = glyphs(n.t, if (vec) size * .62f else size); val y0 = b.up + size * .08f + if (vec) g.down + size * .02f else -(g.up - size * .16f); val w = max(b.w, g.w)
                    Box(w, max(b.up, y0 + g.up), b.down) { x, y -> b.put(this, x + (w - b.w) / 2, y); g.put(this, x + (w - g.w) / 2 + size * .04f, y + y0) } }
                is Node.Line -> { val b = row(n.a, size, small); val y0 = if (n.over) b.up + size * .14f else -b.down - size * .14f; Box(b.w, if (n.over) y0 + thick else b.up, if (n.over) b.down else -y0 + thick) { x, y -> b.put(this, x, y); add(Op.Bar(x + size * .03f, y + y0, b.w - size * .03f, thick)) } }
                is Node.Fence -> fenced(n.l, row(n.a, size, small), n.r, size)
                is Node.Grid -> { val cells = n.rows.map { l -> l.map { row(it, size, small) } }; val cols = cells.maxOf { it.size }; if (cols == 0) return Box(); val widths = (0 until cols).map { c -> cells.maxOf { it.getOrNull(c)?.w ?: 0f } }; val gapX = size * if (n.left) .5f else .9f; val gapY = size * .36f
                    val ups = cells.map { l -> max(size * .7f, l.maxOfOrNull { it.up } ?: 0f) }; val downs = cells.map { l -> max(size * .2f, l.maxOfOrNull { it.down } ?: 0f) }; val total = ups.sum() + downs.sum() + gapY * (cells.size - 1); val top = axis + total / 2
                    val inner = Box(widths.sum() + gapX * (cols - 1), top, total - top) { px, py -> var y = py + top; cells.forEachIndexed { i, l -> y -= ups[i]; var x = px; l.forEachIndexed { j, b -> b.put(this, x + if (n.left) 0f else (widths[j] - b.w) / 2, y); x += widths[j] + gapX }; y -= downs[i] + gapY } }
                    if (n.open.isEmpty() && n.close.isEmpty()) inner else fenced(n.open, inner, n.close, size) }
            } }
        /** Brackets stretched to the height of what's inside. */
        private fun fenced(l: String, b: Box, r: String, size: Float): Box { val axis = size * .26f; val half = max(size * .5f, max(b.up - axis, b.down + axis) + size * .05f)
            fun end(t: String): Box { if (t.isEmpty()) return Box(size * .08f); val m = ruler.measure(t, size, false); val h = m.up + m.down; val k = max(1f, half * 2 / max(1f, abs(h))); val wide = min(1.35f, 1 + (k - 1) * .16f); val mid = (m.up - m.down) / 2
                return Box(m.w * wide, axis + h * k / 2, h * k / 2 - axis) { x, y -> add(Op.Glyphs(t, size, false, x, y + axis - mid * k, wide, k)) } }
            val a = end(l); val z = end(r); return Box(a.w + b.w + z.w, maxOf(a.up, b.up, z.up), maxOf(a.down, b.down, z.down)) { x, y -> a.put(this, x, y); b.put(this, x + a.w, y); z.put(this, x + a.w + b.w, y) } }
    }
}
