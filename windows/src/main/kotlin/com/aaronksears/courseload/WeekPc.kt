package com.aaronksears.courseload

import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.input.key.*
import androidx.compose.ui.input.pointer.*
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.frost.*
import com.aaronksears.courseload.look.*
import kotlin.math.*
import kotlinx.coroutines.launch

fun span(week: String, sunday: Boolean): String { val a = if (sunday) week else Day.add(1, week); val b = Day.add(6, week); return Day.format(a, Day.LONG) + " to " + Day.format(b, if (a.take(7) == b.take(7)) "d" else Day.LONG) }
private const val NONE = "unplanned"

/** Where everything on the week is, for dragging. Only the card in the air moves with the pointer. */
@Stable private class Board { var held by mutableStateOf<String?>(null); var over by mutableStateOf(""); var at by mutableStateOf(Offset.Zero); var size by mutableStateOf(Size.Zero); var landing by mutableStateOf(false); var grab = Offset.Zero; var tight = false; val rows = HashMap<String, Rect>(); val columns = HashMap<String, Rect>(); val ports = HashMap<String, Rect>()
    fun row(p: Offset) = rows.entries.firstOrNull { (k, r) -> r.contains(p) && ports[k.substringBefore('|')]?.contains(p) != false }?.key
    fun nearest(p: Offset) = columns.minByOrNull { (_, r) -> hypot(max(max(r.left - p.x, 0f), p.x - r.right), max(max(r.top - p.y, 0f), p.y - r.bottom)) }?.key }

/** The week as a board: a column for each day, and one for what has no day. Cards drag between them. */
@Composable fun WeekPc() { val d = data; val n = nav; val h = hue; val today = minute().toLocalDate().toString(); val awake = resumed(); val scope = rememberCoroutineScope(); var sunday by flag("b.week.sunday", true); val week = Day.weekStart(n.day); val b = remember { Board() }; val still = LocalStill.current; var origin by remember { mutableStateOf(Offset.Zero) }
    LaunchedEffect(week, awake) { if (awake) { store.loadDays(week, Day.add(6, week)); loadPeople() } }
    val plan = remember(d.work, week, today, sunday, b.held, b.over) { WeekPlan(d.work, week, today, sunday, b.held?.let { it to b.over.takeIf { o -> o != NONE } }) }; val held = d.todos.firstOrNull { it.dragId == b.held }; val todos = held?.let { Todo.moving(it.id, null, d.todos, b.over.takeIf { o -> o != NONE && o.isNotEmpty() } ?: it.date) } ?: d.todos
    fun move(a: Assignment, to: String?) { if (to != null) store.plan(a.id, to) else WeekPlan.move(a, null)?.let { p -> store.act { val own = a.preferredDate ?: a.dueDate; if (update(a.id, p)) say(if (Day.between(week, own) in 0..6) "${a.title} went back to ${Day.format(own, "EEEE")}, the day it's due." else "Unplanned.", "Undo") { act { update(a.id, WeekPlan.undo(p, a)) } } } } }
    val days by rememberUpdatedState(plan.days); val canDrag by rememberUpdatedState(mineOnly)
    fun land() { val id = b.held ?: return; val to = b.over.takeIf { it != NONE }; val s = store.data.value; val a = s.assignment(id); val from = b.at; val goal = b.rows["${b.over}|$id"]; b.landing = true
        if (a != null) move(a, to) else if (to != null) store.plan(id, to)
        scope.launch { if (goal != null && !still) Animatable(0f).animateTo(1f, tween(200, easing = FastOutSlowInEasing)) { b.at = lerp(from, goal.topLeft, value) }; b.held = null; b.landing = false } }
    PageKeys { e -> if (mineOnly) weekKeys(e, plan, n, ::move) else false }
    Box(Modifier.fillMaxSize()) { Column(Modifier.fillMaxSize().onGloballyPositioned { origin = it.positionInRoot() }.pointerInput(Unit) { val slack = 4.dp.toPx(); awaitEachGesture { val down = awaitFirstDown(false, PointerEventPass.Initial); if (!canDrag || b.landing || !currentEvent.buttons.isPrimaryPressed) return@awaitEachGesture; val start = down.position + origin; val key = b.row(start) ?: return@awaitEachGesture; var gone = false
        try { while (true) { val c = awaitPointerEvent(PointerEventPass.Initial).changes.first(); if (!c.pressed) { if (b.held != null) c.consume(); gone = b.held != null; break }; val p = c.position + origin
            if (b.held == null) { if ((p - start).getDistance() < slack || Typing.now) continue; val r = b.rows[key] ?: break; b.grab = start - r.topLeft; b.size = r.size; b.over = key.substringBefore('|'); b.at = r.topLeft; b.held = key.substringAfter('|') }
            c.consume(); b.at = p - b.grab; val to = b.nearest(p); if (to != null && to != b.over && (to == NONE || to in days) && !(to == NONE && b.held!!.startsWith("todo:"))) b.over = to } } finally { if (gone) land() else b.held = null } } }
        .padding(start = 26.dp, end = 26.dp, top = 16.dp, bottom = 22.dp + LocalFoot.current), Arrangement.spacedBy(6.dp)) {
        val out = if (sunday || !mineOnly) 0 else d.work.count { a -> a.plannedDate == week && !a.isDone && plan.unplanned.none { it.id == a.id } } + Todo.on(week, d.todos).count { !it.isDone } + d.events[week].orEmpty().size
        Title(span(week, sunday), chosenName() ?: line(plan)) { WhoseMenu(); if (out > 0) PillButton("$out on Sunday") { sunday = true }; MoreMenu("Week options") { close -> Choice("Show Sunday", on = sunday) { close(); sunday = !sunday } } }
        if (!mineOnly) Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(top = 12.dp)) { Snug { SharedDays(whose, plan.days) } } else BoxWithConstraints(Modifier.weight(1f).padding(top = 12.dp)) { val tight = maxWidth < 1080.dp; b.tight = tight
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { Row(Modifier.weight(1f), Arrangement.spacedBy(if (tight) 6.dp else 8.dp)) { for (x in plan.days) key(x) { DayColumn(x, plan.byDay.getValue(x), Todo.on(x, todos), d.events[x].orEmpty(), tight, b, x == today, Modifier.weight(1f)) }; if (!tight) key(NONE) { DayColumn(null, plan.unplanned, emptyList(), emptyList(), false, b, false, Modifier.weight(1.25f)) } }
                if (tight) Row(Modifier.fillMaxWidth().height(108.dp).onGloballyPositioned { b.columns[NONE] = it.boundsInRoot() }.spot(b.held != null && b.over == NONE, false).padding(start = 16.dp, top = 8.dp, end = 8.dp, bottom = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { DisposableEffect(Unit) { onDispose { b.columns.remove(NONE) } }; Column { T("Unplanned", 17, 700, title = true); T("${plan.unplanned.size} to place", 12, color = h.quiet) }
                    Row(Modifier.fillMaxSize().onGloballyPositioned { b.ports[NONE] = it.boundsInRoot() }.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(6.dp)) { for (a in plan.unplanned) key(a.id) { Card(a, NONE, false, b, Modifier.width(200.dp)) } } } } } }
    // The card in the air.
    b.held?.let { id -> val a = d.assignment(id); val one = LocalDensity.current; val m = Modifier.graphicsLayer { translationX = b.at.x - origin.x; translationY = b.at.y - origin.y; val s = if (b.landing) 1f else 1.03f; scaleX = s; scaleY = s }.width(with(one) { b.size.width.toDp() }).dropShadow(small, Shadow(18.dp, Color.Black, offset = DpOffset(0.dp, 8.dp), alpha = .22f)).clip(small).background(h.solid)
        if (a != null) WorkCard(a, m, b.tight && b.size.width < with(one) { 190.dp.toPx() }, b.over == NONE, h.solid) else if (held != null) Box(m.padding(9.dp)) { T(held.title, 12, 500, lines = 3) } } } }

private fun line(p: WeekPlan): String { if (p.all.isEmpty()) return "Nothing planned this week."; if (p.left == 0) return "Everything here is done."; val by = p.days.associateWith { x -> p.byDay.getValue(x).count { !it.isDone } }; val top = by.maxBy { it.value }; return "${p.left} left to do, ${p.progress}% of the way there." + if (top.value > 2 && by.count { it.value == top.value } == 1) " ${Day.format(top.key, "EEEE")} is the full one." else "" }
@Composable private fun Modifier.spot(over: Boolean, today: Boolean) = clip(big).background(hue.sheet).background(if (over) hue.accent.copy(.16f) else Color.Transparent).border(if (today) 2.dp else 1.dp, if (today) hue.accent else hue.line, big)

@Composable private fun DayColumn(day: String?, items: List<Assignment>, todos: List<Todo>, events: List<CalEvent>, tight: Boolean, b: Board, today: Boolean, modifier: Modifier) { val h = hue; val d = data; val key = day ?: NONE
    DisposableEffect(key) { onDispose { b.columns.remove(key); b.ports.remove(key) } }
    Column(modifier.fillMaxHeight().onGloballyPositioned { b.columns[key] = it.boundsInRoot() }.spot(b.held != null && b.over == key, today).padding(if (tight) 6.dp else 8.dp).padding(top = if (tight) 8.dp else 6.dp)) {
        Column(Modifier.padding(horizontal = if (tight) 7.dp else 10.dp).padding(bottom = 10.dp).semantics(true) { heading() }, Arrangement.spacedBy(1.dp)) { T(if (day == null) "${items.size} to place" else if (today) "Today" else Day.format(day, "EEE"), 13, 600, if (today) h.onChosen else h.quiet, lines = 1)
            if (day != null) T(day.takeLast(2).trimStart('0'), 26, 700, digits = true, title = true) else Box(Modifier.height(33.dp), Alignment.CenterStart) { T("Unplanned", 20, 700, title = true, lines = 1, fit = true) }; Spacer(Modifier.height(3.dp)); InkDots(items.map { h.tint(d.klass(it.classId)?.color) to it.isDone }) }
        Column(Modifier.weight(1f).fillMaxWidth().onGloballyPositioned { b.ports[key] = it.boundsInRoot() }.verticalScroll(rememberScrollState()), Arrangement.spacedBy(6.dp)) {
            for (e in events) Column(Modifier.padding(horizontal = 8.dp)) { T(e.title, 11, 500, lines = 1); T(e.time, 11, color = h.quiet, digits = true, lines = 1) }
            for (a in items) key(a.id) { Card(a, key, tight, b) }; for (t in todos) key(t.dragId) { TodoCard(t, key, b) } } } }
@Composable private fun Modifier.held(id: String, key: String, b: Board): Modifier { val spot = "$key|$id"; DisposableEffect(spot) { onDispose { b.rows.remove(spot) } }; val up = b.held == id; return onGloballyPositioned { b.rows[spot] = it.boundsInRoot() }.then(if (up) Modifier.background(hue.accent.copy(.13f), small) else Modifier).graphicsLayer { alpha = if (up) 0f else 1f } }
@Composable private fun Card(a: Assignment, key: String, tight: Boolean, b: Board, modifier: Modifier = Modifier) = Box(modifier.held(a.id, key, b)) { WorkCard(a, Modifier.opens(a), tight, key == NONE) }
@Composable private fun TodoCard(t: Todo, key: String, b: Board) { var edit by remember { mutableStateOf(false) }; val h = hue
    Row(Modifier.fillMaxWidth().held(t.dragId, key, b).clip(small).lit().clickable { edit = true }.padding(horizontal = 2.dp, vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) { Snug { Tick(t.isDone, t.title, DpSize(28.dp, 32.dp)) { store.act { updateTodo(t.id, patch("status" to if (t.isDone) "not_started" else "done")) } } }; T(t.title, 12, 500, if (t.isDone) h.quiet else h.ink, strike = t.isDone, lines = 4, modifier = Modifier.weight(1f).padding(end = 4.dp)) }
    if (edit) CompositionLocalProvider(LocalAnchor provides Anchor(remember { Mouse.at }, 400.dp)) { TodoSheet(t) { edit = false } } }

/** Arrows choose a card, Enter opens it, Space moves it on, and Ctrl with an arrow moves it a day. */
private fun weekKeys(e: KeyEvent, p: WeekPlan, n: Nav, move: (Assignment, String?) -> Unit): Boolean { if (e.type != KeyEventType.KeyDown || e.isAltPressed) return false; val lists = p.days.map { p.byDay.getValue(it) } + listOf(p.unplanned); var c = lists.indexOfFirst { l -> l.any { it.id == Picked_.id } }; val r = if (c < 0) -1 else lists[c].indexOfFirst { it.id == Picked_.id }; val a = lists.getOrNull(c)?.getOrNull(r)
    fun pick(x: Int, y: Int) { Picked_.id = lists[x][y.coerceIn(0, lists[x].size - 1)].id }
    fun first(): Boolean { val t = p.days.indexOfFirst { it >= Day.today }.let { if (it < 0) p.days.size else it }; val at = (lists.indices.drop(t) + lists.indices.take(t)).firstOrNull { lists[it].isNotEmpty() } ?: return false; pick(at, 0); return true }
    when (e.key) { Key.Enter -> if (a == null) return false else n.over = Over.Work(a.id); Key.Spacebar -> if (a == null) return false else step(a)
        Key.DirectionUp, Key.DirectionDown -> if (a == null) return first() else pick(c, r + if (e.key == Key.DirectionUp) -1 else 1)
        Key.DirectionLeft, Key.DirectionRight -> { val s = if (e.key == Key.DirectionLeft) -1 else 1; if (a == null) return first(); if (e.isCtrlPressed) { val to = c + s; if (to < 0 || to > p.days.size) return false; move(a, p.days.getOrNull(to)); return true }; c += s; while (c in lists.indices && lists[c].isEmpty()) c += s; if (c in lists.indices) pick(c, r) }
        else -> return false }; return true }
