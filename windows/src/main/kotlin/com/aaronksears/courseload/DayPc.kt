package com.aaronksears.courseload

import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.input.key.*
import androidx.compose.ui.input.pointer.*
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.frost.*
import com.aaronksears.courseload.look.*
import kotlin.math.*

private const val TALL = 1.05f
private enum class Hold { CARD, MOVE, SIZE, NEW }
@Stable private class DayBoard { var hold by mutableStateOf<Hold?>(null); var id by mutableStateOf(""); /** Where it would land; null while a card isn't over the day. */ var start by mutableStateOf<Int?>(null); var minutes by mutableIntStateOf(60); /** Exactly where the pointer has it. */ var top by mutableFloatStateOf(0f); var length by mutableFloatStateOf(60f); var at by mutableStateOf(Offset.Zero); var wide = 0f; var grab = Offset.Zero; var anchor = 0f
    val rows = HashMap<String, Rect>(); val slots = HashMap<String, Rect>(); var grid = Rect.Zero; var port = Rect.Zero; var side = Rect.Zero; fun clear() { hold = null; id = ""; start = null } }
private val round = RoundedCornerShape(10.dp)
private fun undone(b: WorkBlock) { val body = if (b.assignmentId != null) patch("date" to b.date, "start" to b.start, "minutes" to b.minutes, "assignment_id" to b.assignmentId) else patch("date" to b.date, "start" to b.start, "minutes" to b.minutes, "title" to b.title); store.act { if (deleteBlock(b.id)) say("Removed.", "Undo") { act { createBlock(body) } } } }
private fun set(b: WorkBlock, start: Int, minutes: Int) { if (BlockTime.hhmm(start) != b.start || minutes != b.minutes) store.act { updateBlock(b.id, patch("start" to BlockTime.hhmm(start), "minutes" to minutes)) } }

/** One day by the hour. Drag a card in to give it a time, drag a block to move it or its lower edge to resize it, and drag open time to make a new one. */
@Composable fun DayPc() { val d = data; val n = nav; val h = hue; val t = minute(); val today = t.toLocalDate().toString(); val day = n.day; val now = if (day == today) t.minutes else null; val awake = resumed(); val b = remember { DayBoard() }; var origin by remember { mutableStateOf(Offset.Zero) }; val one = LocalDensity.current; val k = TALL * one.density; var sheet by remember { mutableStateOf<Aim?>(null) }
    LaunchedEffect(day, awake) { if (awake) { store.loadDays(day, day); loadPeople() } }
    val p = remember(d, day, today) { d.day(day, today) }; val plan by rememberUpdatedState(p); val mine by rememberUpdatedState(mineOnly); val on by rememberUpdatedState(day)
    fun give(a: Assignment) { val m = DayPlan.length(a); store.act { createBlock(patch("date" to day, "assignment_id" to a.id, "start" to BlockTime.hhmm(p.firstFree(m, now ?: (9 * 60))), "minutes" to m)) } }
    fun open(x: WorkBlock) { Picked_.id = x.id; sheet = Aim(BlockTime.minutes(x.start) ?: 0, x.minutes, x.assignmentId, x) }
    fun minuteAt(y: Float) = plan.from + (y - b.grid.top) / k
    fun begin(s: Offset): Boolean { val card = if (b.side.contains(s)) b.rows.entries.firstOrNull { it.value.contains(s) } else null
        if (card != null) { val a = store.data.value.assignment(card.key) ?: return false; b.grab = Offset(s.x - card.value.left, min(s.y - card.value.top, 30 * one.density)); b.wide = card.value.width; b.minutes = DayPlan.length(a); b.id = a.id; b.hold = Hold.CARD; return true }
        if (!b.port.contains(s)) return false; val slot = b.slots.entries.firstOrNull { it.value.contains(s) }
        if (slot != null) { val x = store.data.value.blocks[slot.key] ?: return false; val at = BlockTime.minutes(x.start) ?: 0; val size = s.y > slot.value.bottom - min(11 * one.density, slot.value.height / 3); b.minutes = x.minutes; b.start = at; b.top = at.toFloat(); b.length = x.minutes.toFloat(); b.anchor = minuteAt(s.y) - if (size) at + x.minutes else at; b.id = x.id; b.hold = if (size) Hold.SIZE else Hold.MOVE; return true }
        if (!b.grid.contains(s)) return false; b.anchor = (minuteAt(s.y).toInt() / 15 * 15).toFloat(); b.start = b.anchor.toInt(); b.minutes = 15; b.top = b.anchor; b.length = 15f; b.hold = Hold.NEW; return true }
    fun move(q: Offset) { val at = minuteAt(q.y); fun fit(m: Float) = BlockTime.snap(m.roundToInt()).coerceIn(0, 24 * 60 - b.minutes)
        when (b.hold) { Hold.CARD -> { b.at = q - b.grab; b.start = if (b.port.contains(q)) fit(minuteAt(q.y - b.grab.y)) else null }; Hold.MOVE -> { b.top = (at - b.anchor).coerceIn(0f, 24f * 60 - b.minutes); b.start = fit(b.top) }
            Hold.SIZE -> { val s = b.start ?: 0; b.length = (at - b.anchor - b.top).coerceIn(15f, 24f * 60 - s); b.minutes = max(15, BlockTime.snap(b.length.roundToInt())) }; Hold.NEW -> { val end = at.coerceIn(0f, 24f * 60); val first = b.anchor.toInt(); val snap = BlockTime.snap(end.roundToInt()); b.top = min(b.anchor, end); b.length = max(15f, abs(end - b.anchor)); b.start = max(0, min(first, snap)); b.minutes = max(15, min(24 * 60 - b.start!!, abs(snap - first))) }; null -> {} } }
    fun drop() { val s = b.start; val id = b.id; val m = b.minutes; val what = b.hold; if (s != null) when (what) { Hold.CARD -> store.act { createBlock(patch("date" to on, "assignment_id" to id, "start" to BlockTime.hhmm(s), "minutes" to m)) }; Hold.MOVE, Hold.SIZE -> store.data.value.blocks[id]?.let { set(it, s, m) }; Hold.NEW -> sheet = Aim(s, m); null -> {} }; b.clear() }
    PageKeys { e -> if (!mineOnly || e.type != KeyEventType.KeyDown) false else { val ids = p.slots.filter { it.kind == DayPlan.Kind.BLOCK }.map { it.id } + p.needs.map { it.id }; val i = ids.indexOf(Picked_.id); val x = d.blocks[Picked_.id]; val up = e.key == Key.DirectionUp
        when (e.key) { Key.DirectionUp, Key.DirectionDown -> if (e.isCtrlPressed) { if (x == null) false else { val s = BlockTime.minutes(x.start) ?: 0; set(x, (s + if (up) -15 else 15).coerceIn(0, 24 * 60 - x.minutes), x.minutes); true } } else if (ids.isEmpty()) false else { Picked_.id = ids[(i + if (up) -1 else 1).coerceIn(0, ids.size - 1)]; true }
            Key.Enter -> { val a = p.needs.firstOrNull { it.id == Picked_.id }; if (x != null) open(x) else if (a != null) { if (e.isCtrlPressed) give(a) else n.over = Over.Work(a.id) }; x != null || a != null }; Key.Delete, Key.Backspace -> if (x == null) false else { undone(x); true }; else -> false } } }
    Box { Column(Modifier.fillMaxSize().onGloballyPositioned { origin = it.positionInRoot() }.pointerInput(Unit) { val slack = 4.dp.toPx(); awaitEachGesture { val down = awaitFirstDown(false, PointerEventPass.Initial); if (!mine || !currentEvent.buttons.isPrimaryPressed) return@awaitEachGesture; val s = down.position + origin; var whole = false
        try { while (true) { val c = awaitPointerEvent(PointerEventPass.Initial).changes.first(); if (!c.pressed) { if (b.hold != null) { c.consume(); whole = true }; break }; if (b.hold == null && ((c.position - down.position).getDistance() < slack || !begin(s))) { if ((c.position - down.position).getDistance() >= slack) break; continue }; c.consume(); move(c.position + origin) } } finally { if (whole) drop() else b.clear() } } }
        .padding(start = 26.dp, end = 26.dp, top = 16.dp, bottom = 22.dp + LocalFoot.current), Arrangement.spacedBy(14.dp)) {
        Title(Day.format(day, Day.FULL), chosenName() ?: line(p, now)) { WhoseMenu() }
        if (!mineOnly) Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) { Snug { SharedHours(whose, day) } } else Row(Modifier.weight(1f), Arrangement.spacedBy(14.dp)) {
            val scroll = rememberScrollState(); LaunchedEffect(day) { scroll.scrollTo(max(0f, ((now?.minus(90) ?: (8 * 60)) - p.from) * k).toInt()) }
            Column(Modifier.weight(1f).fillMaxHeight().sheet().onGloballyPositioned { b.port = it.boundsInRoot() }.verticalScroll(scroll).padding(14.dp), Arrangement.spacedBy(6.dp)) {
                for (e in p.allDay) Box(Modifier.padding(start = 70.dp).background(h.tint(e.color).copy(.2f), RoundedCornerShape(8.dp)).padding(horizontal = 10.dp, vertical = 5.dp)) { T(e.title, 12, 500, lines = 1) }
                Box(Modifier.fillMaxWidth().height(((p.to - p.from) * TALL + 20).dp)) {
                    for (m in p.from..p.to step 60) Row(Modifier.offset(y = ((m - p.from) * TALL).dp).height(18.dp).clearAndSetSemantics {}, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { T(BlockTime.clock(m), 12, color = h.quiet, digits = true, lines = 1, fit = true, align = TextAlign.End, modifier = Modifier.width(56.dp)); Box(Modifier.weight(1f).height(1.dp).background(h.line)) }
                    BoxWithConstraints(Modifier.padding(start = 70.dp).offset(y = 9.dp).fillMaxWidth().height(((p.to - p.from) * TALL).dp).onGloballyPositioned { b.grid = Rect(it.positionInRoot(), it.size.toSize()) }.semantics { onClick("Add a block") { sheet = Aim(p.firstFree(60, now ?: (9 * 60)), 60); true } }) { val w = maxWidth; val lanes = BlockTime.lanes(p.slots.map { it.start to it.end })
                        p.slots.forEachIndexed { i, s -> key(s.id) { val (lane, of) = lanes[i]; val it = w / of; val held = b.id == s.id && (b.hold == Hold.MOVE || b.hold == Hold.SIZE)
                            if (held) Box(Modifier.offset(it * lane, (((b.start ?: 0) - p.from) * TALL).dp).size(it - if (of > 1) 4.dp else 0.dp, (b.minutes * TALL - 2).dp).dashed(h.accent))
                            Slot(s, if (held) b.length else s.minutes.toFloat(), if (held) BlockTime.range(b.start ?: 0, b.minutes) else null, b, Modifier.offset(it * lane, ((if (held) b.top else s.start.toFloat()) - p.from).times(TALL).dp).width(it - if (of > 1) 4.dp else 0.dp).then(if (held) Modifier.dropShadow(round, Shadow(12.dp, Color.Black, offset = DpOffset(0.dp, 5.dp), alpha = .2f)) else Modifier)) { val x = d.blocks[s.id]; if (x != null) open(x) else if (s.kind == DayPlan.Kind.MEETING) n.lecture(s.id.drop(6), day) } } }
                        val s = b.start; if (s != null && (b.hold == Hold.CARD || b.hold == Hold.NEW)) { val new = b.hold == Hold.NEW; Box(Modifier.offset(y = (((if (new) b.top else s.toFloat()) - p.from) * TALL).dp).fillMaxWidth().height(((if (new) b.length else b.minutes.toFloat()) * TALL - 2).dp).background(h.accent.copy(.22f), round).border(1.5.dp, h.accent, round).padding(horizontal = 10.dp, vertical = 2.dp)) { T(BlockTime.range(s, b.minutes), 12, 600, digits = true, lines = 1) } } }
                    if (now != null && now in p.from..p.to) Row(Modifier.padding(start = 62.dp).offset(y = ((now - p.from) * TALL + 4.5f).dp).clearAndSetSemantics {}, verticalAlignment = Alignment.CenterVertically) { Box(Modifier.size(9.dp).background(h.accent, CircleShape)); Box(Modifier.weight(1f).height(2.dp).background(h.accent)) } } }
            Column(Modifier.width(290.dp).fillMaxHeight().onGloballyPositioned { b.side = it.boundsInRoot() }.verticalScroll(rememberScrollState()), Arrangement.spacedBy(14.dp)) { Panel("Needs a time") { if (p.needs.isEmpty()) Quiet("Everything for this day has a time."); for (a in p.needs) key(a.id) { DisposableEffect(Unit) { onDispose { b.rows.remove(a.id) } }; Box(Modifier.onGloballyPositioned { b.rows[a.id] = it.boundsInRoot() }.graphicsLayer { alpha = if (b.hold == Hold.CARD && b.id == a.id) .35f else 1f }) { WorkCard(a, Modifier.opens(a), due = true) } } }; TodoPanel(day) } } }
        if (b.hold == Hold.CARD) d.assignment(b.id)?.let { a -> WorkCard(a, Modifier.graphicsLayer { translationX = b.at.x - origin.x; translationY = b.at.y - origin.y; alpha = if (b.start == null) 1f else .85f }.width(with(one) { b.wide.toDp() }).dropShadow(small, Shadow(18.dp, Color.Black, offset = DpOffset(0.dp, 8.dp), alpha = .22f)), due = true, back = h.solid) } }
    sheet?.let { s -> CompositionLocalProvider(LocalAnchor provides Anchor(remember(s) { Mouse.at }, 400.dp)) { BlockSheet(s, day) { sheet = null } } } }
private fun line(p: DayPlan, now: Int?): String { val work = if (p.planned == 0) "No work has a time yet." else "${BlockTime.duration(p.planned)} of work planned."; val f = p.longestFree(max(8 * 60, ((now ?: 0) + 14) / 15 * 15)) ?: return work; return "$work Longest free stretch: ${BlockTime.range(f.first, f.second - f.first)}." }
private fun Modifier.dashed(c: Color) = background(c.copy(.14f), round).drawBehind { drawRoundRect(c.copy(.7f), style = Stroke(1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))), cornerRadius = CornerRadius(10.dp.toPx())) }
@Composable private fun Slot(s: DayPlan.Slot, minutes: Float, held: String?, b: DayBoard, modifier: Modifier, tap: () -> Unit) { val h = hue; val color = h.tint(s.hex); val own = s.kind == DayPlan.Kind.BLOCK; val tall = minutes * TALL; var menu by remember { mutableStateOf(false) }; DisposableEffect(s.id) { onDispose { b.slots.remove(s.id) } }; val resize = remember { PointerIcon(java.awt.Cursor(java.awt.Cursor.S_RESIZE_CURSOR)) }
    Box(modifier.height(max(16f, tall - 2).dp).onGloballyPositioned { b.slots[s.id] = it.boundsInRoot() }.clip(round).background(if (own || held != null) h.solid else Color.Transparent).background(if (own) Color.Transparent else color.copy(.2f)).then(if (own) Modifier.border(1.dp, h.line, round).lit(held != null || Picked_.id == s.id, round).aside { menu = true } else Modifier).then(if (s.kind == DayPlan.Kind.EVENT) Modifier else Modifier.clickable(onClick = tap)).semantics(true) { contentDescription = "${s.title}, ${BlockTime.range(s.start, s.minutes)}" }) {
        Row(Modifier.fillMaxSize().padding(horizontal = 10.dp, vertical = if (tall > 30) 6.dp else 1.dp), Arrangement.spacedBy(9.dp)) { if (own) Box(Modifier.width(4.dp).fillMaxHeight().background(color, CircleShape)); Column(Modifier.weight(1f)) { T(s.title, 13, 600, if (s.done) h.quiet else h.ink, strike = s.done, lines = 1); if (tall > 42) T(held ?: listOf(BlockTime.range(s.start, s.minutes), s.sub).filter { it.isNotEmpty() }.joinToString(", "), 12, color = h.quiet, digits = true, lines = 1) }; if (held != null && tall <= 42) T(held, 12, 500, h.quiet, digits = true, lines = 1); if (s.kind == DayPlan.Kind.MEETING) T("Class", 12, color = h.quiet, lines = 1) }
        if (own) Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(min(11f, tall / 3).dp).pointerHoverIcon(resize), Alignment.Center) { if (tall > 42) Box(Modifier.size(30.dp, 3.dp).background(h.quiet.copy(.4f), CircleShape)) }
        if (menu) Choices(true, { menu = false }) { Choice("Remove This Time", "close", bad = true) { menu = false; store.data.value.blocks[s.id]?.let(::undone) } } } }
