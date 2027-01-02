package com.aaronksears.courseload.frost

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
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
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import kotlin.math.*
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlinx.serialization.json.*

// Semesters: their dates, and setting up a new one (ios/App/Native/Terms.swift, SemesterSetup.swift).

@Composable fun SemestersPart() { val d = data; val n = nav; var editing by remember { mutableStateOf<String?>(null) }; val h = hue
    Push("Set up a new semester", "auto_awesome", Push_.MAIN, Modifier.fillMaxWidth()) { n.push(Page.Setup()) }
    Part("All semesters", end = { Link("Add") { editing = "" } }) { val l = d.terms.sortedByDescending { it.startDate.orEmpty() }; if (l.isEmpty()) Empty("No semesters yet.") else Rows(l, 16.dp, id = { it.name }) { t -> Row(Modifier.fillMaxWidth().clickable { editing = t.name }.heightIn(min = 62.dp).padding(start = 16.dp, end = 12.dp, top = 9.dp, bottom = 9.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(t.name + if (t.archived == true) ", archived" else "", 16, 600); T(t.line, 14, color = h.quiet, digits = true) }; Symbol("chevron_right", 20.dp, h.quiet) } } }
    editing?.let { SemesterSheet(it) { editing = null } }
}

private class Off(val id: Int, start: String, end: String?, label: String) { var start by mutableStateOf(start); var end by mutableStateOf(end); var label by mutableStateOf(label) }
/** One semester: its name, first and last day, finals, days off, and the classes in it. An empty name makes a new one. */
@Composable fun SemesterSheet(old: String, close: () -> Unit) {
    val d = data; val h = hue; val scope = rememberCoroutineScope(); val new = old.isEmpty(); val t = remember { d.terms.firstOrNull { it.name == old } }; var ids by remember { mutableIntStateOf(0) }
    var name by remember { mutableStateOf(old) }; var start by remember { mutableStateOf(t?.startDate) }; var end by remember { mutableStateOf(t?.endDate) }; var finals by remember { mutableStateOf(t?.finalsStart) }; var finalsEnd by remember { mutableStateOf(t?.finalsEnd) }
    val off = remember { mutableStateListOf<Off>().apply { for (o in t?.daysOff.orEmpty()) add(Off(ids++, o.start, o.end?.takeIf { it != o.start }, o.label.orEmpty())) } }
    val mine = d.classes.filter { !new && it.term == old }; val others = d.classes.filter { it.archived != true && (new || it.term != old) }; var adding by remember { mutableStateOf(if (new) others.filter { it.term.isNullOrEmpty() }.map { it.id }.toSet() else emptySet()) }
    var wrong by remember { mutableStateOf("") }; var clash by remember { mutableStateOf<String?>(null) }; var clearing by remember { mutableStateOf(false) }; var busy by remember { mutableStateOf(false) }
    Up(close, tall = true) { hide ->
        fun save(merge: Boolean) { val to = name.split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" "); if (to.isEmpty()) { wrong = "Give the semester a name."; return }; if (new && d.terms.any { it.name == to }) { wrong = "You already have $to."; return }; if (start != null && end != null && end!! < start!!) { wrong = "The last day is before the first."; return }
            busy = true; scope.launch { val r = store.saveTerm(old.ifEmpty { to }, patch("name" to to, "merge" to merge, "start_date" to start, "end_date" to end, "finals_start" to finals, "finals_end" to finalsEnd, "class_ids" to adding.toList()) + ("days_off" to JsonArray(off.map { element(mapOf("start" to it.start, "end" to it.end, "label" to it.label.trim())) })))
                busy = false; if (r == null) { store.say("Saved $to."); hide {} } else if (r.isEmpty()) clash = to else wrong = r } }
        SheetBar(if (new) "New semester" else "Edit semester", { Link("Cancel") { hide {} } }) { Push(if (new) "Add" else "Save", kind = Push_.MAIN, small = true, enabled = !busy) { save(false) } }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 30.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(20.dp)) {
            if (wrong.isNotEmpty()) Trouble(wrong)
            Field("Name", name, "Winter 2027", caps = KeyboardCapitalization.Words) { name = it; wrong = "" }
            Sheet { DateLine("First day of class", start, true) { start = it; wrong = "" }; Hairline(16.dp); DateLine("Last day of class", end, true) { end = it; wrong = "" }; Hairline(16.dp); DateLine("Finals start", finals, true) { finals = it }; Hairline(16.dp); DateLine("Finals end", finalsEnd, true) { finalsEnd = it } }
            Part("Days off", end = { Link("Add") { off += Off(ids++, start ?: Day.today, null, "") } }) { if (off.isEmpty()) Empty("None yet.") else Column(verticalArrangement = Arrangement.spacedBy(10.dp)) { for (o in off) key(o.id) { Sheet { Row(Modifier.padding(start = 16.dp, end = 8.dp).heightIn(min = 54.dp), verticalAlignment = Alignment.CenterVertically) { Entry(o.label, "Spring break", Modifier.weight(1f), bare = true, weight = 600, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) { o.label = it }; X("Remove this day off") { off.remove(o) } }; Hairline(16.dp); DateLine("From", o.start) { it?.let { x -> o.start = x; if (o.end?.let { e -> e <= x } == true) o.end = null } }; Hairline(16.dp); DateLine("To", o.end, true) { o.end = it?.takeIf { e -> e > o.start } } } } } }
            if (mine.isNotEmpty()) Part("Classes") { Rows(mine, 56.dp, id = { it.id }) { k -> Row(Modifier.padding(horizontal = 14.dp).heightIn(min = 50.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Tile(k, 30.dp); T(k.name, lines = 1) } } }
            if (others.isNotEmpty()) Part(if (new) "Classes in it" else "Add classes") { Rows(others, 56.dp, id = { it.id }) { k -> val on = k.id in adding; Row(Modifier.fillMaxWidth().clickable(role = Role.Checkbox) { adding = if (on) adding - k.id else adding + k.id }.semantics { selected = on }.padding(horizontal = 14.dp, vertical = 6.dp).heightIn(min = 44.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Tile(k, 30.dp); Column(Modifier.weight(1f)) { T(k.name, lines = 1); k.term?.ifEmpty { null }?.let { T(it, 14, color = h.quiet) } }; Symbol(if (on) "check_box" else "check_box_outline_blank", 24.dp, if (on) h.accent else h.quiet, on) } } }
            val dated = t != null && (t.startDate != null || t.endDate != null || t.finalsStart != null || !t.daysOff.isNullOrEmpty()); if (!new && (dated || mine.isEmpty())) Push(if (mine.isEmpty()) "Delete semester" else "Clear the dates", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { clearing = true }
        }
        clash?.let { c -> Ask("Merge into $c?", "You already have $c. Dates filled in here replace its dates.", { clash = null }) { Push("Merge", kind = Push_.MAIN, modifier = Modifier.fillMaxWidth()) { clash = null; save(true) }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { clash = null } } }
        if (clearing) Ask(if (mine.isEmpty()) "Delete $old?" else "Clear $old's dates?", if (mine.isEmpty()) "It has no classes." else "Its classes stay in it.", { clearing = false }) { Push(if (mine.isEmpty()) "Delete" else "Clear", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { clearing = false; store.act { if (deleteTerm(old)) hide {} } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { clearing = false } }
    }
}

private class NewClass(val id: Int, color: String) { var k by mutableStateOf(Klass("", "", color = color)); var days by mutableStateOf(setOf<Int>()); var feed by mutableStateOf(""); var more by mutableStateOf(false); val named get() = k.name.isNotBlank() }
private class Doing(val label: String) { var state by mutableStateOf("working"); var detail by mutableStateOf("") }
private val steps = listOf("Semester", "Classes", "Feeds", "Finish")

/** A new semester, step by step: its dates, its classes, where assignments come from, and then it's all made at once. */
@Composable fun SetupPage() {
    val d = data; val n = nav; val h = hue; val scope = rememberCoroutineScope(); val guess = remember { nextSemester() }; val scroll = rememberScrollState()
    var step by rememberSaveable { mutableIntStateOf(0) }; var season by rememberSaveable { mutableStateOf(guess.first) }; var year by rememberSaveable { mutableStateOf("${guess.second}") }; val term = "$season $year"; var start by rememberSaveable { mutableStateOf<String?>(null) }; var end by rememberSaveable { mutableStateOf<String?>(null) }; var archive by rememberSaveable { mutableStateOf(true) }
    val list = remember { mutableStateListOf(NewClass(0, ClassColors.all[0])) }; var canvas by rememberSaveable { mutableStateOf("") }; var connected by remember { mutableStateOf(false) }; var run by remember { mutableStateOf<List<Doing>?>(null) }; var done by remember { mutableStateOf(false) }
    val old = d.classes.filter { it.archived != true && it.term.orEmpty() != term }; val saved = d.terms.firstOrNull { it.name == term }; val named = list.filter { it.named }
    LaunchedEffect(Unit) { runCatching { store.get<List<SyncSource>>("/sync/sources") }.onSuccess { l -> connected = l.any { it.kind == Feed.CANVAS.id } } }
    LaunchedEffect(term, d.loaded) { val others = d.terms.filter { it.name != term } // dates filled in from another semester don't come along
        start = saved?.startDate ?: start?.takeIf { x -> others.none { it.startDate == x } }; end = saved?.endDate ?: end?.takeIf { x -> others.none { it.endDate == x } } }; LaunchedEffect(step) { scroll.scrollTo(0) }
    fun finish() { val jobs = mutableStateListOf<Doing>(); run = jobs; fun begin(s: String): Doing { val j = Doing(s); jobs += j; return j }
        fun Doing.end(ok: Boolean, s: String = "") { state = if (ok) "ok" else "error"; detail = s }
        val first = start; val last = end
        scope.launch {
            if (archive && old.isNotEmpty()) { val j = begin("Archive ${classes(old.size)}"); var ok = true; for (t in old.map { it.term.orEmpty() }.distinct()) ok = store.archiveTerm(t) && ok; j.end(ok, if (ok) "" else "Some are still on your list.") }
            val j = begin("Add ${classes(named.size)}"); val made = HashMap<Int, Klass>(); val missed = mutableListOf<String>()
            for (x in named) { val k = x.k; val c = store.createClass(patch("name" to k.name.trim(), "class_number" to k.classNumber?.trim().orEmpty(), "color" to k.color, "meeting_days" to MeetDays.text(x.days), "start_time" to k.startTime.orEmpty(), "end_time" to k.endTime.orEmpty(), "professor" to k.professor?.trim().orEmpty(), "location" to k.location?.trim().orEmpty(), "room" to k.room?.trim().orEmpty(), "site_url" to webAddress(k.siteUrl.orEmpty()).orEmpty(), "term" to term)); if (c != null) made[x.id] = c else missed += k.name }
            j.end(missed.isEmpty(), if (missed.isEmpty()) "" else "Couldn't add ${missed.joinToString(", ")}.")
            if ((first != null || last != null) && (first != saved?.startDate || last != saved?.endDate)) { val t = begin("Save the dates"); val r = store.saveTerm(term, patch("start_date" to first, "end_date" to last)); t.end(r == null, r.orEmpty()) }
            val feeds = listOfNotNull(canvas.trim().ifEmpty { null }?.let { Triple("Connect Canvas", mapOf("kind" to Feed.CANVAS.id, "url" to it, "label" to "Canvas $term", "token" to ""), Unit) }) + named.mapNotNull { x -> val u = x.feed.trim(); val k = made[x.id]; if (u.isEmpty() || k == null) null else Triple("Connect Learning Suite for ${k.name}", mapOf("kind" to Feed.SUITE.id, "url" to u, "class_id" to k.id, "label" to k.name, "token" to ""), Unit) }
            for ((label, body) in feeds) { val f = begin(label); try { val r = store.send<SyncAnswer>("POST", "/sync/sources", element(body)).result; f.end(r?.ok == true, r?.words ?: "That link didn't work.") } catch (e: CancellationException) { throw e } catch (e: Exception) { f.end(false, store.why(e)) } }
            store.load(); store.setFilter("current"); done = true
        } }
    val busy = run != null
    Scroller({ if (!busy) Round(if (step == 0) "close" else "arrow_back", if (step == 0) "Close" else "Back") { if (step == 0) n.pop() else step-- } else Spacer(Modifier); if (!busy) Push(if (step == 3) "Set it up" else "Next", kind = Push_.MAIN, small = true, enabled = when (step) { 0 -> year.length == 4; else -> step < 1 || named.isNotEmpty() }) { if (step == 3) finish() else step++ } }, scroll = scroll) {
        Head(if (!busy) term else if (!done) "Setting it up" else if (run!!.any { it.state == "error" }) "Almost there" else "You're all set", if (busy) term else "New semester")
        run?.let { l -> Sheet { l.forEachIndexed { i, j -> if (i > 0) Hairline(); Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(end = 16.dp, top = 8.dp, bottom = 8.dp).semantics(true) { liveRegion = LiveRegionMode.Polite }, verticalAlignment = Alignment.CenterVertically) { Box(Modifier.width(54.dp), Alignment.Center) { when (j.state) { "working" -> Spin(); "ok" -> Symbol("check_circle", 24.dp, h.accent, true); else -> Symbol("warning", 24.dp, h.late, true) } }; Column(Modifier.weight(1f)) { T(j.label, 16, 600); if (j.detail.isNotEmpty()) T(j.detail, 14, color = if (j.state == "error") h.late else h.quiet) } } } }
            if (done) Push("Go to Today", kind = Push_.MAIN, modifier = Modifier.fillMaxWidth()) { n.pick(Place.TODAY); if (n.stack.size > 1) n.pick(Place.TODAY) }; return@Scroller }
        Capped { Segmented(steps.mapIndexed { i, s -> i to s }, step, Modifier.fillMaxWidth()) { if (it < 2 || named.isNotEmpty()) step = it } }
        when (step) {
            0 -> { Segmented(listOf("Winter", "Spring", "Summer", "Fall").map { it to it }, season, Modifier.fillMaxWidth()) { season = it }
                Sheet { Line("Year") { Entry(year, "Year", Modifier.width(76.dp), bare = true, end = true, weight = 600, keyboard = KeyboardOptions(keyboardType = KeyboardType.Number)) { year = it.filter(Char::isDigit).take(4) }; Spacer(Modifier.width(6.dp)) }; Hairline(16.dp); DateLine("First day of class", start, true) { start = it }; Hairline(16.dp); DateLine("Last day of class", end, true) { end = it }; if (old.isNotEmpty()) { Hairline(16.dp); Line("Archive ${classes(old.size)} from before") { Switch(archive, "Archive the old classes") { archive = it } } } } }
            1 -> { list.forEachIndexed { i, x -> key(x.id) { val k = x.k; Part(k.name.ifBlank { "Class ${i + 1}" }, end = { if (list.size > 1) Link("Remove") { list.remove(x) } }) { Sheet(pad = 16.dp, gap = 16.dp) {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { Field("Name", k.name, "Organic Chemistry II", Modifier.weight(1.5f), caps = KeyboardCapitalization.Words) { x.k = x.k.copy(name = it) }; Field("Number", k.classNumber.orEmpty(), "CHEM 352", Modifier.weight(1f), caps = KeyboardCapitalization.Characters) { x.k = x.k.copy(classNumber = it) } }
                    Labeled("Days") { DayDots(x.days) { x.days = it } }; Column { TimeLine("Starts", k.startTime.orEmpty(), "09:00") { x.k = x.k.copy(startTime = it) }; TimeLine("Ends", k.endTime.orEmpty(), "09:50") { x.k = x.k.copy(endTime = it) } }; Labeled("Color") { ClassDots(k.color.orEmpty()) { x.k = x.k.copy(color = it) } }
                    Link(if (x.more) "Less" else "Professor, room, course site") { x.more = !x.more }
                    if (x.more) { Field("Professor", k.professor.orEmpty(), "Dr. Alvarez", caps = KeyboardCapitalization.Words) { x.k = x.k.copy(professor = it) }; Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { Field("Building", k.location.orEmpty(), "Chemistry Hall", Modifier.weight(1.6f), caps = KeyboardCapitalization.Words) { x.k = x.k.copy(location = it) }; Field("Room", k.room.orEmpty(), "204", Modifier.weight(1f)) { x.k = x.k.copy(room = it) } }; Field("Course site", k.siteUrl.orEmpty(), "https://canvas.school.edu/courses/1234", kind = KeyboardType.Uri) { x.k = x.k.copy(siteUrl = it) } } } } } }
                Push("Add another class", "add", modifier = Modifier.fillMaxWidth()) { list += NewClass(list.maxOf { it.id } + 1, ClassColors.all[list.size % 10]) } }
            2 -> { Part("Canvas") { if (connected) Empty("Connected.") else Sheet(pad = 16.dp, gap = 10.dp) { T(Feed.CANVAS.where, 15, color = h.quiet); Entry(canvas, Feed.CANVAS.hint, Modifier.fillMaxWidth(), keyboard = KeyboardOptions(KeyboardCapitalization.None, false, KeyboardType.Uri)) { canvas = it } } }
                Part("Learning Suite") { Sheet(pad = 16.dp, gap = 14.dp) { T(Feed.SUITE.where, 15, color = h.quiet); for (x in named) key(x.id) { Field(x.k.name, x.feed, Feed.SUITE.hint, kind = KeyboardType.Uri) { x.feed = it } } } } }
            else -> Part("Ready to go") { Sheet { val lines = listOfNotNull(if (archive && old.isNotEmpty()) "Archive ${classes(old.size)}" else null, "Add ${named.joinToString(", ") { it.k.name.trim() }}", if (start != null && end != null) "${Day.format(start!!, Day.SHORT)} to ${Day.format(end!!, Day.SHORT)}" else start?.let { "Starts ${Day.format(it, Day.SHORT)}" } ?: end?.let { "Ends ${Day.format(it, Day.SHORT)}" }, if (canvas.isNotBlank()) "Connect Canvas" else null, named.count { it.feed.isNotBlank() }.takeIf { it > 0 }?.let { "Connect ${plural(it, "Learning Suite feed")}" }); lines.forEachIndexed { i, s -> if (i > 0) Hairline(16.dp); Box(Modifier.fillMaxWidth().heightIn(min = 50.dp).padding(horizontal = 16.dp, vertical = 12.dp), Alignment.CenterStart) { T(s) } } } }
        }
    }
}
