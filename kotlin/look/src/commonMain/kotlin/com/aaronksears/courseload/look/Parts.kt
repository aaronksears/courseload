package com.aaronksears.courseload.look

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.core.*
import kotlinx.coroutines.launch
import kotlin.math.*

@Composable fun Head(title: String, line: String, modifier: Modifier = Modifier, size: Number = 32) = Column(modifier, Arrangement.spacedBy(4.dp)) { T(title, size, 700, lines = 1, title = true, fit = true); T(line, 16, color = hue.aside) }

/** Something to sit on, so words read over the strong backgrounds. */
@Composable fun Modifier.panel(on: Boolean = hue.strong) = if (on) clip(RoundedCornerShape(26.dp)).background(hue.sheet).padding(8.dp) else this

/** A heading and what's under it. With `open`, the heading folds it away. */
@Composable fun Part(title: String, modifier: Modifier = Modifier, open: Boolean? = null, fold: () -> Unit = {}, end: @Composable () -> Unit = {}, content: @Composable () -> Unit) {
    // Over the strong backgrounds the heading moves inside a panel, where it always reads. Snow needs a whole panel to land on too, or it would cover the heading.
    val panel = hue.strong || LocalStage.current != null
    Perch(title, modifier.fillMaxWidth()) { Column(if (panel) Modifier.fillMaxWidth().panel(true) else Modifier.fillMaxWidth()) {
    Row(Modifier.padding(horizontal = if (panel) 6.dp else 4.dp).padding(top = if (panel) 4.dp else 0.dp).heightIn(min = if (open != null) 44.dp else 0.dp), verticalAlignment = Alignment.CenterVertically) {
        if (open == null) T(title, 19, 700, title = true, modifier = Modifier.weight(1f)) else {
            val turn by animateFloatAsState(if (open) 90f else 0f, spring(.85f, 500f))
            Row(Modifier.weight(1f).clickable(remember { MutableInteractionSource() }, null, role = Role.Button, onClick = fold).heightIn(min = 44.dp).semantics(true) { heading(); stateDescription = if (open) "Open" else "Closed" }, Arrangement.spacedBy(3.dp), Alignment.CenterVertically) { T(title, 19, 700); Symbol("chevron_right", 23.dp, hue.quiet, modifier = Modifier.rotate(turn)) }
        }
        end()
    }
    AnimatedVisibility(open ?: true, enter = expandVertically(spring(.9f, 500f)) + fadeIn(), exit = shrinkVertically(spring(1f, 600f)) + fadeOut()) { Column(Modifier.padding(top = if (open == null) 9.dp else 4.dp)) { content() } }
} }
}
/** Small words at the end of a heading that do something. */
@Composable fun Link(text: String, onClick: () -> Unit) = Box(Modifier.press(onClick = onClick).heightIn(min = 44.dp).padding(horizontal = 4.dp), Alignment.Center) { T(text, 14, 500, hue.accent) }

val rowShape = RoundedCornerShape(20.dp)
/** One rounded sheet. */
@Composable fun Sheet(modifier: Modifier = Modifier, pad: Dp = 0.dp, gap: Dp = 0.dp, content: @Composable ColumnScope.() -> Unit) = Column(modifier.fillMaxWidth().clip(rowShape).background(hue.row).padding(pad), Arrangement.spacedBy(gap), content = content)
@Composable fun Hairline(inset: Dp = 54.dp) = Box(Modifier.padding(start = inset).fillMaxWidth().height(1.dp).background(hue.line))
/** Rows in one rounded sheet, with a hairline between them. */
@Composable fun <I> Rows(items: List<I>, inset: Dp = 54.dp, modifier: Modifier = Modifier, id: (I) -> Any, row: @Composable (I) -> Unit) = Sheet(modifier) { items.forEachIndexed { n, i -> key(id(i)) { Column { if (n > 0) Hairline(inset); row(i) } } } }
@Composable fun Empty(text: String, modifier: Modifier = Modifier) = Box(modifier.fillMaxWidth().background(hue.row, rowShape).heightIn(min = 58.dp).padding(horizontal = 16.dp, vertical = 12.dp), Alignment.CenterStart) { T(text, color = hue.quiet) }

/** Ink filled to a level. After a change its surface rocks a moment before it settles. */
fun Path.pour(r: Rect, level: Float, slosh: Float): Path {
    reset(); if (level <= 0) return this
    // The surface flattens as it nears the top or the bottom, so it never jumps from wavy to full.
    val edge = (min(level, 1 - level) / .3f).coerceIn(0f, 1f); val calm = edge * edge * (3 - 2 * edge); val top = r.bottom - r.height * level; val wave = r.height * .16f * slosh * calm; val shift = slosh * PI.toFloat() * 3
    moveTo(r.left, r.bottom); for (i in 0..12) { val t = i / 12f; lineTo(r.left + r.width * t, top + wave * sin(t * PI.toFloat() * 2 + shift)) }
    lineTo(r.right, r.bottom); close(); return this
}

/** The circle on every assignment: empty until you start, then ink that rises as you get further, and a check when it's done. A tap takes it to the next of the three. */
@Composable fun Ring(a: Assignment, color: Color, size: Dp = 26.dp, room: DpSize = DpSize(54.dp, 54.dp), onStep: (WorkStatus, Offset) -> Unit) {
    val done = a.isDone; val started = !done && (a.work == WorkStatus.IN_PROGRESS || a.effectiveProgress > 0); val still = LocalStill.current; val haptic = LocalHapticFeedback.current
    val goal = if (done) 1f else if (started) .36f + .64f * a.effectiveProgress / 100f else 0f
    val level by animateFloatAsState(goal, if (still) snap() else spring(1f, 190f)); val slosh = remember { Animatable(0f) }; val pop = remember { Animatable(1f) }; var at by remember { mutableStateOf(Offset.Zero) }
    var last by remember { mutableFloatStateOf(goal) }
    LaunchedEffect(goal) { if (goal == last) return@LaunchedEffect; last = goal; if (done) haptic.performHapticFeedback(HapticFeedbackType.Confirm); if (still) return@LaunchedEffect
        launch { slosh.snapTo(1f); slosh.animateTo(0f, tween(1100, easing = EaseOut)) }; launch { pop.snapTo(1.22f); pop.animateTo(1f, spring(.45f, 320f)) } }
    val check by animateFloatAsState(if (done) 1f else 0f, if (still) snap() else spring(.55f, 420f)); val path = remember { Path() }; val round = remember { Path() }
    Box(Modifier.size(room).clickable(remember { MutableInteractionSource() }, null, role = Role.Button) { onStep(a.work.next, at) }.onGloballyPositioned { at = it.boundsInRoot().center }
        .semantics { contentDescription = "Progress on ${a.title}"; stateDescription = if (done) "Done" else "${a.work.label}, ${a.effectiveProgress} percent" }, Alignment.Center) {
        Canvas(Modifier.size(size).graphicsLayer { scaleX = pop.value; scaleY = pop.value }) {
            val w = 2.6.dp.toPx() * if (size > 30.dp) 1.25f else 1f; val inner = this.size.minDimension / 2 - if (done) 0f else 4.6.dp.toPx() * if (size > 30.dp) 1.25f else 1f; val r = Rect(center, inner)
            drawCircle(color.copy(if (started) .2f else .04f)); round.reset(); round.addOval(r); clipPath(round) { drawPath(path.pour(r, level, slosh.value), color) }
            drawCircle(color, this.size.minDimension / 2 - w / 2, style = Stroke(w))
        }
        if (check > .02f) Symbol("check", size * .72f, if (color.luminance() > .45f) rgb(0x15183A) else Color.White, true, modifier = Modifier.graphicsLayer { val s = .3f + .7f * check; scaleX = s; scaleY = s; alpha = check.coerceIn(0f, 1f) })
    }
}

/** A class's icon on its own soft color. */
@Composable fun Tile(k: Klass, size: Dp = 52.dp, modifier: Modifier = Modifier) { val (back, mark) = hue.tile(k); Box(modifier.size(size).background(back, RoundedCornerShape(size * .28f)), Alignment.Center) { Symbol(ClassIcon.of(k).symbol, size * .54f, mark, true) } }

/** How full a day is: one drop of ink for each thing on it. */
@Composable fun Dots(all: List<Pair<Color, Boolean>>, size: Dp = 13.dp) = Row(Modifier.height(size), Arrangement.spacedBy(1.dp), Alignment.CenterVertically) {
    val shown = all.take(if (all.size > 4) 3 else 4); val h = hue
    Canvas(Modifier.size(if (shown.isEmpty()) 0.dp else size + (size - 5.dp) * (shown.size - 1), size).graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }) {
        val r = this.size.height / 2; shown.forEachIndexed { i, (c, done) -> drawCircle(c.copy(if (done) .3f else .9f), r, Offset(r + (r * 2 - 5.dp.toPx()) * i, r), blendMode = if (h.dark) BlendMode.Screen else BlendMode.Multiply) } }
    if (all.size > 4) T("+${all.size - 3}", 10, 600, h.quiet)
}

/** How far through the semester you are: the week, a bar with days off and finals marked, and what's next. */
@Composable fun SemesterBar(term: Term?, today: String, edit: () -> Unit) {
    val s = term?.status(today) ?: TermStatus(TermPhase.NODATES); val h = hue
    Row(verticalAlignment = Alignment.CenterVertically) { T(term?.name ?: "Semester", 16, 600, lines = 1, title = true, modifier = Modifier.weight(1f)); if (s.phase == TermPhase.NODATES) Push("Add Dates", small = true, onClick = edit) else T(now(s), 16, 500, lines = 1, digits = true) }
    if (term == null || s.phase == TermPhase.NODATES) return
    val far by animateFloatAsState(s.progress.toFloat(), if (LocalStill.current) snap() else spring(1f, 150f))
    Canvas(Modifier.fillMaxWidth().height(10.dp).semantics { contentDescription = "${(s.progress * 100).roundToInt()}% of the way through ${term.name}" }) {
        fun mark(m: TermMark, c: Color) = drawRect(c, Offset(size.width * m.from.toFloat(), 0f), Size(max(3.dp.toPx(), size.width * (m.to - m.from).toFloat()), size.height))
        clipPath(Path().apply { addRoundRect(RoundRect(size.toRect(), CornerRadius(size.height / 2))) }) {
            drawRect(h.ink.copy(.1f)); s.marks.forEach { mark(it, h.ink.copy(if (it.finals) .2f else .32f)) }; drawRect(h.accent, size = Size(size.width * far, size.height))
            s.marks.filter { !it.finals && it.to <= s.progress }.forEach { mark(it, h.onAccent.copy(.55f)) } // passed days off show through what's filled
        }
    }
    val n = next(term, s, today)
    // The first and last day at the ends, and one label under its mark, as near as the ends allow.
    Layout({ T(Day.format(term.startDate!!, Day.SHORT), 14, color = h.quiet, lines = 1); T(n?.first ?: "", 14, color = h.quiet, lines = 1); T(Day.format(term.lastDay!!, Day.SHORT), 14, color = h.quiet, lines = 1) }) { m, c ->
        val loose = c.copy(minWidth = 0, minHeight = 0); val a = m[0].measure(loose); val z = m[2].measure(loose); val gap = 14.dp.roundToPx(); val b = m[1].measure(loose.copy(maxWidth = max(0, c.maxWidth - a.width - z.width - gap * 2)))
        layout(c.maxWidth, maxOf(a.height, b.height, z.height)) { a.place(0, 0); b.place((c.maxWidth * (n?.second ?: .5) - b.width / 2).roundToInt().coerceAtLeast(a.width + gap).coerceAtMost(c.maxWidth - z.width - gap - b.width), 0); z.place(c.maxWidth - z.width, 0) }
    }
}
private fun now(s: TermStatus) = when (s.phase) {
    TermPhase.NODATES -> ""; TermPhase.BEFORE -> "Starts ${inDays(s.startsIn)}"; TermPhase.CLASSES, TermPhase.DAYOFF -> "Week ${s.week} of ${s.weeks}"
    TermPhase.BETWEEN -> "Finals ${inDays(s.finalsIn ?: 0)}"; TermPhase.FINALS -> if (s.endsIn == 0) "Last day of finals" else "Finals end ${inDays(s.endsIn)}"; TermPhase.AFTER -> "Finished"
}
/** The next day off, or finals when there isn't one before them, and where its mark is on the bar. */
private fun next(t: Term, s: TermStatus, today: String): Pair<String, Double>? {
    fun named(d: DayOff) = d.label?.ifEmpty { null } ?: "Day off"
    fun at(day: String) = (Day.between(t.startDate!!, day) + .5) / max(1, Day.between(t.startDate!!, t.lastDay!!) + 1)
    return when (s.phase) {
        TermPhase.DAYOFF -> s.todayOff?.let { "${named(it)} today" to at(today) }
        TermPhase.BEFORE, TermPhase.CLASSES -> s.nextOff?.let { "${named(it)}, ${Day.format(it.start, Day.SHORT)}" to at(it.start) } ?: t.finalsStart?.let { "Finals, ${Day.format(it, Day.SHORT)}" to at(it) }
        else -> null
    }
}

/** The stack of books, in the palette's colors. */
@Composable fun Books(size: Dp, modifier: Modifier = Modifier) { val h = hue; val bloom = rgb(Shade.number(h.palette.shapes.getOrNull(1) ?: h.palette.accent))
    Canvas(modifier.size(size)) { val k = this.size.width / 40
        fun bar(x: Float, y: Float, w: Float, t: Float, r: Float, c: Color) = drawRoundRect(c, Offset(x * k, y * k), Size(w * k, t * k), CornerRadius(r * k))
        bar(6f, 27f, 29f, 8f, 2.5f, h.accent); bar(10f, 29.75f, 19f, 2.5f, 1.25f, h.onAccent.copy(.55f)); bar(9f, 17.5f, 25f, 8f, 2.5f, bloom); bar(27f, 17.5f, 3f, 8f, 0f, h.ink.copy(.25f)); bar(4f, 8f, 27f, 8f, 2.5f, h.ink); bar(8f, 10.75f, 15f, 2.5f, 1.25f, h.page.copy(.6f)) } }
