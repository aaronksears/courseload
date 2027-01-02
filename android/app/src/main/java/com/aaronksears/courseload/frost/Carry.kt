package com.aaronksears.courseload.frost

import androidx.compose.animation.core.*
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.*
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.look.*
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlin.math.max
import kotlin.math.min

/** Dragging work on the Week page: the card lifts, follows your finger, and settles where it's dropped (ios/App/B/Carrying.swift). Everything is measured from the corner of the screen. */
@Stable class Carry(private val scope: CoroutineScope, private val haptic: HapticFeedback, private val slack: Float) {
    class Card(val title: String, val color: Color?, val from: Rect)
    /** The assignment, to-do or block that's been picked up, and the day, list or hours it's held over. */
    var id by mutableStateOf<String?>(null); var over by mutableStateOf<String?>(null)
    var card by mutableStateOf<Card?>(null); private set
    var at by mutableStateOf(Offset.Zero)
    private var began = Offset.Zero
    /** It has left its row, so it's small enough to see past; then it's going into the place it was dropped on. */
    var loose by mutableStateOf(false); private set
    var landed by mutableStateOf(false); private set
    val lift = Animatable(0f); val sink = Animatable(0f)
    /** Where each day is. The ones in the row that floats at the top end with a plus. */
    val days = mutableMapOf<String, Rect>(); val lists = mutableMapOf<String, Rect>()
    var takes: (String, String) -> Boolean = { _, _ -> false }; var take: (String, String) -> Unit = { _, _ -> }
    class Hours(val area: () -> Rect, val aim: (Float?) -> Unit, val drop: (String) -> Unit)
    var hours: Hours? = null
    /** What moves along when the page scrolls under a block of time. */
    var follow: (() -> Unit)? = null
    val foot get() = (days.filterKeys { it.endsWith("+") }.ifEmpty { days }).values.maxOfOrNull { it.bottom } ?: 0f

    fun day(p: Offset) = (days.entries.firstOrNull { it.key.endsWith("+") && it.value.contains(p) } ?: days.entries.firstOrNull { it.value.contains(p) })?.key?.take(10)
    fun done() { id = null; over = null; card = null; loose = false; landed = false; hours?.aim?.invoke(null) }
    fun lift(id: String, c: Card, p: Offset) { done(); began = p; at = p; card = c; this.id = id; haptic.performHapticFeedback(HapticFeedbackType.LongPress); scope.launch { lift.snapTo(0f); sink.snapTo(0f) } }
    fun move(p: Offset) {
        if (card == null || landed) return
        at = p
        if (!loose) { if ((p - began).getDistance() <= slack) return; loose = true; scope.launch { lift.animateTo(1f, spring(.9f, 700f)) } }
        aim()
    }
    /** Again when the page scrolls under your finger. */
    fun aim() {
        val id = id; if (id == null || card == null || !loose || landed) return
        var to = day(at)?.let { if (takes(id, it)) it else "" } // a day that has it already takes nothing, and hides what's under it
        val h = hours
        if (to == null && h != null && !id.startsWith("todo:")) { val a = h.area(); if (at.y >= max(a.top, foot) && at.y <= a.bottom) { h.aim(at.y); to = "hours" } }
        if (to != "hours") h?.aim?.invoke(null)
        if (to == null) to = lists.entries.firstOrNull { it.value.contains(at) && takes(id, it.key) }?.key
        if (to == "") to = null
        if (to != over) { over = to; if (to != null) haptic.performHapticFeedback(HapticFeedbackType.SegmentTick) }
    }
    fun drop(cancelled: Boolean = false) {
        val id = id; if (id == null || card == null || landed) return
        val to = if (cancelled || !loose) null else over
        if (to == "hours") { hours?.drop?.invoke(id); done(); return }
        if (to == null) { over = null; scope.launch { lift.animateTo(0f, spring(1f, 700f)); if (this@Carry.id == id) done() }; return }
        haptic.performHapticFeedback(HapticFeedbackType.Confirm); landed = true
        (days["$to+"] ?: days[to])?.let { at = it.center }
        take(to, id); scope.launch { sink.animateTo(1f, tween(240, easing = FastOutSlowInEasing)); if (this@Carry.id == id) done() }
    }
}
val LocalCarry = staticCompositionLocalOf<Carry?> { null }

/** Hold, then drag. A quick swipe still scrolls and a tap still opens. */
fun Modifier.holdToDrag(key: Any, began: (Offset) -> Unit, moved: (Offset) -> Unit, ended: (Boolean) -> Unit): Modifier = pointerInput(key) {
    awaitEachGesture {
        val down = awaitFirstDown(false); val held = awaitLongPressOrCancellation(down.id) ?: return@awaitEachGesture
        began(held.position); var whole = false
        try { while (true) {
            // Before anything under it, so letting go isn't taken for a tap and the page doesn't scroll.
            val c = awaitPointerEvent(PointerEventPass.Initial).changes.firstOrNull { it.id == down.id } ?: break
            val up = c.changedToUpIgnoreConsumed(); c.consume()
            if (up) { whole = true; break }; if (!c.pressed) break
            moved(c.position)
        } } finally { ended(!whole) }
    }
}
@Composable fun Modifier.carried(id: String, title: String, color: Color? = null): Modifier {
    val c = LocalCarry.current ?: return this; var place by remember { mutableStateOf<LayoutCoordinates?>(null) }
    val now by rememberUpdatedState(Triple(id, title, color)); fun root(p: Offset) = place?.takeIf { it.isAttached }?.localToRoot(p) ?: p
    return graphicsLayer { alpha = if (c.card != null && c.id == id) .3f else 1f }.onPlaced { place = it }
        .holdToDrag(id, { p -> val r = place!!.let { Rect(it.positionInRoot(), it.size.toSize()) }; c.lift(now.first, Carry.Card(now.second, now.third, r), root(p)) }, { c.move(root(it)) }, { c.drop(it) })
}
/** A list that work can be dropped on. It gets an outline while something is held over it. */
@Composable fun Modifier.takesWork(key: String): Modifier { val c = LocalCarry.current ?: return this; DisposableEffect(key) { onDispose { c.lists.remove(key) } }
    return onGloballyPositioned { c.lists[key] = it.boundsInRoot() }.then(if (c.over == key) Modifier.border(2.dp, hue.accent, RoundedCornerShape(20.dp)) else Modifier) }

/** The card you're holding, over everything else on the page. */
@Composable fun CarriedCard(c: Carry, width: Float) {
    val k = c.card ?: return; val h = hue; val d = LocalDensity.current
    val under by animateFloatAsState(if (c.at.y < c.foot + with(d) { 46.dp.toPx() }) 74f else -36f, spring(.9f, 500f)); val shown by animateFloatAsState(if (c.over == "hours") 0f else 1f, tween(140)); val t = c.lift.value
    with(d) {
        val w = lerp(k.from.width.toDp(), min(290f, width.toDp().value - 20).dp, t); val tall = lerp(k.from.height.toDp(), 50.dp, t)
        // Above your finger, or under it near the days, so it never covers them.
        val goal = if (c.landed) c.at else Offset(c.at.x.coerceIn(w.toPx() / 2 + 10.dp.toPx(), max(w.toPx() / 2 + 10.dp.toPx(), width - w.toPx() / 2 - 10.dp.toPx())), c.at.y + under.dp.toPx())
        val p = androidx.compose.ui.geometry.lerp(k.from.center, goal, t); val s = (1 + .03f * (1 - t)) * (1 - .8f * c.sink.value)
        Row(Modifier.offset { IntOffset((p.x - w.toPx() / 2).toInt(), (p.y - tall.toPx() / 2).toInt()) }.size(w, tall).graphicsLayer { scaleX = s; scaleY = s; alpha = shown * (1 - c.sink.value) }
            .dropShadow(RoundedCornerShape(16.dp), Shadow(20.dp, Color.Black, offset = DpOffset(0.dp, 8.dp), alpha = .22f)).background(h.solid, RoundedCornerShape(16.dp)).padding(horizontal = 15.dp), Arrangement.spacedBy(11.dp), Alignment.CenterVertically) {
            Box(Modifier.size(22.dp).border(2.6.dp, k.color ?: h.quiet, if (k.color != null) CircleShape else RoundedCornerShape(7.dp))); T(k.title, 16, 600, lines = 1)
        }
    }
}
/** While something is held near the top or bottom, the page scrolls. */
@Composable fun ScrollWhileCarrying(c: Carry, scroll: ScrollState, height: Float, moved: () -> Unit) {
    val d = LocalDensity.current; val now by rememberUpdatedState(moved)
    LaunchedEffect(c.id != null) {
        if (c.id == null) return@LaunchedEffect
        val up = with(d) { 210.dp.toPx() }; val down = height - with(d) { 150.dp.toPx() }; val reach = with(d) { 90.dp.toPx() }; var last = withFrameNanos { it }
        while (true) withFrameNanos { t ->
            val s = (t - last) / 1e9f; last = t; val y = c.at.y
            val pull = if (c.card != null && !c.loose || c.landed || c.over in c.days) 0f else if (y < up) max(-1f, (y - up) / reach) else if (y > down) min(1f, (y - down) / reach) else 0f
            if (pull != 0f && scroll.dispatchRawDelta(pull * with(d) { 460.dp.toPx() } * s) != 0f) now()
        }
    }
}
