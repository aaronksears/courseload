package com.aaronksears.courseload.frost

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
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
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import java.io.File
import kotlin.math.*
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*

// Studying for tests: a test's plan, its study guide, and what a class has to study from (ios/App/Native/Study.swift).

@Composable private fun sunday() = flag("week.showSunday", false).value

/** A test's study sessions, spread over the days before it. */
@Composable fun PlanPart(a: Assignment) {
    val d = data; val h = hue; val sunday = sunday(); val all = StudyPlan.sessions(a, d.assignments); val today = Day.today; val off = StudyPlan.needsRespread(a, all, today); val missed = all.count { !it.isDone && it.dueDate < today }; var planning by remember { mutableStateOf(false) }; var busy by remember { mutableStateOf(false) }; var menu by remember { mutableStateOf(false) }
    fun spread() { busy = true; store.act { respread(a.id, sunday); busy = false } }
    Part("Study plan", end = { if (all.isNotEmpty()) Box { BarIcon("more_horiz", "Study plan options", h.quiet) { menu = true }; Choices(menu, { menu = false }) { Choice("Redo the Plan", "auto_awesome") { menu = false; planning = true }; Choice("Spread Out Again", "refresh") { menu = false; if (!busy) spread() } } } }) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (all.isEmpty()) Push("Make a study plan", "event_note", modifier = Modifier.fillMaxWidth()) { planning = true }
            if (off) Sheet(pad = 14.dp, gap = 10.dp) { T(if (missed > 0) "$missed missed ${if (missed == 1) "session" else "sessions"}." else "The test day moved, so some sessions are no longer before it.", color = h.late); Push(if (missed > 0) "Reschedule them" else "Spread them out again", "refresh", small = true, enabled = !busy) { spread() } }
            if (all.isNotEmpty()) Rows(all, id = { it.id }) { WorkRow(it, dated = true) }
        } }
    if (planning) PlanSheet(a, all.isNotEmpty()) { planning = false }
}

/** How many sessions, how long, and from when, with the days they'd land on. */
@Composable fun PlanSheet(a: Assignment, again: Boolean, close: () -> Unit) {
    val h = hue; val sunday = sunday(); val scope = rememberCoroutineScope(); var f by remember { mutableStateOf(StudyPlan.defaults(a)) }; var days by remember { mutableStateOf<List<PlanPreview.Session>?>(null) }; var trouble by remember { mutableStateOf("") }; var busy by remember { mutableStateOf(false) }
    LaunchedEffect(f) { delay(250); try { days = store.previewPlan(a.id, f.body(sunday)); trouble = "" } catch (e: CancellationException) { throw e } catch (e: Exception) { days = null; trouble = store.why(e) } }
    Up(close, tall = true) { hide -> SheetBar(if (again) "Redo study plan" else "Study plan", { Link("Cancel") { hide {} } }) { Push(if (again) "Replace" else "Add", kind = Push_.MAIN, small = true, enabled = !busy && days != null) { busy = true; scope.launch { val ok = store.savePlan(a.id, f.body(sunday)); busy = false; if (ok) hide {} } } }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 30.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(18.dp)) {
            Sheet { DateLine("Taking it", f.take) { it?.let { x -> f = f.copy(take = minOf(x, a.dueDate)) } }; Hairline(16.dp); DateLine("Window opens", f.opens, clear = true) { f = f.copy(opens = it) }; Hairline(16.dp); DateLine("Start studying", f.start) { it?.let { x -> f = f.copy(start = maxOf(x, Day.today)) } } }
            Sheet { Count("Sessions", f.sessions, 1..30) { f = f.copy(sessions = it) }; Hairline(16.dp); Count("Minutes each", f.minutes, 5..600, 5) { f = f.copy(minutes = it) } }
            Labeled("Topics, one a line") { Entry(f.topics, "Ch. 4 cell respiration", Modifier.fillMaxWidth(), single = false, lines = 3, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) { f = f.copy(topics = it) } }
            Part("Sessions") { val l = days; if (trouble.isNotEmpty()) Trouble(trouble) else if (l == null) Empty("Loading…") else Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { Rows(l.withIndex().toList(), 16.dp, id = { it.index }) { (_, x) -> Row(Modifier.fillMaxWidth().heightIn(min = 46.dp).padding(horizontal = 16.dp, vertical = 8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { T(Day.format(x.date, "EEE, MMM d"), 15, 600, digits = true, lines = 1, modifier = Modifier.width(104.dp)); T(x.title.replace("${a.title} · ", ""), 15, color = h.quiet, lines = 1, modifier = Modifier.weight(1f)) } }
                if (l.size < f.sessions) T("Only ${plural(l.size, "day")} fit before the test.", 14, color = h.quiet, modifier = Modifier.padding(start = 4.dp)); if (again) T("Finished sessions are kept.", 14, color = h.quiet, modifier = Modifier.padding(start = 4.dp)) } } } }
}
/** A number with less and more beside it. */
@Composable fun Count(label: String, n: Int, range: IntRange, step: Int = 1, set: (Int) -> Unit) = Line(label) { BarIcon("remove", "Less, $label") { set((n - step).coerceIn(range)) }; T("$n", 16, 600, digits = true, align = TextAlign.Center, modifier = Modifier.widthIn(min = 34.dp)); BarIcon("add", "More, $label") { set((n + step).coerceIn(range)) } }

@Composable fun GuideState(status: String?) { val h = hue; T(ClassStudy.guide(status), 14, 500, if (status == "failed") h.late else if (status == "done") h.onChosen else h.quiet, lines = 1) }

/** A class's study guides, and the files they can draw on. */
@Composable fun StudyPart(k: Klass, s: ClassStudy?, failed: Boolean, reload: suspend () -> Unit) {
    val n = nav; val h = hue; val scope = rememberCoroutineScope(); var busy by remember { mutableStateOf("") }; var pasting by remember { mutableStateOf(false) }; var naming by remember { mutableStateOf<Material?>(null) }; var removing by remember { mutableStateOf<Material?>(null) }
    val pick = device.picker(Want.FILES) { l -> if (l.isNotEmpty()) { busy = "add"; scope.launch { try { addFiles(k.id, l); reload() } finally { busy = "" } } } }
    if (s == null) return Empty(if (failed) "Couldn't load what there is to study." else "Loading…")
    fun change(m: Material, vararg v: Pair<String, Any?>) { store.act { ask { ok("PATCH", "/materials/${m.id}", element(mapOf(*v))) }; reload() } }
    Sides({
        Part("Study guides") { if (s.exams.isEmpty()) Empty("No exams or quizzes yet.") else Rows(s.exams, 16.dp, id = { it.id }) { e -> Row(Modifier.fillMaxWidth().clickable { n.push(Page.Guide(e.id)) }.heightIn(min = 62.dp).padding(start = 16.dp, end = 12.dp, top = 9.dp, bottom = 9.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(e.title, 16, 600, lines = 2); T("${if (e.type == "quiz") "Quiz" else "Exam"} ${Day.format(e.day, "EEE, MMM d")}, ${plural(e.lecturesInRange, "lecture")}", 14, color = h.quiet, lines = 2) }; GuideState(e.guide?.status); Symbol("chevron_right", 20.dp, h.quiet) } } }
    }, {
        Part("Class materials", end = { if (busy == "add") Spin() else { Link("Paste text") { pasting = true }; Spacer(Modifier.width(12.dp)); Link("Add files") { pick() } } }) { if (s.materials.isEmpty()) Empty("Nothing added yet.") else Rows(s.materials, 62.dp, id = { it.id }) { m -> var menu by remember { mutableIntStateOf(0) }
            Row(verticalAlignment = Alignment.CenterVertically) { Row(Modifier.weight(1f).clickable(m.hasFile && busy.isEmpty()) { busy = m.id; scope.launch { try { pass("/materials/${m.id}/file", m.filename?.ifEmpty { null } ?: m.title, m.contentType.orEmpty(), false) } finally { busy = "" } } }.heightIn(min = 60.dp).padding(start = 14.dp, top = 8.dp, bottom = 8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Box(Modifier.size(34.dp).background(h.accent.copy(.13f), RoundedCornerShape(9.dp)), Alignment.Center) { if (busy == m.id) Spin() else Symbol(m.icon, 20.dp, h.accent) }
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(m.title, 16, 600, lines = 2); T(listOfNotNull(m.kindLabel, if (m.usable) "${"%,d".format(m.words)} words" else m.note.ifEmpty { null }).joinToString(", "), 14, color = if (m.usable) h.quiet else h.late, lines = 2) } }
                Box { BarIcon("more_horiz", "Options for ${m.title}", h.quiet) { menu = 1 }; Choices(menu > 0, { menu = 0 }) { if (menu == 2) for ((id, x) in Material.kinds) Choice(x, on = m.kind == id) { menu = 0; change(m, "kind" to id) } else { Choice("Rename", "edit") { menu = 0; naming = m }; Choice("Kind", "sell", more = true) { menu = 2 }; if (m.hasFile) Choice("Share", "share") { menu = 0; scope.launch { pass("/materials/${m.id}/file", m.filename?.ifEmpty { null } ?: m.title, m.contentType.orEmpty().ifEmpty { "*/*" }, true) } }; MenuLine(); Choice("Delete", "delete", bad = true) { menu = 0; removing = m } } } } } } }
    })
    naming?.let { m -> Naming("Rename file", m.title, "Name", { naming = null }) { change(m, "title" to it) } }
    removing?.let { m -> Ask("Delete ${m.title}?", "Study guides lose it too. This can't be undone.", { removing = null }) { Push("Delete", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { removing = null; store.act { ask { ok("DELETE", "/materials/${m.id}") }; reload() } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { removing = null } } }
    if (pasting) PasteSheet(k.id, { pasting = false }, reload)
}
/** Adds files to a class. Each saves on its own, so one that fails can't hold up the rest. */
suspend fun addFiles(klass: String, l: List<Picked>, date: String? = null, kind: String? = null): Int { var done = 0
    for (u in l) { val f = withContext(Dispatchers.IO) { if (u.size > Material.LIMIT) null else runCatching { u.read() }.getOrNull() }; if (u.size > Material.LIMIT || f != null && f.bytes.size > Material.LIMIT) { store.say("${u.name} is larger than 50 MB.", true); continue }; if (f == null) { store.say("${u.name} couldn't be read.", true); continue }
        if (store.ask { sent { upload("/classes/$klass/materials", listOf(f), buildMap { put("kind", kind ?: Material.guess(f.name)); if (date != null) put("lecture_date", date) }) } } == null) break; done++ }
    if (done == l.size) store.say(if (done == 1) "File added." else "$done files added."); return done }
@Composable private fun PasteSheet(klass: String, close: () -> Unit, saved: suspend () -> Unit) { var title by remember { mutableStateOf("") }; var text by remember { mutableStateOf("") }; var kind by remember { mutableStateOf("notes") }; var busy by remember { mutableStateOf(false) }; val scope = rememberCoroutineScope()
    Up(close, tall = true) { hide -> SheetBar("Paste text", { Link("Cancel") { hide {} } }) { Push("Save", kind = Push_.MAIN, small = true, enabled = !busy && title.isNotBlank() && text.isNotBlank()) { busy = true; scope.launch { val ok = store.ask { ok("POST", "/classes/$klass/materials/text", element(mapOf("title" to title.trim(), "text" to text, "kind" to kind))) } != null; busy = false; if (ok) { saved(); hide {} } } } }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 30.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(16.dp)) { Labeled("Name") { Entry(title, "Chapter 4 reading", Modifier.fillMaxWidth(), keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) { title = it } }; Sheet { PickLine("Kind", Material.kinds.first { it.first == kind }.second, Material.kinds, kind) { kind = it } }; Labeled("Text") { Entry(text, "Paste the text here", Modifier.fillMaxWidth(), single = false, lines = 9, size = 15) { text = it } } } } }

/** Two columns where there's room, and one where there isn't. */
@Composable fun Sides(left: @Composable ColumnScope.() -> Unit, right: @Composable ColumnScope.() -> Unit, at: Dp = 760.dp, gap: Dp = 24.dp) = BoxWithConstraints(Modifier.fillMaxWidth()) { if (maxWidth >= at) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(gap)) { Column(Modifier.weight(1f), Arrangement.spacedBy(gap), content = left); Column(Modifier.weight(1f), Arrangement.spacedBy(gap), content = right) } else Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(gap)) { left(); right() } }

@Serializable private data class GuideJob(val mode: String? = null, val status: String? = null, val error: String? = null)
/** A test's study guide: to read, change and share, or to choose what goes in it. */
@Composable fun GuidePage(exam: String) {
    val n = nav; val d = data; val h = hue; val awake = resumed(); val scope = rememberCoroutineScope(); val path = "/exams/$exam/guide"
    var g by remember { mutableStateOf<StudyGuide?>(null) }; var study by remember { mutableStateOf<ClassStudy?>(null) }; var s by remember { mutableStateOf<ClaudeSettings?>(null) }; var job by remember { mutableStateOf<GuideJob?>(null) }; var gone by remember { mutableStateOf<String?>(null) }
    var picks by remember { mutableStateOf(GuidePicks()) }; var words by remember { mutableStateOf("") }; var chose by remember { mutableStateOf(false) }; var again by rememberSaveable { mutableStateOf(false) }; var over by remember { mutableStateOf("") }; var menu by remember { mutableStateOf(false) }; var busy by remember { mutableStateOf(false) }
    suspend fun jobs(x: StudyGuide) { runCatching { store.get<List<GuideJob>>("/study-guides/${x.id}/jobs") }.onSuccess { job = it.firstOrNull() } }
    fun take(x: StudyGuide) { g = x; n.tone = x.classId }
    LaunchedEffect(exam, awake) { if (!awake) return@LaunchedEffect; val first = g == null
        if (first) store.recall<StudyGuide>(path)?.let { take(it) }
        try { val x = store.fresh<StudyGuide>(path); take(x); gone = null; if (first) { picks = GuidePicks(x.recordingIds.toSet(), x.materialIds.toSet(), x.noteIds.orEmpty().toSet(), x.source); words = x.instructions.ifEmpty { x.defaultInstructions } }; coroutineScope { launch { runCatching { store.get<ClassStudy>("/classes/${x.classId}/study") }.onSuccess { study = it } }; launch { jobs(x) }; launch { runCatching { store.get<ClaudeSettings>("/claude/settings") }.onSuccess { s = it } } } }
        catch (e: CancellationException) { throw e } catch (e: Exception) { if (g == null) gone = store.why(e) } }
    LaunchedEffect(g?.status == "queued") { while (g?.status == "queued") { delay(if (job?.mode == "standard") 10_000 else 30_000); val id = g?.id ?: break; runCatching { store.send<StudyGuide>("POST", "/study-guides/$id/check") }.onSuccess { if (it.status != "queued") { again = false; take(it); jobs(it) } } } }
    DisposableEffect(Unit) { onDispose { if (n.page !is Page.Lecture && n.page !is Page.Class) n.tone = null } }
    fun body(notes: Boolean) = buildMap<String, Any?> { put("recording_ids", picks.lectures.toList()); put("material_ids", picks.materials.toList()); put("source", picks.source); put("instructions", words); if (notes) put("note_ids", picks.notes.toList()) }
    // What you picked is kept for next time. Notes only once you've changed them: until then, new ones join in by themselves.
    var changes by remember { mutableIntStateOf(0) }; LaunchedEffect(changes) { if (changes > 0) { delay(700); g?.let { x -> runCatching { store.ok("PATCH", "/study-guides/${x.id}", element(body(chose))) } } } }
    fun pick(p: GuidePicks, notes: Boolean = false) { picks = p; if (notes) chose = true; changes++ }
    fun write(model: String, mode: String) { val x = g ?: return; busy = true; changes = 0; scope.launch { store.ask { ok("PATCH", "/study-guides/${x.id}", element(body(study?.notes != null))); send<StudyGuide>("POST", "/study-guides/${x.id}/build", element(mapOf("model" to model, "mode" to mode))) }?.let { take(it); again = false; job = GuideJob(mode, "queued") }; busy = false } }
    val x = g; val k = d.klass(x?.classId)
    Scroller({ Back { n.pop() }; if (x?.ready == true) Bar { BarIcon("share", "Share") { over = "share" }; BarIcon("edit", "Edit") { over = "edit" }; Box { BarIcon("more_horiz", "More") { menu = true }; Choices(menu, { menu = false }) { Choice("Rewrite with Claude", "auto_awesome") { menu = false; again = !again }; Choice("Send the File", "download") { menu = false; scope.launch { pass("/study-guides/${x.id}/download", "${x.name}.md", "text/markdown", true) } } } } } }) {
        if (x == null) return@Scroller if (gone != null) Empty(gone!!) else Box(Modifier.fillMaxWidth(), Alignment.Center) { Spin() }
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { if (k != null) T(k.name, 15, 600, h.onChosen); T(x.name, 30, 700, title = true, modifier = Modifier.semantics { heading() })
            T(listOfNotNull(x.exam?.let { "${if (it.type == "quiz") "Quiz" else "Exam"} ${Day.format(it.date ?: it.dueDate, "EEE, MMM d")}" }, x.builtAt?.let { "written ${Day.format(it.take(10), "MMM d")}" + if (x.edited) ", edited by you" else "" }).joinToString(", "), 15, color = h.aside) }
        if (x.status == "queued") Sheet(pad = 14.dp) { Row(verticalAlignment = Alignment.CenterVertically) { Spin(); T(if (job?.mode == "standard") "Writing the study guide, a minute or two." else "Writing the study guide, a few minutes.", color = h.quiet) } }
        if (again || !x.ready && x.status != "queued") Builder(x, study, s, picks, ::pick, words, { words = it; changes++ }, busy, job, { again = false }, ::write)
        if (x.ready) Sheet(pad = 18.dp, gap = 12.dp) { SelectionContainer { Formatted(remember(x.contentMd) { x.linked }) { u -> x.spot(u)?.let { (id, at) -> n.push(Page.Lecture(id, at)); true } ?: false } }; if (job?.status == "failed" && x.status == "done") T("The last rewrite didn't work: ${job?.error.orEmpty()}", 14, color = h.late) }
    }
    if (x != null) when (over) { "edit" -> TextSheet("Edit study guide", x.contentMd, "Save", emptyList(), { over = "" }) { t -> store.ask { send<StudyGuide>("PATCH", "/study-guides/${x.id}", element(mapOf("content_md" to t))) }?.let { take(it); true } ?: false }; "share" -> ShareSheet(x.id) { over = "" } }
}

@Composable private fun Builder(g: StudyGuide, study: ClassStudy?, s: ClaudeSettings?, p: GuidePicks, pick: (GuidePicks, Boolean) -> Unit, words: String, say: (String) -> Unit, busy: Boolean, job: GuideJob?, cancel: () -> Unit, write: (String, String) -> Unit) {
    val h = hue; var more by rememberSaveable { mutableStateOf(false) }
    @Composable fun <I> Choose(title: String, all: List<I>, on: Set<String>, id: (I) -> String, name: (I) -> String, line: (I) -> String, date: ((I) -> String)?, none: String, set: (Set<String>) -> Unit) { var menu by remember { mutableStateOf(false) }; var rest by rememberSaveable { mutableStateOf(false) }; val near = if (date == null) all else all.filter { g.since(date(it)) }; val far = all - near.toSet()
        Part(title, end = { if (all.isNotEmpty()) Box { Link("${on.count { x -> all.any { id(it) == x } }} of ${all.size}") { menu = true }; Choices(menu, { menu = false }) { if (date != null) Choice("Since the Last Exam") { menu = false; set(near.map(id).toSet()) }; Choice("All") { menu = false; set(all.map(id).toSet()) }; Choice("None") { menu = false; set(emptySet()) } } } }) {
            if (all.isEmpty()) Empty(none) else Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                val shown = if (rest) near + far else near
                if (shown.isEmpty()) Empty("None since the last exam.") else Rows(shown, id = id) { i -> val x = id(i); val picked = x in on; Row(Modifier.fillMaxWidth().clickable(role = Role.Checkbox) { set(if (picked) on - x else on + x) }.heightIn(min = 58.dp).padding(end = 14.dp, top = 8.dp, bottom = 8.dp).semantics { selected = picked }, verticalAlignment = Alignment.CenterVertically) { Box(Modifier.width(54.dp), Alignment.Center) { Symbol(if (picked) "check_box" else "check_box_outline_blank", 24.dp, if (picked) h.accent else h.quiet, picked) }; Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(name(i), 16, 600, lines = 2); T(line(i), 14, color = h.quiet, lines = 1) } } }
                if (far.isNotEmpty()) Link(if (rest) "Hide the others" else "Show ${far.size} more") { rest = !rest } } } }
    fun count(n: Int) = "${"%,d".format(n)} words"
    Column(verticalArrangement = Arrangement.spacedBy(24.dp)) { Sides({
        Choose("Lectures", study?.lectures.orEmpty(), p.lectures, { it.id }, { it.title.ifEmpty { "Lecture" } }, { "${Day.format(it.date, Day.SHORT)}, ${if (it.summarized(p.source)) "summary" else "transcript"}, ${count(it.words(p.source))}" }, { it.date }, if (study == null) "Loading…" else "No lectures have a transcript or summary yet.") { pick(p.copy(lectures = it), false) }
        Part("From each lecture") { Segmented(listOf("summaries" to "Summaries", "transcripts" to "Full transcripts"), p.source, Modifier.fillMaxWidth()) { pick(p.copy(source = it), false) } }
    }, {
        study?.notes?.let { l -> Choose("My notes", l, p.notes, { it.id }, { it.name }, { "${Day.format(it.date, Day.SHORT)}, ${count(it.words)}" }, { it.date }, "No notes yet.") { pick(p.copy(notes = it), true) } }
        Choose("Class materials", study?.materials.orEmpty().filter { it.usable }, p.materials, { it.id }, { it.title }, { "${it.kindLabel}, ${count(it.words)}" }, null, if (study == null) "Loading…" else "No class materials yet.") { pick(p.copy(materials = it), false) }
    })
        Part("What it includes", open = more, fold = { more = !more }, end = { if (more && words != g.defaultInstructions) Link("Back to default") { say(g.defaultInstructions) } }) { Entry(words, "Instructions", Modifier.fillMaxWidth(), single = false, lines = 8, size = 15) { say(it) } }
        Sheet(pad = 16.dp, gap = 12.dp) { if (g.edited && g.ready) Trouble("This replaces your edits with Claude's new version."); if (g.status == "failed") job?.error?.ifEmpty { null }?.let { Trouble(it) }
            AskClaude(s, if (study == null) null else p.tokens(study, s), if (g.ready) "Rewrite study guide" else "Write study guide", busy = busy, enabled = p.lectures.isNotEmpty() || p.notes.isNotEmpty(), more = { if (g.ready) Link("Cancel", cancel) }, go = write) } }
}

/** Links anyone can read the guide with, without an account. */
@Composable private fun ShareSheet(id: String, close: () -> Unit) {
    val h = hue; val scope = rememberCoroutineScope(); var l by remember { mutableStateOf<List<ShareLink>?>(null) }; var label by remember { mutableStateOf("") }; var days by remember { mutableIntStateOf(0) }; var busy by remember { mutableStateOf(false) }; var ending by remember { mutableStateOf<ShareLink?>(null) }
    fun address(x: ShareLink) = x.url?.ifEmpty { null } ?: (device.server.orEmpty().trimEnd('/') + x.path)
    suspend fun load() { runCatching { store.get<List<ShareLink>>("/study-guides/$id/shares") }.onSuccess { l = it } }; LaunchedEffect(id) { load() }
    Up(close, tall = true) { hide -> SheetBar("Share links", { Round("close", "Close") { hide {} } })
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 30.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(18.dp)) {
            T("Anyone with a link can read this guide, and nothing else.", 15, color = h.quiet)
            Labeled("Who it's for") { Entry(label, "Optional", Modifier.fillMaxWidth(), keyboard = KeyboardOptions(KeyboardCapitalization.Words)) { label = it } }
            Labeled("Works for") { Segmented(listOf(0 to "Until I stop it", 7 to "A week", 30 to "30 days"), days, Modifier.fillMaxWidth()) { days = it } }
            Push("Make a link and copy it", "link", Push_.MAIN, Modifier.fillMaxWidth(), !busy) { busy = true; scope.launch { store.ask { send<ShareLink>("POST", "/study-guides/$id/shares", element(mapOf("label" to label.trim(), "expires_in_days" to days.takeIf { it > 0 }))) }?.let { label = ""; device.copy(address(it)); store.say("Link copied."); load() }; busy = false } }
            l?.takeIf { it.isNotEmpty() }?.let { all -> Rows(all, 16.dp, id = { it.id }) { x -> Row(Modifier.fillMaxWidth().heightIn(min = 62.dp).padding(start = 16.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(x.label.ifEmpty { "Link" }, 16, 600, lines = 1); T(x.line, 14, color = if (x.expired) h.late else h.quiet) }
                if (!x.expired) { BarIcon("share", "Share ${x.label}") { device.share(address(x)) }; BarIcon("content_copy", "Copy ${x.label}") { device.copy(address(x)); store.say("Link copied.") } }; BarIcon("link_off", "Turn off ${x.label}", h.late) { ending = x } } } }
        } }
    ending?.let { x -> Ask("Turn off this link?", "It stops working for anyone who has it.", { ending = null }) { Push("Turn off", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { ending = null; store.act { ask { ok("DELETE", "/shares/${x.id}") }; load() } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { ending = null } } }
}
