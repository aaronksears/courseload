package com.aaronksears.courseload.frost

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.text.Editable
import android.text.InputType
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.TextPaint
import android.text.TextWatcher
import android.text.style.CharacterStyle
import android.text.style.LeadingMarginSpan
import android.text.style.LineBackgroundSpan
import android.text.style.MetricAffectingSpan
import android.text.style.ReplacementSpan
import android.util.TypedValue
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.toArgb
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.core.NoteText.Kind
import com.aaronksears.courseload.look.DroidPen
import com.aaronksears.courseload.look.Hues
import com.aaronksears.courseload.look.fill
import com.aaronksears.courseload.look.glyph
import kotlin.math.max

/** Lets the buttons over the keyboard reach the text. */
@Stable class NoteTools {
    internal var view: NoteEdit? = null
    var on by mutableStateOf(NoteText.Active(false, false, null)); internal set
    var code by mutableStateOf(false); internal set
    /** The formula the cursor is in, shown as it will look. Empty for one just started. */
    var formula by mutableStateOf<String?>(null); internal set
    private fun change(f: (String, Sel) -> Typed) { view?.let { v -> val r = f(v.words, v.sel); v.become(r); v.type() } }
    fun style(s: NoteText.Style) = change { t, x -> NoteText.toggle(t, x, s) }
    fun line(k: NoteMarkdown.Tool) = change { t, x -> NoteMarkdown.format(t, x, k) }
    /** Turns the selected words into code or a formula and back, or starts an empty one. */
    fun mark(k: Kind) = change { t, x -> NoteMarks.toggle(t, x, k) }
    fun focus() { view?.type() }
    fun done() { view?.let { it.clearFocus(); it.keys.hideSoftInputFromWindow(it.windowToken, 0) } }
}

/**
 * A note's text. It's Markdown underneath, the same as in Obsidian, but shows bold as bold, bullets as bullets and formulas as formulas;
 * the marks appear only where the cursor is. The same as ios/App/B/GlassNoteEditor.swift.
 */
@SuppressLint("ViewConstructor", "AppCompatCustomView")
class NoteEdit(context: Context, private val tools: NoteTools, private val pen: DroidPen, private val symbols: List<Typeface>) : EditText(context) {
    var changed: (String) -> Unit = {}; /** How much of the bottom the buttons cover. */ var covered = 0
    val words get() = text.toString(); val sel get() = Sel(max(0, minOf(selectionStart, selectionEnd)), max(0, maxOf(selectionStart, selectionEnd)))
    internal val keys = context.getSystemService(InputMethodManager::class.java)
    private var busy = true; private var undoing = false; private var before = ""; private var beforeSel = Sel(0); private var last = 0; private var hues: Hues? = null; private val one = resources.displayMetrics.density
    private val lines = object : LinkedHashMap<String, List<NoteText.Span>>(256, .75f, true) { override fun removeEldestEntry(e: MutableMap.MutableEntry<String, List<NoteText.Span>>?) = size > 1500 }
    init {
        background = null; includeFontPadding = false; setTextSize(TypedValue.COMPLEX_UNIT_SP, 16.5f); setLineSpacing(4 * one, 1f); gravity = android.view.Gravity.TOP; typeface = Typeface.createFromAsset(context.assets, "InterVariable.ttf"); paint.fontVariationSettings = "'wght' 400"
        // Curly quotes aren't added by Android's keyboards, so Markdown stays as typed.
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or InputType.TYPE_TEXT_FLAG_AUTO_CORRECT; imeOptions = android.view.inputmethod.EditorInfo.IME_FLAG_NO_EXTRACT_UI; contentDescription = "Note"
        addTextChangedListener(object : TextWatcher { override fun beforeTextChanged(s: CharSequence, a: Int, b: Int, c: Int) { if (!busy) { before = s.toString(); beforeSel = sel } }; override fun onTextChanged(s: CharSequence, a: Int, b: Int, c: Int) {}; override fun afterTextChanged(s: Editable) { if (!busy) edited(s.toString()) } })
        busy = false
    }
    fun colors(h: Hues) { if (h == hues) return; hues = h; setTextColor(h.ink.toArgb()); highlightColor = h.accent.copy(.3f).toArgb(); if (android.os.Build.VERSION.SDK_INT >= 29) textCursorDrawable = android.graphics.drawable.GradientDrawable().apply { setColor(h.accent.toArgb()); setSize((2 * one).toInt(), 0); cornerRadius = one }; restyle() }

    /** New text from somewhere else, such as Obsidian: the cursor stays by the same words. */
    fun show(t: String) { val old = words; if (t == old || android.view.inputmethod.BaseInputConnection.getComposingSpanStart(text) >= 0 && hasFocus()) return; val s = sel; busy = true
        if (old.isEmpty()) setText(SpannableStringBuilder(t).also { dress(it, t, null) }) else replace(t); val a = NoteMarkdown.moveCursor(old, t, s.start).coerceIn(0, t.length); setSelection(a, max(a, NoteMarkdown.moveCursor(old, t, s.end).coerceIn(0, t.length))); busy = false; restyle() }
    /** Touches only the part that's different, as one step you can undo. */
    private fun replace(t: String) { val a = words; var head = 0; var tail = 0; val most = minOf(a.length, t.length); while (head < most && a[head] == t[head]) head++; while (tail < most - head && a[a.length - 1 - tail] == t[t.length - 1 - tail]) tail++
        if (head > 0 && a[head - 1].isHighSurrogate()) head--; if (tail > 0 && a[a.length - tail].isLowSurrogate()) tail--; text.replace(head, a.length - tail, t.substring(head, t.length - tail)) }
    internal fun become(r: Typed) { busy = true; if (r.text != words) replace(r.text); setSelection(r.sel.start, r.sel.end); busy = false; changed(words); restyle() }
    internal fun type() { requestFocus(); post { keys.showSoftInput(this, 0) } }

    /** What Return, Delete and a second mark do in lists, code and highlights. */
    private fun edited(now: String) { val old = before; val s = beforeSel
        if (!undoing && s.empty && s.start <= old.length) { val at = s.start; val grew = now.length - old.length
            if (grew == 1 && now.startsWith(old.substring(0, at)) && now.endsWith(old.substring(at))) { val c = now[at].toString()
                val r = if (NoteMarks.stepsPast(old, at, c)) Typed(old, Sel(at + 1)) else NoteMarks.closes(old, at, c) ?: if (c == "\n") NoteMarks.newLine(old, at) ?: NoteMarkdown.continueList(old, at) else null
                if (r != null) { become(r); keys.restartInput(this); return } }
            else if (grew < 0 && at + grew >= 0 && old.removeRange(at + grew, at) == now) { val cut = NoteText.deleteNearTags(old, at) ?: if (grew == -1) NoteMarks.emptyPair(old, at) else null
                if (cut != null && old.removeRange(cut.start, cut.end) != now) { become(Typed(old.removeRange(cut.start, cut.end), Sel(cut.start))); keys.restartInput(this); return } } }
        changed(now); restyle()
    }
    override fun onTextContextMenuItem(id: Int): Boolean { undoing = id == android.R.id.undo || id == android.R.id.redo; try { return super.onTextContextMenuItem(if (id == android.R.id.paste) android.R.id.pasteAsPlainText else id) } finally { undoing = false } }

    @Suppress("SENSELESS_COMPARISON") // called while EditText is still being made
    override fun onSelectionChanged(a: Int, b: Int) { super.onSelectionChanged(a, b); if (tools == null || busy || hues == null) return
        // Never stop inside a highlight's hidden tag.
        if (a == b && a != last) { val t = words; val from = NoteText.lineStart(t, a); val line = t.substring(from, NoteText.lineEnd(t, a)); val ahead = a > last
            for (x in spans(line)) if (x.tag) for ((p, q) in listOf(x.from to x.a, x.b to x.to)) if (a - from > p && a - from < q) { last = from + if (ahead) q else p; setSelection(last); return } }
        last = a; restyle() }
    override fun onFocusChanged(on: Boolean, direction: Int, previous: android.graphics.Rect?) { super.onFocusChanged(on, direction, previous); if (!busy && hues != null) restyle() }
    override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) { super.onSizeChanged(w, h, ow, oh); if (w != ow && '$' in words) post { restyle() } }
    /** The line being typed stays above the buttons. */
    override fun requestRectangleOnScreen(r: android.graphics.Rect, now: Boolean): Boolean { r.bottom += covered; return super.requestRectangleOnScreen(r, now) }

    /** Tapping a checkbox ticks it instead of moving the cursor. */
    private var ticking: Int? = null
    private fun box(e: MotionEvent): Int? { val l = layout ?: return null; val y = e.y.toInt() - totalPaddingTop; if (y < 0 || y > l.height) return null; val row = l.getLineForVertical(y); val s = l.getLineStart(row)
        return text.getSpans(s, l.getLineEnd(row), Mark::class.java).firstOrNull { m -> (m.look as? Look.Dot)?.box != null && text.getSpanStart(m) >= s && (e.x - totalPaddingLeft - l.getPrimaryHorizontal(text.getSpanStart(m))).let { it > -12 * one && it < 30 * one } }?.let { text.getSpanStart(it) } }
    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean { if (e.actionMasked == MotionEvent.ACTION_DOWN) { ticking = box(e); if (ticking != null) return true }
        val at = ticking ?: return super.onTouchEvent(e); if (e.actionMasked == MotionEvent.ACTION_UP) { ticking = null; if (box(e) == at) { performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK); val t = words; become(Typed(NoteText.toggleTask(t, t.substring(0, at).count { it == '\n' }), sel)) } } else if (e.actionMasked == MotionEvent.ACTION_CANCEL) ticking = null
        return true }

    // How each piece of Markdown looks while you write

    private sealed interface Look {
        data class Font(val bold: Boolean = false, val italic: Boolean = false, val mono: Boolean = false, val scale: Float = 1f) : Look
        data class Ink(val color: Int, val strike: Boolean = false) : Look; data class Back(val color: Int) : Look; data object Gone : Look
        data class Dot(/** Null for a bullet. */ val box: Boolean?) : Look; data class Math(val source: String, val size: Float, val widest: Float) : Look; data class Hang(val by: Int) : Look; data class Code(val first: Int, val to: Int) : Look
    }
    private interface Mark { val look: Look }
    private class Want(val a: Int, val b: Int, val look: Look)
    private fun spans(line: String) = lines.getOrPut(line) { NoteText.spans(line) }
    private fun restyle() { val t = words; val c = if (hasFocus()) sel else null; dress(text, t, c); look(t, c) }
    private fun look(t: String, c: Sel?) { val s = sel; val a = NoteText.lineStart(t, s.start); val b = NoteText.lineEnd(t, s.end); tools.on = NoteText.active(t.substring(a, b), Sel(s.start - a, s.end - a)); tools.code = NoteMarks.around(t, s, Kind.CODE) != null || NoteMarks.block(t, s.start) != null; tools.formula = if (c == null) null else NoteMarks.around(t, s, Kind.MATH)?.let { t.substring(it.a, it.b) } }

    /** Gives the text its looks, changing only the ones that aren't right already. */
    private fun dress(s: Editable, t: String, caret: Sel?) { val h = hues ?: return; val want = HashMap<Triple<Int, Int, Look>, Int>(); val order = wanted(t, caret, h); for (w in order) if (w.b > w.a) want.merge(Triple(w.a, w.b, w.look), 1, Int::plus)
        for (m in s.getSpans(0, s.length, Mark::class.java)) { val k = Triple(s.getSpanStart(m), s.getSpanEnd(m), m.look); val n = want[k]; if (n == null) s.removeSpan(m) else if (n == 1) want -= k else want[k] = n - 1 }
        for (w in order) { val k = Triple(w.a, w.b, w.look); val n = want[k] ?: continue; if (n == 1) want -= k else want[k] = n - 1; s.setSpan(make(w.look, h), w.a, w.b, if (w.look is Look.Hang || w.look is Look.Code) Spanned.SPAN_EXCLUSIVE_INCLUSIVE else Spanned.SPAN_EXCLUSIVE_EXCLUSIVE) } }

    private fun wanted(t: String, caret: Sel?, h: Hues): List<Want> { val out = ArrayList<Want>(); val rows = t.split("\n"); val fences = if ("```" in t || "~~~" in t) NoteText.fences(rows) else emptyList(); var at = 0; val big = textSize; val room = (width - totalPaddingLeft - totalPaddingRight).let { if (it > 100) it.toFloat() else 320 * one }
        val dim = h.quiet.toArgb(); val clear = 0
        fun touched(a: Int, b: Int) = caret != null && caret.start <= b && caret.end >= a
        rows.forEachIndexed { n, line -> val o = at; at += line.length + 1; fun put(l: Look, a: Int, b: Int) { if (b > a) out += Want(o + a, o + b, l) }
            val f = fences.firstOrNull { n in it.from..it.to }
            if (f != null) { val edge = n == f.from || n == f.to && f.closed; out += Want(o, minOf(t.length, o + line.length + 1), Look.Code(f.from, if (f.closed) f.to else -1)); put(Look.Font(mono = true, scale = if (edge) .75f else .87f), 0, line.length)
                if (edge) { put(Look.Ink(dim), 0, line.length); val from = rows.take(f.from).sumOf { it.length + 1 }; if (!touched(from, from + (f.from..f.to).sumOf { rows[it].length + 1 } - 1)) { val marks = line.length - line.dropWhile { it == ' ' || it == '`' || it == '~' }.length; if (marks < line.length) put(Look.Gone, 0, marks) else put(Look.Ink(clear), 0, marks) } }
                return@forEachIndexed }
            val title = title.find(line); val item = item.find(line); var scale = 1f
            if (title != null) { val level = title.groupValues[1].length; scale = if (level == 1) 1.45f else if (level == 2) 1.25f else 1.1f; put(Look.Font(bold = true, scale = scale), 0, line.length); put(if (touched(o, o + line.length)) Look.Ink(dim) else Look.Gone, 0, level + 1) }
            else if (item != null) { val m = item.groups[2]!!.range; val b = item.groups[3]?.value; val end = m.last + 1; out += Want(o, minOf(t.length, o + line.length + 1), Look.Hang((paint.measureText(line.substring(0, m.first)) + if (m.first.let { line[it].isDigit() }) paint.measureText(line.substring(m.first, end)) else big * if (b == null) .85f else 1.55f).toInt()))
                if (!line[m.first].isDigit() && (caret != null && !caret.empty || !touched(o + m.first, o + end - 1))) { put(Look.Ink(dim), 0, m.first); put(Look.Dot(b?.let { it != " " }), m.first, end); if (b != null && b != " ") put(Look.Ink(dim, true), end, line.length) } else put(Look.Ink(dim), 0, end) }
            else quote.find(line)?.let { put(Look.Ink(dim), 0, it.value.length) }
            for (x in spans(line)) { val open = touched(o + x.from, o + x.to)
                when (x.kind) { Kind.BOLD -> put(Look.Font(bold = true), x.a, x.b); Kind.ITALIC -> put(Look.Font(italic = true), x.a, x.b); Kind.STRIKE -> put(Look.Ink(h.ink.toArgb(), true), x.a, x.b); Kind.HIGHLIGHT -> put(Look.Back((x.color ?: NoteText.Highlight.YELLOW).fill(h.dark).toArgb()), x.a, x.b)
                    Kind.CODE -> { put(Look.Font(mono = true, scale = .92f), if (open) x.from else x.a, if (open) x.to else x.b); put(Look.Back(h.ink.copy(.09f).toArgb()), if (open) x.from else x.a, if (open) x.to else x.b) }
                    Kind.MATH -> { val w = NoteMarks.whole(x, line); val source = line.substring(x.a, x.b); val size = big * scale * 1.12f
                        if (!touched(o + w.start, o + w.end) && MathText.draw(source, size, pen) != null) put(Look.Math(source, size, room * .88f), w.start, w.end) else { put(Look.Font(mono = true, scale = .92f), w.start, w.end); put(Look.Back(h.ink.copy(.09f).toArgb()), w.start, w.end); put(Look.Ink(dim), w.start, x.a); put(Look.Ink(dim), x.b, w.end) }; continue }
                    Kind.WIKI, Kind.LINK, Kind.URL, Kind.IMAGE -> put(Look.Ink(h.onChosen.toArgb()), x.a, x.b); Kind.EMBED, Kind.COMMENT -> { put(Look.Ink(dim), x.from, x.to); continue }; Kind.ESC -> {} }
                val mark = if (x.tag || !open) Look.Gone else Look.Ink(dim); put(mark, x.from, x.a); put(mark, x.b, x.to) }
        }
        return out }

    private fun make(l: Look, h: Hues): Any = when (l) { is Look.Font -> FontMark(l); is Look.Ink -> InkMark(l); is Look.Back -> BackMark(l); Look.Gone -> GoneMark(l); is Look.Dot -> DotMark(l, h); is Look.Math -> MathMark(l, h); is Look.Hang -> HangMark(l); is Look.Code -> CodeMark(l, h) }
    private class FontMark(override val look: Look.Font) : MetricAffectingSpan(), Mark {
        override fun updateDrawState(p: TextPaint) = updateMeasureState(p)
        override fun updateMeasureState(p: TextPaint) { if (look.mono) { p.fontVariationSettings = null; p.typeface = Typeface.MONOSPACE }; if (look.bold) { if (p.typeface === Typeface.MONOSPACE) p.isFakeBoldText = true else p.fontVariationSettings = "'wght' 700" }; if (look.italic) p.textSkewX = -.2f; p.textSize *= look.scale } }
    private class InkMark(override val look: Look.Ink) : CharacterStyle(), android.text.style.UpdateAppearance, Mark { override fun updateDrawState(p: TextPaint) { p.color = look.color; if (look.strike) p.isStrikeThruText = true } }
    private class BackMark(override val look: Look.Back) : CharacterStyle(), android.text.style.UpdateAppearance, Mark { override fun updateDrawState(p: TextPaint) { p.bgColor = look.color } }
    private class GoneMark(override val look: Look) : ReplacementSpan(), Mark { override fun getSize(p: Paint, t: CharSequence?, a: Int, b: Int, m: Paint.FontMetricsInt?) = 0.also { m?.let(p::getFontMetricsInt) }; override fun draw(c: Canvas, t: CharSequence?, a: Int, b: Int, x: Float, top: Int, y: Int, bottom: Int, p: Paint) {} }
    private inner class DotMark(override val look: Look.Dot, private val h: Hues) : ReplacementSpan(), Mark {
        override fun getSize(p: Paint, t: CharSequence?, a: Int, b: Int, m: Paint.FontMetricsInt?) = (textSize * if (look.box == null) .85f else 1.55f).toInt().also { m?.let(p::getFontMetricsInt) }
        override fun draw(c: Canvas, t: CharSequence?, a: Int, b: Int, x: Float, top: Int, y: Int, bottom: Int, p: Paint) { val s = textSize; val q = Paint(Paint.ANTI_ALIAS_FLAG)
            if (look.box == null) { q.color = h.accent.toArgb(); c.drawCircle(x + s * .22f, y - s * .34f, s * .17f, q) } else { q.color = (if (look.box) h.accent else h.quiet).toArgb(); q.typeface = symbols[if (look.box) 1 else 0]; q.textSize = s * 1.3f; val g = glyph(if (look.box) "check_box" else "check_box_outline_blank"); val r = android.graphics.Rect(); q.getTextBounds(g, 0, g.length, r); c.drawText(g, x - r.left, y - s * .36f - r.exactCenterY(), q) } } }
    private inner class MathMark(override val look: Look.Math, private val h: Hues) : ReplacementSpan(), Mark { private val d = MathText.draw(look.source, look.size, pen, look.widest)!!; private val pad = 2 * one
        override fun getSize(p: Paint, t: CharSequence?, a: Int, b: Int, m: Paint.FontMetricsInt?): Int { if (m != null) { p.getFontMetricsInt(m); m.ascent = minOf(m.ascent, -(d.up * d.scale + pad).toInt()); m.top = m.ascent; m.descent = max(m.descent, (d.down * d.scale + pad).toInt()); m.bottom = m.descent }; return (d.w * d.scale + pad).toInt() }
        override fun draw(c: Canvas, t: CharSequence?, a: Int, b: Int, x: Float, top: Int, y: Int, bottom: Int, p: Paint) = pen.draw(c, d, x + pad / 2, y.toFloat(), h.ink.toArgb()) }
    /** Wrapped lines start under the words, not under the bullet. */
    private class HangMark(override val look: Look.Hang) : LeadingMarginSpan, Mark { override fun getLeadingMargin(first: Boolean) = if (first) 0 else look.by; override fun drawLeadingMargin(c: Canvas, p: Paint, x: Int, d: Int, top: Int, base: Int, bottom: Int, t: CharSequence?, a: Int, b: Int, first: Boolean, l: android.text.Layout?) {} }
    /** The panel behind a block of code, drawn a line at a time. */
    private inner class CodeMark(override val look: Look.Code, private val h: Hues) : LeadingMarginSpan, LineBackgroundSpan, Mark {
        override fun getLeadingMargin(first: Boolean) = (13 * one).toInt(); override fun drawLeadingMargin(c: Canvas, p: Paint, x: Int, d: Int, top: Int, base: Int, bottom: Int, t: CharSequence?, a: Int, b: Int, first: Boolean, l: android.text.Layout?) {}
        override fun drawBackground(c: Canvas, p: Paint, left: Int, right: Int, top: Int, base: Int, bottom: Int, t: CharSequence, a: Int, b: Int, n: Int) { val s = t as? Spanned ?: return; val from = s.getSpanStart(this); val to = s.getSpanEnd(this); fun same(i: Int) = i in t.indices && s.getSpans(i, i + 1, CodeMark::class.java).any { it.look.first == look.first }
            val starts = a == from && !same(from - 1); val ends = b >= to && !same(to); val r = 13 * one; val q = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = h.ink.copy(.06f).toArgb() }; c.save(); c.clipRect(left.toFloat(), top.toFloat(), right.toFloat(), bottom.toFloat()); c.drawRoundRect(left.toFloat(), if (starts) top.toFloat() else top - r * 2, right.toFloat(), if (ends) bottom.toFloat() else bottom + r * 2, r, r, q); c.restore() } }
    private companion object { val title = Regex("^(#{1,6}) "); val item = Regex("""^(\s*(?:>\s?)*)([-*+] \[([ xX])] |[-*+] |\d+[.)] )"""); val quote = Regex("""^\s*>[\s>]*(?:\[![\w-]+][-+]?)?""") }
}
