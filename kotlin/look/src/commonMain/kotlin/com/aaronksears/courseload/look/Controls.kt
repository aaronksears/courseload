package com.aaronksears.courseload.look

import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.drawOutline
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.*
import kotlin.math.roundToInt

private val shadow = rgb(0x141833)

/** A control's raised surface. */
@Composable fun Modifier.raised(shape: Shape = CircleShape, lift: Dp = 7.dp): Modifier { val h = hue; val k = if (h.dark) 2.2f else 1f; return this
    .dropShadow(shape, Shadow(lift * 2.4f, shadow, offset = DpOffset(0.dp, lift * .7f), alpha = .15f * k))
    .dropShadow(shape, Shadow(2.dp, shadow, offset = DpOffset(0.dp, 1.dp), alpha = .083f * k))
    .background(Brush.verticalGradient(h.frost), shape).border(1.dp, Brush.verticalGradient(h.edge), shape) }

/** The pill that slides to whatever is chosen. */
@Composable fun Modifier.thumb(shape: Shape = CircleShape) = dropShadow(shape, Shadow(5.dp, Color.Black, offset = DpOffset(0.dp, 2.dp), alpha = .16f)).background(hue.thumb, shape)

/** On for buttons at the top of a sheet: a finger that slides a little while pressing still presses, instead of dragging the sheet. */
val LocalFirm = staticCompositionLocalOf { false }

/** On a PC: how many pixels one of these pages' points takes, which is a little less than on a phone. 0 on a phone. */
val LocalDesk = staticCompositionLocalOf { 0f }
val desk: Boolean @Composable @ReadOnlyComposable get() = LocalDesk.current > 0
/** The pages made for a finger, drawn at a PC's size. Windows that open over the page start at full size, so they ask again. */
@Composable fun Snug(content: @Composable () -> Unit) { val k = LocalDesk.current; if (k > 0) CompositionLocalProvider(LocalDensity provides androidx.compose.ui.unit.Density(k, LocalDensity.current.fontScale), content = content) else content() }
/** How many text fields have the cursor. Keys belong to them first. */
object Typing { var count = 0; val now get() = count > 0 }
/** Lights up under the pointer. */
@Composable fun Modifier.glow(source: MutableInteractionSource, shape: Shape = CircleShape): Modifier { if (!desk) return this; val on by source.collectIsHoveredAsState(); val a by animateFloatAsState(if (on) 1f else 0f); val ink = hue.ink
    return hoverable(source).drawWithContent { drawContent(); if (a > 0) drawOutline(shape.createOutline(size, layoutDirection, this), ink.copy(.06f * a)) } }

/** Pressing it gives a little. */
@Composable fun Modifier.press(label: String? = null, enabled: Boolean = true, role: Role = Role.Button, scale: Float = .95f, onClick: () -> Unit): Modifier {
    val source = remember { MutableInteractionSource() }; val down by source.collectIsPressedAsState()
    val s by animateFloatAsState(if (down) scale else 1f, spring(if (down) 1f else .5f, 900f))
    return graphicsLayer { scaleX = s; scaleY = s; alpha = if (enabled) 1f else .45f }.then(if (enabled) Modifier.glow(source) else Modifier).clickable(source, null, enabled, role = role, onClickLabel = label, onClick = onClick).then(if (enabled && LocalFirm.current) Modifier.firm(source, onClick) else Modifier)
}
@Composable private fun Modifier.firm(source: MutableInteractionSource, tap: () -> Unit): Modifier { val go by rememberUpdatedState(tap); return pointerInput(source) { awaitEachGesture {
    val first = awaitFirstDown(); first.consume(); val held = PressInteraction.Press(first.position); source.tryEmit(held); var done = false
    while (!done) { val e = awaitPointerEvent(); val c = e.changes.firstOrNull { it.id == first.id }; e.changes.forEach { it.consume() }
        if (c == null || !c.pressed) { done = true; val near = 12.dp.toPx(); val inside = c != null && c.position.x in -near..size.width + near && c.position.y in -near..size.height + near
            source.tryEmit(if (inside) PressInteraction.Release(held) else PressInteraction.Cancel(held)); if (inside) go() } }
} }
}
@Composable fun Modifier.selected(shape: Shape = CircleShape, on: Boolean) = then(if (on) Modifier.background(hue.chosen, shape).border(1.dp, hue.accent.copy(.45f), shape) else Modifier.background(hue.ink.copy(.05f), shape))

enum class Kind { PLAIN, MAIN, BAD, RECORD }

/** A button with words on it. MAIN is the one thing a page is for. */
@Composable fun Push(text: String, icon: String? = null, kind: Kind = Kind.PLAIN, modifier: Modifier = Modifier, enabled: Boolean = true, small: Boolean = false, onClick: () -> Unit) {
    val h = hue; val color = when (kind) { Kind.PLAIN -> h.accent; Kind.MAIN -> h.onAccent; Kind.BAD -> h.late; Kind.RECORD -> Color.White }
    val back = when (kind) { Kind.MAIN -> Modifier.dropShadow(CircleShape, Shadow(10.dp, h.accent, offset = DpOffset(0.dp, 4.dp), alpha = .28f)).background(h.accent, CircleShape); Kind.RECORD -> Modifier.dropShadow(CircleShape, Shadow(10.dp, record, offset = DpOffset(0.dp, 4.dp), alpha = .3f)).background(record, CircleShape); else -> Modifier.raised(lift = if (small) 4.dp else 7.dp) }
    Row(modifier.press(enabled = enabled, onClick = onClick).then(if (small) Modifier.minimumInteractive() else Modifier).then(back).heightIn(min = if (small) 36.dp else 50.dp).padding(horizontal = if (small) 13.dp else 20.dp, vertical = if (small) 6.dp else 10.dp), Arrangement.Center, Alignment.CenterVertically) {
        if (icon != null) { Symbol(icon, if (small) 18.dp else 21.dp, color, fill = true); Spacer(Modifier.width(7.dp)) }
        T(text, if (small) 14 else 16, 600, color, lines = 2, align = androidx.compose.ui.text.style.TextAlign.Center)
    }
}
/** The recorder's red, the same in light and dark, so white words read on it. */
val record = rgb(0xB3403A)
/** Small things still get a finger's width to be tapped. */
fun Modifier.minimumInteractive() = layout { m, c -> val p = m.measure(c); val h = maxOf(p.height, 44.dp.roundToPx()); layout(p.width, h) { p.place(0, (h - p.height) / 2) } }

/** A round button with an icon. */
@Composable fun Round(icon: String, label: String, modifier: Modifier = Modifier, color: Color = hue.accent, size: Dp = 46.dp, fill: Boolean = false, onClick: () -> Unit) =
    Box(modifier.press(onClick = onClick).size(size).raised().semantics { contentDescription = label }, Alignment.Center) { Symbol(icon, size * .52f, color, fill) }
/** Words or icons that share one raised bar. */
@Composable fun Bar(modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) = Row(modifier.height(46.dp).raised().padding(horizontal = 5.dp), verticalAlignment = Alignment.CenterVertically, content = content)
@Composable fun BarIcon(icon: String, label: String, color: Color = hue.accent, fill: Boolean = false, onClick: () -> Unit) = Box(Modifier.press(onClick = onClick).size(46.dp).semantics { contentDescription = label }, Alignment.Center) { Symbol(icon, 24.dp, color, fill) }

/** One of a few choices. The pill slides to the one that's picked, and can be dragged there. */
@Composable fun <K> Segmented(options: List<Pair<K, String>>, chosen: K, modifier: Modifier = Modifier, height: Dp = 40.dp, size: Double = 14.5, pick: (K) -> Unit) {
    val at = options.indexOfFirst { it.first == chosen }.coerceAtLeast(0); val now by rememberUpdatedState(chosen); val act by rememberUpdatedState(pick); val h = hue
    val x by animateFloatAsState(at.toFloat(), if (LocalStill.current) snap() else spring(.82f, 520f)); val haptic = LocalHapticFeedback.current
    BoxWithConstraints(modifier.heightIn(min = height).then(if (h.strong) Modifier.background(h.sheet, CircleShape) else Modifier).background(h.track, CircleShape).padding(3.dp).selectableGroup().pointerInput(options) {
        awaitEachGesture {
            val d = awaitFirstDown(false); var last = -1
            horizontalDrag(d.id) { p -> val i = (p.position.x / this.size.width * options.size).toInt().coerceIn(0, options.lastIndex); if (i != last) { last = i; if (options[i].first != now) { haptic.performHapticFeedback(HapticFeedbackType.SegmentTick); act(options[i].first) } }; p.consume() }
        }
    }) {
        val w = maxWidth / options.size
        Box(Modifier.matchParentSize()) { Box(Modifier.width(w).fillMaxHeight().offset { IntOffset((w.toPx() * x).roundToInt(), 0) }.thumb()) }
        Row(Modifier.fillMaxWidth()) { options.forEachIndexed { i, (k, s) -> Box(Modifier.weight(1f).heightIn(min = height - 6.dp).selectable(i == at, remember { MutableInteractionSource() }, null, role = Role.RadioButton) { pick(k) }.padding(horizontal = 3.dp, vertical = 4.dp), Alignment.Center) { T(s, size, if (i == at) 600 else 500, if (i == at) h.onThumb else h.ink, lines = 1, fit = true) } } }
    }
}

/** A chip among many, like the type of an assignment. */
@Composable fun Chip(text: String, on: Boolean, modifier: Modifier = Modifier, icon: String? = null, onClick: () -> Unit) =
    Row(modifier.press(role = Role.RadioButton, onClick = onClick).semantics { selected = on }.selected(on = on).heightIn(min = 44.dp).padding(horizontal = 15.dp, vertical = 6.dp), Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        if (icon != null) Symbol(icon, 18.dp, if (on) hue.onChosen else hue.quiet, on); T(text, 15, if (on) 600 else 500, if (on) hue.onChosen else hue.ink, lines = 1) }

@Composable fun Switch(on: Boolean, label: String, modifier: Modifier = Modifier, set: (Boolean) -> Unit) {
    val x by animateFloatAsState(if (on) 1f else 0f, spring(.8f, 600f)); val h = hue
    Box(modifier.toggleable(on, remember { MutableInteractionSource() }, null, role = Role.Switch, onValueChange = set).semantics { contentDescription = label }.size(54.dp, 44.dp), Alignment.Center) {
        Box(Modifier.size(52.dp, 31.dp).background(lerp(h.ink.copy(.16f), h.accent, x), CircleShape).padding(3.dp)) { Box(Modifier.offset { IntOffset((21.dp.toPx() * x).roundToInt(), 0) }.size(25.dp).dropShadow(CircleShape, Shadow(4.dp, Color.Black, offset = DpOffset(0.dp, 1.dp), alpha = .25f)).background(lerp(Color.White, h.onAccent, x), CircleShape)) }
    }
}

/** A slider from 0 to 1. `done` runs once you let go. */
@Composable fun Dial(value: Float, label: String, modifier: Modifier = Modifier, color: Color = hue.accent, steps: Int = 100, done: () -> Unit = {}, set: (Float) -> Unit) {
    val h = hue; val act by rememberUpdatedState(set); val end by rememberUpdatedState(done); var held by remember { mutableStateOf(false) }; val big by animateFloatAsState(if (held) 1.16f else 1f, spring(.6f, 700f))
    fun snap(v: Float) = (v.coerceIn(0f, 1f) * steps).roundToInt() / steps.toFloat()
    Canvas(modifier.height(44.dp).semantics { contentDescription = label; progressBarRangeInfo = ProgressBarRangeInfo(value, 0f..1f); setProgress { v -> act(snap(v)); end(); true } }.systemGestureExclusion2().pointerInput(steps) {
        val r = 13.dp.toPx(); fun at(x: Float) = snap((x - r) / (size.width - 2 * r))
        awaitEachGesture { val d = awaitFirstDown(); held = true; act(at(d.position.x)); try { horizontalDrag(d.id) { act(at(it.position.x)); it.consume() } } finally { held = false; end() } }
    }) {
        val r = 13.dp.toPx(); val x = r + (size.width - 2 * r) * value.coerceIn(0f, 1f); val y = center.y; val w = 7.dp.toPx()
        drawLine(h.ink.copy(.13f), Offset(w / 2, y), Offset(size.width - w / 2, y), w, StrokeCap.Round); drawLine(color, Offset(w / 2, y), Offset(x, y), w, StrokeCap.Round)
        drawCircle(Color.Black.copy(.10f), r * big + 1.5.dp.toPx(), Offset(x, y + 1.5.dp.toPx())); drawCircle(Color.White, r * big, Offset(x, y)); drawCircle(Color.Black.copy(.10f), r * big, Offset(x, y), style = androidx.compose.ui.graphics.drawscope.Stroke(.7.dp.toPx()))
    }
}
/** Keeps the phone's edge swipe from stealing a drag. */
internal expect fun Modifier.systemGestureExclusion2(): Modifier

/** A place to type. */
@Composable fun Entry(value: String, hint: String, modifier: Modifier = Modifier, size: Number = 16, weight: Int = 400, single: Boolean = true, bare: Boolean = false, end: Boolean = false, lines: Int = 1, keyboard: KeyboardOptions = KeyboardOptions.Default, actions: KeyboardActions = KeyboardActions.Default, set: (String) -> Unit) {
    var on by remember { mutableStateOf(false) }; val h = hue; val shape = RoundedCornerShape(16.dp); val style = words(LocalFaces.current.text, size.toDouble(), weight, h.ink).let { if (end) it.copy(textAlign = androidx.compose.ui.text.style.TextAlign.End) else it }
    DisposableEffect(Unit) { onDispose { if (on) Typing.count-- } }
    BasicTextField(value, set, modifier.onFocusChanged { if (on != it.isFocused) Typing.count += if (it.isFocused) 1 else -1; on = it.isFocused }.semantics { if (value.isEmpty()) contentDescription = hint }, textStyle = style, cursorBrush = SolidColor(h.accent), singleLine = single, minLines = lines, keyboardOptions = keyboard, keyboardActions = actions, decorationBox = { field ->
        Box(Modifier.fillMaxWidth().then(if (bare) Modifier else Modifier.heightIn(min = 52.dp).background(h.solid.copy(if (h.dark) .7f else .9f), shape).border(if (on) 2.dp else 1.dp, if (on) h.accent else h.line, shape).padding(horizontal = 15.dp, vertical = 14.dp)), if (end) Alignment.CenterEnd else if (single) Alignment.CenterStart else Alignment.TopStart) {
            if (value.isEmpty()) BasicTextHint(hint, size, weight); field() } })
}
@Composable private fun BasicTextHint(s: String, size: Number, weight: Int) = T(s, size, weight, hue.quiet, lines = 1)
