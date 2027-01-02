@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)

package com.aaronksears.courseload.frost

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay

/** Every recording, newest first, a week at a time. */
@Composable fun Lectures() {
    val n = nav; val d = data; val h = hue; val up by Uploader.state.collectAsState(); val awake = resumed()
    var rows by remember { mutableStateOf<List<ClassRecording>?>(null) }; var failed by remember { mutableStateOf(false) }; var only by rememberSaveable { mutableStateOf("") }; var q by rememberSaveable { mutableStateOf("") }; var menu by remember { mutableStateOf(false) }; var adding by remember { mutableStateOf(false) }
    suspend fun load() { try { rows = store.fresh("/recordings"); failed = false } catch (e: CancellationException) { throw e } catch (e: Exception) { failed = true; if (rows == null) rows = emptyList() } }
    LaunchedEffect(only) { n.tone = only.ifEmpty { null } }
    LaunchedEffect(awake, up.waiting) { if (!awake) return@LaunchedEffect; if (rows == null) rows = store.recall("/recordings"); load(); while (rows.orEmpty().any { it.status in ClassRecording.busy }) { delay(15_000); load() } }
    val seen = remember(d.visibleClasses) { d.visibleClasses.map { it.id }.toSet() }; val find = q.trim()
    val list = rows.orEmpty().filter { r -> (if (only.isEmpty()) r.classId == null || r.classId in seen else r.classId == only) && (find.isEmpty() || r.title.contains(find, true)) }.sortedByDescending { it.date }
    val weeks = list.groupBy { Day.weekStart(it.date) }.toSortedMap(compareByDescending { it })
    LongScroller({ TopBar() }, { load() }) {
        item("head") { Head("Lectures", if (rows == null) "Loading…" else "${list.size} ${if (list.size == 1) "recording" else "recordings"}" + (d.klass(only)?.let { " in ${it.name}" } ?: ""), Modifier.padding(bottom = 18.dp)) }
        item("find") { Row(Modifier.padding(bottom = 20.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Row(Modifier.weight(1f).heightIn(min = 46.dp).background(h.row, CircleShape).padding(horizontal = 15.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Symbol("search", 21.dp, h.quiet); Entry(q, "Find by title", Modifier.weight(1f), bare = true, keyboard = KeyboardOptions(imeAction = ImeAction.Search, autoCorrectEnabled = false)) { q = it }; if (q.isNotEmpty()) X("Clear", 30.dp) { q = "" } }
            Box { Round("filter_list", "Show one class", fill = only.isNotEmpty(), color = if (only.isEmpty()) h.accent else h.onChosen) { menu = true }; Choices(menu, { menu = false }) { Choice("All Classes", on = only.isEmpty()) { menu = false; only = "" }; for (k in d.visibleClasses) Choice(k.name, on = only == k.id, dot = h.tint(k.color)) { menu = false; only = k.id } } }
            Round("upload_file", "Add an audio file") { adding = true } } }
        if (up.waiting > 0) item("up") { Sheet(Modifier.padding(bottom = 20.dp), pad = 14.dp) { Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Symbol("cloud_upload", 24.dp, h.accent); Column(Modifier.weight(1f)) { T("${up.waiting} to upload", 16, 600); T(up.text.ifEmpty { "Waiting for your server" }, 14, color = h.quiet, lines = 2) }; Push("Try Again", small = true) { Uploader.kick() } } } }
        if (rows == null) item("wait") { Box(Modifier.fillMaxWidth().padding(top = 30.dp), Alignment.Center) { Spin() } }
        else if (list.isEmpty()) item("none") { Empty(if (find.isNotEmpty() || only.isNotEmpty()) "Nothing matches." else if (failed) "Couldn't load your lectures. Pull down to try again." else "No lectures yet.") }
        for ((w, l) in weeks) item(w) { Part(Day.weekName(w), Modifier.padding(bottom = 22.dp)) { Rows(l, 70.dp, id = { it.id }) { LectureRow(it) } } }
    }
    if (adding) AudioSheet(null, only.ifEmpty { null }, { adding = false }) { id -> n.push(Page.Lecture(id)) }
}

@Composable fun LectureRow(r: ClassRecording) {
    val n = nav; val k = data.klass(r.classId); val h = hue; val more = listOf(Day.pretty(r.date), lectureLength(r.durationSec), if (r.partsCount > 1) "${r.partsCount} parts" else "", when (r.kind) { "review" -> "Review"; "other" -> "Other"; else -> "" }).filter { it.isNotEmpty() }.joinToString(", ")
    Row(Modifier.fillMaxWidth().clickable { n.push(Page.Lecture(r.id)) }.heightIn(min = 66.dp).padding(horizontal = 14.dp, vertical = 10.dp).semantics(true) {}, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        if (k != null) Tile(k, 42.dp) else Box(Modifier.size(42.dp).background(h.ink.copy(.07f), RoundedCornerShape(12.dp)), Alignment.Center) { Symbol("graphic_eq", 23.dp, h.quiet) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(r.name, 16, 600, lines = 2); T(more, 14, color = h.quiet, lines = if (large) 2 else 1); r.news?.let { T(it, 14, 500, if (r.status == "failed") h.late else h.onChosen) } }
        if (r.summaryStatus == "done") Symbol("notes", 20.dp, h.quiet, label = "Has a summary"); Symbol("chevron_right", 20.dp, h.quiet)
    }
}

/** The lecture's player, where the record strip sits. */
@Composable fun PlayerStrip(r: Recording) = Capped(1.1f) {
    val p = LecturePlayer; val h = hue; var menu by remember { mutableStateOf(false) }; fun speed(x: Float) = (if (x % 1 == 0f) "${x.toInt()}" else "$x") + "x"
    @Composable fun jump(by: Double, name: String) = Box(Modifier.press { p.skip(by) }.size(38.dp, 46.dp).semantics { contentDescription = name }, Alignment.Center) { Symbol("replay", 27.dp, h.ink, modifier = if (by > 0) Modifier.graphicsLayer { scaleX = -1f } else Modifier); T("15", 8, 700, modifier = Modifier.padding(top = 3.dp), tall = 1.0) }
    Row(Modifier.fillMaxWidth().height(54.dp).raised(CircleShape, 9.dp).clickable(remember { MutableInteractionSource() }, null) {}.padding(horizontal = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.press { p.toggle() }.size(44.dp, 50.dp).semantics { contentDescription = if (p.playing) "Pause" else "Play" }, Alignment.Center) { Symbol(if (p.playing) "pause" else "play_arrow", 30.dp, h.accent, true) }
        jump(-15.0, "Back 15 seconds"); T(clock(p.time), 13, 600, digits = true, lines = 1, align = TextAlign.Center, modifier = Modifier.widthIn(min = 42.dp))
        Scrubber(r, Modifier.weight(1f).padding(horizontal = 4.dp)); jump(15.0, "Forward 15 seconds")
        Box { Box(Modifier.press { menu = true }.size(44.dp, 46.dp).semantics { contentDescription = "Speed ${speed(p.rate)}, and marking" }, Alignment.Center) { T(speed(p.rate), 13, 700, h.accent, digits = true, lines = 1) }
            Choices(menu, { menu = false }) { Choice("Mark This Moment", "star") { menu = false; val t = Math.round(p.time).toDouble(); store.act { ask { send<Recording>("PATCH", "/recordings/${r.id}", element(mapOf("marks" to (p.rec?.marks ?: r.marks) + t))) }?.let { new -> if (p.rec?.id == new.id) p.show(new, klassName(new)) } } }; MenuLine(); for (x in p.rates) Choice(speed(x), on = p.rate == x) { menu = false; p.speed(x) } } }
    }
}
fun klassName(r: Recording) = store.data.value.klass(r.classId)?.name

/** Where you are in the lecture, with its marks, photos and part breaks above the line. */
@Composable private fun Scrubber(r: Recording, modifier: Modifier) {
    val p = LecturePlayer; val h = hue; var held by remember { mutableStateOf<Float?>(null) }; val total = r.total.coerceAtLeast(.1); val at = held ?: (p.time / total).toFloat().coerceIn(0f, 1f); val now by rememberUpdatedState(total)
    Canvas(modifier.height(46.dp).semantics { contentDescription = "Position"; stateDescription = "${clock(p.time)} of ${clock(total)}"; progressBarRangeInfo = ProgressBarRangeInfo(at, 0f..1f); setProgress { p.seek(it * total, p.playing); true } }.pointerInput(Unit) {
        val e = 7.dp.toPx(); fun to(x: Float) = ((x - e) / (size.width - 2 * e)).coerceIn(0f, 1f)
        awaitEachGesture { val d = awaitFirstDown(); d.consume(); held = to(d.position.x); var ok = false; try { ok = horizontalDrag(d.id) { held = to(it.position.x); it.consume() } } finally { if (ok) held?.let { p.seek(it * now, p.playing) }; held = null } }
    }) {
        val e = 7.dp.toPx(); val w = size.width - 2 * e; val y = center.y; fun x(t: Double) = e + w * (t / total).toFloat().coerceIn(0f, 1f)
        val t = 5.dp.toPx()
        drawLine(h.ink.copy(.16f), Offset(e, y), Offset(size.width - e, y), t, StrokeCap.Round); if (at > 0) drawLine(h.accent, Offset(e, y), Offset(e + w * at, y), t, StrokeCap.Round)
        for (b in r.offsets.drop(1)) drawLine(h.ink.copy(.45f), Offset(x(b), y - 12.dp.toPx()), Offset(x(b), y - 5.dp.toPx()), 2.dp.toPx())
        for (f in r.livePhotos) drawRect(h.ink.copy(.5f), Offset(x(f.atSec) - 2.dp.toPx(), y - 12.dp.toPx()), Size(4.dp.toPx(), 4.dp.toPx()))
        for (m in r.marks) drawCircle(h.accent, 2.6.dp.toPx(), Offset(x(m), y - 10.dp.toPx()))
        drawCircle(h.accent, e, Offset(e + w * at, y))
    }
}
