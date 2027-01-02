package com.aaronksears.courseload.frost

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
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
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*

// School feeds, calendars, spreadsheets and wrapping up a semester (ios/App/Native/SemesterSetup.swift, Schedules.swift).

/** Yes or stop, for things that can't be undone. */
@Composable fun Sure(title: String, text: String?, yes: String, close: () -> Unit, go: () -> Unit) = Ask(title, text, close) { Push(yes, kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { close(); go() }; Push("Cancel", modifier = Modifier.fillMaxWidth(), onClick = close) }
@Composable fun Waiting() = Box(Modifier.fillMaxWidth().padding(24.dp), Alignment.Center) { Spin() }

@Composable fun FeedsPart() {
    val d = data; val h = hue; val scope = rememberCoroutineScope(); var all by remember { mutableStateOf<List<SyncSource>?>(null) }; var open by rememberSaveable { mutableStateOf("") }; var busy by remember { mutableStateOf("") }; var adding by remember { mutableStateOf(false) }; var removing by remember { mutableStateOf<SyncSource?>(null) }; var skipping by remember { mutableStateOf<Pair<SyncSource, SyncSource.Course>?>(null) }; var failed by remember { mutableStateOf(false) }
    suspend fun load() { runCatching { store.get<List<SyncSource>>("/sync/sources") }.onSuccess { all = it; failed = false }.onFailure { failed = all == null } }
    LaunchedEffect(Unit) { load() }
    fun put(s: SyncSource?) { if (s != null) all = all?.map { if (it.id == s.id) s else it } }
    fun change(s: SyncSource, c: SyncSource.Course, vararg v: Pair<String, Any?>) { busy = s.id + c.course; scope.launch { store.ask { send<SyncAnswer>("PATCH", "/sync/sources/${s.id}/course", element(mapOf("course" to c.course, *v))) }?.let { r -> put(r.source); val res = r.result; val m = r.moved ?: 0; val gone = r.removed ?: 0; val kept = r.kept ?: 0
        if (res != null) store.say(res.words, !res.ok) else if (m > 0) store.say("Moved ${plural(m, "assignment")}.") else if (gone + kept > 0) store.say("Removed $gone, kept $kept you'd already worked on."); store.load() }; busy = "" } }
    Part("Connected", end = { Link("Connect") { adding = true } }) { val l = all; if (l == null) { if (failed) Empty("Can't reach your server right now.") else Waiting() } else if (l.isEmpty()) Empty("Nothing connected yet.") else Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { for (s in l) key(s.id) { val on = open == s.id; Sheet(Modifier.animateContentSize()) {
        Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 6.dp), verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f).clickable { open = if (on) "" else s.id }.heightIn(min = 62.dp).padding(vertical = 10.dp), Arrangement.spacedBy(2.dp)) { T(listOfNotNull(s.name, d.klass(s.classId)?.name?.takeIf { it != s.name }).joinToString(", "), 16, 600, lines = 2); T(s.line, 14, color = if (s.failed) h.late else h.quiet, lines = 3); if (s.courses.isNotEmpty()) T("${s.courses.count { !it.skip }} of ${s.courses.size} courses", 14, color = h.quiet) }
            if (busy == s.id) Box(Modifier.size(46.dp), Alignment.Center) { Spin() } else BarIcon("refresh", "Sync ${s.name} now") { busy = s.id; scope.launch { store.ask { send<SyncAnswer>("POST", "/sync/sources/${s.id}/run") }?.let { put(it.source); it.result?.let { r -> store.say(r.words, !r.ok) }; store.load() }; busy = "" } }; BarIcon("delete", "Stop syncing ${s.name}", h.quiet) { removing = s } }
        if (on) { for (c in s.courses) { Hairline(16.dp); Column(Modifier.padding(start = 16.dp, end = 12.dp, top = 8.dp, bottom = 8.dp)) { Row(verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f)) { T(c.course, 15, 600, if (c.skip) h.quiet else h.ink, strike = c.skip); T(if (c.skip) "Skipped" else "${plural(c.count, "assignment")} brought in", 14, color = h.quiet) }; Switch(!c.skip, c.course) { yes -> if (busy.isEmpty()) { if (!yes && c.count > 0) skipping = s to c else change(s, c, "skip" to !yes) } } }
            if (!c.skip) Box(Modifier.padding(start = 0.dp)) { PickLine("Class", d.klass(c.classId)?.name ?: "Choose", d.classes.map { it.id to it.name + if (it.archived == true) " (archived)" else "" }, c.classId.orEmpty()) { change(s, c, "class_id" to it) } } } }
            if (s.kind != Feed.SUITE.id) { Hairline(16.dp); Line("New courses too") { Switch(s.includeNew, "New courses too") { v -> store.act { ask { send<SyncSource>("PATCH", "/sync/sources/${s.id}", element(mapOf("include_new" to v))) }?.let(::put) } } } } } } } } }
    removing?.let { s -> Sure("Stop syncing ${s.name}?", "Assignments it already added stay.", "Stop", { removing = null }) { store.act { ask { ok("DELETE", "/sync/sources/${s.id}") }; load() } } }
    skipping?.let { (s, c) -> Ask("Skip ${c.course}?", "Work you've started or finished stays.", { skipping = null }) { Push("Remove its ${plural(c.count, "assignment")}", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { skipping = null; change(s, c, "skip" to true, "remove_existing" to true) }; Push("Keep them", modifier = Modifier.fillMaxWidth()) { skipping = null; change(s, c, "skip" to true, "remove_existing" to false) }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { skipping = null } } }
    if (adding) FeedSheet({ adding = false }) { scope.launch { load(); store.load() } }
}
@Composable private fun FeedSheet(close: () -> Unit, done: () -> Unit) { val d = data; val h = hue; val scope = rememberCoroutineScope(); var kind by remember { mutableStateOf(Feed.CANVAS) }; var url by remember { mutableStateOf("") }; var token by remember { mutableStateOf("") }; var klass by remember { mutableStateOf("") }; var label by remember { mutableStateOf("") }; var busy by remember { mutableStateOf(false) }; var wrong by remember { mutableStateOf("") }
    Up(close, tall = true) { hide -> SheetBar("Connect", { Link("Cancel") { hide {} } }) { Push(if (busy) "Connecting…" else "Connect", kind = Push_.MAIN, small = true, enabled = !busy && url.isNotBlank() && (kind != Feed.TOKEN || token.isNotBlank())) { busy = true; wrong = ""; scope.launch {
        try { val r = store.send<SyncAnswer>("POST", "/sync/sources", element(mapOf("kind" to kind.id, "url" to url.trim(), "token" to token.trim(), "label" to label.trim(), "class_id" to klass.ifEmpty { null }.takeIf { kind == Feed.SUITE }))).result; if (r?.ok == false) store.say(r.words, true) else hide { store.say(r?.words ?: "Connected.") }; done() } catch (e: CancellationException) { throw e } catch (e: Exception) { wrong = store.why(e) }; busy = false } } }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 30.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(18.dp)) { Segmented(Feed.entries.map { it to it.label }, kind, Modifier.fillMaxWidth()) { kind = it; wrong = "" }; T(kind.where, 15, color = h.quiet); if (wrong.isNotEmpty()) Trouble(wrong)
            Field(if (kind == Feed.TOKEN) "Canvas address" else "Feed link", url, kind.hint, kind = KeyboardType.Uri) { url = it }; if (kind == Feed.TOKEN) Field("Access token", token, "Access token", secret = true) { token = it }
            if (kind == Feed.SUITE) Sheet { PickLine("Class", d.klass(klass)?.name ?: "A new one", listOf("" to "A new one") + d.visibleClasses.map { it.id to it.name }, klass) { klass = it } }; Field("Name", label, "Optional") { label = it } } } }

@Composable fun CalendarsPart() {
    val h = hue; val scope = rememberCoroutineScope(); var l by remember { mutableStateOf<List<Calendar>?>(null) }; var busy by remember { mutableStateOf(false) }; var wrong by remember { mutableStateOf("") }; var removing by remember { mutableStateOf<Calendar?>(null) }; var open by remember { mutableStateOf("") }; var series by remember { mutableStateOf<List<Repeating>?>(null) }; val family = people.size > 1
    var url by remember { mutableStateOf("") }; var name by remember { mutableStateOf("") }; var color by remember { mutableStateOf(calendarColors[0]) }; var shared by remember { mutableStateOf(true) }; var adding by remember { mutableStateOf(false) }
    // Every calendar request answers with the whole list.
    suspend fun ask(method: String, path: String, body: Map<String, Any?>? = null): Boolean { busy = true; wrong = ""; return try { l = store.send("$method", path, body?.let { element(it) }); if (method != "GET") store.calendarsChanged(); true } catch (e: CancellationException) { throw e } catch (e: Exception) { wrong = store.why(e); false } finally { busy = false } }
    LaunchedEffect(Unit) { ask("GET", "/calendars"); loadPeople() }
    fun hide(c: Calendar, s: Repeating, off: Boolean) { fun mark(v: Boolean) { series = series?.map { if (it.key == s.key) it.copy(hidden = v) else it } }; mark(off); scope.launch { val r = store.ask { send<List<Repeating>>("PUT", "/calendars/${c.id}/series", element(mapOf("key" to s.key, "hidden" to off))) }; if (r == null) mark(!off) else { l = l?.map { if (it.id == c.id) it.copy(hidden = r.count { x -> x.hidden }) else it }; store.calendarsChanged() } } }
    Part("Google Calendar", end = { if (busy) Spin() else { if (!l.isNullOrEmpty()) { Link("Refresh") { scope.launch { ask("POST", "/calendars/refresh") } }; Spacer(Modifier.width(12.dp)) }; Link("Add") { adding = true } } }) { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { if (wrong.isNotEmpty()) Trouble(wrong); val all = l
        if (all == null) { if (wrong.isEmpty()) Waiting() } else if (all.isEmpty()) Empty("No calendars yet.") else for (c in all) key(c.id) { Sheet(Modifier.animateContentSize()) { Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(start = 16.dp, end = 6.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Box(Modifier.size(14.dp).background(h.tint(c.color), CircleShape)); Column(Modifier.weight(1f)) { T(c.name, 16, 600); T(if (c.error.isNotEmpty()) "Couldn't update: ${c.error}" else plural(c.events, "event"), 14, color = if (c.error.isNotEmpty()) h.late else h.quiet) }; BarIcon("delete", "Remove ${c.name}", h.quiet) { removing = c } }
            if (family) { Hairline(16.dp); Line("Family can see it") { Switch(c.shared, "Family can see it") { v -> scope.launch { ask("PATCH", "/calendars/${c.id}", mapOf("shared" to v)) } } } }
            c.hidden?.let { n -> Hairline(16.dp); val on = open == c.id; Row(Modifier.fillMaxWidth().clickable { open = if (on) "" else c.id; series = null; if (!on) scope.launch { runCatching { store.get<List<Repeating>>("/calendars/${c.id}/series") }.onSuccess { if (open == c.id) series = it }.onFailure { open = ""; store.say("Can't reach your server right now.", true) } } }.heightIn(min = 52.dp).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) { T("Repeating events", modifier = Modifier.weight(1f)); if (n > 0) T("$n hidden", 14, color = h.quiet); Symbol("keyboard_arrow_down", 22.dp, h.quiet, modifier = Modifier.rotate(if (on) 180f else 0f)) }
                if (on) { val r = series; if (r == null) Waiting() else if (r.isEmpty()) T("Nothing in it repeats.", 15, color = h.quiet, modifier = Modifier.padding(16.dp)) else for (s in r) { Hairline(16.dp); Row(Modifier.padding(start = 16.dp, end = 12.dp).heightIn(min = 58.dp), verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f).padding(vertical = 8.dp)) { T(s.title, 15, 600); T(s.time + if (s.sameAs.isEmpty()) "" else ", same time as ${s.sameAs}", 14, color = h.quiet) }; Switch(!s.hidden, s.title) { hide(c, s, !it) } } } } } } } } }
    removing?.let { c -> Sure("Remove ${c.name}?", "The calendar itself isn't changed.", "Remove", { removing = null }) { scope.launch { ask("DELETE", "/calendars/${c.id}") } } }
    if (adding) Up({ adding = false }, tall = true) { hide -> SheetBar("Add a calendar", { Link("Cancel") { hide {} } }) { Push(if (busy) "Adding…" else "Add", kind = Push_.MAIN, small = true, enabled = !busy && url.isNotBlank()) { scope.launch { if (ask("POST", "/calendars", mapOf("url" to url.trim(), "name" to name.trim(), "color" to color, "shared" to shared))) { url = ""; name = ""; shared = true; color = calendarColors[(l?.size ?: 0) % calendarColors.size]; hide {} } } } }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 30.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(18.dp)) { if (wrong.isNotEmpty()) Trouble(wrong); T("In Google Calendar on a computer: the calendar's Settings and sharing, then Secret address in iCal format. Anyone with this address can read the calendar.", 15, color = h.quiet)
            Field("Secret address", url, "https://calendar.google.com/…/basic.ics", kind = KeyboardType.Uri) { url = it }; Field("Name", name, "Campus events") { name = it }; Labeled("Color") { Row { calendarColors.forEachIndexed { i, c -> Box(Modifier.press(role = Role.RadioButton) { color = c }.size(44.dp).semantics { contentDescription = "Color ${i + 1}"; selected = color == c }.border(2.5.dp, if (color == c) h.accent else Color.Transparent, CircleShape), Alignment.Center) { Box(Modifier.size(32.dp).background(h.tint(c), CircleShape)) } } } }
            if (family) Sheet { Line("Family can see it") { Switch(shared, "Family can see it") { shared = it } } } } }
}

@Composable fun ImportPart() {
    val h = hue; val scope = rememberCoroutineScope(); var l by remember { mutableStateOf<List<TermExport>?>(null) }; var failed by remember { mutableStateOf(false) }; var audio by rememberSaveable { mutableStateOf(true) }; var busy by remember { mutableStateOf("") }; var deleting by remember { mutableStateOf<TermExport?>(null) }
    suspend fun load() { runCatching { store.get<List<TermExport>>("/semester/terms") }.onSuccess { l = it; failed = false }.onFailure { failed = l == null } }; LaunchedEffect(Unit) { load() }
    val pick = device.picker(Want.TABLE) { f -> f.firstOrNull()?.let { u -> busy = "import"; scope.launch { val file = withContext(Dispatchers.IO) { runCatching { u.read() }.getOrNull() }; if (file == null) store.say("That file couldn't be read.", true) else store.importWork(null, file)?.let { store.say(it.words, it.errors.isNotEmpty()) }; busy = ""; load() } } }
    fun get(key: String, path: String, name: String, type: String) { busy = key; scope.launch { try { pass(path, name, type, true) } finally { busy = "" } } }
    Part("Import a spreadsheet") { Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { Push("Template", "download", modifier = Modifier.weight(1f), enabled = busy.isEmpty()) { get("template", "/import/csv-template", "CourseLoad import template.csv", "text/csv") }; Push(if (busy == "import") "Importing…" else "Import", "upload_file", modifier = Modifier.weight(1f), enabled = busy.isEmpty()) { pick() } } }
    Part("Wrap up a semester") { val all = l; if (all == null) { if (failed) Empty("Can't reach your server right now.") else Waiting() } else if (all.isEmpty()) Empty("No classes yet.") else Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { Sheet { Line("Include lecture audio") { Switch(audio, "Include lecture audio") { audio = it } } }
        for (t in all) Sheet(pad = 16.dp, gap = 12.dp) { Column(verticalArrangement = Arrangement.spacedBy(2.dp)) { T(t.name + if (t.archived) ", archived" else "", 16, 600); T(t.line(audio), 14, color = h.quiet) }; Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { Push(if (busy == t.term) "Getting it…" else "Download", "download", small = true, enabled = busy.isEmpty()) { get(t.term, "/semester/export.zip?term=${Store.escaped(t.term)}&audio=$audio", "${t.name}.zip", "application/zip") }; if (t.photos > 0) Push("Delete photos", "delete", Push_.BAD, small = true) { deleting = t } } } } }
    deleting?.let { t -> Sure("Delete ${plural(t.photos, "photo")} from ${t.name}?", "This can't be undone. Download the semester first to keep them.", "Delete photos", { deleting = null }) { store.act { ask { send<Freed>("DELETE", "/semester/photos?term=${Store.escaped(t.term)}") }?.let { say("Deleted ${plural(it.deleted, "photo")} and freed ${size(it.bytes)}.") }; load() } } }
}
@Serializable class Freed(val deleted: Int = 0, val bytes: Long = 0)
