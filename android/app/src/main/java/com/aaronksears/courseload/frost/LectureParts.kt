@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)

package com.aaronksears.courseload.frost

import android.content.Context
import android.content.Intent
import android.graphics.ImageDecoder
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.pager.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.*
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.*
import androidx.core.content.FileProvider
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import java.io.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Gets a file from the server and opens it in another app, or offers it to one. */
suspend fun pass(c: android.content.Context, from: String, name: String, type: String, send: Boolean) {
    val dir = File(c.cacheDir, "files/" + Integer.toHexString(from.hashCode())).apply { mkdirs() }; val to = File(dir, name.replace(Regex("[/\\\\:\\p{Cntrl}]"), "-").trimStart('.').ifEmpty { "file" }.takeLast(120))
    if (store.ask { fetch(from, to); true } == null) return
    val u = FileProvider.getUriForFile(c, c.packageName + ".files", to)
    val i = if (send) Intent.createChooser(Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM, u).apply { clipData = android.content.ClipData.newRawUri(name, u) }.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), null) else Intent(Intent.ACTION_VIEW).setDataAndType(u, type.substringBefore(';').ifEmpty { "application/octet-stream" }).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    runCatching { c.startActivity(i) }.onFailure { store.say("Nothing on this phone opens that file.", true) }
}

/** The summary, and the button that asks Claude for one, with its price. */
@Composable fun Summary(r: Recording, set: (Recording) -> Unit, seek: (Double) -> Unit) {
    val n = nav; val h = hue; val scope = rememberCoroutineScope(); val path = "/recordings/${r.id}"; val status = r.summaryStatus ?: "none"; val open = status in listOf("none", "failed", "empty")
    var s by remember { mutableStateOf<ClaudeSettings?>(null) }; var e by remember { mutableStateOf<SummaryEstimate?>(null) }; var job by remember { mutableStateOf<SummaryJob?>(null) }; var model by rememberSaveable { mutableStateOf<String?>(null) }; var mode by rememberSaveable { mutableStateOf<String?>(null) }; var tag by remember { mutableStateOf(false) }; var busy by remember { mutableStateOf(false) }; var over by remember { mutableStateOf("") }; var menu by remember { mutableStateOf(false) }
    LaunchedEffect(r.id, status, r.hasLines) { runCatching { store.get<ClaudeSettings>("/claude/settings") }.onSuccess { s = it }; if (r.hasLines) { runCatching { store.get<SummaryEstimate>("$path/summary/estimate") }.onSuccess { x -> e = x; if (model == null) { model = x.model; mode = x.mode }; tag = x.topics?.auto == true }; runCatching { store.get<List<SummaryJob>>("$path/summary/jobs") }.onSuccess { job = it.firstOrNull() } } }
    LaunchedEffect(status == "queued") { while (status == "queued") { delay(30_000); runCatching { store.send<Recording>("POST", "$path/summary/check") }.onSuccess { if (it.summaryStatus != "queued") set(it) } } }
    val price = e?.let { x -> s?.price(model, mode, x.inputTokens, x.outputTokens) }.orEmpty(); val free = e?.topics?.let { it.status != "queued" } == true
    fun ask(words: String?) { if (price.isEmpty() || busy) return; busy = true; scope.launch { store.ask { send<Recording>("POST", "$path/summarize", element(mapOf("with_topics" to (tag && free), "instructions" to words, "model" to model, "mode" to mode))) }?.let(set); busy = false } }
    val md = r.summaryMd.orEmpty()
    Sheet(pad = 18.dp, gap = 14.dp) {
        Row(verticalAlignment = Alignment.CenterVertically) { T("Summary", 19, 700, title = true, modifier = Modifier.weight(1f)); if (status == "done") Box { BarIcon("more_horiz", "Summary options", h.quiet) { menu = true }; Choices(menu, { menu = false }) { Choice("Edit the Text", "edit") { menu = false; over = "text" }; if (s?.hasKey == true && price.isNotEmpty()) Choice("Re-summarize…", "refresh") { menu = false; over = "redo" } } } }
        if (status == "queued") Row(verticalAlignment = Alignment.CenterVertically) { Spin(); T(if (job?.mode == "standard") "Writing the summary, about a minute." else "Writing the summary, a few minutes.", 15, color = h.quiet) }
        else if (md.isNotBlank()) { Formatted(remember(md) { Block.seekLinks(md) }) { u -> u.removePrefix(Block.SEEK).toDoubleOrNull()?.let { seek(it); true } ?: false }; if (r.summaryEdited == true) T("Edited by you.", 13, color = h.quiet) }
        if (status == "failed") job?.error?.ifEmpty { null }?.let { Trouble(it) }; if (status == "done" && job?.status == "failed") T("The last re-summary didn't work: ${job?.error.orEmpty()}", 14, color = h.late)
        if (!r.hasLines) { if (md.isBlank()) T("Needs a transcript first.", color = h.quiet) }
        else if (open && s?.hasKey == false) { T("To summarize with Claude, add your Anthropic API key in Settings.", color = h.quiet); Push("Open Settings") { n.classic("/settings", "Settings") } }
        else if (open && s != null && price.isNotEmpty()) {
            T(price, 15, color = h.quiet, digits = true)
            if (free) Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) { val more = e?.topics?.let { s?.cost(model, mode, it.inputTokens, it.outputTokens) }?.let { " (about ${ClaudeSettings.money(it)} more)" }.orEmpty(); T("Tag topics too$more", 15, modifier = Modifier.weight(1f)); Switch(tag, "Tag topics too") { on -> tag = on; store.act { ask { ok("PUT", "/claude/settings", element(mapOf("auto_topics" to on))) } } } }
            Push(if (status == "failed") "Try again" else "Summarize with Claude", "auto_awesome", Push_.MAIN, Modifier.fillMaxWidth(), !busy) { ask(null) }
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(18.dp)) { Box { Link("Change model") { over = "model" }; Choices(over == "model", { over = "" }) { for (m in s!!.modes) { T(m.name, 13, 600, h.quiet, Modifier.padding(start = 16.dp, top = 8.dp, bottom = 4.dp)); for (x in s!!.models) Choice("${x.name}  ${e?.let { c -> s?.cost(x.id, m.id, c.inputTokens, c.outputTokens) }?.let(ClaudeSettings::money).orEmpty()}", on = model == x.id && mode == m.id) { over = ""; model = x.id; mode = m.id } } } }; Link("Change instructions") { over = "words" } }
        }
    }
    if (over == "words" || over == "redo") TextSheet(if (over == "redo") "Re-summarize" else "Summarize", e?.instructions ?: s?.defaultInstructions.orEmpty(), if (over == "redo") "Re-summarize" else "Summarize", listOfNotNull(if (r.summaryEdited == true) "This replaces your edits with Claude's new version." else null, price), { over = "" }) { ask(it); true }
    if (over == "text") TextSheet("Edit summary", md, "Save", emptyList(), { over = "" }) { t -> store.ask { send<Recording>("PATCH", path, element(mapOf("summary_md" to t))) }?.let { set(it); true } ?: false }
}
/** A lot of text to change, in a sheet of its own. */
@Composable fun TextSheet(title: String, text: String, button: String, notes: List<String>, close: () -> Unit, save: suspend (String) -> Boolean) {
    var t by remember { mutableStateOf(text) }; var busy by remember { mutableStateOf(false) }; val scope = rememberCoroutineScope()
    Up(close, tall = true) { hide -> SheetBar(title, { Link("Cancel") { hide {} } }) { if (busy) Spin() else Push(button, kind = Push_.MAIN, small = true, enabled = t.isNotBlank()) { busy = true; scope.launch { val ok = save(t); busy = false; if (ok) hide {} } } }
        Column(Modifier.fillMaxHeight().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(12.dp)) { for (x in notes) if (x.isNotEmpty()) T(x, 15, color = hue.quiet, digits = true); Entry(t, "", Modifier.fillMaxWidth(), single = false, lines = 12, size = 15, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) { t = it } } }
}

/** What the lecture was about, with the moments each topic came up. */
@Composable fun TopicsSheet(r: Recording, close: () -> Unit, seek: (Double) -> Unit) {
    val n = nav; val h = hue; val scope = rememberCoroutineScope(); val path = "/recordings/${r.id}/topics"; var t by remember { mutableStateOf<LectureTopics?>(null) }; var s by remember { mutableStateOf<ClaudeSettings?>(null) }; var busy by remember { mutableStateOf(false) }; var failed by remember { mutableStateOf(false) }
    LaunchedEffect(r.id) { t = store.recall(path); runCatching { store.fresh<LectureTopics>(path) }.onSuccess { t = it }.onFailure { failed = t == null }; runCatching { store.get<ClaudeSettings>("/claude/settings") }.onSuccess { s = it } }
    LaunchedEffect(t?.status == "queued") { while (t?.status == "queued") { delay(30_000); runCatching { store.send<LectureTopics>("POST", "$path/check") }.onSuccess { t = it } } }
    Up(close) { hide -> SheetBar("Topics", { Round("close", "Close") { hide {} } })
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp).navigationBarsPadding(), Arrangement.spacedBy(14.dp)) {
            val x = t; if (x == null) { if (failed) Empty("Can't reach your server right now.") else Box(Modifier.fillMaxWidth(), Alignment.Center) { Spin() }; return@Column }
            val price = x.estimate?.let { s?.price(s?.model, s?.mode, it.inputTokens, it.outputTokens) }.orEmpty()
            @Composable fun go(label: String, main: Boolean) { T(price, 15, color = h.quiet, digits = true, modifier = Modifier.padding(start = 4.dp)); Push(label, "sell", if (main) Push_.MAIN else Push_.PLAIN, Modifier.fillMaxWidth(), !busy) { busy = true; scope.launch { store.ask { send<LectureTopics>("POST", path, element(mapOf("model" to s?.model, "mode" to s?.mode))) }?.let { t = it }; busy = false } } }
            if (x.status == "queued") Row(verticalAlignment = Alignment.CenterVertically) { Spin(); T("Finding topics.", color = h.quiet) } else if (x.tags.isNotEmpty()) Rows(x.tags, 16.dp, id = { it.topicId }) { g -> Topic(g, { seek(it); hide {} }) { store.act { ask { send<LectureTopics>("DELETE", "$path/${g.topicId}") }?.let { t = it } } } }
            if (x.status == "failed") x.error?.ifEmpty { null }?.let { Trouble(it) }
            if (x.status != "queued") { if (s?.hasKey == false && x.tags.isEmpty()) T("Add your Anthropic API key in Settings to tag topics.", color = h.quiet) else if (s?.hasKey == true && price.isNotEmpty()) go(if (x.tags.isEmpty()) "Tag topics" else "Tag again", x.tags.isEmpty()) }
            if (x.tags.isNotEmpty() && r.classId != null) Push("All of this class's topics", modifier = Modifier.fillMaxWidth()) { hide { n.classic("/classes/${r.classId}", klassName(r) ?: "Class") } }
        } }
}
private val stress = listOf("Mentioned in passing", "Covered briefly", "Taught properly", "Stressed", "Stressed hard")
@Composable private fun Topic(g: TopicTag, play: (Double) -> Unit, remove: () -> Unit) { val h = hue; var menu by remember { mutableStateOf(false) }; val e = (g.emphasis ?: 1).coerceIn(1, 5)
    Row(Modifier.padding(start = 16.dp, end = 2.dp, top = 6.dp, bottom = 12.dp)) { Column(Modifier.weight(1f).padding(top = 8.dp), Arrangement.spacedBy(7.dp)) {
        T(g.name, 16, 600); Row(Modifier.semantics(true) {}, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Row(Modifier.semantics { contentDescription = stress[e - 1] }, Arrangement.spacedBy(3.dp)) { for (i in 1..5) Box(Modifier.size(7.dp).background(if (i <= e) h.accent else h.ink.copy(.16f), CircleShape)) }; if (g.exam == true) T("On a test", 14, 600, h.late); g.minutes?.takeIf { it > 0 }?.let { T("about ${Math.round(it).coerceAtLeast(1)} min", 14, color = h.quiet) } }
        if (g.about.isNotEmpty()) T(g.about, 14, color = h.quiet); if (g.moments.isNotEmpty()) Wrap { for (m in g.moments) Value(clock(m.t), label = "Play ${g.name} from") { play(m.t) } } }
        Box { BarIcon("more_horiz", "More for ${g.name}", h.quiet) { menu = true }; Choices(menu, { menu = false }) { Choice("Remove From This Lecture", "close", bad = true) { menu = false; remove() } } } }
}

/** Your note for that day, and its handwriting. */
@Composable fun LectureNotes(r: Recording) { val n = nav; val s by Planner.notes.now.collectAsState(); var busy by remember { mutableStateOf(false) }; val scope = rememberCoroutineScope(); val k = r.classId; LaunchedEffect(r.id) { Planner.notes.refresh(false) }
    if (k == null || r.kind == "other") return Empty("To add notes, choose a class in Edit Details."); val note = s.lecture(k, r.date); val text = note?.let { s.text(it.id) }.orEmpty(); val hand = s.hand(k, r.date)
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) { Sheet(pad = 18.dp, gap = 16.dp) { if (note != null && text.isNotBlank()) NoteView(text, limit = 700) { Planner.notes.type(note.id, NoteText.toggleTask(text, it)) }
        Push(if (text.isBlank()) "Write notes" else "Open note", "edit_note", modifier = Modifier.fillMaxWidth(), enabled = !busy) { busy = true; scope.launch { try { n.push(Page.Note(Planner.notes.openLecture(k, r.date))) } catch (e: CancellationException) { throw e } catch (e: Exception) { store.say(e.message.orEmpty(), true) } finally { busy = false } } } }
        if (hand != null) Box(Modifier.press("Open the handwriting", scale = .98f) { n.push(Page.Hand(hand.id)) }.fillMaxWidth().height(220.dp).clip(RoundedCornerShape(20.dp)).background(Color.White)) { HandPeek(hand) } } }

@Composable fun AudioRow(p: AudioPart, i: Int, count: Int, retry: () -> Unit, delete: () -> Unit) { val h = hue; var menu by remember { mutableStateOf(false) }; val again = p.audioDeletedAt == null && (p.status == "failed" || p.status == "transcribed")
    Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(start = 16.dp, top = 8.dp, bottom = 8.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(if (count > 1) "Part ${i + 1}" else "Audio", 16, 600); T(listOf(lectureLength(p.durationSec), ClassRecording.label(p.status, p.progress), if (p.audioDeletedAt != null) "audio deleted" else "").filter { it.isNotEmpty() }.joinToString(", "), 14, color = h.quiet); if (p.status == "failed" && !p.error.isNullOrEmpty()) T(p.error!!, 14, color = h.late) }
        if (again || count > 1) Box { BarIcon("more_horiz", "More for part ${i + 1}", h.quiet) { menu = true }; Choices(menu, { menu = false }) { if (again) Choice(if (p.status == "failed") "Try Again" else "Transcribe Again", "refresh") { menu = false; retry() }; if (count > 1) Choice("Delete", "delete", bad = true) { menu = false; delete() } } } } }

val Material.icon get() = when (kind) { "slides" -> "slideshow"; "reading" -> "menu_book"; "old_exam" -> "quiz"; "notes" -> "sticky_note_2"; "syllabus" -> "assignment"; else -> "description" }
/** Slides, handouts and anything else kept with one lecture. */
@Composable fun LectureFiles(r: Recording) {
    val k = r.classId ?: return; val c = LocalContext.current; val h = hue; val scope = rememberCoroutineScope(); val path = "/classes/$k/materials?lecture_date=${r.date}"; var files by remember { mutableStateOf<List<Material>?>(null) }; var busy by remember { mutableStateOf<String?>(null) }; var naming by remember { mutableStateOf<Material?>(null) }; var removing by remember { mutableStateOf<Material?>(null) }; var failed by remember { mutableStateOf(false) }
    suspend fun load() { runCatching { store.fresh<List<Material>>(path) }.onSuccess { files = it; failed = false }.onFailure { failed = files == null } }
    LaunchedEffect(path) { files = store.recall(path); load() }
    fun change(f: Material, vararg v: Pair<String, Any?>) { store.act { ask { ok("PATCH", "/materials/${f.id}", element(mapOf(*v))) }; load() } }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { l -> if (l.isNotEmpty()) { busy = "add"; scope.launch { var done = 0
        for (u in l) { val f = withContext(Dispatchers.IO) { runCatching { read(c, u) }.getOrNull() }; if (f == null) { store.say("A file couldn't be read.", true); continue }; if (f.bytes.size > Material.LIMIT) { store.say("${f.name} is larger than 50 MB.", true); continue }
            if (store.ask { sent { upload("/classes/$k/materials", listOf(f), mapOf("kind" to Material.guess(f.name), "lecture_date" to r.date)) } } == null) break; done++ }
        busy = null; load(); if (done == l.size) store.say(if (done == 1) "File added." else "$done files added.") } } }
    Part("Files", end = { if (busy == "add") Spin() else Link("Add") { pick.launch(arrayOf("*/*")) } }) { val l = files
        if (l.isNullOrEmpty()) Empty(if (failed) "Couldn't load this lecture's files." else if (l == null) "Loading…" else "No files.") else Rows(l, 62.dp, id = { it.id }) { f -> var menu by remember { mutableStateOf(0) }
            Row(verticalAlignment = Alignment.CenterVertically) { Row(Modifier.weight(1f).clickable(f.hasFile && busy == null) { busy = f.id; scope.launch { try { pass(c, "/materials/${f.id}/file", f.filename?.ifEmpty { null } ?: f.title, f.contentType.orEmpty(), false) } finally { busy = null } } }.heightIn(min = 60.dp).padding(start = 14.dp, top = 8.dp, bottom = 8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Box(Modifier.size(34.dp).background(h.accent.copy(.13f), RoundedCornerShape(9.dp)), Alignment.Center) { if (busy == f.id) Spin() else Symbol(f.icon, 20.dp, h.accent) }; Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(f.title, 16, 600, lines = 2); T(f.kindLabel, 14, color = h.quiet) } }
                Box { BarIcon("more_horiz", "Options for ${f.title}", h.quiet) { menu = 1 }; Choices(menu > 0, { menu = 0 }) { if (menu == 2) for ((id, s) in Material.kinds) Choice(s, on = f.kind == id) { menu = 0; change(f, "kind" to id) } else { Choice("Rename", "edit") { menu = 0; naming = f }; Choice("Kind", "sell", more = true) { menu = 2 }; Choice("Take Off This Lecture", "do_not_disturb_on") { menu = 0; change(f, "lecture_date" to null) }; MenuLine(); Choice("Delete", "delete", bad = true) { menu = 0; removing = f } } } } } } }
    naming?.let { f -> Naming("Rename file", f.title, "Name", { naming = null }) { change(f, "title" to it) } }
    removing?.let { f -> Ask("Delete ${f.title}?", "Study guides lose it too. This can't be undone.", { removing = null }) { Push("Delete", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { removing = null; store.act { ask { ok("DELETE", "/materials/${f.id}") }; load() } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { removing = null } } }
}

// Photos

private val shots = object : android.util.LruCache<String, ImageBitmap>(48 shl 20) { override fun sizeOf(key: String, v: ImageBitmap) = v.width * v.height * 4 }
/** A lecture photo, kept on the device once it's been seen. */
@Composable private fun Shot(id: String, modifier: Modifier, wide: Int, fit: ContentScale, label: String) { val c = LocalContext.current; val key = "$id@$wide"; var bad by remember(id) { mutableStateOf(false) }
    val b by produceState(shots[key], key) { if (value != null) return@produceState; val f = File(c.cacheDir, "photos/$id").apply { parentFile!!.mkdirs() }
        value = try { if (!f.exists()) { val t = File(f.path + ".new"); store.fetch("/photos/$id/image", t); t.renameTo(f) }; withContext(Dispatchers.IO) { android.graphics.ImageDecoder.decodeBitmap(android.graphics.ImageDecoder.createSource(f)) { d, i, _ -> val k = i.size.width.toFloat() / wide; if (k > 1) d.setTargetSize(wide, (i.size.height / k).toInt().coerceAtLeast(1)) }.asImageBitmap() }.also { shots.put(key, it) } } catch (e: CancellationException) { throw e } catch (e: Exception) { bad = true; null } }
    Box(modifier.semantics { contentDescription = label }, Alignment.Center) { val x = b; if (x != null) Image(x, null, Modifier.fillMaxSize(), contentScale = fit) else if (bad) Symbol("image", 28.dp, hue.quiet) else Spin() } }

@Composable fun Photos(r: Recording, changed: () -> Unit, open: (String) -> Unit) { val c = LocalContext.current; val scope = rememberCoroutineScope(); val h = hue; var busy by remember { mutableStateOf(false) }; val now = r.livePhotos.lastOrNull { it.atSec <= LecturePlayer.time + .5 && LecturePlayer.time > 0 }?.id
    // Put where the lecture is playing now.
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia()) { l -> if (l.isNotEmpty()) { busy = true; val t = LecturePlayer.time; scope.launch { for (u in l) { val f = withContext(Dispatchers.IO) { runCatching { read(c, u) }.getOrNull() }; if (f == null) { store.say("A photo couldn't be read.", true); continue }; if (store.ask { sent { bytes("POST", "/recordings/${r.id}/photos?at_sec=$t", f.type, f.bytes) } } == null) break }; busy = false; changed() } } }
    Part("Photos", end = { if (busy) Spin() else Link("Add") { pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) } }) { if (r.livePhotos.isEmpty()) Empty("No photos.") else Sideways(10.dp) { for (p in r.livePhotos) { val s = RoundedCornerShape(14.dp)
        Box(Modifier.press { open(p.id) }.size(150.dp, 100.dp).clip(s).background(h.row).then(if (p.id == now) Modifier.border(2.dp, h.accent, s) else Modifier)) { Shot(p.id, Modifier.fillMaxSize(), 480, ContentScale.Crop, p.caption?.ifEmpty { null } ?: "Photo at ${clock(p.atSec)}"); Box(Modifier.align(Alignment.BottomStart).padding(6.dp).background(Color.Black.copy(.65f), CircleShape).padding(horizontal = 8.dp, vertical = 2.dp)) { T(clock(p.atSec), 12, 600, Color.White, digits = true) } } } } }
}
/** One photo, big. Swipe between them. */
@Composable fun PhotoSheet(r: Recording, start: String, close: () -> Unit) { val all = r.livePhotos; val c = LocalContext.current; val scope = rememberCoroutineScope(); val pages = rememberPagerState(all.indexOfFirst { it.id == start }.coerceAtLeast(0)) { all.size }; val words = remember { mutableStateMapOf<String, String>() }; var asking by remember { mutableStateOf(false) }; val p = all.getOrNull(pages.currentPage) ?: return close()
    fun keep() { for (x in all) words[x.id]?.takeIf { it != x.caption.orEmpty() }?.let { t -> words.remove(x.id); store.act { ask { ok("PATCH", "/photos/${x.id}", element(mapOf("caption" to t))) }; close() } } }
    Up({ keep(); close() }, tall = true) { hide -> SheetBar("Photo at ${clock(p.atSec)}", { Round("close", "Close") { keep(); hide {} } }) { Bar { BarIcon("share", "Share photo") { scope.launch { pass(c, "/photos/${p.id}/image", "Lecture photo ${clock(p.atSec).replace(':', '.')}.jpg", "image/jpeg", true) } }; BarIcon("delete", "Delete photo", hue.late) { asking = true } } }
        HorizontalPager(pages, Modifier.weight(1f).fillMaxWidth()) { i -> Shot(all[i].id, Modifier.fillMaxSize().padding(horizontal = 16.dp), 1600, ContentScale.Fit, all[i].caption?.ifEmpty { null } ?: "Photo") }
        Column(Modifier.padding(16.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(12.dp)) { Entry(words[p.id] ?: p.caption.orEmpty(), "Add a caption", Modifier.fillMaxWidth(), keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done)) { words[p.id] = it }; if (r.parts.any { it.playable }) Push("Play from here", "play_arrow", Push_.MAIN, Modifier.fillMaxWidth()) { keep(); hide { LecturePlayer.seek((p.atSec - 15).coerceAtLeast(0.0)) } } } }
    if (asking) Ask("Delete this photo?", close = { asking = false }) { Push("Delete", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { asking = false; store.act { ask { ok("DELETE", "/photos/${p.id}") }; close() } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { asking = false } }
}
