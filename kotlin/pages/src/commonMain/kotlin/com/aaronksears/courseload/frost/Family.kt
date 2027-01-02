package com.aaronksears.courseload.frost

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.input.pointer.*
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import kotlin.math.*
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlinx.serialization.json.*

// The family: who's in it, what each shares, and their days beside yours (ios/App/Native/Schedules.swift, People.swift).

/** Everyone in the family, and whose schedule is on screen: "me", one person's id, or "all". */
var people by mutableStateOf(emptyList<FamilyPerson>()); private set
private var peopleOf = ""
private var chosen by mutableStateOf("me")
suspend fun loadPeople() { val who = device.account.orEmpty(); if (who != peopleOf) { peopleOf = who; people = emptyList(); chosen = "me" }; runCatching { store.get<List<FamilyPerson>>("/schedule/people") }.onSuccess { people = it } }
private val sharing get() = people.filter { !it.me && (it.classes || it.week || it.day) }
/** Whose schedule to show. Yours, unless someone sharing is picked. */
val whose: List<String> get() = if (chosen == "all" && sharing.isNotEmpty()) people.filter { it.me }.map { it.id } + sharing.map { it.id } else if (sharing.any { it.id == chosen }) listOf(chosen) else listOf("me")
val mineOnly get() = whose == listOf("me")
fun chosenName(): String? = if (mineOnly) null else sharing.firstOrNull { it.id == chosen }?.let { "${Shared.first(it.name)}'s schedule" } ?: if (sharing.size > 1) "Everyone's schedule" else "Both schedules"
/** You, the others, or everyone. Hidden until someone in the family shares something. */
@Composable fun WhosePicker(modifier: Modifier = Modifier) { val l = sharing; if (l.isNotEmpty()) Segmented(listOf("me" to "Me") + l.map { it.id to Shared.first(it.name) } + ("all" to if (l.size > 1) "Everyone" else "Both"), if (mineOnly) "me" else chosen, modifier.fillMaxWidth()) { chosen = it } }

@Composable private fun loaded(ids: List<String>, view: String, from: String, to: String): Pair<List<PersonSchedule>?, Boolean> { val awake = resumed(); val key = ids.joinToString(",") + view + from + to; var l by remember(key) { mutableStateOf<List<PersonSchedule>?>(null) }; var failed by remember(key) { mutableStateOf(false) }; val events = data.events.size
    LaunchedEffect(key, awake, events) { if (!awake) return@LaunchedEffect; try { l = ids.map { store.fresh("/schedule?view=$view&start=$from&end=$to" + if (it == "me") "" else "&person=$it") }; failed = false } catch (e: CancellationException) { throw e } catch (e: Exception) { failed = true; if (l == null) l = ids.map { store.recall<PersonSchedule>("/schedule?view=$view&start=$from&end=$to" + if (it == "me") "" else "&person=$it") ?: return@LaunchedEffect }; if (e is HttpError && e.status == 404) loadPeople() } }
    return l to failed }
@Composable private fun Limits(l: List<PersonSchedule>, what: String, shares: (PersonSchedule.Shares) -> Boolean) { for (s in l) if (!shares(s.shares)) Empty(if (s.shares.classes) "${s.first} shares only class times." else "${s.first} doesn't share their $what.") }
@Composable private fun Happening(e: CalEvent) = Row(Modifier.fillMaxWidth().heightIn(min = 46.dp).padding(horizontal = 16.dp, vertical = 7.dp).semantics(true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Box(Modifier.size(10.dp).background(hue.tint(e.color), CircleShape)); Column(Modifier.weight(1f)) { T(e.title, 15, 600, lines = 2); T(listOf(e.time, e.place).filter { it.isNotEmpty() }.joinToString(", "), 14, color = hue.quiet, digits = true) } }
@Composable private fun Mark(color: String, title: String, line: String) = Row(Modifier.fillMaxWidth().heightIn(min = 46.dp).padding(horizontal = 16.dp, vertical = 7.dp).semantics(true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Box(Modifier.size(10.dp).background(hue.tint(color), RoundedCornerShape(3.dp))); Column(Modifier.weight(1f)) { T(title, 15, 600, lines = 2); T(line, 14, color = hue.quiet, digits = true) } }

/** Their days as lists. */
@Composable fun SharedDays(ids: List<String>, days: List<String>) { val (l, failed) = loaded(ids, "week", days.first(), days.last()); val many = ids.size > 1
    if (failed && l == null) return Empty("Couldn't load this schedule."); if (l == null) return Waiting()
    Limits(l, "week") { it.week }
    BoxWithConstraints { val cols = (maxWidth / 300.dp).toInt().coerceIn(1, days.size); Column(verticalArrangement = Arrangement.spacedBy(20.dp)) { for (row in days.indices.chunked(cols)) Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) { for (i in row) Column(Modifier.weight(1f), Arrangement.spacedBy(14.dp)) { val (both, each) = Shared.splitEvents(l.map { s -> s.days.firstOrNull { it.date == days[i] } ?: DaySchedule(days[i]) })
        if (days.size > 1) T(Day.pretty(days[i]), 19, 700, title = true)
        if (both.isNotEmpty()) Part(if (l.size > 2) "Everyone" else "Both") { Sheet { both.forEachIndexed { n, e -> if (n > 0) Hairline(38.dp); Happening(e) } } }
        each.forEachIndexed { p, day -> val list = @Composable { if (day.meetings.isEmpty() && day.events.isEmpty() && day.work.isEmpty()) Empty("Nothing on.") else Sheet { var n = 0; @Composable fun line() { if (n++ > 0) Hairline(38.dp) }
            for (m in day.meetings) { line(); Mark(m.color, m.title, listOf(Shared.range(m.start, m.end), m.place).filter { it.isNotEmpty() }.joinToString(", ")) }; for (e in day.events) { line(); Happening(e) }; for (w in day.work) { line(); Mark(w.color, w.title, w.line) } } }
            if (many) Part(if (p == 0) "You" else l[p].first) { list() } else list() } }; repeat(cols - row.size) { Spacer(Modifier.weight(1f)) } } } }
    l.forEachIndexed { i, s -> if ((!many || i > 0) && s.classes.isNotEmpty()) Part("${s.first}'s classes") { Rows(s.classes, 38.dp, id = { it.name + it.start }) { Mark(it.color, it.name, it.line) } } }
}

/** One day by the hour, each person in a column, with the time they're all free. */
@Composable fun SharedHours(ids: List<String>, day: String) { val (l, failed) = loaded(ids, "day", day, day); val h = hue; val many = ids.size > 1
    if (failed && l == null) return Empty("Couldn't load this schedule."); if (l == null) return Waiting(); val days = l.map { it.days.firstOrNull() ?: DaySchedule(day) }; val t = minute(); val now = if (day == t.toLocalDate().toString()) t.minutes else null
    // Only when everyone shares their whole day: hidden plans would look like free time.
    val whole = l.all { it.shares.day }; val free = if (many && whole) Shared.free(days).filter { now == null || it.end > now } else emptyList()
    Limits(l, "day") { it.day }
    if (many && whole) Part(if (l.size > 2) "Everyone's free" else "Both free") { if (free.isEmpty()) Empty("No time free for both between 8 AM and 10 PM.") else Wrap { for (f in free) Box(Modifier.background(h.row, CircleShape).padding(horizontal = 14.dp, vertical = 9.dp)) { T(BlockTime.range(f.start, f.end - f.start), 15, 600, digits = true) } } }
    val whole1 = days.flatMap { d -> d.events.filter { it.allDay } }.distinctBy { it.key }; if (whole1.isNotEmpty()) Sheet { whole1.forEachIndexed { i, e -> if (i > 0) Hairline(38.dp); Happening(e) } }
    val (together, columns) = Shared.split(days); val all = together + columns.flatten(); val from = minOf(8 * 60, all.minOfOrNull { it.start / 60 * 60 } ?: (8 * 60)); val to = minOf(24 * 60, maxOf(22 * 60, all.maxOfOrNull { (it.end + 59) / 60 * 60 } ?: 0)); val pm = 1.dp
    Column(Modifier.fillMaxWidth().background(h.sheet, rowShape).padding(start = 6.dp, end = 12.dp, top = if (many) 12.dp else 18.dp, bottom = 8.dp)) {
        if (many) Row(Modifier.padding(start = 56.dp, bottom = 14.dp)) { l.forEachIndexed { i, s -> T(if (i == 0) "You" else s.first, 15, 600, align = TextAlign.Center, modifier = Modifier.weight(1f), lines = 1) } }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { Capped(1f) { Column(Modifier.clearAndSetSemantics {}) { for (m in from until to step 60) Box(Modifier.size(48.dp, pm * 60), Alignment.TopEnd) { T(BlockTime.clock(m), 12, color = h.quiet, digits = true, lines = 1, modifier = Modifier.offset(y = (-8).dp)) } } }
            BoxWithConstraints(Modifier.weight(1f).height(pm * (to - from))) { val col = maxWidth / columns.size
                Canvas(Modifier.fillMaxSize()) { for (m in from..to step 60) { val y = (pm * (m - from)).toPx(); drawLine(h.line, Offset(0f, y), Offset(size.width, y), 1.dp.toPx()) }; for (i in 1 until columns.size) { val x = (col * i).toPx(); drawLine(h.line, Offset(x, 0f), Offset(x, size.height), 1.dp.toPx()) }
                    for (f in free) { val a = maxOf(f.start, from); drawRect(h.accent.copy(.09f), Offset(0f, (pm * (a - from)).toPx()), Size(size.width, (pm * (minOf(f.end, to) - a)).toPx())) }; if (now != null && now in from..to) { val y = (pm * (now - from)).toPx(); drawLine(h.late, Offset(0f, y), Offset(size.width, y), 2.dp.toPx()) } }
                @Composable fun Block(x: Shared.Item, left: Dp, wide: Dp) { val c = h.tint(x.color); val high = maxOf(22.dp, pm * (x.end - x.start) - 2.dp); val s = RoundedCornerShape(10.dp); Capped(1.1f) { Column(Modifier.offset(left + 2.dp, pm * (x.start - from) + 1.dp).size(wide - 4.dp, high).clip(s).background(h.solid).background(c.copy(if (x.kind == Shared.Kind.EVENT) .12f else .24f)).then(if (x.kind == Shared.Kind.EVENT) Modifier.border(1.dp, c.copy(.6f), s) else Modifier).padding(horizontal = 8.dp, vertical = if (high < 34.dp) 1.dp else 5.dp).clearAndSetSemantics { contentDescription = listOf(x.title, BlockTime.range(x.start, x.end - x.start), x.sub).filter { it.isNotEmpty() }.joinToString(", ") }) { T(x.title, 13, 600, lines = if (high > 70.dp) 2 else 1); if (high > 42.dp) T(BlockTime.range(x.start, x.end - x.start), 12, color = h.quiet, lines = 1, digits = true); if (high > 60.dp && x.sub.isNotEmpty()) T(x.sub, 12, color = h.quiet, lines = 1) } } }
                columns.forEachIndexed { i, items -> val lanes = BlockTime.lanes(items.map { it.start to it.end }); items.forEachIndexed { j, x -> val w = col / lanes[j].second; Block(x, col * i + w * lanes[j].first, w) } }; for (x in together) Block(x, 0.dp, maxWidth) } } }
    l.forEachIndexed { i, s -> if (s.shares.day) Part(if (many && i == 0) "Your work" else "${s.first}'s work") { val w = days[i].work; if (w.isEmpty()) Empty("Nothing left to do.") else Rows(w, 38.dp, id = { it.title + it.dueDate + it.klass }) { Mark(it.color, it.title, it.line) } } }
}

// Settings

/** People asking for an account (the server's owner only), the family, and what each of you shares. */
@Composable fun FamilyPart() {
    val h = hue; val scope = rememberCoroutineScope(); var f by remember { mutableStateOf<Family?>(null) }; var asks by remember { mutableStateOf<List<AccountRequest>?>(null) }; var join by remember { mutableStateOf(setOf<String>()) }; var name by remember { mutableStateOf("") }; var wrong by remember { mutableStateOf("") }; var busy by remember { mutableStateOf(false) }; var removing by remember { mutableStateOf<Family.Member?>(null) }; var leaving by remember { mutableStateOf(false) }
    suspend fun load() { try { val x = store.get<Family>("/family"); val a = if (x.canInvite) store.get<List<AccountRequest>>("/auth/requests") else null; f = x; asks = a; loadPeople() } catch (e: CancellationException) { throw e } catch (e: Exception) { wrong = store.why(e) } }; LaunchedEffect(Unit) { load() }
    fun act(method: String, path: String, body: Map<String, Any?>? = null, then: () -> Unit = {}) { busy = true; wrong = ""; scope.launch { try { store.ok(method, path, body?.let { element(it) }); then(); load() } catch (e: CancellationException) { throw e } catch (e: Exception) { wrong = store.why(e) }; busy = false } }
    if (wrong.isNotEmpty()) Trouble(wrong); val x = f; if (x == null) { if (wrong.isEmpty()) Waiting(); return }
    asks?.let { l -> if (l.isNotEmpty()) Part("Asking for an account") { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { for (r in l) Sheet(pad = 16.dp, gap = 12.dp) { Column { T(r.name, 16, 600); T("@${r.username}, asked ${ago(r.createdAt)}", 14, color = h.quiet) }
        if (r.taken) Trouble("That username is taken. Decline, and ask them to pick another.") else { if (r.repeated) Trouble("More than one person asked for this username. Check which is theirs."); Row(verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f)) { T("Add to my family"); T("Shares your Claude key and Mac", 14, color = h.quiet) }; Switch(r.id in join, "Add to my family") { join = if (it) join + r.id else join - r.id } } }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { if (!r.taken) Push("Approve", kind = Push_.MAIN, small = true, enabled = !busy) { act("POST", "/auth/requests/${r.id}/approve", mapOf("family" to (r.id in join))) }; Push("Decline", small = true, enabled = !busy) { act("DELETE", "/auth/requests/${r.id}") } } } } } }
    Part("Members") { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        x.membership?.let { m -> val told = "You share ${m.ownerName}'s Claude key and Mac. They see your recordings' titles and what your requests cost."; Sheet(pad = 16.dp, gap = 12.dp) { T(if (m.status == "joined") "${m.ownerName}'s family" else "${m.ownerName} invited you", 16, 600); T(told, 15, color = h.quiet); Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { if (m.status == "joined") Push("Leave", small = true, enabled = !busy) { leaving = true } else { Push("Join", kind = Push_.MAIN, small = true, enabled = !busy) { act("POST", "/family/accept") }; Push("Decline", small = true, enabled = !busy) { act("DELETE", "/family/members/${m.id}") } } } } }
        if (x.members.isNotEmpty()) Rows(x.members, 16.dp, id = { it.id }) { m -> Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(start = 16.dp, end = 10.dp, top = 8.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f)) { T(m.name, 16, 600); T("@${m.username}, " + if (m.status == "invited") "invited" else "${ClaudeSettings.money(m.spentUsd)} spent with your key", 14, color = h.quiet) }; Push(if (m.status == "invited") "Cancel" else "Remove", small = true) { removing = m } } } else if (x.membership == null && !x.canInvite) Empty("You're not in a family.")
        if (x.canInvite) Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) { Entry(name, "Their username", Modifier.weight(1f), keyboard = KeyboardOptions(KeyboardCapitalization.None, false)) { name = it }; Push("Invite", kind = Push_.MAIN, enabled = !busy && name.isNotBlank()) { act("POST", "/family/invite", mapOf("username" to name.trim())) { name = "" } } } } }
    val me = people.firstOrNull { it.me }; val others = people.filter { !it.me }; if (me != null && others.isNotEmpty()) Part("What ${others.joinToString(" and ") { Shared.first(it.name) }} can see") { Sheet { fun set(key: String, v: Boolean) { people = people.map { if (it.me) when (key) { "classes" -> it.copy(classes = v); "week" -> it.copy(week = v); else -> it.copy(day = v) } else it }; store.act { ask { ok("PUT", "/schedule/sharing", element(mapOf(key to v))) }; loadPeople() } }
        Line("Class times and rooms") { Switch(me.classes, "Class times and rooms") { set("classes", it) } }; Hairline(16.dp); Line("Week: classes, events, work") { Switch(me.week, "Week") { set("week", it) } }; Hairline(16.dp); Line("Day: planned times") { Switch(me.day, "Day") { set("day", it) } } } }
    removing?.let { m -> val asked = m.status == "invited"; Sure(if (asked) "Cancel the invitation to ${m.name}?" else "Remove ${m.name}?", if (asked) null else "They keep their account, but stop using your Claude key and Mac.", if (asked) "Cancel invitation" else "Remove", { removing = null }) { act("DELETE", "/family/members/${m.id}") } }
    if (leaving) x.membership?.let { m -> Sure("Leave ${m.ownerName}'s family?", "You'll need your own Claude key and Mac for new recordings.", "Leave", { leaving = false }) { act("DELETE", "/family/members/${m.id}") } }
}
