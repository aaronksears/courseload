package com.aaronksears.courseload.frost

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.core.Kind
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File

val Kind.icon get() = when (this) { Kind.HOMEWORK -> "edit_note"; Kind.READING -> "menu_book"; Kind.EXAM -> "school"; Kind.QUIZ -> "quiz"; Kind.PROJECT -> "folder"; Kind.STUDY -> "psychology"; Kind.OTHER -> "assignment" }

/** An assignment over what you were doing. */
@Composable fun WorkSheet(id: String, close: () -> Unit) {
    val a = data.assignment(id); val n = nav; var removing by remember { mutableStateOf(false) }; LaunchedEffect(a == null) { if (a == null) close() }; if (a == null) return
    Up(close) { hide ->
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(bottom = 10.dp), Arrangement.SpaceBetween) { Round("close", "Close") { hide {} }; Bar { BarIcon("open_in_full", "Full page") { hide { n.push(Page.Work(id)) } }; BarIcon("edit", "Edit") { hide { n.over = Over.Form(a) } }; More { removing = true } } }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 30.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(20.dp)) { Work(a, false) { then -> hide(then) } }
    }
    if (removing) Remove(a, { removing = false }) { close() }
}
/** The same assignment as a page of its own, tinted by its class. */
@Composable fun WorkPage(id: String) {
    val a = data.assignment(id); val n = nav; var removing by remember { mutableStateOf(false) }
    Scroller({ Back { n.pop() }; if (a != null) Bar { BarIcon("edit", "Edit") { n.over = Over.Form(a) }; More { removing = true } } }, { store.load() }, gap = 20.dp) { if (a == null) Empty(if (data.loaded) "This assignment was deleted." else "Loading…") else Work(a, true) { it() } }
    if (a != null && removing) Remove(a, { removing = false }) { n.pop() }
}
@Composable private fun More(delete: () -> Unit) = Box { var open by remember { mutableStateOf(false) }; BarIcon("more_horiz", "More") { open = true }; Choices(open, { open = false }) { Choice("Delete", "delete", bad = true) { open = false; delete() } } }

@Composable private fun Work(a: Assignment, page: Boolean, leave: (() -> Unit) -> Unit) {
    val d = data; val n = nav; val h = hue; val k = d.klass(a.classId); val color = h.tint(k?.color); val steps = a.subtasks.orEmpty(); val sessions = if (a.isTest) StudyPlan.sessions(a, d.assignments) else emptyList()
    Row(Arrangement.spacedBy(14.dp).let { Modifier }, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { if (k != null) Tile(k, 52.dp); Column(Modifier.weight(1f)) { T(a.title, if (page) 26 else 21, 700, title = true, strike = a.isDone)
        if (k != null) Row(Modifier.clickable { leave { n.classic("/classes/${k.id}", k.name) } }.heightIn(min = 32.dp), Arrangement.spacedBy(2.dp), Alignment.CenterVertically) { T("${k.name}, ${a.kind.label}", 15, color = h.quiet, modifier = Modifier.weight(1f, false)); Symbol("chevron_right", 18.dp, h.quiet) } } }
    if (page) Facts(a, k, leave)
    var at by remember(a.effectiveProgress) { mutableFloatStateOf(a.effectiveProgress / 100f) }
    Sheet(pad = 14.dp, gap = 10.dp) {
        Row(verticalAlignment = Alignment.CenterVertically) { WorkRing(a, color, 38.dp, DpSize(52.dp, 48.dp)); Spacer(Modifier.width(8.dp)); Capped(1.2f) { Segmented(WorkStatus.entries.map { it to it.label }, a.work, Modifier.weight(1f), size = 14.0) { s -> store.act { setStatus(a.id, s) } } } }
        val by = if (steps.isNotEmpty()) "checklist" else if (sessions.isNotEmpty()) "study plan" else null
        Row(Modifier.padding(horizontal = 6.dp)) { T("Progress" + if (by != null) " · set by $by" else "", 14, color = h.quiet, modifier = Modifier.weight(1f)); T("${(at * 100).toInt()}%", 15, 600, digits = true) }
        if (by == null) Dial(at, "Progress", Modifier.fillMaxWidth(), color, 20, { WeekPlan.progress(a, Math.round(at * 100))?.let { p -> store.act { update(a.id, p) } } }) { at = it }
        else Box(Modifier.padding(horizontal = 6.dp).padding(bottom = 6.dp).fillMaxWidth().height(7.dp).clip(CircleShape).background(h.ink.copy(.13f))) { Box(Modifier.fillMaxWidth(at).fillMaxHeight().background(color, CircleShape)) }
    }
    if (!page) Facts(a, k, leave)
    if (a.isTest) Sheet { Fact("event_note", "Study plan", if (sessions.isEmpty()) "Make one" else "${sessions.count { it.isDone }} of ${sessions.size} done") { leave { n.classic("/assignments/${a.id}", "Study plan") } }; Hairline(); Fact("auto_stories", "Study guide", "") { leave { n.classic("/exams/${a.id}/guide", "Study guide") } } }
    if (sessions.isNotEmpty() && page) Part("Study sessions") { Rows(sessions, id = { it.id }) { WorkRow(it, dated = true) } }
    Checklist(a, color); About(a); Files(a)
}

@Composable private fun Fact(icon: String, label: String, value: String, color: Color = hue.ink, tap: (() -> Unit)? = null) = Row(Modifier.fillMaxWidth().then(if (tap != null) Modifier.clickable(onClick = tap) else Modifier).heightIn(min = 50.dp).padding(end = 14.dp, top = 8.dp, bottom = 8.dp).semantics(true) {}, verticalAlignment = Alignment.CenterVertically) {
    Box(Modifier.width(54.dp), Alignment.Center) { Symbol(icon, 22.dp, hue.accent) }; T(label, color = hue.quiet, modifier = Modifier.padding(end = 12.dp)); T(value, 16, 500, color, Modifier.weight(1f), align = TextAlign.End, digits = true); if (tap != null) Symbol("chevron_right", 20.dp, hue.quiet, modifier = Modifier.padding(start = 4.dp)) }
private fun web(s: String?) = s?.trim()?.ifEmpty { null }?.let { if ("://" in it) it else "https://$it" }?.takeIf { it.startsWith("http") }

@Composable private fun Facts(a: Assignment, k: Klass?, leave: (() -> Unit) -> Unit) {
    val d = data; val n = nav; val uri = LocalUriHandler.current; var moving by remember { mutableStateOf(false) }; val series = a.seriesId?.let { s -> d.assignments.filter { it.seriesId == s }.sortedBy { it.dueDate } }.orEmpty(); fun open(u: String) { runCatching { uri.openUri(u) }.onFailure { store.say("Nothing on this phone opens that link.", true) } }
    Sheet {
        Fact("event", if (a.isTest) "Closes" else "Due", listOfNotNull(Day.pretty(a.dueDate), Day.time(a.dueTime)).joinToString(", "), if (!a.isDone && a.dueDate < Day.today) hue.late else hue.ink)
        Hairline(); Fact("edit_calendar", if (a.isTest) "Taking it" else "Do it on", if (a.plannedDate == a.dueDate) "The day it's due" else Day.pretty(a.plannedDate)) { moving = true }
        a.points?.trim()?.ifEmpty { null }?.let { Hairline(); Fact("star", "Points", it) }
        a.estimatedMinutes?.takeIf { it > 0 }?.let { Hairline(); Fact("timer", "Takes", BlockTime.duration(it)) }
        if (series.size > 1) { Hairline(); Fact("repeat", "Series", "${series.indexOfFirst { it.id == a.id } + 1} of ${series.size}") }
        d.assignment(a.studyForId)?.let { t -> Hairline(); Fact("school", "Study plan for", t.title) { leave { n.push(Page.Work(t.id)) } } }
        val own = web(a.externalUrl); val site = web(k?.siteUrl)
        if (own != null) { Hairline(); Fact("open_in_new", "Open in", when (a.externalSource) { "canvas" -> "Canvas"; "learning_suite" -> "Learning Suite"; else -> "Its website" }) { open(own) } } else if (site != null) { Hairline(); Fact("language", "Open", "Course site") { open(site) } }
    }
    if (moving) MoveSheet(a) { moving = false }
}

@Composable private fun Checklist(a: Assignment, color: Color) {
    val steps = a.subtasks.orEmpty(); val h = hue; var text by remember { mutableStateOf("") }; val focus = remember { FocusRequester() }; var naming by remember { mutableStateOf<String?>(null) }; var name by remember { mutableStateOf("") }
    Part("Checklist", end = { if (steps.isNotEmpty()) T("${steps.count { it.done }} of ${steps.size} done", 14, color = h.quiet, digits = true) }) { Sheet(Modifier.animateContentSize()) {
        steps.forEachIndexed { i, s -> key(s.id) { var menu by remember { mutableStateOf(false) }; fun move(by: Int) { menu = false; val ids = steps.map { it.id }.toMutableList(); ids.add(i + by, ids.removeAt(i)); store.act { orderSteps(a.id, ids) } }; fun rename() { menu = false; naming = s.id; name = s.title }
            fun save() { val t = name.trim(); naming = null; if (t.isNotEmpty() && t != s.title) store.act { updateStep(a.id, s.id, patch("title" to t)) } }
            Row(verticalAlignment = Alignment.CenterVertically) { Tick(s.done, s.title) { store.act { updateStep(a.id, s.id, patch("done" to !s.done)) } }
                if (naming == s.id) { val f = remember { FocusRequester() }; LaunchedEffect(Unit) { f.requestFocus() }; Entry(name, "Step", Modifier.weight(1f).focusRequester(f), bare = true, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done), actions = KeyboardActions { save() }) { name = it }; Link("Save") { save() }; Spacer(Modifier.width(10.dp)) }
                else { Box(Modifier.weight(1f).clickable(onClickLabel = "Rename") { rename() }.heightIn(min = 52.dp).padding(vertical = 8.dp), Alignment.CenterStart) { T(s.title, color = if (s.done) h.quiet else h.ink, strike = s.done) }
                    Box { BarIcon("more_horiz", "More for ${s.title}", h.quiet) { menu = true }; Choices(menu, { menu = false }) { Choice("Rename", "edit") { rename() }; if (i > 0) Choice("Move up", "arrow_upward") { move(-1) }; if (i < steps.lastIndex) Choice("Move down", "arrow_downward") { move(1) }; Choice("Delete", "delete", bad = true) { menu = false; store.act { deleteStep(a.id, s.id) } } } } } }
            Hairline() } }
        Row(Modifier.clickable { focus.requestFocus() }.heightIn(min = 52.dp).padding(end = 14.dp), verticalAlignment = Alignment.CenterVertically) { Box(Modifier.width(54.dp), Alignment.Center) { Symbol("add", 23.dp, h.accent) }
            Entry(text, if (steps.isEmpty()) "Break it into steps" else "Add a step", Modifier.weight(1f).focusRequester(focus), bare = true, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done), actions = KeyboardActions { val t = text.trim(); if (t.isNotEmpty()) { text = ""; store.act { if (!addStep(a.id, t) && text.isEmpty()) text = t } } }) { text = it } }
    } }
}

private val inline = Regex("""\*\*(.+?)\*\*|__(.+?)__|\*([^*\n]+?)\*|~~(.+?)~~|`([^`]+)`|\[([^\]]+)]\((https?://[^)\s]+)\)|(https?://[^\s<>)]+)""")
/** The little formatting a description has: headings, lists, bold, italics and links. */
fun marked(text: String, accent: Color): AnnotatedString = buildAnnotatedString {
    val link = TextLinkStyles(SpanStyle(accent, textDecoration = TextDecoration.Underline))
    fun line(s: String) { var i = 0; for (m in inline.findAll(s)) { append(s.substring(i, m.range.first)); i = m.range.last + 1; val g = m.groupValues
        when { g[1].isNotEmpty() || g[2].isNotEmpty() -> withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(g[1] + g[2]) }; g[3].isNotEmpty() -> withStyle(SpanStyle(fontStyle = FontStyle.Italic)) { append(g[3]) }; g[4].isNotEmpty() -> withStyle(SpanStyle(textDecoration = TextDecoration.LineThrough)) { append(g[4]) }; g[5].isNotEmpty() -> append(g[5]); g[6].isNotEmpty() -> withLink(LinkAnnotation.Url(g[7], link)) { append(g[6]) }; else -> withLink(LinkAnnotation.Url(g[8], link)) { append(g[8]) } } }; append(s.substring(i)) }
    text.trim().lines().forEachIndexed { n, l -> if (n > 0) append('\n'); val t = l.trimStart()
        if (Regex("#{1,6} .*").matches(t)) withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { line(t.trimStart('#').trim()) } else if (Regex("[-*+] .*").matches(t)) { append(" ".repeat(l.length - t.length) + "•  "); line(t.drop(2)) } else line(l) }
}
@Composable private fun About(a: Assignment) {
    var editing by remember { mutableStateOf(false) }; var text by remember { mutableStateOf("") }; val now = a.description.orEmpty(); val focus = remember { FocusRequester() }; fun edit() { text = now; editing = true }
    if (now.isBlank() && !editing) { Sheet { Row(Modifier.fillMaxWidth().clickable { edit() }.heightIn(min = 52.dp).padding(end = 14.dp), verticalAlignment = Alignment.CenterVertically) { Box(Modifier.width(54.dp), Alignment.Center) { Symbol("description", 22.dp, hue.accent) }; T("Add a description", color = hue.quiet) } }; return }
    Part("Description", end = { if (!editing) Link("Edit") { edit() } }) {
        if (editing) Column(verticalArrangement = Arrangement.spacedBy(10.dp)) { LaunchedEffect(Unit) { focus.requestFocus() }; Entry(text, "Description", Modifier.fillMaxWidth().focusRequester(focus), single = false, lines = 4, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) { text = it }
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp, Alignment.End), Alignment.CenterVertically) { Link("Cancel") { editing = false }; Push("Save", kind = Push_.MAIN, small = true) { editing = false; val t = text; if (t != now) store.act { if (!update(a.id, patch("description" to t))) { text = t; editing = true } } } } }
        else Sheet(pad = 16.dp) { val accent = hue.onChosen; BasicText(remember(now, accent) { marked(now, accent) }, style = words(LocalFaces.current.text, 16.0, 400, hue.ink, tall = 1.42)) }
    }
}

@Composable private fun Files(a: Assignment) {
    val c = LocalContext.current; val scope = rememberCoroutineScope(); var files by remember(a.id) { mutableStateOf<List<AssignmentFile>>(emptyList()) }; var busy by remember { mutableStateOf(false) }; var opening by remember { mutableStateOf<String?>(null) }; var adding by remember { mutableStateOf(false) }; var removing by remember { mutableStateOf<AssignmentFile?>(null) }
    LaunchedEffect(a.id) { store.files(a.id)?.let { files = it } }
    fun send(l: List<Uri>) { if (l.isEmpty()) return; busy = true; scope.launch { try { val up = withContext(Dispatchers.IO) { l.mapNotNull { u -> runCatching { read(c, u) }.getOrNull() } }; if (up.size < l.size) store.say("A file couldn't be read.", true); if (up.isNotEmpty() && store.attach(a.id, up)) { store.files(a.id)?.let { files = it }; store.say(if (up.size == 1) "Attached ${up[0].name}" else "Attached ${up.size} files") } } finally { busy = false } } }
    val photos = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia()) { send(it) }; val docs = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { send(it) }
    fun open(f: AssignmentFile) { if (opening != null) return; opening = f.id; scope.launch { try {
        val dir = File(c.cacheDir, "files/${f.id}").apply { mkdirs() }; val to = File(dir, f.filename.replace(Regex("[/\\\\\\p{Cntrl}]"), "-").trimStart('.').ifEmpty { "file" }.takeLast(120))
        if (store.download(f, to)) runCatching { c.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(FileProvider.getUriForFile(c, c.packageName + ".files", to), f.contentType.substringBefore(';').ifEmpty { "application/octet-stream" }).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)) }.onFailure { store.say("Nothing on this phone opens that file.", true) } } finally { opening = null } } }
    Part("Files", end = { Box { if (busy) Spin() else Link("Add") { adding = true }; Choices(adding, { adding = false }) { Choice("Photo Library", "image") { adding = false; photos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }; Choice("Choose File", "attach_file") { adding = false; docs.launch(arrayOf("*/*")) } } } }) {
        if (files.isEmpty()) Empty("No files.") else Rows(files, id = { it.id }) { f -> Row(Modifier.fillMaxWidth().clickable { open(f) }.heightIn(min = 56.dp), verticalAlignment = Alignment.CenterVertically) { Box(Modifier.width(54.dp), Alignment.Center) { Symbol(if (f.contentType.startsWith("image/")) "image" else "description", 23.dp, hue.accent) }
            Column(Modifier.weight(1f)) { T(f.filename, 16, 600, lines = 1); T(size(f.size), 14, color = hue.quiet) }; if (opening == f.id) Spin(); BarIcon("delete", "Remove ${f.filename}", hue.quiet) { removing = f } } }
    }
    removing?.let { f -> Ask("Remove ${f.filename}?", close = { removing = null }) { Push("Remove", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { removing = null; scope.launch { if (store.deleteFile(f)) files = files.filter { it.id != f.id } } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { removing = null } } }
}
@Composable fun Spin() = Box(Modifier.size(44.dp), Alignment.Center) { CircularProgressIndicator(Modifier.size(20.dp), hue.accent, 2.5.dp) }
internal fun size(n: Long) = if (n < 1024) "$n B" else if (n < 1024 * 1024) "${n / 1024} KB" else "%.1f MB".format(n / 1048576.0)
internal fun read(c: android.content.Context, u: Uri): Upload {
    val type = c.contentResolver.getType(u) ?: "application/octet-stream"; var name = c.contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null } ?: ("File." + (MimeTypeMap.getSingleton().getExtensionFromMimeType(type) ?: "bin"))
    // HEIC doesn't open everywhere, so it goes as a JPEG.
    if (type in listOf("image/heic", "image/heif")) { val b = ImageDecoder.decodeBitmap(ImageDecoder.createSource(c.contentResolver, u)) { d, _, _ -> d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE }; val out = ByteArrayOutputStream(); b.compress(Bitmap.CompressFormat.JPEG, 85, out); name = name.substringBeforeLast('.') + ".jpg"; return Upload(name, "image/jpeg", out.toByteArray()) }
    return Upload(name, type, c.contentResolver.openInputStream(u)!!.use { it.readBytes() })
}

@Composable private fun Remove(a: Assignment, close: () -> Unit, gone: () -> Unit) {
    val d = data; val series = a.seriesId?.let { s -> d.assignments.filter { it.seriesId == s } }.orEmpty(); val later = series.count { it.dueDate >= a.dueDate }; val sessions = d.assignments.count { it.studyForId == a.id }
    @Composable fun Go(text: String, work: suspend Store.() -> Unit) = Push(text, kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { close(); store.act { work() }; gone() }
    Ask("Delete ${a.title}?", if (series.size > 1) "It's part of a series of ${series.size}." else if (sessions > 0) "It has $sessions study ${if (sessions == 1) "session" else "sessions"} on your planner." else "This can't be undone.", close) {
        if (series.size > 1) { Go("Just this one") { delete(a.id) }; if (later in 2 until series.size) Go("This one and the ${later - 1} after it") { deleteSeries(a.seriesId!!, a.dueDate) }; Go("All ${series.size} in the series") { deleteSeries(a.seriesId!!, null) } }
        else if (sessions > 0) { Go("Delete the test and its sessions") { delete(a.id, true) }; Go("Delete the test, keep the sessions") { delete(a.id) } } else Go("Delete") { delete(a.id) }
        Push("Cancel", modifier = Modifier.fillMaxWidth(), onClick = close)
    }
}

/** Picks the day to do it. */
@Composable fun MoveSheet(a: Assignment, close: () -> Unit) = Up(close, true) { hide ->
    val d = data; val h = hue; val current = a.plannedDate; var at by remember { mutableStateOf(Day.weekStart(maxOf(current, Day.today))) }; val sunday by flag("week.showSunday", false); val days = (if (sunday) 0..6 else 1..6).map { Day.add(it, at) }; var other by remember { mutableStateOf(false) }
    fun move(day: String) { hide {}; if (day != current) store.act { if (update(a.id, patch("scheduled_date" to day))) say("Planned for ${Day.pretty(day)}") } }
    SheetBar("Move", { Link("Cancel") { hide {} } })
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp).navigationBarsPadding(), Arrangement.spacedBy(14.dp)) {
        T(a.title, 16, 600, align = TextAlign.Center, modifier = Modifier.fillMaxWidth())
        Row(verticalAlignment = Alignment.CenterVertically) { Round("chevron_left", "Previous week") { at = Day.add(-7, at) }; T("${Day.format(days[0], Day.SHORT)} to ${Day.format(days.last(), Day.SHORT)}", 16, 600, align = TextAlign.Center, modifier = Modifier.weight(1f), lines = 1); Round("chevron_right", "Next week") { at = Day.add(7, at) } }
        for (pair in days.chunked(2)) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { for (x in pair) { val on = x == current; val count = d.work.count { it.plannedDate == x }; val s = RoundedCornerShape(18.dp)
            Column(Modifier.weight(1f).press { move(x) }.selected(s, on).heightIn(min = 70.dp).padding(horizontal = 16.dp, vertical = 11.dp).semantics(true) { selected = on; contentDescription = "${Day.format(x, Day.FULL)}, $count planned" }, Arrangement.Center) { T(if (x == Day.today) "Today" else Day.format(x, "EEEE"), 13, 600, if (on) h.onChosen else h.quiet, lines = 1); Row(verticalAlignment = Alignment.CenterVertically) { T(Day.format(x, Day.SHORT), 18, 700, if (on) h.onChosen else h.ink, Modifier.weight(1f), lines = 1); if (on) Symbol("check", 20.dp, h.onChosen, true) else if (count > 0) T("$count", 14, 600, h.quiet, digits = true) } } }; if (pair.size == 1) Spacer(Modifier.weight(1f)) }
        if (current != a.dueDate) Push("Back to its due date, ${Day.pretty(a.dueDate)}", "undo", modifier = Modifier.fillMaxWidth()) { move(a.dueDate) }
        Push("Another date", "event", modifier = Modifier.fillMaxWidth()) { other = true }
    }
    if (other) PickDate(current, { other = false }) { move(it) }
}

@Composable fun TodoSheet(t: Todo, close: () -> Unit) = Up(close, true) { hide ->
    var text by remember { mutableStateOf(t.title) }; var day by remember { mutableStateOf(t.date) }
    SheetBar("To-do", { Link("Cancel") { hide {} } }) { Push("Save", kind = Push_.MAIN, small = true, enabled = text.isNotBlank()) { hide {}; if (text.trim() != t.title || day != t.date) store.act { updateTodo(t.id, patch("title" to text.trim(), "date" to day)) } } }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(16.dp)) {
        Entry(text, "To-do", Modifier.fillMaxWidth(), single = false, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) { text = it.replace("\n", " ") }
        Sheet { Line("On a day") { Switch(day != null, "On a day") { day = if (it) Day.today else null } }; if (day != null) { Hairline(16.dp); DateLine("Day", day) { day = it } } }
        Push("Delete", "delete", Push_.BAD, Modifier.fillMaxWidth()) { hide {}; store.act { removeTodo(t) } }
    }
}

/** Adds or changes a block of time. */
@Composable fun BlockSheet(aim: Aim, day: String, close: () -> Unit) = Up(close, true) { hide ->
    val d = data; val n = nav; val h = hue; val a = d.assignment(aim.work); val b = aim.block?.let { d.blocks[it.id] ?: it }; var title by remember { mutableStateOf("") }; var start by remember { mutableIntStateOf(aim.start) }; var minutes by remember { mutableIntStateOf(aim.minutes) }; var clock by remember { mutableStateOf(false) }
    fun begin(s: Int) { start = s.coerceIn(0, 24 * 60 - 15); minutes = minOf(minutes, 24 * 60 - start) }
    SheetBar(if (b != null) a?.title ?: b.title.ifEmpty { "Block" } else if (a != null) "Set aside time" else "Add a block", { Link("Cancel") { hide {} } })
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(18.dp)) {
        if (b == null && a != null) T(a.title, 16, 600)
        if (b == null && a == null) Entry(title, "Study group, gym…", Modifier.fillMaxWidth(), keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done)) { title = it }
        if (b != null) { if (a != null) Segmented(WorkStatus.entries.map { it to it.label }, a.work, Modifier.fillMaxWidth()) { s -> store.act { setStatus(a.id, s) } } else Segmented(listOf(false to "Not done", true to "Done"), b.done, Modifier.fillMaxWidth()) { v -> store.act { updateBlock(b.id, patch("done" to v)) } } }
        Sheet { Line("Starts") { Round("remove", "15 minutes earlier", size = 42.dp) { begin(BlockTime.snap(start) - 15) }; Box(Modifier.width(112.dp), Alignment.Center) { Value(Day.time(BlockTime.hhmm(start)) ?: "", label = "Starts") { clock = true } }; Round("add", "15 minutes later", size = 42.dp) { begin(BlockTime.snap(start) + 15) } }
            Hairline(16.dp); Line("Length") { Round("remove", "15 minutes shorter", size = 42.dp) { minutes = maxOf(15, minutes - 15) }; T(BlockTime.duration(minutes), 16, 600, align = TextAlign.Center, digits = true, modifier = Modifier.width(112.dp)); Round("add", "15 minutes longer", size = 42.dp) { minutes = minOf(24 * 60 - start, minutes + 15) } } }
        Wrap { for (m in listOf(15, 30, 45, 60, 90, 120, 180)) Chip(BlockTime.duration(m), m == minutes) { minutes = minOf(m, 24 * 60 - start) } }
        val range = BlockTime.range(start, minutes)
        Push(if (b != null) "Save, $range" else if (a != null) "Add $range" else "Add block, $range", kind = Push_.MAIN, modifier = Modifier.fillMaxWidth(), enabled = b != null || a != null || title.isNotBlank()) { hide {}; val p = patch("start" to BlockTime.hhmm(start), "minutes" to minutes); store.act { if (b != null) updateBlock(b.id, p) else createBlock(p + patch("date" to day) + if (a != null) patch("assignment_id" to a.id) else patch("title" to title.trim())) } }
        if (b != null) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) { if (a != null) Push("Details", modifier = Modifier.weight(1f)) { hide { n.over = Over.Work(a.id) } }; Push("Take off", kind = Push_.BAD, modifier = Modifier.weight(1f)) { hide {}; store.act { deleteBlock(b.id) } } }
    }
    if (clock) PickTime(BlockTime.hhmm(start), { clock = false }) { begin(BlockTime.minutes(it) ?: start) }
}
