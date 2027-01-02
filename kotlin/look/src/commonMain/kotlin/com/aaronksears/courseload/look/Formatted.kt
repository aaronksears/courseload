package com.aaronksears.courseload.look

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import com.aaronksears.courseload.core.Block

private val inline = Regex("""\*\*\s*(.+?)\s*\*\*|__(.+?)__|(?<![*\w])\*([^*\s][^*\n]*?)\*|~~\s*(.+?)\s*~~|`([^`]+)`|\[([^\]]+)]\(((?:https?://|mailto:)[^)\s]+)\)|(https?://[^\s<>)\]]*[^\s<>)\].,;:!?])""")

/** Bold, italics, struck out, code and links inside one line. `tap` gets a link first, and says if it dealt with it. */
fun AnnotatedString.Builder.formatted(s: String, hues: Hues, tap: ((String) -> Boolean)? = null) {
    val look = TextLinkStyles(SpanStyle(hues.onChosen, textDecoration = TextDecoration.Underline))
    fun link(to: String) = if (tap == null) LinkAnnotation.Url(to, look) else if (to.startsWith(Block.SEEK)) LinkAnnotation.Clickable(to, TextLinkStyles(SpanStyle(hues.onChosen, fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"))) { tap(to) } else LinkAnnotation.Url(to, look)
    var i = 0
    for (m in inline.findAll(s)) { append(s.substring(i, m.range.first)); i = m.range.last + 1; val g = m.groupValues
        when {
            g[1].isNotEmpty() || g[2].isNotEmpty() -> withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { formatted(g[1] + g[2], hues, tap) }
            g[3].isNotEmpty() -> withStyle(SpanStyle(fontStyle = FontStyle.Italic)) { formatted(g[3], hues, tap) }
            g[4].isNotEmpty() -> withStyle(SpanStyle(textDecoration = TextDecoration.LineThrough)) { append(g[4]) }
            g[5].isNotEmpty() -> withStyle(SpanStyle(fontFamily = FontFamily.Monospace, background = hues.ink.copy(.08f))) { append(g[5]) }
            g[6].isNotEmpty() -> withLink(link(g[7])) { append(g[6]) }
            else -> withLink(link(g[8])) { append(g[8]) }
        } }
    append(s.substring(i))
}

/** A summary or a study guide, with its headings and lists. */
@Composable fun Formatted(text: String, modifier: Modifier = Modifier, tap: ((String) -> Boolean)? = null) {
    val h = hue; val blocks = remember(text) { Block.parse(text) }; val say by rememberUpdatedState(tap); val face = LocalFaces.current.text
    @Composable fun line(s: String, size: Double = 16.0, weight: Int = 400, mod: Modifier = Modifier) = BasicText(remember(s, h) { buildAnnotatedString { formatted(s, h, tap?.let { { u -> say?.invoke(u) ?: false } }) } }, mod, style = words(face, size, weight, h.ink, tall = 1.42))
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) { for (b in blocks) when (b) {
        is Block.Heading -> T(b.text.replace("**", ""), if (b.level == 1) 21 else if (b.level == 2) 18 else 16, 700, title = true, modifier = Modifier.padding(top = 6.dp))
        is Block.Text -> line(b.text)
        is Block.Items -> Column(verticalArrangement = Arrangement.spacedBy(6.dp)) { var n = 0; for ((depth, s) in b.items) Row(Modifier.padding(start = 16.dp * depth), Arrangement.spacedBy(9.dp)) { if (b.ordered && depth == 0) n++; T(if (b.ordered && depth == 0) "$n." else "•", 16, color = h.quiet, tall = 1.42, digits = true); line(s, mod = Modifier.weight(1f)) } }
        is Block.Code -> Box(Modifier.fillMaxWidth().background(h.ink.copy(.07f), RoundedCornerShape(12.dp)).horizontalScroll(rememberScrollState()).padding(12.dp)) { BasicText(b.text, style = words(FontFamily.Monospace, 14.0, 400, h.ink, 0.0), softWrap = false) }
        Block.Rule -> Box(Modifier.padding(vertical = 4.dp).fillMaxWidth().height(1.dp).background(h.line))
    } }
}
