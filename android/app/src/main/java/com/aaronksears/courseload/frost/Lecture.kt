@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)

package com.aaronksears.courseload.frost

import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.pager.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.*
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** One lecture: what was said, its summary, your notes, and its files. */
@Composable fun LecturePage(p: Page.Lecture) {
    val n = nav; val h = hue; val awake = resumed(); val c = LocalContext.current; val scope = rememberCoroutineScope(); val path = "/recordings/${p.id}"
    var rec by remember { mutableStateOf<Recording?>(null) }; var gone by remember { mutableStateOf<String?>(null) }; var part by rememberSaveable { mutableStateOf("Transcript") }; var again by remember { mutableIntStateOf(0) }; var jumped by rememberSaveable { mutableStateOf(false) }
    var over by remember { mutableStateOf<String?>(null) }; var fixing by rememberSaveable { mutableStateOf(false) }; var fix by remember { mutableStateOf<Recording.Flat?>(null) }; var naming by remember { mutableStateOf<String?>(null) }; var photo by remember { mutableStateOf<String?>(null) }; var retry by remember { mutableStateOf<AudioPart?>(null) }; var busy by remember { mutableStateOf(false) }
    val player = LecturePlayer; val r = rec; val list = rememberLazyListState()
    fun set(x: Recording) { rec = x; n.tone = x.classId; if (n.page == p) { player.show(x, klassName(x)); if (!jumped && p.at != null) player.seek(p.at, false) }; jumped = true }
    // The strip can mark a moment too.
    LaunchedEffect(player.rec) { player.rec?.let { if (it.id == p.id && it !== rec) rec = it } }
    suspend fun load() { try { set(store.fresh(path)); gone = null } catch (e: CancellationException) { throw e } catch (e: HttpError) { if (e.status == 404) { gone = "This recording was deleted."; rec = null } else store.say(store.why(e), true) } catch (e: Exception) { if (rec == null) gone = "Can't reach your server right now." } }
    LaunchedEffect(p.id, awake, again) { if (!awake) return@LaunchedEffect; if (rec == null) store.recall<Recording>(path)?.let(::set); load(); while (rec?.parts?.any { it.status in ClassRecording.busy } == true) { delay(15_000); load() } }
    DisposableEffect(p.id) { onDispose { if (n.page != p) { player.close(); n.tone = null } } }
    fun patch(vararg v: Pair<String, Any?>) { store.act { ask { send<Recording>("PATCH", path, element(mapOf(*v))) }?.let(::set) } }
    fun share(from: String, name: String, type: String) { if (busy) return; busy = true; scope.launch { try { pass(c, from, name, type, true) } finally { busy = false } } }

    // The transcript follows what's playing until you scroll it yourself.
    var follow by remember { mutableStateOf(true) }; val active = if (r != null && (player.playing || player.time > 0)) r.lineAt(player.time) else -1; val lead = 3 + (if (r?.marks.isNullOrEmpty()) 0 else 1) + if (fixing) 1 else 0
    LaunchedEffect(list) { list.interactionSource.interactions.collect { if (it is DragInteraction.Start) follow = false } }; LaunchedEffect(player.playing) { if (player.playing) follow = true }
    LaunchedEffect(active, part, follow) { if (active >= 0 && player.playing && follow && part == "Transcript") list.animateScrollToItem(lead + active, -list.layoutInfo.viewportSize.height / 3) }

    LongScroller({ Back { n.pop() }; if (r != null) Bar {
        if (r.hasLines || !r.summaryMd.isNullOrEmpty()) BarIcon("lightbulb", "Explain") { n.classic(path, "Explain") }
        if (r.hasLines) BarIcon("sell", "Topics") { over = "topics" }
        Box { var open by remember { mutableStateOf(false) }; var sharing by remember { mutableStateOf(false) }; if (busy) Spin() else BarIcon("more_horiz", "More") { sharing = false; open = true }
            Choices(open, { open = false }) { fun go(f: () -> Unit) { open = false; f() }
                if (sharing) { val a = r.parts.filter { it.playable }; a.forEachIndexed { i, x -> val nth = if (a.size > 1) " part ${i + 1}" else ""; Choice("Audio" + if (a.size > 1) ", part ${i + 1}" else "", "graphic_eq") { go { share("/parts/${x.id}/audio", "${r.name}$nth.${x.ext ?: "m4a"}", "audio/*") } } }
                    if (r.hasLines) { Choice("Transcript", "notes") { go { share("$path/transcript.txt", "${r.name} transcript.txt", "text/plain") } }; Choice("Transcript (subtitles)", "text_fields") { go { share("$path/transcript.srt", "${r.name}.srt", "application/x-subrip") } } }
                    if (!r.summaryMd.isNullOrEmpty()) Choice("Summary (Markdown)", "description") { go { share("$path/summary.md", "${r.name} summary.md", "text/markdown") } }
                } else {
                    if (r.hasLines) Choice(if (fixing) "Done Fixing Typos" else "Fix Typos", "edit") { go { part = "Transcript"; fixing = !fixing } }
                    Choice("Edit Details", "edit_note") { go { over = "edit" } }; Choice("Add Audio", "graphic_eq") { go { over = "audio" } }; if (r.parts.any { it.playable } || r.hasLines || !r.summaryMd.isNullOrEmpty()) Choice("Share", "share", more = true) { sharing = true }
                    MenuLine(); Choice("Delete", "delete", bad = true) { go { over = "delete" } } } } }
    } }, { load() }, list) {
        if (r == null) { item { if (gone != null) Empty(gone!!) else Box(Modifier.fillMaxWidth().padding(top = 60.dp), Alignment.Center) { Spin() } }; return@LongScroller }
        item("head") { Column(Modifier.padding(bottom = 16.dp), Arrangement.spacedBy(4.dp)) { T(r.name, 28, 700, title = true); T(listOf(klassName(r) ?: "No class", Day.format(r.date, Day.FULL), lectureLength(r.durationSec).replace(' ', '\u00a0')).filter { it.isNotEmpty() }.joinToString(", "), 16, color = h.quiet) } }
        item("parts") { Capped(1.2f) { Segmented(listOf("Transcript", "Summary", "Notes", "Files").map { it to it }, part, Modifier.fillMaxWidth(), 44.dp) { part = it } } }
        item("gap") { Spacer(Modifier.height(18.dp)) }
        when (part) {
            "Summary" -> item("summary") { Summary(r, ::set) { player.seek(it) } }
            "Notes" -> item("notes") { LectureNotes(r) }
            "Files" -> item("files") { Column(verticalArrangement = Arrangement.spacedBy(20.dp)) { LectureFiles(r); Photos(r, { again++ }) { photo = it }; if (r.parts.isNotEmpty()) Part("Audio") { Rows(r.parts.withIndex().toList(), 16.dp, id = { it.value.id }) { (i, x) -> AudioRow(x, i, r.parts.size, { if (x.lines.orEmpty().any { it.original != null }) retry = x else store.act { ask { ok("POST", "/parts/${x.id}/retry") }; again++ } }) { over = "part:${x.id}" } } } } }
            else -> {
                if (r.marks.isNotEmpty()) item("marks") { Sheet(Modifier.padding(bottom = 16.dp), pad = 14.dp, gap = 10.dp) { T("Important moments", 14, 600, h.quiet); Wrap { for (m in r.marks.sorted()) Row(Modifier.background(h.accent.copy(.1f), CircleShape), verticalAlignment = Alignment.CenterVertically) {
                    Row(Modifier.press("Play from 30 seconds before") { player.seek((m - 30).coerceAtLeast(0.0)) }.heightIn(min = 42.dp).padding(start = 12.dp), Arrangement.spacedBy(5.dp), Alignment.CenterVertically) { Symbol("star", 17.dp, h.onChosen, true); T(clock(m), 15, 600, h.onChosen, digits = true) }
                    Box(Modifier.press { patch("marks" to r.marks.filter { it != m }) }.size(36.dp, 42.dp).semantics { contentDescription = "Remove the mark at ${clock(m)}" }, Alignment.Center) { Symbol("close", 16.dp, h.quiet) } } } } }
                if (r.lines.isEmpty()) item("none") { Empty(nothing(r)) } else {
                    if (fixing) item("fixing") { Row(Modifier.fillMaxWidth().padding(bottom = 10.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) { T("Tap a line to correct it.", 15, color = h.quiet, modifier = Modifier.padding(start = 4.dp)); Push("Done", small = true) { fixing = false } } }
                    itemsIndexed(r.lines, key = { i, _ -> "line$i" }) { i, l -> Said(r, l, i == 0, i == r.lines.lastIndex, i == active, fixing, { naming = l.speaker }, { if (fixing) fix = l else player.seek(l.start) }, { fix = l }) { patch("marks" to r.marks + Math.round(l.start).toDouble()) } }
                }
            }
        }
    }

    if (r == null) return
    when (over) {
        "topics" -> TopicsSheet(r, { over = null }) { player.seek(it) }
        "edit" -> DetailsSheet(r, { over = null }) { patch(*it) }
        "audio" -> AudioSheet(r.id, r.classId, { over = null }) { again++ }
        "delete" -> Ask("Delete this recording?", "Its audio and transcript are deleted too. This can't be undone.", { over = null }) { Push("Delete", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { over = null; store.act { if (ask { ok("DELETE", path) } != null) { say("Deleted ${r.name}"); if (n.page == p) n.pop() } } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { over = null } }
    }
    over?.takeIf { it.startsWith("part:") }?.let { o -> Ask("Delete this part?", "Its audio and transcript are deleted too. This can't be undone.", { over = null }) { Push("Delete", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { over = null; store.act { ask { ok("DELETE", "/parts/${o.drop(5)}") }; again++ } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { over = null } } }
    retry?.let { x -> Ask("Transcribe this again?", "The new transcript replaces the lines you corrected.", { retry = null }) { Push("Transcribe again", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { retry = null; store.act { ask { ok("POST", "/parts/${x.id}/retry") }; again++ } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { retry = null } } }
    naming?.let { id -> Naming("Rename speaker", r.speakerNames?.get(id).orEmpty(), "Professor, Me, Classmate…", { naming = null }, true) { patch("speaker_names" to r.speakerNames.orEmpty() + (id to it)) } }
    fix?.let { l -> FixSheet(r.id, l, { fix = null }, ::set) }
    photo?.let { id -> PhotoSheet(r, id, { photo = null; again++ }) }
}
private fun nothing(r: Recording): String = r.parts.firstOrNull { it.status == "transcribing" }?.let { "Transcribing on the Mac. " + (it.progress?.let { x -> "$x%" } ?: "") } ?: when (r.status) { "empty" -> "No audio yet."; "recording" -> "The audio is still uploading."; "waiting" -> "Waiting for the Mac, plugged in or above 40% battery."; "failed" -> "Transcription failed. Try again in Files."; else -> "No speech was found in this recording." }

/** One line of the transcript. They stack into one sheet. */
@Composable private fun Said(r: Recording, l: Recording.Flat, first: Boolean, last: Boolean, on: Boolean, fixing: Boolean, name: () -> Unit, tap: () -> Unit, fix: () -> Unit, mark: () -> Unit) {
    val h = hue; var menu by remember { mutableStateOf(false) }; val clip = LocalClipboard.current; val scope = rememberCoroutineScope(); val haptic = LocalHapticFeedback.current; val e = 20.dp
    Column(Modifier.fillMaxWidth().background(h.row, RoundedCornerShape(if (first) e else 0.dp, if (first) e else 0.dp, if (last) e else 0.dp, if (last) e else 0.dp)).padding(start = 8.dp, end = 8.dp, top = if (first) 8.dp else 0.dp, bottom = if (last) 12.dp else 0.dp)) {
        if (l.resumes) Row(Modifier.padding(horizontal = 8.dp, vertical = 12.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Box(Modifier.weight(1f).height(1.dp).background(h.line)); T("Recording resumed", 13, 500, h.quiet); Box(Modifier.weight(1f).height(1.dp).background(h.line)) }
        if (l.opens) Box(Modifier.press("Rename", l.speaker != null, scale = .98f, onClick = name).heightIn(min = 44.dp).padding(horizontal = 8.dp), Alignment.CenterStart) { T(r.speaker(l.speaker), 15, 700, h.onChosen, lines = 1) }
        Box { Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(if (on) h.accent.copy(.15f) else Color.Transparent).combinedClickable(onClickLabel = if (fixing) "Correct this line" else "Play from here", onLongClick = { haptic.performHapticFeedback(HapticFeedbackType.LongPress); menu = true }, onClick = tap).padding(horizontal = 8.dp, vertical = 6.dp), Arrangement.spacedBy(10.dp)) {
            Column(Modifier.widthIn(min = 42.dp), horizontalAlignment = Alignment.End) { T(clock(l.start), 13, color = h.quiet, digits = true, lines = 1, tall = 1.7); if (r.isMarked(l)) Symbol("star", 15.dp, h.accent, true, "Marked") }
            T(l.text, 16, tall = 1.42, modifier = Modifier.weight(1f)); if (fixing) Symbol("edit", 17.dp, h.accent) }
            Choices(menu, { menu = false }) { Choice("Play From Here", "play_arrow") { menu = false; LecturePlayer.seek(l.start) }; Choice("Fix Typos", "edit") { menu = false; fix() }; Choice("Copy", "content_copy") { menu = false; scope.launch { clip.setClipEntry(android.content.ClipData.newPlainText("Transcript", l.text).toClipEntry()) } }; Choice("Mark As Important", "star") { menu = false; mark() } } }
    }
}

/** A name to type, in a small box over the page. */
@Composable fun Naming(title: String, now: String, hint: String, close: () -> Unit, blank: Boolean = false, save: (String) -> Unit) {
    var t by remember { mutableStateOf(now) }; val f = remember { FocusRequester() }; fun done() { val s = t.trim(); if (s.isEmpty() && !blank) return; close(); if (s != now) save(s) }
    Ask(title, close = close) { Entry(t, hint, Modifier.fillMaxWidth().focusRequester(f), keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done), actions = KeyboardActions { done() }) { t = it }; LaunchedEffect(Unit) { f.requestFocus() }
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp, Alignment.End), Alignment.CenterVertically) { Link("Cancel", close); Push("Save", kind = Push_.MAIN, small = true, enabled = blank || t.isNotBlank()) { done() } } }
}

/** Corrects one line, then offers the same correction for the rest of the lecture. */
@Composable private fun FixSheet(id: String, l: Recording.Flat, close: () -> Unit, set: (Recording) -> Unit) {
    var t by remember { mutableStateOf(l.text) }; var busy by remember { mutableStateOf(false) }; var more by remember { mutableStateOf<FixAgain?>(null) }; val scope = rememberCoroutineScope(); val clean = t.trim().split(Regex("\\s+")).joinToString(" "); val f = remember { FocusRequester() }
    Up(close, tall = true) { hide ->
        fun save(v: String) { if (v == l.text) return hide {}; busy = true; scope.launch { val a = store.ask { send<LineFixed>("PATCH", "/recordings/$id/lines/${l.lineId}", element(mapOf("was" to l.text, "text" to v))) }; busy = false; if (a != null) { set(a.recording); if (a.again != null) more = a.again else hide {} } } }
        val m = more
        SheetBar(if (m == null) "Fix the line at ${clock(l.start)}" else "Saved", { Link(if (m == null) "Cancel" else "Close") { hide {} } }) { if (m == null) { if (busy) Spin() else Push("Save", kind = Push_.MAIN, small = true, enabled = clean.isNotEmpty() && l.lineId != null) { save(clean) } } }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(14.dp)) {
            if (m == null) {
                Entry(t, "What was said", Modifier.fillMaxWidth().focusRequester(f), single = false, lines = 3, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) { t = it }; LaunchedEffect(Unit) { f.requestFocus() }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { Push("Listen", "play_arrow", small = true) { LecturePlayer.seek(l.start) }; if (l.original != null) Push("Put back the original", "undo", small = true, enabled = !busy) { save(l.original!!) } }
                if (l.original != null) T("Originally: ${l.original}", 14, color = hue.quiet)
            } else { val one = m.lines == 1
                T("“${m.find}” is in ${m.lines} other ${if (one) "line" else "lines"}. Change ${if (one) "it" else "them"} to “${m.replace}” too?")
                Push(if (one) "Fix it" else "Fix all ${m.lines}", kind = Push_.MAIN, modifier = Modifier.fillMaxWidth(), enabled = !busy) { busy = true; scope.launch { val a = store.ask { send<LineFixed>("POST", "/recordings/$id/lines/replace", element(mapOf("find" to m.find, "replace" to m.replace))) }; busy = false; if (a != null) { set(a.recording); hide {} } } }
                Push("No, just that line", modifier = Modifier.fillMaxWidth()) { hide {} } }
        } }
}

/** A choice on a line, with its menu. */
@Composable fun PickLine(label: String, value: String, options: List<Pair<String, String>>, on: String, dot: (String) -> Color? = { null }, set: (String) -> Unit) { var open by remember { mutableStateOf(false) }
    Line(label) { Box(Modifier.weight(2f), Alignment.CenterEnd) { Row(Modifier.press { open = true }.heightIn(min = 44.dp).semantics { role = Role.DropdownList }, Arrangement.spacedBy(7.dp), Alignment.CenterVertically) { dot(on)?.let { Box(Modifier.size(10.dp).background(it, CircleShape)) }; T(value, 16, 600, lines = 1, modifier = Modifier.weight(1f, false)); Symbol("expand_more", 20.dp, hue.quiet) }
        Choices(open, { open = false }) { for ((k, s) in options) Choice(s, on = k == on, dot = dot(k)) { open = false; set(k) } } } } }
@Composable private fun ClassLine(id: String, set: (String) -> Unit) { val d = data; val h = hue; PickLine("Class", d.klass(id)?.name ?: "No class", d.classes.filter { it.archived != true || it.id == id }.map { it.id to it.name } + ("" to "No class"), id, { k -> d.klass(k)?.let { h.tint(it.color) } }, set) }

@Composable private fun DetailsSheet(r: Recording, close: () -> Unit, save: (Array<Pair<String, Any?>>) -> Unit) {
    var title by remember { mutableStateOf(r.title) }; var k by remember { mutableStateOf(r.classId.orEmpty()) }; var date by remember { mutableStateOf(r.date) }; var kind by remember { mutableStateOf(r.kind) }
    Up(close, tall = true) { hide -> SheetBar("Edit details", { Link("Cancel") { hide {} } }) { Push("Save", kind = Push_.MAIN, small = true) { hide { save(arrayOf("title" to title.trim(), "class_id" to k.ifEmpty { null }, "date" to date, "kind" to kind)) } } }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(16.dp)) {
            Labeled("Title") { Entry(title, "Title", Modifier.fillMaxWidth(), keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) { title = it } }; Sheet { ClassLine(k) { k = it }; Hairline(16.dp); DateLine("Date", date) { if (it != null) date = it } }; Segmented(ClassRecording.kinds, kind, Modifier.fillMaxWidth()) { kind = it } } }
}

/** Adds an audio or video file: to this lecture, or as a new one. */
@Composable fun AudioSheet(into: String?, klass: String?, close: () -> Unit, day: String = Day.today, done: (String) -> Unit) {
    val c = LocalContext.current; val scope = rememberCoroutineScope(); val d = data; val h = hue; var uri by remember { mutableStateOf<Uri?>(null) }; var name by remember { mutableStateOf("") }; var bytes by remember { mutableLongStateOf(0L) }; var length by remember { mutableDoubleStateOf(0.0) }
    var k by remember { mutableStateOf(klass.orEmpty()) }; var date by remember { mutableStateOf(day) }; var kind by remember { mutableStateOf("lecture") }; var typed by remember { mutableStateOf<String?>(null) }; var far by remember { mutableStateOf<Float?>(null) }; var target by remember { mutableStateOf(into.orEmpty()) }; var same by remember { mutableStateOf<List<ClassRecording>>(emptyList()) }
    val started = remember { mutableStateMapOf<String, String>() } // what a try that failed had already made
    val title = typed ?: Schedule.title(d.klass(k)?.info, kind, d.terms.map { it.info }, Day.date(date) ?: java.time.LocalDate.now())
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { u -> if (u != null) { uri = u; started.clear(); scope.launch(Dispatchers.IO) { runCatching { c.contentResolver.query(u, null, null, null, null)?.use { q -> if (q.moveToFirst()) { name = q.getString(q.getColumnIndexOrThrow(android.provider.OpenableColumns.DISPLAY_NAME)) ?: "recording"; bytes = q.getLong(q.getColumnIndexOrThrow(android.provider.OpenableColumns.SIZE)) } } }
        length = runCatching { android.media.MediaMetadataRetriever().run { try { setDataSource(c, u); extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)?.toDouble()?.div(1000) } finally { release() } } }.getOrNull() ?: 0.0 } } }
    LaunchedEffect(k, date) { if (into == null) { target = ""; same = store.data.value.klass(k)?.let { runCatching { store.get<List<ClassRecording>>("/recordings?class_id=$k&date_from=$date&date_to=$date") }.getOrNull() }.orEmpty() } }
    Up({ if (far == null) close() }, tall = true) { hide ->
        fun send() { val u = uri ?: return; far = 0f; scope.launch {
            val id = store.ask {
                val rid = target.ifEmpty { null } ?: started["rec"] ?: send<ClassRecording>("POST", "/recordings", element(mapOf("class_id" to k.ifEmpty { null }, "title" to title.trim(), "kind" to kind, "date" to date))).id.also { started["rec"] = it }
                // A try that broke off is started over, so a piece is never added twice.
                started.remove("part")?.let { old -> runCatching { ok("DELETE", "/parts/$old") } }
                val pid = send<AudioPart>("POST", "/recordings/$rid/parts", element(mapOf("source" to "upload", "original_name" to name, "content_type" to (c.contentResolver.getType(u) ?: "")))).id.also { started["part"] = it }
                withContext(Dispatchers.IO) { c.contentResolver.openInputStream(u) ?: throw java.io.IOException() }.use { s -> var i = 0; var sent = 0L
                    while (true) { val piece = withContext(Dispatchers.IO) { s.readNBytesSafe(4 shl 20) }; if (piece.isEmpty()) break; sent { bytes("PUT", "/parts/$pid/chunks/${i++}", "application/octet-stream", piece) }; sent += piece.size; if (bytes > 0) far = (sent.toFloat() / bytes).coerceAtMost(1f) } }
                send<AudioPart>("POST", "/parts/$pid/finish", element(mapOf("duration_sec" to length))); started.clear(); rid }
            far = null; if (id != null) { hide { done(id) } } } }
        SheetBar(if (into != null) "Add audio" else "Add a recording", { Link("Cancel") { if (far == null) hide {} } }) { if (far == null) Push("Upload", kind = Push_.MAIN, small = true, enabled = uri != null) { send() } else T("${((far ?: 0f) * 100).toInt()}%", 16, 600, digits = true) }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(16.dp)) {
            Sheet { Row(Modifier.fillMaxWidth().clickable(far == null) { pick.launch(arrayOf("audio/*", "video/*")) }.heightIn(min = 66.dp).padding(horizontal = 14.dp, vertical = 10.dp), Arrangement.spacedBy(13.dp), Alignment.CenterVertically) { Symbol("graphic_eq", 26.dp, h.accent); Column(Modifier.weight(1f)) { T(if (uri == null) "Choose an audio or video file" else name, 16, 600, lines = 2); if (uri != null) T(listOf(lectureLength(length), if (bytes > 0) size(bytes) else "").filter { it.isNotEmpty() }.joinToString(", "), 14, color = h.quiet) }; Symbol("chevron_right", 20.dp, h.quiet) } }
            far?.let { f -> Box(Modifier.fillMaxWidth().height(8.dp).clip(CircleShape).background(h.ink.copy(.12f))) { Box(Modifier.fillMaxWidth(f).fillMaxHeight().background(h.accent, CircleShape)) }; T("Keep the app open.", 14, color = h.quiet) }
            if (into == null && uri != null) { Sheet { ClassLine(k) { k = it }; Hairline(16.dp); DateLine("Date", date) { if (it != null) date = it }; if (same.isNotEmpty()) { Hairline(16.dp); val o = listOf("" to "A new recording") + same.map { it.id to "Add to ${it.name}" }; PickLine("Save to", o.firstOrNull { it.first == target }?.second ?: "A new recording", o, target) { target = it } } }
                if (target.isEmpty()) { Segmented(ClassRecording.kinds, kind, Modifier.fillMaxWidth()) { kind = it; typed = null }; Labeled("Title") { Entry(title, "Title", Modifier.fillMaxWidth(), keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) { typed = it } } } }
        } }
}
private fun java.io.InputStream.readNBytesSafe(n: Int): ByteArray { val b = ByteArray(n); var at = 0; while (at < n) { val r = read(b, at, n - at); if (r < 0) break; at += r }; return if (at == n) b else b.copyOf(at) }
