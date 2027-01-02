@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)

package com.aaronksears.courseload.frost

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import java.io.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** A class's recordings, topics and study materials. Kept while the app is open, so going back to a class is instant. */
private class ClassData(val recs: List<ClassRecording>? = null, val topics: ClassTopics? = null, val study: ClassStudy? = null)
private val seen = HashMap<String, ClassData>()

@Composable private fun Head(k: Klass) = Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { Tile(k, 62.dp)
    Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) { T(k.name, 27, 700, title = true, lines = 2, modifier = Modifier.semantics { heading() }); val line = listOf(if (k.archived == true) "Archived" else null, k.classNumber, k.professor, k.place).filter { !it.isNullOrBlank() }.joinToString(", "); if (line.isNotEmpty()) T(line, 15, color = hue.quiet, lines = 2) } }

/** One class, a part at a time: what's next in it, its work, and its lectures. */
@Composable fun ClassPage(id: String, at: String = "Overview", wanted: String = "") {
    val n = nav; val d = data; val h = hue; val scope = rememberCoroutineScope(); val awake = resumed(); val urls = LocalUriHandler.current; val k = d.klass(id); val notes by device.notes.now.collectAsState(); val key = "${device.account}/$id"
    var all by remember(key) { mutableStateOf(seen[key] ?: ClassData()) }; var part by rememberSaveable { mutableStateOf(at) }; var topic by rememberSaveable { mutableStateOf(wanted) }; var off by remember { mutableStateOf(setOf<String>()) }; var over by remember { mutableStateOf("") }; var busy by remember { mutableStateOf("") }; var menu by remember { mutableStateOf(false) }; var failed by remember { mutableStateOf(false) }
    fun put(x: ClassData) { all = x; seen[key] = x }
    suspend fun study() { try { val x = store.fresh<ClassStudy>("/classes/$id/study"); put(ClassData(all.recs, all.topics, x)); off = off - "study" } catch (e: CancellationException) { throw e } catch (e: Exception) { off = off + "study" } }
    suspend fun load() = coroutineScope {
        launch { device.notes.refresh() }; launch { study() }
        launch { try { val x = store.fresh<ClassTopics>("/classes/$id/topics"); put(ClassData(all.recs, x, all.study)); off = off - "topics" } catch (e: CancellationException) { throw e } catch (e: Exception) { off = off + "topics" } }
        launch { try { val x = store.fresh<List<ClassRecording>>("/recordings?class_id=$id"); put(ClassData(x, all.topics, all.study)); failed = false } catch (e: CancellationException) { throw e } catch (e: Exception) { failed = true } }
        Unit
    }
    LaunchedEffect(id, awake) { if (!awake) return@LaunchedEffect; if (all.recs == null) put(ClassData(store.recall("/recordings?class_id=$id"), store.recall("/classes/$id/topics"), store.recall("/classes/$id/study"))); load() }
    var kind by remember { mutableStateOf("") }
    fun add(l: List<Picked>) { if (l.isEmpty()) return; busy = if (kind == "work") "Importing…" else "Adding…"; scope.launch { try {
        for (u in l) { val f = withContext(Dispatchers.IO) { runCatching { u.read() }.getOrNull() }; if (f == null) { store.say("A file couldn't be read.", true); continue }; if (f.bytes.size > Material.LIMIT) { store.say("${f.name} is larger than 50 MB.", true); continue }
            if (kind == "work") { store.importWork(id, f)?.let { store.say(it.words, it.errors.isNotEmpty()) }; continue }
            if (store.ask { sent { upload("/classes/$id/materials", listOf(f), mapOf("kind" to "syllabus")) } } != null) { study(); store.say("Syllabus added.") } } } finally { busy = "" } } }
    val one = device.picker(Want.FILE) { add(it) }; val sheet = device.picker(Want.TABLE) { add(it) }; val files = device.picker(Want.FILES) { l -> if (l.isNotEmpty()) { busy = "Adding…"; scope.launch { try { addFiles(id, l); study() } finally { busy = "" } } } }
    fun pick(what: String) { kind = what; if (what == "work") sheet() else one() }
    fun syllabus() { val s = all.study?.syllabus; if (all.study == null) store.say("Still loading this class. Try again in a moment.") else if (s == null) over = "syllabus" else { busy = "Opening the syllabus…"; scope.launch { try { pass("/materials/${s.id}/file", s.filename?.ifEmpty { null } ?: s.title, s.contentType.orEmpty(), false) } finally { busy = "" } } } }
    val meetings = remember(k, d.terms, all.recs, notes, Day.today) { if (k == null) emptyList() else Meeting.all(k, d.terms.firstOrNull { it.name == k.term }, all.recs.orEmpty(), Day.today, notes.notes.values.filter { it.classId == id && it.deletedAt == null }, notes.pages.filter { it.classId == id && it.kind == "lecture" && !it.blank }.map { it.date }.toSet()) }
    val work = remember(d.work, d.assignments) { d.assignments.filter { it.classId == id } }
    LongScroller({ Back { n.pop() }; if (k != null) Bar { BarIcon("description", "Syllabus") { syllabus() }; Box { BarIcon("more_horiz", "More") { menu = true }; Choices(menu, { menu = false }) { fun go(x: String) { menu = false; over = x }
        Choice("Class Details", "info") { go("details") }; k.site?.let { u -> Choice("Course Site", "language") { menu = false; runCatching { urls.openUri(u) }.onFailure { store.say("Nothing on this ${device.name} can open that.", true) } } }; Choice("Edit Class", "edit") { menu = false; over = "edit" }; MenuLine()
        Choice("New Assignment", "add") { menu = false; n.over = Over.Form(start = QuickAdd.into(id)) }; Choice("Import Assignments", "download") { menu = false; pick("work") }; Choice("Add Files", "upload_file") { menu = false; part = "Study"; files() }; if (all.study?.syllabus != null) Choice("Replace the Syllabus", "description") { menu = false; pick("syllabus") }; MenuLine()
        Choice(if (k.archived == true) "Bring Back from the Archive" else "Archive", "archive") { menu = false; val on = k.archived != true; store.act { if (archive(id, on)) say(if (on) "Archived ${k.name}." else "${k.name} is back.") } }; Choice("Delete", "delete", bad = true) { go("delete") } } } } }, { load() }) {
        if (k == null) { item { if (d.loaded) Empty("This class was deleted.") else Box(Modifier.fillMaxWidth(), Alignment.Center) { Spin() } }; return@LongScroller }
        item("head") { Column(Modifier.padding(bottom = 20.dp), Arrangement.spacedBy(20.dp)) { Head(k); Capped { Segmented(listOf("Overview", "Work", "Lectures", "Topics", "Study").map { it to it }, part, size = 14.0) { topic = ""; part = it } }
            if (busy.isNotEmpty()) Row(Modifier.fillMaxWidth().background(h.row, RoundedCornerShape(20.dp)).heightIn(min = 52.dp), Arrangement.Center, Alignment.CenterVertically) { Spin(); T(busy) } } }
        when (part) { "Overview" -> item("glance") { Glance(k, all, work, meetings, failed, { part = it }) { topic = it; part = "Topics" } }; "Work" -> jobs(k, work); "Topics" -> item("topics") { TopicsPart(k, all.topics, { put(ClassData(all.recs, it, all.study)) }, "topics" in off, topic) }; "Study" -> item("study") { StudyPart(k, all.study, "study" in off, ::study) }; else -> lectures(k, meetings, all, failed) { over = "audio" } } }
    if (k != null) when (over) {
        "details" -> Details(k) { over = "" }; "edit" -> ClassForm(k, { over = "" }); "audio" -> AudioSheet(null, id, { over = "" }) { n.push(Page.Lecture(it)) }
        "syllabus" -> Ask("Add the syllabus?", "No syllabus yet.", { over = "" }) { Push("Choose a File", kind = Push_.MAIN, modifier = Modifier.fillMaxWidth()) { over = ""; pick("syllabus") }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { over = "" } }
        "delete" -> Ask("Delete ${k.name}?", "Its ${work.size} ${if (work.size == 1) "assignment is" else "assignments are"} deleted too. This can't be undone. You can archive it instead.", { over = "" }) { Push("Delete Class", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { over = ""; store.act { if (deleteClass(id)) { say("Deleted ${k.name}."); if ((n.page as? Page.Class)?.id == id) n.pop() } } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { over = "" } }
    }
}

// Overview

@Composable private fun Glance(k: Klass, all: ClassData, work: List<Assignment>, meetings: List<Meeting>, failed: Boolean, see: (String) -> Unit, topic: (String) -> Unit) { val n = nav; val h = hue; val today = Day.today; val left = work.filter { !it.isDone }; fun test(a: Assignment) = a.kind == Kind.EXAM || a.kind == Kind.QUIZ
    val next = left.filter { !test(it) }.sortedWith(compareBy({ it.dueDate }, { it.dueTime ?: "" }, { it.title })); val exam = left.filter { test(it) && StudyPlan.takeDay(it) >= today }.minByOrNull(StudyPlan::takeDay); val ahead = meetings.firstOrNull { it.ahead }; val few = listOfNotNull(ahead) + meetings.filter { it.date <= today && it.date != ahead?.date }.reversed().take(2)
    Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
        Part("Due next", end = { if (next.size > 3) Link("See all ${next.size}") { see("Work") } }) { if (next.isEmpty()) Empty(if (work.isEmpty()) "No assignments yet." else "Nothing left to turn in.") else Rows(next.take(3), id = { it.id }) { WorkRow(it, dated = true, inClass = true) } }
        if (exam != null) Part("Next test") { val day = StudyPlan.takeDay(exam); val days = maxOf(0, Day.between(today, day)); val s = StudyPlan.sessions(exam, work)
            Sheet { Row(Modifier.fillMaxWidth().clickable { n.over = Over.Work(exam.id) }.padding(14.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { Box(Modifier.size(44.dp).background(h.tint(k.color).copy(.24f), CircleShape), Alignment.Center) { Capped(1f) { T("$days", 19, 700, digits = true) } }
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(exam.title, 16, 600, lines = 2); T(if (days == 0) "Today" else if (days == 1) "Tomorrow" else "In $days days, ${Day.format(day, "EEE, MMM d")}", 15, color = h.quiet); if (s.isNotEmpty()) T("${s.count { it.isDone }} of ${s.size} study sessions done", 15, color = h.quiet) } }
                Hairline(72.dp); Row(Modifier.fillMaxWidth().clickable { n.push(Page.Guide(exam.id)) }.heightIn(min = 52.dp).padding(horizontal = 14.dp, vertical = 8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { Box(Modifier.width(44.dp), Alignment.Center) { Symbol("school", 24.dp, h.accent) }; T("Study guide", 16, 600, modifier = Modifier.weight(1f)); T(ClassStudy.guide(all.study?.exams?.firstOrNull { it.id == exam.id }?.guide?.status), 14, 500, h.quiet); Symbol("chevron_right", 20.dp, h.quiet) } } }
        Part("Lectures", end = { if (meetings.size > 3) Link("See all") { see("Lectures") } }) { if (few.isEmpty()) Empty(if (all.recs == null) (if (failed) "Couldn't load this class's lectures." else "Loading…") else "Needs meeting days and semester dates.") else Rows(few, 66.dp, id = { it.date }) { MeetingRow(it, k) } }
        val top = all.topics?.topics.orEmpty().sortedByDescending { it.score }.take(4)
        if (top.isNotEmpty()) Part("Study first", end = { Link("All topics") { see("Topics") } }) { Rows(top, 16.dp, id = { it.id }) { t -> Row(Modifier.fillMaxWidth().clickable { topic(t.name) }.heightIn(min = 50.dp).padding(horizontal = 16.dp).semantics(true) { stateDescription = t.label }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { T(t.name, 16, 500, lines = 1, modifier = Modifier.weight(1f)); Meter(t.level, h.tint(k.color)) } } }
    }
}

// Work

private fun LazyListScope.jobs(k: Klass, work: List<Assignment>) {
    item("work") { val n = nav; var show by rememberSaveable { mutableStateOf("To Do") }; val done = show == "Done"; val list = work.filter { it.isDone == done }.sortedWith(compareBy({ it.dueDate }, { it.dueTime ?: "99" }, { it.title })).let { if (done) it.reversed() else it }
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) { Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) { Segmented(listOf("To Do", "Done", "Month").map { it to it }, show, Modifier.weight(1f)) { show = it }; Round("add", "New assignment", size = 44.dp) { n.over = Over.Form(start = QuickAdd.into(k.id)) } }
            if (show == "Month") Month(k, work) else if (list.isEmpty()) Empty(if (done) "Nothing finished yet." else if (work.isEmpty()) "No assignments yet." else "Nothing left to do here.") else Rows(list, id = { it.id }) { WorkRow(it, dated = true, inClass = true) } } }
}
/** What's due, a month at a time. */
@Composable private fun Month(k: Klass, work: List<Assignment>) { val h = hue; val today = Day.today; var first by rememberSaveable { mutableStateOf(today.take(7) + "-01") }; var on by rememberSaveable { mutableStateOf(today) }; val by = remember(work) { work.groupBy { it.dueDate } }; val start = Day.weekStart(first); val end = Day.date(first)!!.plusMonths(1).toString(); val weeks = (Day.between(start, Day.add(-1, end)) / 7) + 1; fun turn(by: Long) { first = Day.date(first)!!.plusMonths(by).toString() }
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) { Sheet(pad = 12.dp, gap = 4.dp) { Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) { T(Day.format(first, "MMMM yyyy"), 18, 700, title = true, lines = 1, modifier = Modifier.weight(1f).padding(start = 4.dp)); BarIcon("chevron_left", "Previous month") { turn(-1) }; Link("Today") { first = today.take(7) + "-01"; on = today }; BarIcon("chevron_right", "Next month") { turn(1) } }
        Capped(1.15f) { Row { for (i in 0..6) T(Day.format(Day.add(i, start), "EEEEE"), 13, 600, h.quiet, Modifier.weight(1f), align = TextAlign.Center) }
            for (w in 0 until weeks) Row { for (i in 0..6) { val day = Day.add(w * 7 + i, start); val items = by[day].orEmpty(); val isNow = day == today
                Column(Modifier.weight(1f).clip(RoundedCornerShape(11.dp)).background(if (day == on) h.accent.copy(.14f) else Color.Transparent).clickable { on = day }.heightIn(min = 46.dp).padding(vertical = 5.dp).clearAndSetSemantics { contentDescription = "${Day.format(day, "MMMM d")}, ${items.size} due"; selected = day == on; role = Role.Button }, Arrangement.spacedBy(3.dp), Alignment.CenterHorizontally) {
                    Box(Modifier.size(27.dp).background(if (isNow) h.accent else Color.Transparent, CircleShape), Alignment.Center) { T(day.takeLast(2).trimStart('0'), 14, if (isNow) 700 else 500, if (isNow) h.onAccent else if (day >= first && day < end) h.ink else h.quiet.copy(.55f), digits = true) }
                    Row(Modifier.height(5.dp), Arrangement.spacedBy(2.dp)) { for (a in items.take(3)) Box(Modifier.size(5.dp).background(h.tint(k.color).copy(if (a.isDone) .35f else 1f), CircleShape)) } } } } } }
        val due = by[on].orEmpty().sortedBy { it.dueTime ?: "" }; Part(Day.pretty(on)) { if (due.isEmpty()) Empty("Nothing due.") else Rows(due, id = { it.id }) { WorkRow(it, inClass = true) } } }
}

// Lectures

private fun LazyListScope.lectures(k: Klass, all: List<Meeting>, d: ClassData, failed: Boolean, audio: () -> Unit) { val today = Day.today; val later = all.filter { it.date > today }; val weeks = all.filter { it.date <= today }.reversed().groupBy { Day.weekStart(it.date) }
    item("top") { val n = nav; val term = data.terms.firstOrNull { it.name == k.term }; Column(Modifier.padding(bottom = 20.dp), Arrangement.spacedBy(20.dp)) { Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { Push("Record", "mic", modifier = Modifier.weight(1f)) { n.record(RecordHint(k.id, null, null)) }; Push("Add audio", "download", modifier = Modifier.weight(1f), onClick = audio) }
        if (k.term.isNullOrEmpty()) Empty("Needs a semester. Choose one in Edit Class.") else if (term?.hasDates != true) Sheet(pad = 16.dp, gap = 12.dp) { T("${k.term} needs its dates."); Push("Set the Dates", small = true) { n.settings("semesters") } } else if (k.meetingDays.isNullOrEmpty()) Empty("Needs meeting days. Add them in Edit Class.")
        if (all.isEmpty()) Empty(if (d.recs == null) (if (failed) "Couldn't load this class's lectures." else "Loading…") else "No lectures yet.")
        if (later.isNotEmpty()) { var open by rememberSaveable { mutableStateOf(false) }; Part("Still to come", open = open, fold = { open = !open }, end = { T("${later.size}", 16, color = hue.quiet, digits = true) }) { Rows(later, 66.dp, id = { it.date }) { MeetingRow(it, k) } } } } }
    for ((w, l) in weeks) item(w) { Part(Day.weekName(w), Modifier.padding(bottom = 24.dp)) { Rows(l, 66.dp, id = { it.date }) { MeetingRow(it, k) } } }
    item("other") { OtherNotes(k) }
}
@Composable private fun OtherNotes(k: Klass) { val n = nav; val s by device.notes.now.collectAsState(); if (s.unsupported) return; val rows: List<Any> = s.notes.values.filter { it.classId == k.id && !it.isLecture && it.deletedAt == null }.sortedByDescending { it.updatedAt ?: "9" } + s.pages.filter { it.classId == k.id && it.kind == "page" }
    Part("Other notes", end = { if (s.loaded) Link("New note") { val id = device.notes.create(k.id, k.term.orEmpty()); if (id == null) store.say("Couldn't make a note. Check your connection.", true) else n.push(Page.Note(id, true)) } }) { if (!s.loaded) Empty(if (s.unreachable) "Couldn't load your notes. Check your connection." else "Loading…") else if (rows.isEmpty()) Empty("No other notes yet.")
        else Rows(rows, 66.dp, id = { (it as? NoteItem)?.id ?: (it as HandPage).id }) { x -> if (x is NoteItem) NoteRow(x.name, x.preview.ifEmpty { "Blank" }, x.date, "description", x.written) { n.push(Page.Note(x.id)) } else if (x is HandPage) NoteRow(x.name, x.said.firstOrNull() ?: if (x.blank) "Blank" else "Handwritten", x.date, "draw", !x.blank) { n.push(Page.Hand(x.id)) } } } }

/** One of a class's meetings: recorded, still to come, or missed. A note written for it shows too. */
@Composable private fun MeetingRow(m: Meeting, k: Klass) { val n = nav; val s by device.notes.now.collectAsState(); val written = m.drawn || m.note?.let { it.written || s.text(it.id).isNotBlank() } == true
    @Composable fun line(icon: String, title: String, detail: String, date: String, quiet: Boolean = false, go: () -> Unit) { val h = hue; Row(Modifier.fillMaxWidth().clickable(onClick = go).heightIn(min = 62.dp).padding(horizontal = 14.dp, vertical = 8.dp).semantics(true) {}, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { Box(Modifier.size(38.dp).background(if (quiet) h.line else h.accent.copy(.13f), RoundedCornerShape(11.dp)), Alignment.Center) { Symbol(icon, 21.dp, if (quiet) h.quiet else h.accent) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(title, 16, 600, if (quiet) h.quiet else h.ink, lines = 2); if (detail.isNotEmpty()) T(detail, 14, color = h.quiet, lines = if (large) 2 else 1) }; T(Day.pretty(date), 14, color = h.quiet, lines = 1, digits = true) } }
    if (m.recordings.isEmpty()) line(if (m.ahead) "calendar_today" else if (written) "description" else "mic_off", if (written && m.number == null) m.note?.name ?: m.name else m.name, if (m.ahead) listOfNotNull(Day.time(k.startTime)?.let { "${if (m.state == Meeting.State.TODAY) "Today" else Day.format(m.date, "EEEE")} at $it" }, if (written) "has notes" else null).joinToString(", ") else if (m.state == Meeting.State.EXTRA) "Notes only" else if (written) "Not recorded, has notes" else "Not recorded", m.date, !m.ahead && !written) { n.push(Page.Missed(k.id, m.date)) }
    else Column { m.recordings.forEachIndexed { i, r -> if (i > 0) Hairline(66.dp); val ready = r.status == "transcribed"; line(if (r.status == "failed") "warning" else "graphic_eq", r.title.ifEmpty { m.name }, listOf(if (ready) lectureLength(r.durationSec) else ClassRecording.label(r.status, r.progress), if (ready && r.summaryStatus == "done") "summary" else "", if (written) "notes" else "").filter { it.isNotEmpty() }.joinToString(", "), r.date) { n.push(Page.Lecture(r.id)) } } }
}

/** A day the class met, or will, without a recording. */
@Composable fun MissedPage(p: Page.Missed) { val n = nav; val d = data; val k = d.klass(p.klass); val today = Day.today; var adding by remember { mutableStateOf(false) }; val awake = resumed(); val name = remember(k, d.terms) { Schedule.title(k?.info, "lecture", d.terms.map { it.info }, Day.date(p.date) ?: java.time.LocalDate.now()) }
    // Recorded meanwhile, here or somewhere else: that recording shows instead.
    LaunchedEffect(awake) { if (awake) runCatching { store.get<List<ClassRecording>>("/recordings?class_id=${p.klass}&date_from=${p.date}&date_to=${p.date}") }.getOrNull()?.maxByOrNull { it.durationSec }?.let { if (n.page == p) n.swap(Page.Lecture(it.id)) } }
    Scroller({ Back { n.pop() } }) { if (k == null) return@Scroller Empty("This class was deleted.")
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { T(name, 32, 700, title = true, modifier = Modifier.semantics { heading() }); T(listOf(k.name, Day.format(p.date, "EEEE, MMMM d"), listOfNotNull(Day.time(k.startTime), Day.time(k.endTime)).joinToString(" to ") { it.replace(' ', '\u00A0') }, k.place).filter { it.isNotEmpty() }.joinToString(", "), 16, color = hue.quiet) }
        Empty(if (p.date > today) "This lecture hasn't happened yet." else if (p.date == today) "Not recorded yet." else "Not recorded.")
        if (p.date <= today) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { if (p.date == today) Push("Record", "mic", Push_.MAIN, Modifier.weight(1f)) { n.record(RecordHint(p.klass, null, null)) }; Push("Add audio", "download", if (p.date == today) Push_.PLAIN else Push_.MAIN, Modifier.weight(1f)) { adding = true } }
        Part("Notes") { DayNotes(p.klass, p.date) } }
    if (adding) AudioSheet(null, p.klass, { adding = false }, p.date) { n.swap(Page.Lecture(it)) }
}

/** Everything else about a class, a line each. */
@Composable private fun Details(k: Klass, close: () -> Unit) = Up(close, true) { hide -> SheetBar("Class details", { X("Close") { hide {} } })
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 30.dp), Arrangement.spacedBy(18.dp)) { Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) { Tile(k); T(k.name, 21, 700, title = true) }
        val rows = listOf("Code" to k.classNumber, "Section" to k.section, "Professor" to k.professor, "Days" to k.dayNames, "Time" to listOfNotNull(Day.time(k.startTime), Day.time(k.endTime)).joinToString(" to "), "Place" to k.place, "Semester" to k.term, "Credits" to k.credits).filter { !it.second.isNullOrBlank() }; val notes = k.notes?.trim().orEmpty()
        if (rows.isEmpty() && notes.isEmpty()) Empty("No details yet.") else androidx.compose.foundation.text.selection.SelectionContainer { Column(verticalArrangement = Arrangement.spacedBy(18.dp)) { if (rows.isNotEmpty()) Rows(rows, 16.dp, id = { it.first }) { (a, b) -> Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 13.dp), Arrangement.spacedBy(16.dp)) { T(a, 16, color = hue.quiet); T(b!!, 16, 500, align = TextAlign.End, modifier = Modifier.weight(1f)) } }
            if (notes.isNotEmpty()) Part("Notes") { Sheet(pad = 16.dp) { NoteView(notes) } } } } } }
