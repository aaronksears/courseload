package com.aaronksears.courseload.look

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp

/** The app's letters and its icons, outlined and filled. Each platform loads them from kotlin/look/fonts. */
@Immutable class Faces(val text: FontFamily, val line: FontFamily, val fill: FontFamily, val math: MathPen)
val LocalFaces = staticCompositionLocalOf<Faces> { error("No fonts") }

fun words(face: FontFamily, size: Double, weight: Int, color: Color, tight: Double = -0.011, tall: Double = 1.28, digits: Boolean = false) = TextStyle(
    color, size.sp, FontWeight(weight), fontFamily = face, letterSpacing = tight.em, lineHeight = (size * tall).sp, fontFeatureSettings = if (digits) "tnum" else null,
    lineHeightStyle = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.None))

/** Text. Sizes: 32 page title, 21 day, 19 heading, 16 body, 14 second line, 12 smallest. */
@Composable fun T(s: String, size: Number = 16, weight: Int = 400, color: Color = hue.ink, modifier: Modifier = Modifier, lines: Int = Int.MAX_VALUE, strike: Boolean = false, align: TextAlign = TextAlign.Start, digits: Boolean = false, title: Boolean = false, tight: Double = if (size.toDouble() >= 26) -0.028 else -0.011, tall: Double = if (size.toDouble() >= 26) 1.18 else 1.28, fit: Boolean = false) =
    BasicText(s, if (title) modifier.semantics { heading() } else modifier, words(LocalFaces.current.text, size.toDouble(), weight, color, tight, tall, digits).copy(textDecoration = if (strike) TextDecoration.LineThrough else null, textAlign = align, hyphens = if (lines > 1) Hyphens.Auto else Hyphens.None, lineBreak = LineBreak.Paragraph),
        maxLines = lines, overflow = TextOverflow.Ellipsis, autoSize = if (fit) TextAutoSize.StepBased((size.toDouble() * .62).sp, size.toDouble().sp, .5.sp) else null)

/** An icon by its name in Symbols.kt. Its size doesn't follow the text size, so it always fits where it's put.
 * The font's line is taller than the icon but even around it, so it's centered whole and not squeezed into the box. */
@Composable fun Symbol(name: String, size: Dp = 24.dp, color: Color = hue.ink, fill: Boolean = false, label: String? = null, modifier: Modifier = Modifier) {
    val f = LocalFaces.current; val sp = with(LocalDensity.current) { size.toSp() }
    val said = if (label == null) Modifier.clearAndSetSemantics { } else Modifier.clearAndSetSemantics { contentDescription = label }
    Box(modifier.size(size).then(said), Alignment.Center) { BasicText(glyph(name), Modifier.wrapContentSize(unbounded = true), style = TextStyle(color, sp, if (fill) FontWeight.W700 else FontWeight.W500, fontFamily = if (fill) f.fill else f.line), softWrap = false, overflow = TextOverflow.Visible) }
}
fun glyph(name: String): String = (symbols[name] ?: symbols.getValue("star")).let { if (it < 0x10000) it.toChar().toString() else String(Character.toChars(it)) }
