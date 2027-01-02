package com.aaronksears.courseload.frost

import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import androidx.compose.ui.zIndex
import com.aaronksears.courseload.Prefs
import com.aaronksears.courseload.Session
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import kotlinx.coroutines.launch

@Composable fun flag(key: String, default: Boolean): MutableState<Boolean> = remember(key) { val s = mutableStateOf(Prefs.flag(key, default)); object : MutableState<Boolean> by s { override var value: Boolean get() = s.value; set(v) { s.value = v; Prefs.put(key, v) } } }
private const val MIDDLE = 1000

/** The week: a row of days, and the day you pick, as a list or by the hour. Swipe the row for another week. Work can be dragged onto a day, into the list, or onto an hour. */
@Composable fun Week() {
    val d = data; val n = nav; val h = hue; val scope = rememberCoroutineScope(); val haptic = LocalHapticFeedback.current; val today = minute().toLocalDate().toString(); val awake = resumed(); val density = LocalDensity.current
    var sunday by flag("week.showSunday", false); var hours by flag("b.week.timeline", false); var others by flag("b.week.others", true); var every by rememberSaveable { mutableStateOf(false) }; val day = n.day
    LaunchedEffect(n.hours) { if (n.hours) { hours = true; n.hours = false } }
    val first = Day.weekStart(today); fun start(page: Int) = Day.add((page - MIDDLE) * 7, first)
    fun page(x: String) = MIDDLE + Day.between(first, Day.weekStart(x)) / 7
    // A Sunday a link opened is shown even when Sundays are hidden.
    fun days(s: String) = (if (sunday || day == s) 0..6 else 1..6).map { Day.add(it, s) }
    fun landing(l: List<String>) = if (today in l) today else l[0]
    val pager = rememberPagerState(page(day)) { MIDDLE * 2 }
    LaunchedEffect(day) { val p = page(day); if (pager.currentPage != p) pager.scrollToPage(p) }
    LaunchedEffect(pager) { snapshotFlow { pager.settledPage }.collect { p -> if (page(n.day) != p) { haptic.performHapticFeedback(HapticFeedbackType.SegmentTick); n.day = landing(days(start(p))) } } }
    LaunchedEffect(sunday) { if (!sunday && day == Day.weekStart(day) && day != today) n.day = Day.add(1, day) }
    val at = Day.weekStart(day); val week = days(at); val plan = remember(d.work, at, sunday, today) { WeekPlan(d.work, at, today, sunday || day == at) }; val mine = plan.byDay[day].orEmpty(); val by = remember(d.work) { d.work.groupBy { it.plannedDate } }
    LaunchedEffect(at, awake) { if (awake) store.loadDays(at, Day.add(6, at)) }

    val carry = remember { Carry(scope, haptic, with(density) { 10.dp.toPx() }) }; var high by remember { mutableFloatStateOf(0f) }; var wide by remember { mutableFloatStateOf(0f) }; var gone by remember { mutableStateOf(false) }; val head = with(density) { (WindowInsets.statusBars.getTop(this) + 56.dp.toPx()) }; val scroll = rememberScrollState()
    SideEffect {
        carry.takes = { id, to -> val s = store.data.value; val t = s.todos.firstOrNull { it.dragId == id }; val a = s.assignment(id)
            if (t != null) to != "others" && t.date != (if (to == "list") day else to) else if (a == null) false else if (to == "others") a.plannedDate == day && a.dueDate != day else a.plannedDate != if (to == "list") day else to }
        carry.take = { to, id -> if (to == "others") store.putBack(id, day) else store.plan(id, if (to == "list") day else to) }
    }
    @Composable fun Cell(x: String, live: Boolean, chosen: Boolean, floating: Boolean, modifier: Modifier) {
        val work = by[x].orEmpty(); val todos = Todo.on(x, d.todos); val over = carry.over == x; val key = x + if (floating) "+" else ""; val shape = RoundedCornerShape(16.dp)
        if (live) DisposableEffect(key) { onDispose { carry.days.remove(key) } }
        Column(modifier.then(if (live) Modifier.onGloballyPositioned { carry.days[key] = it.boundsInRoot() } else Modifier).clip(shape).background(if (over) h.accent.copy(.22f) else if (chosen) h.row else Color.Transparent).then(if (over) Modifier.border(2.dp, h.accent, shape) else Modifier)
            .clickable(remember { MutableInteractionSource() }, null) { if (x != n.day) haptic.performHapticFeedback(HapticFeedbackType.SegmentTick); n.day = x }.padding(vertical = 9.dp).semantics(true) { contentDescription = "${Day.format(x, Day.FULL)}, ${work.size + todos.size} planned"; selected = chosen; role = Role.Tab }, Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
            Capped(1.1f) { T(Day.format(x, "EEE"), 12, 600, if (x == today) h.onChosen else h.quiet, lines = 1); T("${x.takeLast(2).toInt()}", 20, 700, if (x == today && !chosen) h.onChosen else h.ink, digits = true); Dots(work.map { h.tint(d.klass(it.classId)?.color) to it.isDone } + todos.map { h.accent to it.isDone }) } }
    }
    CompositionLocalProvider(LocalCarry provides carry) { Box(Modifier.fillMaxSize().onSizeChanged { high = it.height.toFloat(); wide = it.width.toFloat() }) {
        ScrollWhileCarrying(carry, scroll, high) { carry.follow?.invoke() ?: carry.aim() }
        Scroller({ TopBar { close -> Choice("Sundays", on = sunday) { close(); sunday = !sunday }; MenuLine() } }, { store.load(); store.loadDays(at, Day.add(6, at)) }, scroll, 20.dp, over = {
            AnimatedVisibility(gone && carry.id != null, Modifier.align(Alignment.TopCenter), enter = fadeIn() + slideInVertically { -it }, exit = fadeOut() + slideOutVertically { -it }) {
                Row(Modifier.statusBarsPadding().padding(horizontal = 16.dp, vertical = 6.dp).widthIn(max = 668.dp).raised(RoundedCornerShape(20.dp), 10.dp).padding(4.dp)) { for (x in week) Cell(x, true, x == day, true, Modifier.weight(1f)) } }
        }) {
            Row(verticalAlignment = Alignment.Bottom) { Head(span(week), summary(plan, by[at].orEmpty().count { !it.isDone }.takeIf { at !in week } ?: 0), Modifier.weight(1f)); if (today !in week && at != first) Push("This week", small = true) { n.day = today } }
            HorizontalPager(pager, Modifier.clip(RoundedCornerShape(20.dp)).background(h.sheet).onGloballyPositioned { gone = it.positionInRoot().y < head - it.size.height * .4f }.semantics { customActions = listOf(CustomAccessibilityAction("Previous week") { n.day = Day.add(-7, n.day); true }, CustomAccessibilityAction("Next week") { n.day = Day.add(7, n.day); true }) }) { p ->
                val w = days(start(p)); val on = if (p == page(day)) day else landing(w); Row(Modifier.fillMaxWidth().padding(4.dp)) { for (x in w) Cell(x, p == pager.currentPage, x == on, false, Modifier.weight(1f)) } }
            Row(Modifier.padding(horizontal = 4.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Column(Modifier.weight(1f)) { T(if (day == today) "Today" else Day.format(day, "EEEE"), 21, 700, lines = 1, title = true); T(count(mine, day), 14, color = h.quiet, lines = 1, digits = true) }
                Capped(1.15f) { Segmented(listOf(false to "List", true to "Timeline"), hours, Modifier.width(184.dp)) { hours = it } } }
            if (hours) key(day) { Timeline(day, carry) } else {
                d.events[day].orEmpty().takeIf { it.isNotEmpty() }?.let { l -> Column(Modifier.fillMaxWidth().background(h.sheet, rowShape)) { for (e in l) Row(Modifier.fillMaxWidth().heightIn(min = 46.dp).padding(horizontal = 22.dp, vertical = 6.dp).semantics(true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Box(Modifier.size(10.dp).background(h.tint(e.color), CircleShape)); T(e.title, 16, 500, lines = 1, modifier = Modifier.weight(1f)); T(e.time, 14, color = h.quiet, digits = true, lines = 1) } } }
                Box(Modifier.takesWork("list")) { if (mine.isEmpty()) Empty("Nothing planned for this day.") else Rows(mine, id = { it.id }) { WorkRow(it) } }
                val away = remember(d.work, day) { d.others(day) }
                if (away.isNotEmpty()) Part("Other assignments", Modifier.takesWork("others"), others, { others = !others }, { if (!others) T("${away.size}", 14, color = h.quiet, digits = true) else if (away.size > 3) Link(if (every) "Show less" else "See all ${away.size}") { every = !every } }) {
                    Rows(if (every) away else away.take(3), id = { it.id }) { a -> WorkRow(a, planned = true) { Push(if (day == today) "Do today" else "Do " + Day.format(day, "EEE"), small = true) { store.plan(a.id, day) } } } }
                Part("To-dos") { Todos(Todo.on(day, d.todos), day) }
            }
        }
        CarriedCard(carry, wide)
    } }
}
private fun span(w: List<String>) = Day.format(w[0], Day.LONG) + " to " + Day.format(w.last(), if (w[0].take(7) == w.last().take(7)) "d" else Day.SHORT)
private fun summary(p: WeekPlan, hidden: Int) = (if (p.all.isEmpty()) "Nothing planned this week" else if (p.left == 0) "All done this week" else "${p.left} left to do, ${p.progress}% done") + if (hidden > 0) ", $hidden on Sunday" else ""
private fun count(l: List<Assignment>, day: String): String { val left = l.count { !it.isDone }; val done = l.size - left; return if (l.isEmpty()) Day.format(day, Day.LONG) else if (done == 0) "$left left" else if (left == 0) "$done done" else "$left left, $done done" }

/** What the block sheet is for: a new one, a time for some work, or one that's there. */
class Aim(val start: Int, val minutes: Int, val work: String? = null, val block: WorkBlock? = null)
private class Spot(val id: String?, val start: Int, val minutes: Int)
private val HOUR = 62.dp

/** One day by the hour. Tap an open time to plan something, tap a block to change it, hold one to move it to another time or day, and drag its lower edge to make it longer. */
@Composable fun Timeline(day: String, carry: Carry) {
    val d = data; val n = nav; val h = hue; val px = with(LocalDensity.current) { HOUR.toPx() / 60 }; val dp = HOUR / 60; val haptic = LocalHapticFeedback.current; val t = minute(); val today = t.toLocalDate().toString(); val now = if (day == today) t.minutes else null; val grab = with(LocalDensity.current) { 18.dp.toPx() }
    val plan = remember(d, day, today) { d.day(day, today) }; var sheet by remember { mutableStateOf<Aim?>(null) }; var held by remember { mutableStateOf<Spot?>(null) }; var coming by remember { mutableStateOf<Spot?>(null) }; var area by remember { mutableStateOf(Rect.Zero, neverEqualPolicy()) }; var others by flag("b.week.others", true)
    val from = plan.from; val to = plan.to
    fun ask(a: Assignment) { val m = DayPlan.length(a); sheet = Aim(plan.firstFree(m, now ?: (9 * 60)), m, a.id) }
    val span by rememberUpdatedState(from to to)
    DisposableEffect(day) {
        val mine = Carry.Hours({ area }, { y -> coming = if (y == null) null else { val id = carry.id; val m = store.data.value.assignment(id)?.let(DayPlan::length) ?: 60; val s = BlockTime.snap(span.first + ((y - grab - area.top) / px).toInt()).coerceIn(span.first, maxOf(span.first, span.second - m)); if (coming?.start != s) haptic.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick); Spot(id, s, m) } },
            { id -> val a = store.data.value.assignment(id); val s = coming?.start; coming = null; if (a != null && s != null) { val m = DayPlan.length(a); store.act { createBlock(patch("date" to day, "assignment_id" to a.id, "start" to BlockTime.hhmm(minOf(s, 24 * 60 - m)), "minutes" to m)) } } })
        carry.hours = mine; onDispose { if (carry.hours === mine) carry.hours = null; carry.follow = null }
    }
    @Composable fun Need(a: Assignment, due: Boolean) { val color = h.tint(d.klass(a.classId)?.color)
        Row(Modifier.carried(a.id, a.title, color).widthIn(max = 230.dp).clip(RoundedCornerShape(15.dp)).background(h.row).clickable(onClickLabel = "Pick a time") { ask(a) }.heightIn(min = 46.dp).padding(horizontal = 13.dp, vertical = 7.dp), Arrangement.spacedBy(9.dp), Alignment.CenterVertically) { Box(Modifier.size(18.dp).border(2.4.dp, color, CircleShape)); Column { T(a.title, 14, 600, lines = 1); if (due) T("Due " + Day.inline(a.dueDate), 13, color = if (a.dueDate < today) h.late else h.quiet, lines = 1) } } }
    if (plan.needs.isNotEmpty()) Part("Needs a time") { Sideways(8.dp) { for (a in plan.needs) key(a.id) { Need(a, false) } } }
    val timed = d.blocksOn(day).mapNotNull { it.assignmentId }; val away = d.others(day).filter { a -> a.id !in timed && plan.needs.none { it.id == a.id } }
    if (away.isNotEmpty()) Part("Other assignments", open = others, fold = { others = !others }, end = { T("${away.size}", 14, color = h.quiet, digits = true) }) { Sideways(8.dp) { for (a in away.take(30)) key(a.id) { Need(a, true) } } }
    if (plan.allDay.isNotEmpty()) Box(Modifier.fillMaxWidth().background(h.row, RoundedCornerShape(16.dp)).heightIn(min = 44.dp).padding(horizontal = 16.dp, vertical = 8.dp), Alignment.CenterStart) { T(plan.allDay.joinToString(", ") { it.title }, 14, 500) }

    val lanes = remember(plan) { BlockTime.lanes(plan.slots.map { it.start to it.end }) }
    Row(Modifier.fillMaxWidth().background(h.sheet, rowShape).padding(start = 6.dp, end = 12.dp, top = 18.dp, bottom = 8.dp), Arrangement.spacedBy(8.dp)) {
        Capped(1f) { Column(Modifier.clearAndSetSemantics {}) { for (m in from until to step 60) Box(Modifier.size(48.dp, HOUR), Alignment.TopEnd) { T(BlockTime.clock(m), 12, color = h.quiet, digits = true, lines = 1, modifier = Modifier.offset(y = (-8).dp)) } } }
        BoxWithConstraints(Modifier.weight(1f).height(HOUR * ((to - from) / 60f)).onGloballyPositioned { area = Rect(it.positionInRoot(), it.size.toSize()) }) {
            val w = maxWidth; val line = h.line
            Canvas(Modifier.fillMaxSize().pointerInput(from, to) { detectTapGestures { p -> sheet = Aim(minOf(from + (p.y / px).toInt() / 30 * 30, to - 30), 60) } }.semantics { contentDescription = "Open time"; onClick("Add a block") { sheet = Aim(plan.firstFree(60, now ?: (9 * 60)), 60); true } }) { for (i in 0..(to - from) / 60) drawRect(line, Offset(0f, i * 60 * px), Size(size.width, 1.dp.toPx())) }
            plan.slots.forEachIndexed { i, s -> key(s.id) {
                val (lane, of) = lanes[i]; val mine = held?.id == s.id; val start = if (mine) held!!.start else s.start; val m = if (mine) held!!.minutes else s.minutes; val one = w / of
                Block(s, start, m, maxOf(28.dp, dp * m - 3.dp), mine && carry.id == s.id, if (s.kind == DayPlan.Kind.MEETING && of == 1) d.klass(s.id.drop(6)) else null,
                    Modifier.zIndex(if (mine) 2f else 1f).offset(one * lane, dp * (start - from) + 2.dp).width(one - if (of > 1) 4.dp else 0.dp).graphicsLayer { alpha = if (mine && carry.over != null) .45f else 1f }, px, carry, area = { area }, from = from,
                    put = { st, mi -> if (held?.start != st || held?.minutes != mi) { if (held != null) haptic.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick); held = Spot(s.id, st, mi) } },
                    drop = { cancelled -> val x = held; val goal = carry.over.takeIf { carry.id == s.id }; if (carry.id == s.id) carry.done(); carry.follow = null
                        if (cancelled || x == null || goal == day) held = null
                        else if (goal != null) { held = null; store.act { if (updateBlock(s.id, patch("date" to goal))) say("Moved to ${if (goal == Day.today) "today" else Day.format(goal, "EEEE")}.", "Undo") { act { updateBlock(s.id, patch("date" to day)) } } } }
                        else if (x.start == s.start && x.minutes == s.minutes) held = null
                        else { store.act { updateBlock(s.id, patch("start" to BlockTime.hhmm(x.start), "minutes" to x.minutes)) }; held = null } }) {
                    when (s.kind) { DayPlan.Kind.BLOCK -> d.blocks[s.id]?.let { sheet = Aim(s.start, s.minutes, it.assignmentId, it) }; DayPlan.Kind.EVENT -> {}
                        DayPlan.Kind.MEETING -> { val id = s.id.drop(6); val r = Session.data.value.recordings.firstOrNull { it.classId == id && it.date == day }; n.classic(if (r != null) "/recordings/${r.id}" else "/lectures/$id/$day", "Lecture") } }
                }
            } }
            if (now != null && now in from..to) Row(Modifier.zIndex(1.5f).offset((-5).dp, dp * (now - from) - 4.dp).fillMaxWidth().clearAndSetSemantics {}, verticalAlignment = Alignment.CenterVertically) { Box(Modifier.size(9.dp).background(h.late, CircleShape)); Box(Modifier.weight(1f).height(2.dp).background(h.late)) }
            coming?.let { x -> val a = d.assignment(x.id); val color = h.tint(d.klass(a?.classId)?.color); val shape = RoundedCornerShape(12.dp)
                Column(Modifier.zIndex(3f).offset(0.dp, dp * (x.start - from) + 2.dp).fillMaxWidth().height(maxOf(28.dp, dp * x.minutes - 3.dp)).clip(shape).background(h.solid.copy(.9f)).background(color.copy(.16f)).drawBehind { drawRoundRect(color, style = Stroke(2.dp.toPx() * 2, pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx()))), cornerRadius = CornerRadius(12.dp.toPx())) }.padding(horizontal = 10.dp, vertical = 6.dp)) { T(a?.title ?: "", 14, 600, lines = 1); T(BlockTime.range(x.start, x.minutes), 12, color = h.quiet, digits = true, lines = 1) } }
        }
    }
    sheet?.let { BlockSheet(it, day) { sheet = null } }
}

@Composable private fun Block(s: DayPlan.Slot, start: Int, minutes: Int, tall: Dp, up: Boolean, klass: Klass?, modifier: Modifier, px: Float, carry: Carry, area: () -> Rect, from: Int, put: (Int, Int) -> Unit, drop: (Boolean) -> Unit, tap: () -> Unit) {
    val h = hue; val mine = s.kind == DayPlan.Kind.BLOCK; val color = h.tint(s.hex); val shape = RoundedCornerShape(12.dp); val short = tall < 44.dp; var place by remember { mutableStateOf<LayoutCoordinates?>(null) }; val haptic = LocalHapticFeedback.current
    val now by rememberUpdatedState(Triple(s, put, drop)); val click by rememberUpdatedState(tap)
    fun root(p: Offset) = place?.takeIf { it.isAttached }?.localToRoot(p) ?: p
    var grip by remember { mutableFloatStateOf(0f) }
    fun follow() { val s2 = now.first; if (carry.over == null) now.second(BlockTime.snap(from + ((carry.at.y - grip - area().top) / px).toInt()).coerceIn(from, 24 * 60 - s2.minutes), s2.minutes) }
    Box(modifier.height(tall).onPlaced { place = it }.then(if (mine) Modifier.holdToDrag(s.id, { p ->
        val q = root(p); grip = q.y - area().top - (now.first.start - from) * px; haptic.performHapticFeedback(HapticFeedbackType.LongPress); carry.done(); carry.at = q; carry.id = s.id; now.second(now.first.start, now.first.minutes); carry.follow = ::follow
    }, { p -> carry.at = root(p); val over = carry.day(carry.at); if (carry.over != over) { carry.over = over; if (over != null) haptic.performHapticFeedback(HapticFeedbackType.SegmentTick) }; follow() }, { now.third(it) }) else Modifier)
        .then(if (up) Modifier.dropShadow(shape, Shadow(18.dp, Color.Black, offset = DpOffset(0.dp, 6.dp), alpha = .22f)) else Modifier).clip(shape).background(h.solid).background(color.copy(if (mine) .10f else .2f)).then(if (mine) Modifier.border(if (up) 2.dp else 1.5.dp, color.copy(if (up) 1f else .7f), shape) else Modifier)
        .then(if (s.kind == DayPlan.Kind.EVENT) Modifier else Modifier.clickable { click() }).semantics(true) { contentDescription = "${s.title}, ${BlockTime.range(start, minutes)}" }) {
        Capped(1.15f) { Row(Modifier.padding(horizontal = 10.dp, vertical = if (short) 4.dp else 8.dp), Arrangement.spacedBy(10.dp)) { if (klass != null && !short) Tile(klass, 30.dp); Column { T(s.title, 14, 600, if (s.done) h.quiet else h.ink, lines = 1, strike = s.done); if (!short) T(BlockTime.range(start, minutes), 12, color = h.quiet, digits = true, lines = 1) } } }
        if (mine && !short) Box(Modifier.align(Alignment.BottomCenter).size(120.dp, 24.dp).pointerInput(s.id) { var far = 0f; detectVerticalDragGestures({ far = 0f }, { now.third(false) }, { now.third(true) }) { c, y -> c.consume(); far += y; val b = now.first; now.second(b.start, BlockTime.snap(b.minutes + (far / px).toInt()).coerceIn(15, 24 * 60 - b.start)) } }.clearAndSetSemantics {}, Alignment.BottomCenter) { Box(Modifier.padding(bottom = 5.dp).size(34.dp, 4.dp).background(color.copy(.8f), CircleShape)) }
    }
}
