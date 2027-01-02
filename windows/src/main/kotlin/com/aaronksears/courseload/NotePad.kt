package com.aaronksears.courseload

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.focus.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.input.key.*
import androidx.compose.ui.input.pointer.*
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.core.NoteText.Kind
import com.aaronksears.courseload.frost.NoteTools
import com.aaronksears.courseload.look.*
import kotlin.math.max

/** What's being written, and where the cursor is. The formatting buttons reach it through here. */
internal class PadTools : NoteTools() {
    var value by mutableStateOf(TextFieldValue("")); var changed: (String) -> Unit = {}; val focus = FocusRequester(); var focused by mutableStateOf(false); var leave: () -> Unit = {}
    val sel get() = Sel(value.selection.min, value.selection.max)
    fun become(r: Typed) { val new = r.text != value.text; value = TextFieldValue(r.text, TextRange(r.sel.start, r.sel.end)); if (new) changed(r.text); look() }
    private fun change(f: (String, Sel) -> Typed) { become(f(value.text, sel)); focus() }
    override fun style(s: NoteText.Style) = change { t, x -> NoteText.toggle(t, x, s) }
    override fun line(k: NoteMarkdown.Tool) = change { t, x -> NoteMarkdown.format(t, x, k) }
    override fun mark(k: Kind) = change { t, x -> NoteMarks.toggle(t, x, k) }
    override fun focus() { runCatching { focus.requestFocus() } }
    override fun done() = leave()
    fun look() { val t = value.text; val s = sel; val a = NoteText.lineStart(t, s.start); val b = NoteText.lineEnd(t, s.end); on = NoteText.active(t.substring(a, b), Sel(s.start - a, s.end - a)); code = NoteMarks.around(t, s, Kind.CODE) != null || NoteMarks.block(t, s.start) != null; formula = if (!focused) null else NoteMarks.around(t, s, Kind.MATH)?.let { t.substring(it.a, it.b) } }
    /** New text from somewhere else, such as Obsidian: the cursor stays by the same words. */
    fun show(t: String) { val old = value.text; if (t == old || value.composition != null && focused) return; val s = sel; val a = NoteMarkdown.moveCursor(old, t, s.start).coerceIn(0, t.length); value = TextFieldValue(t, TextRange(a, max(a, NoteMarkdown.moveCursor(old, t, s.end).coerceIn(0, t.length)))); look() }
    /** What Return, Backspace and a second mark do in lists, code and highlights. */
    fun typed(new: TextFieldValue) { val old = value.text; val s = sel; val now = new.text
        if (now == old) { var v = new; val at = new.selection
            if (at.collapsed && at.start != value.selection.start) { val from = NoteText.lineStart(now, at.start); val line = now.substring(from, NoteText.lineEnd(now, at.start)); val ahead = at.start > value.selection.start // never stop inside a highlight's hidden tag
                for (x in NoteText.spans(line)) if (x.tag) for ((p, q) in listOf(x.from to x.a, x.b to x.to)) if (at.start - from > p && at.start - from < q) v = new.copy(selection = TextRange(from + if (ahead) q else p)) }
            value = v; look(); return }
        if (s.empty && s.start <= old.length) { val at = s.start; val grew = now.length - old.length
            if (grew == 1 && now.startsWith(old.substring(0, at)) && now.endsWith(old.substring(at))) { val c = now[at].toString()
                val r = if (NoteMarks.stepsPast(old, at, c)) Typed(old, Sel(at + 1)) else NoteMarks.closes(old, at, c) ?: if (c == "\n") NoteMarks.newLine(old, at) ?: NoteMarkdown.continueList(old, at) else null
                if (r != null) return become(r) }
            else if (grew < 0 && at + grew >= 0 && old.removeRange(at + grew, at) == now) { val cut = NoteText.deleteNearTags(old, at) ?: if (grew == -1) NoteMarks.emptyPair(old, at) else null
                if (cut != null && old.removeRange(cut.start, cut.end) != now) return become(Typed(old.removeRange(cut.start, cut.end), Sel(cut.start))) } }
        value = new; changed(now); look() }
}

/** A note as it's shown: the text with its marks hidden and its formulas in place, and how places in one match the other. */
internal class Dressed(val text: AnnotatedString, val there: IntArray, val back: IntArray, val art: List<Art>) : OffsetMapping {
    sealed interface Art { class Dot(val at: Int, val box: Boolean?, /** In the note itself. */ val source: Int) : Art; class Math(val at: Int, val drawing: MathText.Drawing) : Art; class Code(val from: Int, val to: Int) : Art }
    override fun originalToTransformed(offset: Int) = there[offset.coerceIn(0, there.lastIndex)]
    override fun transformedToOriginal(offset: Int) = back[offset.coerceIn(0, back.lastIndex)]
}

private val lines = object : LinkedHashMap<String, List<NoteText.Span>>(256, .75f, true) { override fun removeEldestEntry(e: MutableMap.MutableEntry<String, List<NoteText.Span>>?) = size > 1500 }
private fun spans(line: String) = lines.getOrPut(line) { NoteText.spans(line) }
private val title = Regex("^(#{1,6}) "); private val item = Regex("""^(\s*(?:>\s?)*)([-*+] \[([ xX])] |[-*+] |\d+[.)] )"""); private val quote = Regex("""^\s*>[\s>]*(?:\[![\w-]+][-+]?)?""")

/** `big` is the text's size in pixels, `room` the width there is, and `caret` what's selected while you're writing. The same looks as android's NoteEdit.kt. */
internal fun dress(t: String, caret: Sel?, h: Hues, big: Float, room: Float, pen: MathPen, one: Density): Dressed { val gone = BooleanArray(t.length); val swap = HashMap<Int, Triple<Int, String, SpanStyle>>(); val looks = ArrayList<Triple<Int, Int, SpanStyle>>(); val art = ArrayList<(IntArray) -> Dressed.Art>(); val paragraphs = ArrayList<Triple<Int, Int, ParagraphStyle>>()
    val rows = t.split("\n"); val fences = if ("```" in t || "~~~" in t) NoteText.fences(rows) else emptyList(); var at = 0; val dim = SpanStyle(h.quiet); fun Float.px() = with(one) { toSp() }
    fun touched(a: Int, b: Int) = caret != null && caret.start <= b && caret.end >= a
    rows.forEachIndexed { n, line -> val o = at; at += line.length + 1; fun put(s: SpanStyle, a: Int, b: Int) { if (b > a) looks += Triple(o + a, o + b, s) }; fun hide(a: Int, b: Int) { for (i in a until b) gone[o + i] = true }
        var scale = 1f; var first = 0f; var rest = 0f; var extra = 0f; val mono = SpanStyle(fontFamily = FontFamily.Monospace, fontSize = (big * .9f).px())
        val f = fences.firstOrNull { n in it.from..it.to }
        if (f != null) { val edge = n == f.from || n == f.to && f.closed; first = big * .9f; rest = first; put(mono.copy(fontSize = (big * if (edge) .75f else .87f).px()), 0, line.length)
            if (edge) { put(dim, 0, line.length); val from = rows.take(f.from).sumOf { it.length + 1 }; if (!touched(from, from + (f.from..f.to).sumOf { rows[it].length + 1 } - 1)) { val marks = line.length - line.dropWhile { it == ' ' || it == '`' || it == '~' }.length; if (marks < line.length) hide(0, marks) else put(SpanStyle(Color.Transparent), 0, marks) } }
            if (n == f.from) { val end = (f.from..f.to).sumOf { rows[it].length + 1 } + o - 1; art += { m -> Dressed.Art.Code(m[o], m[minOf(end, t.length)]) } } }
        else { val heading = title.find(line); val li = item.find(line)
            if (heading != null) { val level = heading.groupValues[1].length; scale = if (level == 1) 1.45f else if (level == 2) 1.25f else 1.1f; put(SpanStyle(fontWeight = FontWeight.Bold, fontSize = (big * scale).px()), 0, line.length); if (touched(o, o + line.length)) put(dim, 0, level + 1) else hide(0, level + 1) }
            else if (li != null) { val m = li.groups[2]!!.range; val b = li.groups[3]?.value; val end = m.last + 1; val lead = m.first * big * .28f; val number = line[m.first].isDigit(); rest = lead + big * if (number) .62f * (end - m.first) - .1f else if (b == null) .95f else 1.6f
                if (!number && (caret != null && !caret.empty || !touched(o + m.first, o + end - 1))) { put(dim, 0, m.first); val w = big * if (b == null) .95f else 1.6f; swap[o + m.first] = Triple(o + end, "\u2007", SpanStyle(letterSpacing = (w - big * .63f).px())); art += { x -> Dressed.Art.Dot(x[o + m.first], b?.let { it != " " }, o + m.first) }; if (b != null && b != " ") put(dim.copy(textDecoration = TextDecoration.LineThrough), end, line.length) } else put(dim, 0, end) }
            else quote.find(line)?.let { put(dim, 0, it.value.length) }
            for (x in spans(line)) { val open = touched(o + x.from, o + x.to); val tint = h.ink.copy(.09f)
                when (x.kind) { Kind.BOLD -> put(SpanStyle(fontWeight = FontWeight.Bold), x.a, x.b); Kind.ITALIC -> put(SpanStyle(fontStyle = FontStyle.Italic), x.a, x.b); Kind.STRIKE -> put(SpanStyle(textDecoration = TextDecoration.LineThrough), x.a, x.b); Kind.HIGHLIGHT -> put(SpanStyle(background = (x.color ?: NoteText.Highlight.YELLOW).fill(h.dark)), x.a, x.b)
                    Kind.CODE -> put(mono.copy(background = tint), if (open) x.from else x.a, if (open) x.to else x.b)
                    Kind.MATH -> { val w = NoteMarks.whole(x, line); val source = line.substring(x.a, x.b); val d = if (touched(o + w.start, o + w.end)) null else MathText.draw(source, big * scale * 1.12f, pen, room * .88f)
                        if (d != null) { swap[o + w.start] = Triple(o + w.end, "\u2007", SpanStyle(letterSpacing = max(0f, d.w * d.scale + big * .2f - big * .63f).px())); extra = max(extra, max(d.up * d.scale - big * 1.05f, d.down * d.scale - big * .38f)); art += { m -> Dressed.Art.Math(m[o + w.start], d) } } else { put(mono.copy(background = tint), w.start, w.end); put(dim, w.start, x.a); put(dim, x.b, w.end) }; continue }
                    Kind.WIKI, Kind.LINK, Kind.URL, Kind.IMAGE -> put(SpanStyle(h.onChosen), x.a, x.b); Kind.EMBED, Kind.COMMENT -> { put(dim, x.from, x.to); continue }; Kind.ESC -> {} }
                if (x.tag || !open) { hide(x.from, x.a); hide(x.b, x.to) } else { put(dim, x.from, x.a); put(dim, x.b, x.to) } } }
        paragraphs += Triple(o, at, ParagraphStyle(lineHeight = (big * (if (scale > 1) scale * 1.42f else 1.5f) + max(0f, extra) * 2).px(), lineHeightStyle = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.None), textIndent = TextIndent(first.px(), rest.px()))) }
    // A line break becomes a very wide space, and each line is a paragraph of its own. That's what lets lines hang under their bullets.
    val out = StringBuilder(); val there = IntArray(t.length + 2); val back = ArrayList<Int>(t.length + 2); val extras = ArrayList<Triple<Int, Int, SpanStyle>>(); val wide = SpanStyle(letterSpacing = (big * 400).px()); var i = 0
    while (i <= t.length) { val s = swap[i]
        if (s != null) { val a = out.length; for (k in i until s.first) there[k] = a; back += i; out.append(s.second); extras += Triple(a, out.length, s.third); i = s.first; continue }
        there[i] = out.length
        if (i == t.length || t[i] == '\n') { extras += Triple(out.length, out.length + 1, wide); out.append(' '); back += i } else if (!gone[i]) { out.append(t[i]); back += i }; i++ }
    there[t.length + 1] = out.length; back += t.length
    val text = buildAnnotatedString { append(out.toString()); for ((a, b, p) in paragraphs) addStyle(p, there[a], there[minOf(b, t.length + 1)]); for ((a, b, s) in looks) if (there[b] > there[a]) addStyle(s, there[a], there[b]); for ((a, b, s) in extras) addStyle(s, a, b) }
    return Dressed(text, there.copyOf(t.length + 1), back.toIntArray(), art.map { it(there) }) }

/** A note's text. It's Markdown underneath, the same as in Obsidian, but shows bold as bold, bullets as bullets and formulas as formulas; the marks appear only where the cursor is. */
@OptIn(ExperimentalComposeUiApi::class)
@Composable internal fun NotePad(text: String, tools: PadTools, scroll: ScrollState = rememberScrollState(), foot: Dp = 84.dp, changed: (String) -> Unit) { val h = hue; val faces = LocalFaces.current; val one = LocalDensity.current; val focusing = LocalFocusManager.current
    tools.changed = changed; tools.leave = { focusing.clearFocus() }; LaunchedEffect(text) { tools.show(text) }
    var wide by remember { mutableIntStateOf(0) }; var layout by remember { mutableStateOf<TextLayoutResult?>(null) }; val big = with(one) { 16.sp.toPx() }; val v = tools.value
    val shown = remember(v.text, v.selection, tools.focused, h, wide, big) { dress(v.text, if (tools.focused) tools.sel else null, h, big, if (wide > 100) wide.toFloat() else 600f, faces.math, one) }; val now by rememberUpdatedState(shown)
    fun box(p: Offset): Dressed.Art.Dot? { val l = layout ?: return null; return now.art.firstOrNull { a -> a is Dressed.Art.Dot && a.box != null && a.at < l.layoutInput.text.length && l.getCursorRect(a.at).let { r -> p.x > r.left - 4 && p.x < r.left + big * 1.5f && p.y > r.top - 2 && p.y < r.bottom + 2 } } as? Dressed.Art.Dot }
    DisposableEffect(tools) { onDispose { if (tools.focused) { tools.focused = false; Typing.count-- } } }
    Box(Modifier.fillMaxSize().verticalScroll(scroll).pointerInput(Unit) { awaitPointerEventScope { while (true) { val e = awaitPointerEvent(); if (e.type == PointerEventType.Press && !e.changes[0].isConsumed) tools.focus() } } }) {
        BasicTextField(v, tools::typed, Modifier.fillMaxWidth().padding(start = 26.dp, end = 26.dp, top = 18.dp, bottom = foot).focusRequester(tools.focus).onFocusChanged { if (tools.focused != it.isFocused) Typing.count += if (it.isFocused) 1 else -1; tools.focused = it.isFocused; tools.look() }.onSizeChanged { wide = it.width }.semantics { contentDescription = "Note" }
            .onPreviewKeyEvent { e -> if (e.type != KeyEventType.KeyDown || !(e.isCtrlPressed || !Pc.windows && e.isMetaPressed) || e.isAltPressed) false else when (e.key) { Key.B -> { tools.style(NoteText.Style.Bold); true }; Key.I -> { tools.style(NoteText.Style.Italic); true }; Key.H -> if (e.isShiftPressed) { tools.style(NoteText.Style.Color(NoteText.Highlight.YELLOW)); true } else false; Key.E -> { tools.mark(Kind.CODE); true }; Key.M -> if (e.isShiftPressed) { tools.mark(Kind.MATH); true } else false; else -> false } }
            .pointerInput(Unit) { awaitPointerEventScope { while (true) { val e = awaitPointerEvent(PointerEventPass.Initial); if (e.type == PointerEventType.Press && e.buttons.isPrimaryPressed) box(e.changes[0].position)?.let { d -> e.changes.forEach { it.consume() }; val t = tools.value.text; tools.become(Typed(NoteText.toggleTask(t, t.substring(0, d.source).count { it == '\n' }), tools.sel)) } } } }
            .drawBehind { layout?.let { paint(it, shown, h, big, faces) } },
            textStyle = words(faces.text, 16.0, 400, h.ink, tight = 0.0).copy(lineHeight = TextUnit.Unspecified), cursorBrush = SolidColor(h.accent), onTextLayout = { layout = it }, visualTransformation = { TransformedText(shown.text, shown) })
    } }

private fun DrawScope.paint(l: TextLayoutResult, d: Dressed, h: Hues, big: Float, faces: Faces) { if (l.layoutInput.text.text != d.text.text) return
    fun base(at: Int) = l.getLineBaseline(l.getLineForOffset(at))
    for (a in d.art) when (a) {
        is Dressed.Art.Code -> { val top = l.getLineTop(l.getLineForOffset(a.from)); val end = l.getLineBottom(l.getLineForOffset(a.to)); drawRoundRect(h.ink.copy(.06f), Offset(0f, top), Size(size.width, end - top), CornerRadius(big * .8f)) }
        is Dressed.Art.Math -> { val x = l.getCursorRect(a.at).left; drawIntoCanvas { faces.math.draw(it, a.drawing, x + big * .06f, base(a.at), h.ink.toArgb()) } }
        is Dressed.Art.Dot -> { val x = l.getCursorRect(a.at).left; val y = base(a.at)
            if (a.box == null) drawCircle(h.accent, big * .17f, Offset(x + big * .3f, y - big * .34f))
            else { val s = big * 1.08f; val at = Offset(x, y - big * .9f); val c = if (a.box) h.accent else h.quiet; val r = CornerRadius(big * .28f); if (a.box) { drawRoundRect(c, at, Size(s, s), r); drawPath(Path().apply { moveTo(at.x + s * .25f, at.y + s * .53f); lineTo(at.x + s * .43f, at.y + s * .7f); lineTo(at.x + s * .76f, at.y + s * .33f) }, h.onAccent, style = androidx.compose.ui.graphics.drawscope.Stroke(big * .13f, cap = StrokeCap.Round, join = StrokeJoin.Round)) } else drawRoundRect(c, at + Offset(big * .06f, big * .06f), Size(s - big * .12f, s - big * .12f), r, style = androidx.compose.ui.graphics.drawscope.Stroke(big * .12f)) } } } }
