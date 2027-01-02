package com.aaronksears.courseload

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.input.key.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.frost.*
import com.aaronksears.courseload.look.*

/** Arrows choose from a list, Enter opens, Space moves it on. */
fun listKeys(e: KeyEvent, list: List<Assignment>, n: Nav): Boolean { if (e.type != KeyEventType.KeyDown || e.isCtrlPressed || e.isAltPressed || list.isEmpty()) return false; val i = list.indexOfFirst { it.id == Picked_.id }
    when (e.key) { Key.DirectionDown -> Picked_.id = list[minOf(list.size - 1, i + 1)].id; Key.DirectionUp -> Picked_.id = list[maxOf(0, (if (i < 0) 1 else i) - 1)].id; Key.Enter -> if (i < 0) return false else n.over = Over.Work(list[i].id); Key.Spacebar -> if (i < 0) return false else step(list[i]); else -> return false }; return true }

@Composable fun TodayPc() { val d = data; val n = nav; val t = minute(); val now = t.minutes; val today = t.toLocalDate().toString(); val work = d.work; val awake = resumed()
    val late = remember(work, today) { work.filter { !it.isDone && it.dueDate < today }.sortedWith(compareBy({ it.dueDate }, { it.title })) }; val mine = remember(work, today) { work.filter { it.plannedDate == today && (it.isDone || it.dueDate >= today) }.sortedWith(WeekPlan.order) }
    val soon = remember(work, today) { (1..3).map { Day.add(it, today) }.map { x -> x to work.filter { !it.isDone && it.plannedDate == x && it.dueDate >= today }.sortedWith(WeekPlan.order) }.filter { it.second.isNotEmpty() } }; val plan = remember(d, today) { d.day(today, today) }
    LaunchedEffect(awake, today) { if (awake) store.loadDays(today, today) }; PageKeys { listKeys(it, mine + late + soon.flatMap { s -> s.second }, n) }
    BoxWithConstraints { val narrow = maxWidth < 780.dp; Whole {
        Title(Day.format(today, Day.FULL), line(d, mine, late, plan, now)); Snug { device.Update() }
        if (d.classes.isEmpty()) { if (d.loaded) Panel("No classes yet") { PillButton("Set Up a Semester…", main = true) { n.push(Page.Setup()) } } } else {
            Perch("semester") { Box(Modifier.fillMaxWidth().sheet().padding(horizontal = 18.dp, vertical = 13.dp)) { Snug { Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { SemesterBar(pickTerm(d.terms, d.filter, today), today) { n.settings("semesters") } } } } }
            val left = @Composable { Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Panel("Today") { if (mine.isEmpty()) Quiet("Nothing planned for today."); for (a in mine) key(a.id) { WideRow(a) } }; if (late.isNotEmpty()) Panel("Overdue") { for (a in late) key(a.id) { WideRow(a) } }
                if (soon.isNotEmpty()) Panel("Next three days") { for ((x, l) in soon) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { T(Day.format(x, "EEE"), 13, 600, hue.quiet, Modifier.width(34.dp).padding(top = 12.dp)); Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) { for (a in l) key(a.id) { WideRow(a) } } } } } }
            val right = @Composable { Column(verticalArrangement = Arrangement.spacedBy(14.dp)) { Schedule(plan, now, today); if (flag("home.showUpcomingTests", true).value) Tests(work, today); TodoPanel(null) } }
            if (narrow) { left(); right() } else Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) { Box(Modifier.weight(1f)) { left() }; Box(Modifier.width(320.dp)) { right() } } } } } }
private fun line(d: Data, mine: List<Assignment>, late: List<Assignment>, p: DayPlan, now: Int): String { if (d.offline) return "Offline. Showing what's saved on this PC."; val left = mine.count { !it.isDone }; var s = if (left == 0) (if (mine.isEmpty()) "Nothing to do today" else "Today is done") else "$left to do today"; if (late.isNotEmpty()) s += ", ${late.size} overdue"
    p.slots.firstOrNull { it.start > now && it.kind != DayPlan.Kind.BLOCK }?.let { s += ". ${it.title} at ${BlockTime.clock(it.start)}" }; return "$s." }

@Composable private fun Schedule(p: DayPlan, now: Int, day: String) { val n = nav; val h = hue; Panel("Schedule") { if (p.slots.isEmpty() && p.allDay.isEmpty()) Quiet("Nothing on today.")
    for (e in p.allDay) Row(Modifier.padding(start = 6.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Box(Modifier.size(10.dp).background(h.tint(e.color), CircleShape)); T(e.title, 13, lines = 1) }
    for (s in p.slots) { val past = s.end <= now; val on = now in s.start until s.end; Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(9.dp)).lit(shape = RoundedCornerShape(9.dp)).clickable(onClickLabel = "Open the day") { n.week(day, true) }.padding(vertical = 5.dp), Arrangement.spacedBy(11.dp), Alignment.CenterVertically) { T(BlockTime.clock(s.start), 12, if (on) 600 else 400, if (on) h.onChosen else h.quiet, Modifier.width((66 * LocalDensity.current.fontScale).dp), align = TextAlign.End, digits = true, lines = 1)
        Box(Modifier.size(10.dp).background(h.tint(s.hex).copy(if (past) .6f else 1f), CircleShape)); Column(Modifier.weight(1f)) { T(s.title, 13, 500, if (past || s.done) h.quiet else h.ink, lines = 1, strike = s.done); T(if (on) "Now, until ${BlockTime.clock(s.end)}" else listOf(s.sub, BlockTime.duration(s.minutes)).filter { it.isNotEmpty() }.joinToString(", "), 12, color = h.quiet, lines = 1, digits = true) } } } } }
@Composable private fun Tests(work: List<Assignment>, today: String) { val h = hue; val d = data; val next = remember(work, today) { work.filter { it.isTest && !it.isDone && Day.between(today, StudyPlan.takeDay(it)) in 0..30 }.sortedBy { StudyPlan.takeDay(it) }.take(4) }; if (next.isEmpty()) return
    Panel("Tests coming up") { for (a in next) key(a.id) { val k = d.klass(a.classId); val away = Day.between(today, StudyPlan.takeDay(a)); val s = StudyPlan.sessions(a, d.assignments)
        Box { Row(Modifier.fillMaxWidth().clip(small).opens(a, "test:" + a.id).padding(4.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Box(Modifier.size(38.dp).background(h.tint(k?.color).copy(.22f), CircleShape), Alignment.Center) { T("$away", 18, 700, digits = true) }
            Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) { T(a.title, 13, 600, lines = 1); T("${inDays(away).replaceFirstChar { it.uppercase() }}, ${k?.name ?: ""}", 12, color = h.quiet, lines = 1); if (s.isNotEmpty()) T("${s.count { it.isDone }} of ${s.size} study sessions done", 12, color = h.quiet, lines = 1) } } } } } }
@Composable fun TodoPanel(day: String?) { val d = data; var all by remember { mutableStateOf(false) }; val done = Todo.done(d.todos)
    Panel("To-dos", end = { if (day == null && done.isNotEmpty()) Box(Modifier.press { all = !all }.padding(horizontal = 4.dp)) { T(if (all) "Hide done" else "${done.size} done", 12, 500, hue.accent) } }) { Snug { Todos(if (day != null) Todo.on(day, d.todos) else Todo.open(d.todos) + if (all) done else emptyList(), day, day == null) } } }
