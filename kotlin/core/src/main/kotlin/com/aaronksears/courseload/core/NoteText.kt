package com.aaronksears.courseload.core

/** A selection, or a cursor when `start == end`. */
data class Sel(val start: Int, val end: Int = start) { val empty get() = start == end }
/** Text after a button or key changed it, and where the cursor goes. */
data class Typed(val text: String, val sel: Sel)

/**
 * What a note's Markdown means: which words are bold, italic or highlighted, and what each line is (ios/Core/NoteText.swift and the
 * website's lib/noteText.js, with the same rules and results). The reading view, the editor and its buttons all use this.
 */
object NoteText {
    /** Yellow is Obsidian's own ==highlight==. The others are saved as <mark style="background: ...">, which Obsidian shows in color too. */
    enum class Highlight(val hex: String) { YELLOW("#FFF3A3A6"), GREEN("#BBFABBA6"), BLUE("#ADCCFFA6"), PINK("#FFB8EBA6"), ORANGE("#FFB86CA6"), PURPLE("#D2B3FFA6");
        val label get() = name.lowercase()
        companion object {
            /** The closest of our colors to a <mark> tag's own, whoever wrote it. */
            fun from(attributes: String): Highlight {
                val s = attributes.lowercase(); entries.firstOrNull { it.label in s }?.let { return it }
                if ("cyan" in s) return BLUE; if ("red" in s) return PINK
                var h = Regex("#([0-9a-f]{6}|[0-9a-f]{3})").find(s)?.groupValues?.get(1) ?: return YELLOW
                if (h.length == 3) h = h.map { "$it$it" }.joinToString("")
                fun rgb(x: String) = x.toInt(16).let { listOf(it shr 16, it shr 8 and 255, it and 255) }
                val c = rgb(h); return entries.minBy { k -> rgb(k.hex.substring(1, 7)).zip(c).sumOf { (a, b) -> (a - b) * (a - b) } }
            }
        }
    }
    enum class Kind { BOLD, ITALIC, STRIKE, HIGHLIGHT, CODE, MATH, WIKI, EMBED, IMAGE, LINK, URL, ESC, COMMENT }
    sealed interface Style { data object Bold : Style; data object Italic : Style; data class Color(val c: Highlight) : Style }

    /** `from` to `to` is all of it with its marks; `a` to `b` is only the words. */
    data class Span(val kind: Kind, val from: Int, val to: Int, val a: Int, val b: Int, val color: Highlight? = null, val href: String? = null, val tag: Boolean = false) {
        /** Nothing inside is formatted. */
        val whole get() = kind in plain
        fun holds(s: Int, e: Int) = a <= s && e <= b
    }
    private val plain = setOf(Kind.CODE, Kind.MATH, Kind.WIKI, Kind.EMBED, Kind.IMAGE, Kind.URL, Kind.ESC, Kind.COMMENT)

    private val esc = Regex("""\\([!-/:-@\[-`{-~])"""); private val code = Regex("""(`+)([^`\n]+)\1(?!`)"""); private val math = Regex("""\$(?=\S)([^$\n]*[^\s$])\$(?!\d)""")
    private val comment = Regex("""%%[^\n]*?%%"""); private val mark = Regex("""<mark((?:\s[^>\n]*)?)>([^\n]*?)</mark>""", RegexOption.IGNORE_CASE)
    private val equals = Regex("""==(?=[^\s=])([^\n]*?[^\s=])=="""); private val strike = Regex("""~~(?=[^\s~])([^\n]*?[^\s~])~~""")
    private val url = Regex("""https?://[^\s<>)\]]*[^\s<>)\].,;:!?'"*=~_]"""); private val bold = Regex("""\*\*(?=[^\s*]|\*[^\s*])([^\n]*?\S)\*\*(?!\*)""")
    private val bold2 = Regex("""__(?=[^\s_])([^\n]*?\S)__(?!\w)"""); private val italic2 = Regex("""_(?=[^\s_])([^_\n]*[^\s_])_(?!\w)""")
    private val wiki = Regex("""(!?)\[\[([^]|\n]+)(\|[^]\n]*)?]]"""); private val link = Regex("""(!?)\[([^]\n]*)]\(([^)\s]+)\)""")
    private val web = Regex("^(https?://|mailto:)", RegexOption.IGNORE_CASE)

    private fun isWord(c: Char) = c in '0'..'9' || c in 'A'..'Z' || c in 'a'..'z' || c == '_'
    private fun isLetter(c: Char) = c == '\'' || c == '’' || c.isLetterOrDigit()

    private fun italicEnd(s: String, i: Int, end: Int): Int? {
        if (i + 1 >= end || s[i + 1] == '*' || s[i + 1].isWhitespace()) return null
        var j = i + 1
        while (j < end) { val c = s[j]
            if (c == '\n') return null
            if (c == '\\') { j += 2; continue }
            if (c == '*' && j + 1 < end && s[j + 1] == '*') { val k = s.indexOf("**", j + 2); j = (if (k < 0 || k + 2 > end) j else k) + 2; continue }
            if (c == '*' && !s[j - 1].isWhitespace()) return j
            j++ }
        return null
    }
    private fun spanAt(s: String, i: Int, end: Int): Span? {
        // Only what's inside the words around it counts, but the marks can see what comes before them.
        val part = if (end == s.length) s else s.substring(0, end)
        fun at(r: Regex) = r.matchAt(part, i)
        fun len(m: MatchResult, g: Int) = m.groups[g]?.value?.length ?: 0
        fun span(k: Kind, m: MatchResult, open: Int, close: Int) = Span(k, i, m.range.last + 1, i + open, m.range.last + 1 - close)
        val afterWord = i > 0 && isWord(s[i - 1])
        return when (s[i]) {
            '*' -> at(bold)?.let { span(Kind.BOLD, it, 2, 2) } ?: if (i + 1 < end && s[i + 1] == '*') null else italicEnd(s, i, end)?.let { Span(Kind.ITALIC, i, it + 1, i + 1, it) }
            '_' -> if (afterWord) null else at(bold2)?.let { span(Kind.BOLD, it, 2, 2) } ?: at(italic2)?.let { span(Kind.ITALIC, it, 1, 1) }
            '[', '!' -> { at(wiki)?.let { w -> val bang = len(w, 1); val label = len(w, 3); val named = bang == 0 && label > 1
                    return span(if (bang > 0) Kind.EMBED else Kind.WIKI, w, bang + 2 + if (named) len(w, 2) + 1 else 0, 2 + if (named) 0 else label) }
                val m = at(link)?.takeIf { len(it, 1) > 0 || len(it, 2) > 0 } ?: return null; val to = m.groupValues[3]
                span(if (len(m, 1) > 0) Kind.IMAGE else Kind.LINK, m, len(m, 1) + 1, to.length + 3).copy(href = to.takeIf { web.find(it) != null }) }
            'h' -> if (afterWord) null else at(url)?.let { span(Kind.URL, it, 0, 0).copy(href = it.value) }
            '<' -> at(mark)?.let { span(Kind.HIGHLIGHT, it, len(it, 1) + 6, 7).copy(color = Highlight.from(it.groupValues[1]), tag = true) }
            '=' -> at(equals)?.let { span(Kind.HIGHLIGHT, it, 2, 2).copy(color = Highlight.YELLOW) }
            '\\' -> at(esc)?.let { span(Kind.ESC, it, 1, 0) }
            '`' -> at(code)?.let { span(Kind.CODE, it, len(it, 1), len(it, 1)) }
            '$' -> at(math)?.let { span(Kind.MATH, it, 1, 1) }
            '%' -> at(comment)?.let { span(Kind.COMMENT, it, 0, 0) }
            '~' -> at(strike)?.let { span(Kind.STRIKE, it, 2, 2) }
            else -> null
        }
    }
    /** The formatting in one line, outermost first. */
    fun spans(line: String): List<Span> { val out = mutableListOf<Span>()
        fun scan(from: Int, end: Int) { var i = from; while (i < end) { val x = spanAt(line, i, end); if (x == null) { i++; continue }; out += x; if (!x.whole) scan(x.a, x.b); i = x.to } }
        scan(0, line.length); return out }

    /** The words of a line with the formatting around each, without the marks. */
    fun runs(line: String): List<Pair<String, List<Span>>> {
        val all = spans(line); val out = mutableListOf<Pair<String, List<Span>>>(); var n = 0
        fun add(a: Int, b: Int, inside: List<Span>) { if (b > a) out += line.substring(a, b) to inside }
        fun walk(from: Int, to: Int, inside: List<Span>) { var at = from
            while (n < all.size && all[n].from < to) { val x = all[n++]; add(at, x.from, inside)
                if (x.kind == Kind.ESC) add(x.a, x.b, inside) else if (x.kind == Kind.IMAGE && x.a == x.b) out += "Image" to inside + x
                else if (x.kind != Kind.COMMENT) { if (x.whole) add(x.a, x.b, inside + x) else walk(x.a, x.b, inside + x); if (x.kind == Kind.EMBED) out += " (in Obsidian)" to inside + x }
                at = x.to }
            add(at, to, inside) }
        walk(0, line.length, emptyList()); return out
    }

    // The formatting buttons

    private val prefix = Regex("""^\s*(?:>\s?)*(?:#{1,6} |[-*+] \[[ xX]] |[-*+] |\d+[.)] )?""")
    private class Piece(val from: Int, val line: String, var s: Int, var e: Int, val spans: List<Span>)
    private fun prefixLength(line: String) = prefix.find(line)?.value?.length ?: 0

    /** The parts of a selection to format: one per line, without list marks or the spaces at each end. */
    private fun pieces(t: String, start: Int, end: Int): List<Piece> {
        val out = mutableListOf<Piece>(); var from = lineStart(t, start)
        while (from <= end) { val to = lineEnd(t, from); val line = t.substring(from, to); var s = maxOf(start - from, prefixLength(line)); var e = minOf(end - from, line.length)
            while (s < e && line[s].isWhitespace()) s++; while (e > s && line[e - 1].isWhitespace()) e--
            val all = spans(line)
            // Selecting **word** with its marks is selecting the word.
            for (x in all) if (s < e && !x.whole && x.from <= s && e <= x.to) { s = maxOf(s, x.a); e = minOf(e, x.b) }
            out += Piece(from, line, s, e, all); from = to + 1 }
        return out
    }
    fun lineStart(t: String, at: Int) = if (at == 0) 0 else t.lastIndexOf('\n', at - 1) + 1
    fun lineEnd(t: String, at: Int) = t.indexOf('\n', at).let { if (it < 0) t.length else it }
    private fun kind(s: Style) = when (s) { Style.Bold -> Kind.BOLD; Style.Italic -> Kind.ITALIC; is Style.Color -> Kind.HIGHLIGHT }
    private fun marks(s: Style) = when (s) { Style.Bold -> "**" to "**"; Style.Italic -> "*" to "*"; is Style.Color -> if (s.c == Highlight.YELLOW) "==" to "==" else "<mark style=\"background: ${s.c.hex};\">" to "</mark>" }

    data class Active(val bold: Boolean, val italic: Boolean, val highlight: Highlight?)
    /** Which formatting the cursor or selection is in, to show the buttons pressed. */
    fun active(text: String, sel: Sel): Active {
        val list = pieces(text, sel.start, sel.end).let { l -> if (sel.empty) l.take(1).onEach { it.s = sel.start - it.from; it.e = it.s } else l.filter { it.s < it.e } }
        fun on(k: Kind) = list.isNotEmpty() && list.all { p -> p.spans.any { it.kind == k && it.holds(p.s, p.e) } }
        return Active(on(Kind.BOLD), on(Kind.ITALIC), if (on(Kind.HIGHLIGHT)) list[0].spans.last { it.kind == Kind.HIGHLIGHT && it.holds(list[0].s, list[0].e) }.color else null)
    }
    /** Bold, italic or a highlight color on or off for a selection, or for the word the cursor is in. */
    fun toggle(text: String, sel: Sel, style: Style): Typed {
        val (start, end) = sel; val caret = sel.empty; val (open, close) = marks(style); val color = (style as? Style.Color)?.c; val kind = kind(style); var list = pieces(text, start, end)
        if (caret) { val p = list[0]; val at = start - p.from; val first = prefixLength(p.line); p.s = at; p.e = at
            // Pressed twice with nothing typed between: take the empty marks away.
            var stars = 0; while (start - stars > 0 && text[start - stars - 1] == '*') stars++
            if (start >= open.length && text.startsWith(open, start - open.length) && text.startsWith(close, start) && (color != null || if (style == Style.Bold) stars != 1 else stars % 2 == 1))
                return Typed(text.removeRange(start - open.length, start + close.length), Sel(start - open.length))
            // At the end of bold words, Bold means "stop here": step past the marks. Again steps back in.
            for (x in p.spans) if (x.kind == kind && x.a != x.b && (color == null || x.color == color)) { if (at == x.b) return Typed(text, Sel(p.from + x.to)); if (at == x.to && (at >= p.line.length || !isLetter(p.line[at]))) return Typed(text, Sel(p.from + x.b)) }
            if (p.spans.none { it.kind == kind && it.holds(at, at) }) {
                while (p.s > first && isLetter(p.line[p.s - 1])) p.s--; while (p.e < p.line.length && isLetter(p.line[p.e])) p.e++
                if (p.s == p.e) return if (color != null) Typed(text, sel) else Typed(text.replaceRange(start, start, open + close), Sel(start + open.length)) }
            list = listOf(p)
        } else list = list.filter { it.s < it.e }
        if (list.isEmpty()) return Typed(text, sel)
        fun holder(p: Piece) = p.spans.firstOrNull { it.kind == kind && it.holds(p.s, p.e) }
        val off = list.all { p -> holder(p)?.let { color == null || it.color == color } ?: false }
        val edits = mutableListOf<Triple<Int, Int, String>>()
        for (p in list) { fun edit(a: Int, b: Int, s: String) { edits += Triple(p.from + a, p.from + b, s) }
            val h = holder(p)
            if (h != null) { if (off || color != null && h.color != color) { edit(h.from, h.a, if (off) "" else open); edit(h.b, h.to, if (off) "" else close) }; continue }
            // Half of something else can't be formatted: take all of it.
            var moved = true
            while (moved) { moved = false; for (x in p.spans) { if (x.to <= p.s || p.e <= x.from || p.s <= x.from && x.to <= p.e || x.holds(p.s, p.e) && !x.whole) continue; p.s = minOf(p.s, x.from); p.e = maxOf(p.e, x.to); moved = true } }
            edit(p.s, p.s, open); for (x in p.spans) if (x.kind == kind && x.from >= p.s && x.to <= p.e) { edit(x.from, x.a, ""); edit(x.b, x.to, "") }; edit(p.e, p.e, close) }
        val order = edits.sortedBy { it.first }; val out = StringBuilder(); var at = 0
        for ((a, b, s) in order) { out.append(text, at, maxOf(at, a)).append(s); at = maxOf(at, b) }; out.append(text, at, text.length)
        /** `after`: a mark added right here ends up before the cursor. */
        fun move(pos: Int, after: Boolean) = pos + order.filterNot { it.first > pos || it.first == pos && !after }.sumOf { it.third.length - (minOf(it.second, pos) - it.first) }
        if (caret) return Typed(out.toString(), Sel(move(start, start == list[0].from + list[0].s)))
        return Typed(out.toString(), Sel(move(list[0].from + list[0].s, true), move(list.last().from + list.last().e, false)))
    }

    /** Where the character before `at` starts: an emoji is two. */
    private fun before(s: String, at: Int): Int { val b = java.text.BreakIterator.getCharacterInstance(); b.setText(s); return b.preceding(at).coerceAtLeast(0) }
    /** A colored highlight's tags are hidden while you type, so deleting has to step over them, and has to take them along with the last letter. The part to delete, or null when plain deleting is right. */
    fun deleteNearTags(text: String, at: Int): Sel? {
        val from = lineStart(text, at); val line = text.substring(from, lineEnd(text, at)); val tags = spans(line).filter { it.tag }; var p = at - from; var moved = true
        while (moved) { moved = false; for (x in tags) { val to = if (p > x.from && p <= x.a) x.from else if (p > x.b && p <= x.to) x.b else p; if (to != p) { p = to; moved = true }; if (x.a == x.b && p == x.b) return Sel(from + x.from, from + x.to) } }
        var a = p - 1; var b = p; var emptied = false; if (p in 1..line.length) a = before(line, p)
        for (x in tags.reversed()) if (x.a == a && x.b == b) { a = x.from; b = x.to; emptied = true }
        return if (p == at - from && !emptied) null else Sel(maxOf(0, from + a), from + b)
    }

    // Lines

    data class Item(val depth: Int, val number: Int?, val checked: Boolean?, val text: String, val line: Int)
    sealed interface Block {
        data class Heading(val level: Int, val text: String) : Block; data class Para(val text: String) : Block; data class Listed(val items: List<Item>) : Block; data class Code(val text: String) : Block; data object Rule : Block
        data class Quote(val title: String?, val inside: List<Block>) : Block; data class Table(val head: List<String>, val rows: List<List<String>>) : Block
    }
    private val item = Regex("""^(\s*)(?:[-*+]|(\d+)[.)])\s+(?:\[([ xX])]\s+)?(.*)$"""); private val heading = Regex("""^\s{0,3}(#{1,6})\s+(.*?)\s*#*$""")
    private val rule = Regex("""^\s*([-*_])(?:\s*\1){2,}\s*$"""); private val fence = Regex("""^\s*(`{3,}(?!.*`)|~{3,})""")
    private val divider = Regex("""^\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*$"""); private val callout = Regex("""^\[!([\w-]+)][-+]?\s*(.*)$""")

    /** A block of code, from its opening line to its closing one. One that's never closed runs to the end. */
    class Fence(val from: Int, val to: Int, val closed: Boolean)
    fun fences(lines: List<String>): List<Fence> { val out = mutableListOf<Fence>(); var mark = ""; var at = -1
        lines.forEachIndexed { i, l -> val m = fence.find(l)?.groupValues?.get(1); if (at >= 0) { if (m != null && l.trim().startsWith(mark)) { out += Fence(at, i, true); at = -1 } } else if (m != null) { mark = m; at = i } }
        if (at >= 0) out += Fence(at, lines.size - 1, false); return out }

    private val front = Regex("""\A\uFEFF?---[ \t]*\n[\s\S]*?\n---[ \t]*(?=\n|\z)"""); private val hidden = Regex("""%%[\s\S]*?%%""")
    /** A note as blocks to show. List items know their line in the note, so a checkbox can be ticked while reading. */
    fun blocks(md: String): List<Block> { var t = md.replace("\r\n", "\n"); for (r in listOf(front, hidden)) t = r.replace(t) { m -> if ('\n' in m.value) "\n".repeat(m.value.count { it == '\n' }) else m.value }
        return blocks(t.split("\n").mapIndexed { i, s -> s to i }, 0) }
    private fun blocks(rows: List<Pair<String, Int>>, deep: Int): List<Block> {
        val out = mutableListOf<Block>(); var para: String? = null; val list = mutableListOf<Item>(); val indents = mutableListOf<Int>(); var gap = false
        fun endPara() { para?.let { out += Block.Para(it) }; para = null }
        fun endList() { if (list.isNotEmpty()) { out += Block.Listed(list.toList()); list.clear(); indents.clear() } }
        fun close() { endPara(); endList() }
        fun cells(l: String) = l.trim().replace("\\|", "\u0001").removePrefix("|").removeSuffix("|").split("|").map { it.trim().replace('\u0001', '|') }
        var i = 0
        while (i < rows.size) { val (t, line) = rows[i]; val f = fence.find(t)?.groupValues?.get(1); val h = heading.find(t); val m = item.find(t)
            if (f != null) { close(); val body = mutableListOf<String>(); i++; while (i < rows.size && !rows[i].first.trim().startsWith(f)) body += rows[i++].first; out += Block.Code(body.joinToString("\n")) }
            else if (t.isBlank()) { endPara(); gap = true }
            else if (h != null) { close(); out += Block.Heading(h.groupValues[1].length, h.groupValues[2]) }
            else if (rule.containsMatchIn(t)) { close(); out += Block.Rule }
            else if (t.trim().startsWith(">") && deep < 20) { close(); val inner = mutableListOf<Pair<String, Int>>(); while (i < rows.size && rows[i].first.trim().startsWith(">")) { inner += rows[i].first.replace(Regex("^\\s*> ?"), "") to rows[i].second; i++ }; i--
                val c = callout.find(inner[0].first); out += if (c != null) Block.Quote(c.groupValues[2].ifEmpty { c.groupValues[1].lowercase().replaceFirstChar(Char::uppercase) }, blocks(inner.drop(1), deep + 1)) else Block.Quote(null, blocks(inner, deep + 1)) }
            else if (m != null) { endPara(); val w = m.groupValues[1].sumOf { (if (it == '\t') 4 else 1).toInt() }; while (indents.isNotEmpty() && w < indents.last()) indents.removeAt(indents.lastIndex); if (indents.isEmpty() || w > indents.last()) indents += w
                gap = false; list += Item(indents.size - 1, m.groups[2]?.value?.toIntOrNull(), m.groups[3]?.value?.let { it != " " }, m.groupValues[4], line) }
            else if ('|' in t && i + 1 < rows.size && '|' in rows[i + 1].first && divider.containsMatchIn(rows[i + 1].first)) { close(); val head = cells(t); val body = mutableListOf<List<String>>(); i += 2
                while (i < rows.size && '|' in rows[i].first) { val c = cells(rows[i++].first); body += head.indices.map { c.getOrElse(it) { "" } } }; i--; out += Block.Table(head, body) }
            else if (list.isNotEmpty() && (!gap || t.startsWith("  ") || t.startsWith("\t"))) list[list.lastIndex] = list.last().let { it.copy(text = it.text + "\n" + t.trim()) }
            else { endList(); para = para?.let { it + "\n" + t.trim() } ?: t.trim() }
            i++ }
        close(); return out
    }
    private val box = Regex("""^([\s>]*(?:[-*+]|\d+[.)])\s+\[)([ xX])]""")
    /** Ticks or unticks the checklist item on a line of the note. */
    fun toggleTask(text: String, line: Int): String { val lines = text.split("\n").toMutableList(); val l = lines.getOrNull(line) ?: return text; val m = box.find(l)?.groups?.get(2) ?: return text
        lines[line] = l.replaceRange(m.range, if (m.value == " ") "x" else " "); return lines.joinToString("\n") }
}

/** The list and heading buttons, and what Return does in a list. */
object NoteMarkdown {
    enum class Tool { HEADING, BULLET, NUMBER, TASK }
    private val anyLine = Regex("""^(\s*)(?:#{1,6} |- \[[ xX]] |[-*+] |\d+[.)] )""")
    private val marks = mapOf(Tool.HEADING to Regex("^#{1,6} "), Tool.NUMBER to Regex("""^\s*\d+[.)] """), Tool.TASK to Regex("""^\s*- \[[ xX]] """), Tool.BULLET to Regex("""^\s*[-*+] (?!\[[ xX]] )"""))
    fun format(text: String, sel: Sel, tool: Tool): Typed {
        val from = NoteText.lineStart(text, sel.start); val to = NoteText.lineEnd(text, sel.end); val lines = text.substring(from, to).split("\n"); val used = lines.filter { it.isNotBlank() }; val has = marks.getValue(tool)
        val off = used.isNotEmpty() && used.all { has.containsMatchIn(it) }; var n = 0
        val next = lines.joinToString("\n") { l -> if (l.isBlank() && lines.size > 1) return@joinToString l; val bare = anyLine.replace(l, "$1"); if (off) return@joinToString bare; n++
            val indent = if (tool == Tool.HEADING) "" else bare.takeWhile { it == ' ' || it == '\t' }; indent + when (tool) { Tool.HEADING -> "## "; Tool.NUMBER -> "$n. "; Tool.TASK -> "- [ ] "; Tool.BULLET -> "- " } + bare.dropWhile { it == ' ' || it == '\t' } }
        val out = text.substring(0, from) + next + text.substring(to)
        return Typed(out, if (sel.empty) Sel(maxOf(from, sel.start + next.length - (to - from))) else Sel(from, from + next.length))
    }
    private val listLine = Regex("""^(\s*)(- \[[ xX]] |[-*+] |(\d+)([.)]) )(.*)$""")
    /** Return at the end of a list line starts the next item; on an empty item it ends the list. Null = a plain Return. */
    fun continueList(text: String, at: Int): Typed? { val from = NoteText.lineStart(text, at); val m = listLine.find(text.substring(from, at)) ?: return null
        if (m.groupValues[5].isBlank()) return Typed(text.removeRange(from, at), Sel(from))
        val old = m.groupValues[2]; val n = m.groups[3]?.value?.toIntOrNull(); val add = "\n" + m.groupValues[1] + if (old.startsWith("- [")) "- [ ] " else if (n != null) "${n + 1}${m.groupValues[4]} " else old
        return Typed(text.replaceRange(at, at, add), Sel(at + add.length)) }
    /** Where the cursor belongs after the text around it changed somewhere else. */
    fun moveCursor(before: String, after: String, at: Int): Int { var same = 0; while (same < at && same < after.length && before[same] == after[same]) same++; return if (same == at) at else maxOf(same, after.length - (before.length - at)) }
}

/** Inline code and formulas in a note: `code` and $formula$, written the same way Obsidian does (ios/Core/NoteMarks.swift). */
object NoteMarks {
    private fun mark(k: NoteText.Kind) = if (k == NoteText.Kind.CODE) '`' else '$'
    /** A formula on a line, with both pairs of marks when it's written $$like this$$. */
    fun whole(x: NoteText.Span, line: String) = if (x.kind == NoteText.Kind.MATH && x.from > 0 && x.to < line.length && line[x.from - 1] == '$' && line[x.to] == '$') Sel(x.from - 1, x.to + 1) else Sel(x.from, x.to)
    /** `a` to `b` is what's between the marks; they're equal in an empty pair. */
    data class Pair(val from: Int, val a: Int, val b: Int, val to: Int)
    /** The code or formula around the cursor. */
    fun around(text: String, sel: Sel, k: NoteText.Kind): Pair? {
        if (block(text, sel.start) != null) return null; val o = NoteText.lineStart(text, sel.start); val line = text.substring(o, NoteText.lineEnd(text, sel.start)); val s = sel.start - o; val e = sel.end - o; if (e > line.length) return null
        for (x in NoteText.spans(line)) if (x.kind == k) { val w = whole(x, line); if (if (sel.empty) w.start < s && s < w.end else w.start <= s && e <= w.end) return Pair(o + w.start, o + x.a, o + x.b, o + w.end) }
        fun at(i: Int) = line.getOrNull(i) == mark(k)
        return if (sel.empty && at(s - 1) && at(s) && !at(s - 2) && !at(s + 1)) Pair(o + s - 1, o + s, o + s, o + s + 1) else null
    }
    /** Turns code or a formula on for the selection, or off when it already is. Nothing selected starts an empty pair. */
    fun toggle(text: String, sel: Sel, k: NoteText.Kind): Typed {
        val code = k == NoteText.Kind.CODE; val m = mark(k); val same = Typed(text, sel)
        block(text, sel.start)?.let { b -> return if (code && b.close != null && sel.end <= b.close.end) unblock(text, sel) ?: same else same }
        around(text, sel, k)?.let { x -> val n = x.b - x.a; return Typed(text.replaceRange(x.from, x.to, text.substring(x.a, x.b)), Sel(x.from + (sel.start - x.a).coerceIn(0, n), x.from + (sel.end - x.a).coerceIn(0, n))) }
        var a = sel.start; var b = sel.end; while (a < b && text[a].isWhitespace()) a++; while (b > a && text[b - 1].isWhitespace()) b--
        if (a == b) return Typed(text.replaceRange(sel.start, sel.start, "$m$m"), Sel(sel.start + 1)); if ('\n' in text.substring(a, b)) return several(text, a, b, code)
        // Take in any it overlaps, so no half pair is left behind.
        val o = NoteText.lineStart(text, a); val line = text.substring(o, NoteText.lineEnd(text, a)); for (x in NoteText.spans(line)) if (x.kind == k) { val w = whole(x, line); if (o + w.start < b && o + w.end > a) { a = minOf(a, o + w.start); b = maxOf(b, o + w.end) } }
        val new = m + text.substring(a, b).replace("$m", "") + m; return if (new.length == 2) same else Typed(text.replaceRange(a, b, new), Sel(a, a + new.length))
    }
    /** Several lines: a block of code, or a formula on each line. */
    private fun several(t: String, a: Int, b: Int, code: Boolean): Typed { val from = NoteText.lineStart(t, a); val to = NoteText.lineEnd(t, b); var lines = t.substring(from, to).split("\n")
        lines = if (code) listOf("```") + lines + "```" else { val on = lines.all { val x = it.trim(); x.isEmpty() || x.length > 2 && x.startsWith("$") && x.endsWith("$") }; lines.map { l -> val x = l.trim(); if (x.isEmpty()) l else if (on) x.drop(1).dropLast(1) else "$" + x.replace("$", "") + "$" } }
        val new = lines.joinToString("\n"); return Typed(t.replaceRange(from, to, new), Sel(from, from + new.length)) }
    /** Typing the closing mark when it's already there steps past it. */
    fun stepsPast(text: String, at: Int, typed: String): Boolean { if (typed != "`" && typed != "$") return false; val x = around(text, Sel(at), if (typed == "`") NoteText.Kind.CODE else NoteText.Kind.MATH) ?: return false; return x.b == at && x.a < x.b && x.to == at + 1 }
    /** Deleting the first mark of an empty pair takes both. */
    fun emptyPair(text: String, at: Int): Sel? = listOf(NoteText.Kind.CODE, NoteText.Kind.MATH).firstNotNullOfOrNull { k -> around(text, Sel(at), k)?.takeIf { it.a == it.b }?.let { Sel(it.from, it.from + 2) } }

    class Block(val range: Sel, val open: Sel, val close: Sel?)
    /** The block of code the cursor is in, its ``` lines included. `range` leaves out the last line's own ending. */
    fun block(text: String, at: Int): Block? { if ("```" !in text && "~~~" !in text) return null; val lines = text.split("\n"); val n = (0 until at).count { text[it] == '\n' }; val f = NoteText.fences(lines).firstOrNull { n in it.from..it.to } ?: return null
        val starts = lines.runningFold(0) { s, l -> s + l.length + 1 }; fun line(i: Int) = Sel(starts[i], starts[i] + lines[i].length)
        return Block(Sel(starts[f.from], line(f.to).end), line(f.from), if (f.closed) line(f.to) else null) }
    /** Return in a block: after the opening ``` it adds the closing one, and inside it keeps the line's indent. */
    fun newLine(text: String, at: Int): Typed? { val b = block(text, at) ?: return null
        // Text already below stays out of the new block.
        if (b.close == null && at == b.open.end) return Typed(text.replaceRange(at, at, "\n\n" + text.substring(b.open.start, b.open.end).trim().takeWhile { it == '`' || it == '~' }), Sel(at + 1))
        if (b.close != null && at >= b.close.start) return Typed(text.replaceRange(at, at, "\n"), Sel(at + 1))
        val indent = if (at <= b.open.end) "" else text.substring(NoteText.lineStart(text, at), at).takeWhile { it == ' ' || it == '\t' }; return Typed(text.replaceRange(at, at, "\n$indent"), Sel(at + 1 + indent.length)) }
    /** Typing the closing ``` just above the one that was added: the two become one. */
    fun closes(text: String, at: Int, typed: String): Typed? { if (typed != "`") return null; val b = block(text, at) ?: return null; val c = b.close ?: return null; val from = NoteText.lineStart(text, at); val to = NoteText.lineEnd(text, at)
        if (to + 1 != c.start || from <= b.open.start || at != to || text.substring(from, to).trim() != "``" || text.substring(c.start, c.end).trim() != "```") return null
        return Typed(text.removeRange(from, to + 1), Sel(c.end - (to + 1 - from))) }
    /** Takes a block's ``` lines away, leaving what was in it. */
    private fun unblock(text: String, sel: Sel): Typed? { val b = block(text, sel.start) ?: return null; val c = b.close ?: return null; val a = b.open.end + 1; val inside = if (a < c.start) text.substring(a, c.start - 1) else ""; val n = inside.length; val s = (sel.start - a).coerceIn(0, n); val e = (sel.end - a).coerceIn(s, n)
        return Typed(text.replaceRange(b.range.start, b.range.end, inside), Sel(b.range.start + s, b.range.start + e)) }
}
