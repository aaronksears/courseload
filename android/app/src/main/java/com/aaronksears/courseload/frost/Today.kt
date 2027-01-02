package com.aaronksears.courseload.frost

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.aaronksears.courseload.Planner
import com.aaronksears.courseload.Updates
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException
import java.time.YearMonth

@Composable fun Today() {
    val d = data; val n = nav; val t = minute(); val now = t.minutes; val today = t.toLocalDate().toString(); val work = d.work; var doneTodos by rememberSaveable { mutableStateOf(false) }; val awake = resumed()
    // Each assignment shows once: overdue, else on the day it's planned for.
    val late = remember(work, today) { work.filter { !it.isDone && it.dueDate < today }.sortedWith(compareBy({ it.dueDate }, { it.title })) }
    val mine = remember(work, today) { work.filter { it.plannedDate == today && (it.isDone || it.dueDate >= today) }.sortedWith(WeekPlan.order) }
    val soon = remember(work, today) { work.filter { !it.isDone && it.plannedDate > today && it.plannedDate <= Day.add(3, today) && it.dueDate >= today }.sortedWith(compareBy({ it.plannedDate }, { it.title })) }
    val plan = remember(d, today) { d.day(today, today) }
    LaunchedEffect(awake, today) { if (awake) store.loadDays(today, today) }
    Scroller({ TopBar() }, { store.load(); store.loadDays(today, today); withContext(Dispatchers.IO) { runCatching { Updates.check() } } }) {
        Head(Day.format(today, Day.FULL), line(d, mine, late, plan, now))
        Update()
        if (d.classes.isEmpty()) { if (d.loaded) Sheet(pad = 18.dp, gap = 12.dp) { T("No classes yet", 20, 700); Push("Set Up a Semester", kind = Push_.MAIN) { n.classic("/setup", "Semester") } } }
        else {
            Sheet(pad = 16.dp, gap = 9.dp) { SemesterBar(pickTerm(d.terms, d.filter, today), today) { n.classic("/settings#semesters", "Settings") } }
            Part("To do") { if (mine.isEmpty()) Empty("Nothing planned for today.") else Rows(mine, id = { it.id }) { WorkRow(it) } }
            if (late.isNotEmpty()) Part("Overdue") { Rows(late, id = { it.id }) { WorkRow(it) } }
            if (d.visibleClasses.isNotEmpty()) Part("Classes") { Sideways(4.dp) { for (k in d.visibleClasses) Column(Modifier.press { n.classic("/classes/${k.id}", k.name) }.width(76.dp).semantics(true) { contentDescription = k.name }, Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) { Tile(k); Capped { T(k.code, 12, 500, lines = 2, align = TextAlign.Center) } } } }
            if (plan.slots.isNotEmpty() || plan.allDay.isNotEmpty()) Part("Schedule") { Slots(plan, now, today) }
            if (soon.isNotEmpty()) Part("Next three days") { Rows(soon, id = { it.id }) { WorkRow(it, dated = true) } }
            Tests(work, today)
        }
        val done = Todo.done(d.todos)
        Part("To-dos", end = { if (done.isNotEmpty()) Link(if (doneTodos) "Hide done" else "${done.size} done") { doneTodos = !doneTodos } }) { Todos(Todo.open(d.todos) + if (doneTodos) done else emptyList(), null, true) }
        if (work.isNotEmpty()) Go("All assignments", "${work.count { !it.isDone }} to do") { n.push(Page.All) }
    }
}
private fun line(d: Data, mine: List<Assignment>, late: List<Assignment>, p: DayPlan, now: Int): String {
    if (d.offline) return "Offline. Showing what's saved on this phone."
    val left = mine.count { !it.isDone }; var s = if (left == 0) (if (mine.isEmpty()) "Nothing to do today" else "Today is done") else "$left to do today"
    if (late.isNotEmpty()) s += ", ${late.size} overdue"
    p.slots.firstOrNull { it.start > now && it.kind != DayPlan.Kind.BLOCK }?.let { s += ". ${it.title} at ${BlockTime.clock(it.start)}" }
    return "$s."
}

@Composable private fun Slots(p: DayPlan, now: Int, day: String) { val n = nav; val h = hue
    Sheet(Modifier.clickable(onClickLabel = "Open the day") { n.week(day, true) }) {
        for ((i, e) in p.allDay.withIndex()) { if (i > 0) Hairline(116.dp); SlotRow("All day", null, h.tint(e.color), e.title, e.place, "", false) }
        for ((i, s) in p.slots.withIndex()) { if (i > 0 || p.allDay.isNotEmpty()) Hairline(116.dp)
            val on = now in s.start until s.end; SlotRow(BlockTime.clock(s.start), s, h.tint(s.hex), s.title, s.sub, if (on) "Now, until ${BlockTime.clock(s.end)}" else BlockTime.duration(s.minutes), on) }
    } }
@Composable private fun SlotRow(time: String, s: DayPlan.Slot?, color: Color, title: String, sub: String, end: String, on: Boolean) { val h = hue
    Row(Modifier.fillMaxWidth().heightIn(min = 54.dp).padding(end = 14.dp, top = 8.dp, bottom = 8.dp).semantics(true) {}, verticalAlignment = Alignment.CenterVertically) {
        Capped(1.15f) { T(time, 14, if (on) 600 else 400, if (on) h.onChosen else h.quiet, Modifier.width(82.dp), align = TextAlign.End, digits = true, lines = 1) }; Box(Modifier.width(34.dp), Alignment.Center) { Box(Modifier.size(10.dp).background(color, CircleShape)) }
        Column(Modifier.weight(1f)) { T(title, 16, 600, if (s?.done == true) h.quiet else h.ink, lines = 1, strike = s?.done == true); val under = listOf(sub, end).filter { it.isNotEmpty() }.joinToString(", "); if (under.isNotEmpty()) T(under, 14, if (on) 500 else 400, if (on) h.onChosen else h.quiet, lines = 1, digits = true) }
    } }

@Composable private fun Tests(work: List<Assignment>, today: String) { val n = nav; val h = hue; val d = data
    val tests = remember(work, today) { work.filter { it.isTest && !it.isDone && Day.between(today, StudyPlan.takeDay(it)) in 0..30 }.sortedBy { StudyPlan.takeDay(it) }.take(4) }; if (tests.isEmpty()) return
    Part("Tests coming up") { Rows(tests, 72.dp, id = { it.id }) { a ->
        val k = d.klass(a.classId); val color = h.tint(k?.color); val away = Day.between(today, StudyPlan.takeDay(a)); val sessions = StudyPlan.sessions(a, d.assignments)
        Row(Modifier.fillMaxWidth().clickable { n.over = Over.Work(a.id) }.heightIn(min = 66.dp).padding(end = 14.dp, top = 8.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.width(72.dp), Alignment.Center) { Box(Modifier.size(44.dp).background(color.copy(.16f), CircleShape), Alignment.Center) { Capped(1.1f) { T("$away", 18, 700, digits = true, modifier = Modifier.clearAndSetSemantics {}) } } }
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(a.title, 16, 600, lines = 2); T(listOfNotNull(inDays(away).replaceFirstChar { it.uppercase() }, k?.name).joinToString(", "), 14, color = h.quiet, lines = 1) }
            if (sessions.isNotEmpty()) T("${sessions.count { it.isDone }} of ${sessions.size}", 14, color = h.quiet, digits = true, modifier = Modifier.padding(start = 8.dp).semantics { contentDescription = "${sessions.count { it.isDone }} of ${sessions.size} study sessions done" })
        }
    } }
}

@Composable private fun Update() { val b by Updates.available.collectAsState(); val problem by Updates.problem.collectAsState(); val c = LocalContext.current; val scope = rememberCoroutineScope(); var busy by remember { mutableStateOf(false) }
    if (b == null) return
    Sheet(pad = 14.dp) { Row(Arrangement.spacedBy(10.dp).let { Modifier }, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Symbol("download", 24.dp, hue.accent); T(problem ?: "An update is ready.", 15, 500, if (problem != null) hue.late else hue.ink, Modifier.weight(1f)); Push(if (busy) "Downloading…" else "Update", small = true, enabled = !busy) { busy = true; scope.launch(Dispatchers.IO) { try { Updates.install(c) } catch (e: Exception) { Updates.problem.value = if (e is IOException) "The update couldn't be downloaded." else e.message }; busy = false } } } }
}

private enum class Show(val label: String) { TODO("To Do"), DONE("Done"), MONTH("Month") }
/** Every assignment: what's left, what's done, or the month. */
@Composable fun All() {
    val d = data; val n = nav; var show by rememberSaveable { mutableStateOf(Show.TODO) }; val work = d.work
    val left = remember(work) { work.filter { !it.isDone }.sortedWith(compareBy({ it.dueDate }, { it.dueTime ?: "99" }, { it.title })) }; val done = remember(work) { work.filter { it.isDone }.sortedWith(compareByDescending<Assignment> { it.dueDate }.thenBy { it.title }) }
    var most by rememberSaveable(show) { mutableIntStateOf(40) }
    Scroller({ Back { n.pop() }; Bar { BarIcon("search", "Search") { n.push(Page.Search) }; BarIcon("add", "Add an assignment") { n.over = Over.Add } } }, { store.load() }) {
        Head("Assignments", "${left.size} to do, ${done.size} done"); Segmented(Show.entries.map { it to it.label }, show, Modifier.fillMaxWidth()) { show = it }
        if (show == Show.MONTH) Month(work) else {
            val list = if (show == Show.TODO) left else done
            if (list.isEmpty()) Empty(if (show == Show.TODO) "All caught up." else "Nothing finished yet.") else Rows(list.take(most), id = { it.id }) { WorkRow(it, dated = true) }
            if (list.size > most) Push("Show more", modifier = Modifier.fillMaxWidth()) { most += 60 }
        }
        if (show == Show.TODO && work.isNotEmpty()) Workload(work)
    }
}

@Composable private fun Month(work: List<Assignment>) {
    val d = data; val h = hue; val today = Day.today; var month by rememberSaveable { mutableStateOf(today.take(7)) }; var day by rememberSaveable { mutableStateOf<String?>(today) }; val by = remember(work) { work.groupBy { it.dueDate } }
    val m = YearMonth.parse(month); val first = m.atDay(1).toString(); val last = m.atEndOfMonth().toString(); val start = Day.weekStart(first); val weeks = Day.between(start, Day.weekStart(last)) / 7 + 1; fun go(k: Long) { month = m.plusMonths(k).toString(); day = null }
    Sheet(pad = 14.dp, gap = 8.dp) {
        Row(verticalAlignment = Alignment.CenterVertically) { T(Day.format(first, "MMMM yyyy"), 19, 700, lines = 1, title = true, modifier = Modifier.weight(1f)); BarIcon("chevron_left", "Previous month") { go(-1) }; Link("Today") { month = today.take(7); day = today }; BarIcon("chevron_right", "Next month") { go(1) } }
        Capped(1.15f) { Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Row { for (i in 0..6) T(Day.format(Day.add(i, start), "EEE"), 12, 600, h.quiet, Modifier.weight(1f).clearAndSetSemantics {}, lines = 1, align = TextAlign.Center) }
            for (w in 0 until weeks) Row { for (i in 0..6) { val x = Day.add(w * 7 + i, start); val l = by[x].orEmpty(); val now = x == today
                Column(Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).background(if (day == x) h.chosen else Color.Transparent).clickable { day = x }.heightIn(min = 50.dp).padding(top = 4.dp, bottom = 6.dp).semantics(true) { contentDescription = "${Day.format(x, Day.LONG)}, ${l.size} due"; selected = day == x }, Arrangement.spacedBy(3.dp), Alignment.CenterHorizontally) {
                    Box(Modifier.size(28.dp).background(if (now) h.accent else Color.Transparent, CircleShape), Alignment.Center) { T("${x.takeLast(2).toInt()}", 15, if (now) 700 else 500, if (now) h.onAccent else if (x in first..last) h.ink else h.quiet.copy(.6f), digits = true) }
                    Row(Modifier.height(6.dp), Arrangement.spacedBy(2.dp)) { for (a in l.take(3)) Box(Modifier.size(6.dp).background(h.tint(d.klass(a.classId)?.color).copy(if (a.isDone) .35f else 1f), CircleShape)) }
                } } }
        } }
    }
    day?.let { x -> Part(Day.pretty(x)) { val l = by[x].orEmpty().sortedWith(WeekPlan.order); if (l.isEmpty()) Empty("Nothing due.") else Rows(l, id = { it.id }) { WorkRow(it) } } }
}

private val weight = mapOf("exam" to 3.0, "project" to 3.0, "quiz" to 1.5, "reading" to .75)
/** How heavy each week of the semester is. Tap a week, then open it. */
@Composable private fun Workload(work: List<Assignment>) {
    val h = hue; val n = nav; val today = Day.today; var picked by remember { mutableStateOf<String?>(null) }; val scroll = rememberScrollState()
    val weeks = remember(work, today) { val from = Day.weekStart(minOf(work.minOf { it.dueDate }, today)); val to = maxOf(work.maxOf { it.dueDate }, today); val by = work.groupBy { it.dueDate }
        List(minOf(Day.between(from, to) / 7 + 1, 30)) { w -> Day.add(w * 7, from) to List(7) { i -> by[Day.add(w * 7 + i, from)].orEmpty().sumOf { weight[it.type] ?: 1.0 } } } }
    val most = weeks.maxOf { it.second.max() }; val full = weeks.maxOf { it.second.sum() }; if (most <= 0) return
    val rows = if (weeks.any { it.second[0] > 0 }) 0..6 else 1..6; val this_ = Day.weekStart(today)
    Part("Semester workload", end = { picked?.let { Link("Open ${Day.format(it, Day.SHORT)}") { n.week(if (it == this_) today else Day.add(1, it)) } } }) { Sheet(pad = 14.dp) { Capped(1.1f) { Row(Modifier.horizontalScroll(scroll), Arrangement.spacedBy(4.dp)) {
        for ((i, w) in weeks.withIndex()) { val (start, days) = w; val label = Day.format(Day.add(6, start), "MMM").takeIf { i == 0 || it != Day.format(Day.add(-1, start), "MMM") }
            Column(Modifier.clip(RoundedCornerShape(7.dp)).background(if (picked == start) h.chosen else Color.Transparent).clickable { picked = start }.width(24.dp).padding(2.dp).semantics(true) { contentDescription = "Week of ${Day.format(start, Day.SHORT)}" }, Arrangement.spacedBy(3.dp), Alignment.CenterHorizontally) {
                Box(Modifier.height(42.dp), Alignment.BottomCenter) { Box(Modifier.width(14.dp).height((38 * days.sum() / full).dp).background(h.accent.copy(if (start == this_) 1f else .55f), RoundedCornerShape(4.dp))) }
                Box(Modifier.height(15.dp).wrapContentWidth(Alignment.Start, true)) { if (label != null) T(label, 11, 500, h.quiet, lines = 1) }
                for (r in rows) { val v = days[r] / most; Box(Modifier.size(20.dp, 15.dp).background(if (v == 0.0) h.ink.copy(.06f) else h.accent.copy((.2 + .72 * v).toFloat()), RoundedCornerShape(4.dp)).then(if (Day.add(r, start) == today) Modifier.border(1.5.dp, h.ink, RoundedCornerShape(4.dp)) else Modifier)) }
            } }
    } } } }
}
