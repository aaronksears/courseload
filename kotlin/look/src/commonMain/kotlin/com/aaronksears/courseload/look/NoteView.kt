package com.aaronksears.courseload.look

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.InlineTextContent
import androidx.compose.foundation.text.appendInlineContent
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Canvas as Paper
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.aaronksears.courseload.core.Block
import com.aaronksears.courseload.core.MathText
import com.aaronksears.courseload.core.NoteMarks
import com.aaronksears.courseload.core.NoteText
import com.aaronksears.courseload.core.NoteText.Kind

/** Measures a formula's letters and draws the whole thing. `x`, `y`: the left end of its baseline. */
interface MathPen : MathText.Ruler { fun draw(canvas: Paper, d: MathText.Drawing, x: Float, y: Float, color: Int) }

private fun rgb(r: Int, g: Int, b: Int) = Color(r, g, b)
/** The color of a highlight's button. */
val NoteText.Highlight.swatch get() = when (this) { NoteText.Highlight.YELLOW -> rgb(255, 235, 130); NoteText.Highlight.GREEN -> rgb(170, 240, 170); NoteText.Highlight.BLUE -> rgb(165, 205, 255); NoteText.Highlight.PINK -> rgb(255, 175, 225); NoteText.Highlight.ORANGE -> rgb(255, 190, 120); NoteText.Highlight.PURPLE -> rgb(210, 180, 255) }
/** The color behind highlighted words; fainter in dark mode, where the words are light. */
fun NoteText.Highlight.fill(dark: Boolean) = swatch.copy(if (dark) .32f else .8f)

/** A formula by itself. */
@Composable fun Formula(source: String, size: Dp, modifier: Modifier = Modifier, widest: Dp = 300.dp) { val pen = LocalFaces.current.math; val d = LocalDensity.current; val ink = hue.ink; val m = remember(source, size, d) { with(d) { MathText.draw(source, size.toPx(), pen, widest.toPx()) } } ?: return
    Canvas(modifier.size(with(d) { (m.w * m.scale).toDp() + 3.dp }, with(d) { ((m.up + m.down) * m.scale).toDp() + 3.dp }).semantics { contentDescription = source }) { drawIntoCanvas { pen.draw(it, m, 1.5.dp.toPx(), m.up * m.scale + 1.5.dp.toPx(), ink.toArgb()) } } }

/** What a link that plays or opens something in the app does. Without one, every link opens in the browser. */
internal val LocalTap = staticCompositionLocalOf<((String) -> Boolean)?> { null }
/** Words with their bold, italics, highlights, links and formulas. */
@Composable fun NoteWords(s: String, modifier: Modifier = Modifier, size: Double = 16.0, weight: Int = 400, color: Color = hue.ink, strike: Boolean = false, title: Boolean = false) {
    val h = hue; val f = LocalFaces.current; val tap = LocalTap.current; val density = LocalDensity.current; val inline = remember(s, h, density, size) { mutableMapOf<String, InlineTextContent>() }; val px = with(density) { size.sp.toPx() }
    val text = remember(s, h, density, size, tap) { buildAnnotatedString { var n = 0
        fun styled(line: String) { for ((t, inside) in NoteText.runs(line)) { var x = SpanStyle(); var to: String? = null
            for (i in inside) when (i.kind) { Kind.BOLD -> x = x.copy(fontWeight = FontWeight.Bold); Kind.ITALIC -> x = x.copy(fontStyle = FontStyle.Italic); Kind.STRIKE -> x = x.copy(textDecoration = TextDecoration.LineThrough); Kind.HIGHLIGHT -> x = x.copy(background = (i.color ?: NoteText.Highlight.YELLOW).fill(h.dark))
                Kind.CODE, Kind.MATH -> x = x.copy(fontFamily = FontFamily.Monospace, background = h.ink.copy(.08f)); Kind.WIKI -> x = x.copy(color = h.onChosen); Kind.EMBED -> x = x.copy(color = h.quiet); Kind.LINK, Kind.URL, Kind.IMAGE -> to = i.href; else -> {} }
            val link = to; if (link != null && tap != null && Block.inApp(link)) withLink(LinkAnnotation.Clickable(link, TextLinkStyles(x.copy(color = h.onChosen, fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"))) { tap(link) }) { append(t) }
                else if (link != null) withLink(LinkAnnotation.Url(link, TextLinkStyles(x.copy(color = h.onChosen, textDecoration = TextDecoration.Underline)))) { append(t) } else withStyle(x) { append(t) } } }
        s.split("\n").forEachIndexed { i, line -> if (i > 0) append("\n"); var at = 0
            for (x in NoteText.spans(line)) if (x.kind == Kind.MATH) { val w = NoteMarks.whole(x, line); if (w.start < at) continue; val source = line.substring(x.a, x.b); val d = MathText.draw(source, px * 1.1f, f.math, with(density) { 300.dp.toPx() }) ?: continue
                styled(line.substring(at, w.start)); val id = "f${n++}"; val pad = with(density) { 1.5.dp.toPx() }; val up = d.up * d.scale + pad; val down = d.down * d.scale + pad
                // It sits on the line's baseline: the taller of its two halves decides how much room it takes around the middle.
                val middle = px * .36f; val half = maxOf(up - middle, down + middle)
                inline[id] = InlineTextContent(Placeholder(with(density) { (d.w * d.scale + pad * 2).toSp() }, with(density) { (half * 2).toSp() }, PlaceholderVerticalAlign.Center)) { Canvas(Modifier.fillMaxSize().semantics { contentDescription = source }) { drawIntoCanvas { c -> f.math.draw(c, d, pad, half + middle, color.toArgb()) } } }
                appendInlineContent(id, source); at = w.end }
            styled(line.substring(at)) }
    } }
    BasicText(text, modifier, inlineContent = inline, style = words(f.text, size, weight, color, if (title) -.02 else -.011, 1.42).let { b -> (if (strike) b.copy(textDecoration = TextDecoration.LineThrough) else b).let { if (inline.isNotEmpty()) it.copy(lineHeight = androidx.compose.ui.unit.TextUnit.Unspecified) else it } })
}

/** A note laid out for reading. `tick` gets the line of a checklist item. `limit` shows about that many characters, for a preview. */
@Composable fun NoteView(text: String, modifier: Modifier = Modifier, limit: Int? = null, tick: ((Int) -> Unit)? = null) {
    val blocks = remember(text, limit) { val all = NoteText.blocks(text); if (limit == null) all else { var left: Int = limit; val out = mutableListOf<NoteText.Block>()
        for (b in all) { if (left <= 0) { out += NoteText.Block.Para("…"); break }; if (b is NoteText.Block.Listed) { val fit = b.items.takeWhile { left > 0 && run { left -= it.text.length + 20; true } }; out += NoteText.Block.Listed(fit); continue }; left -= (b as? NoteText.Block.Para)?.text?.length ?: 80; out += b }; out } }
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) { blocks.forEachIndexed { i, b -> Piece(b, i == 0, tick) } }
}
@Composable internal fun Piece(b: NoteText.Block, first: Boolean, tick: ((Int) -> Unit)?) { val h = hue
    when (b) {
        is NoteText.Block.Heading -> NoteWords(b.text, Modifier.padding(top = if (first) 0.dp else 8.dp).semantics { heading() }, if (b.level == 1) 24.0 else if (b.level == 2) 20.0 else 17.0, 700, title = true)
        is NoteText.Block.Para -> NoteWords(b.text); NoteText.Block.Rule -> Box(Modifier.padding(vertical = 6.dp).fillMaxWidth().height(1.dp).background(h.line))
        is NoteText.Block.Code -> Box(Modifier.fillMaxWidth().background(h.ink.copy(.06f), RoundedCornerShape(13.dp)).horizontalScroll(rememberScrollState()).padding(13.dp)) { BasicText(b.text, style = words(FontFamily.Monospace, 14.0, 400, h.ink, 0.0, 1.4), softWrap = false) }
        is NoteText.Block.Listed -> Column(verticalArrangement = Arrangement.spacedBy(7.dp)) { for (x in b.items) { val done = x.checked; val row = Modifier.padding(start = 22.dp * x.depth).fillMaxWidth()
            Row(if (done != null && tick != null) row.press(if (done) "Untick" else "Tick", scale = .98f) { tick(x.line) }.semantics { stateDescription = if (done) "Done" else "Not done" } else row, Arrangement.spacedBy(10.dp)) {
                if (done != null) Symbol(if (done) "check_box" else "check_box_outline_blank", 21.dp, if (done) h.accent else h.quiet, done, modifier = Modifier.alignBy { (it.measuredHeight * .8f).toInt() }) else T(x.number?.let { "$it." } ?: if (x.depth % 2 == 0) "•" else "◦", 16, color = h.quiet, digits = true, tall = 1.42, modifier = Modifier.alignByBaseline())
                NoteWords(x.text, Modifier.weight(1f).alignByBaseline(), color = if (done == true) h.quiet else h.ink, strike = done == true) } } }
        is NoteText.Block.Quote -> { val bar = h.accent; Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).background(h.accent.copy(.07f)).drawBehind { drawRect(bar.copy(.6f), size = Size(3.dp.toPx(), size.height)) }.padding(start = 16.dp, end = 12.dp, top = 12.dp, bottom = 12.dp), Arrangement.spacedBy(8.dp)) { b.title?.let { NoteWords(it, size = 15.0, weight = 600, color = h.onChosen) }; b.inside.forEachIndexed { i, x -> Piece(x, i == 0, tick) } } }
        is NoteText.Block.Table -> Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(20.dp)) { b.head.indices.forEach { c -> Column(Modifier.width(IntrinsicSize.Max), Arrangement.spacedBy(7.dp)) { NoteWords(b.head[c], size = 15.0, weight = 600); for (r in b.rows) { Box(Modifier.fillMaxWidth().height(1.dp).background(h.line)); NoteWords(r[c].ifEmpty { " " }, size = 15.0) } } } }
    } }
