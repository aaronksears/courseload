package com.aaronksears.courseload.look

import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.text.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.*
import androidx.compose.ui.unit.*
import kotlin.math.*

/** The gentle color picker's range, and the exact codes you can type. */
object SoftColor {
    private const val TOP = .93; private const val REACH = .52
    fun light(depth: Double) = TOP - REACH * depth
    fun depth(light: Double) = ((TOP - light) / REACH).coerceIn(0.0, 1.0)
    fun clean(s: String) = s.trim('#', ' ').uppercase().takeIf { it.length == 6 && it.all { c -> c in '0'..'9' || c in 'A'..'F' } }?.let { "#$it" }
}

/** A color picker that stays gentle: hues across, light to deep down, and how strong they are. For an exact color, type its code. `most` is the strongest it gets: background shapes need less than buttons and classes do. */
@Composable fun SoftColors(hex: String, most: Double = .125, modifier: Modifier = Modifier, set: (String) -> Unit) {
    val now = remember(hex) { Shade.evenly(Shade.number(hex)) }; var mine by remember { mutableStateOf("") }; var typed by remember { mutableStateOf(hex.uppercase()) }; val h = hue
    var at by remember { mutableStateOf(Offset(now.third.toFloat(), SoftColor.depth(now.first).toFloat())) }; var strength by remember { mutableDoubleStateOf(min(1.0, now.second / most)) }; val act by rememberUpdatedState(set)
    LaunchedEffect(hex) { typed = hex.uppercase(); if (hex != mine) { at = Offset(if (now.second > .012) now.third.toFloat() else at.x, SoftColor.depth(now.first).toFloat()); strength = min(1.0, now.second / most) } }
    fun send() { mine = Shade.hex(Shade.even(SoftColor.light(at.y.toDouble()), strength * most, at.x.toDouble())); act(mine) }
    fun enter() { SoftColor.clean(typed)?.let { act(it) } }
    // Every color at this strength, small, and smoothed out.
    val picture = remember((strength * 40).roundToInt()) { pixels(60, 36, IntArray(60 * 36) { Shade.even(SoftColor.light(it / 60 / 35.0), strength * most, it % 60 / 59.0) or (255 shl 24) }) }
    Column(modifier, Arrangement.spacedBy(14.dp)) {
        val shape = RoundedCornerShape(16.dp)
        Canvas(Modifier.fillMaxWidth().height(180.dp).systemGestureExclusion2().semantics { contentDescription = "Color"; stateDescription = "Hue ${(at.x * 360).roundToInt()}, ${(at.y * 100).roundToInt()} percent deep"; progressBarRangeInfo = ProgressBarRangeInfo(at.x, 0f..1f); setProgress { at = at.copy(x = it.coerceIn(0f, .999f)); send(); true } }.pointerInput(Unit) {
            awaitEachGesture { val d = awaitFirstDown(); fun go(o: Offset) { at = Offset((o.x / size.width).coerceIn(0f, .999f), (o.y / size.height).coerceIn(0f, 1f)); send() }
                d.consume(); go(d.position); drag(d.id) { it.consume(); go(it.position) } }
        }) {
            clipRound(16.dp.toPx()) { drawImage(picture, dstSize = IntSize(size.width.roundToInt(), size.height.roundToInt()), filterQuality = FilterQuality.High) }
            val p = Offset(at.x * size.width, at.y * size.height); drawCircle(Color.Black.copy(.25f), 13.dp.toPx(), p + Offset(0f, 1.dp.toPx())); drawCircle(Color.White, 12.dp.toPx(), p); drawCircle(rgb(Shade.number(hex)), 9.dp.toPx(), p)
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) { T("Muted", 15, color = h.quiet); Dial(strength.toFloat(), "How strong the color is", Modifier.weight(1f)) { strength = it.toDouble(); send() }; T("Vivid", 15, color = h.quiet) }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.size(38.dp).background(rgb(Shade.number(hex)), CircleShape).border(1.dp, h.line, CircleShape))
            Entry(typed, "Color code", Modifier.width(140.dp), keyboard = KeyboardOptions(KeyboardCapitalization.Characters, false, imeAction = ImeAction.Done), actions = KeyboardActions { enter(); defaultKeyboardAction(ImeAction.Done) }) { typed = it.take(7) }
            if (typed.uppercase() != hex.uppercase()) Push("Use", small = true, enabled = SoftColor.clean(typed) != null) { enter() }
        }
    }
}
private fun androidx.compose.ui.graphics.drawscope.DrawScope.clipRound(r: Float, draw: androidx.compose.ui.graphics.drawscope.DrawScope.() -> Unit) { val p = Path().apply { addRoundRect(androidx.compose.ui.geometry.RoundRect(0f, 0f, size.width, size.height, androidx.compose.ui.geometry.CornerRadius(r))) }; drawContext.canvas.save(); drawContext.canvas.clipPath(p); draw(); drawContext.canvas.restore() }
