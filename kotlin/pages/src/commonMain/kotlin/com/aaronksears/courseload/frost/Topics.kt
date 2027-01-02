package com.aaronksears.courseload.frost

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.ui.input.pointer.PointerType
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Fill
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
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*

// What a class has taught: its topics, how they connect, and asking Claude to find them (ios/App/Native/Topics.swift).

/** What a request to Claude costs, the button that sends it, and which model does it. Nothing can be sent before its price shows. */
@Composable fun AskClaude(s: ClaudeSettings?, tokens: Pair<Int, Int>?, label: String, icon: String = "auto_awesome", busy: Boolean = false, enabled: Boolean = true, count: Int = 1, modes: Boolean = true, main: Boolean = true, more: @Composable RowScope.() -> Unit = {}, go: (model: String, mode: String) -> Unit) {
    val n = nav; val h = hue; var model by rememberSaveable { mutableStateOf<String?>(null) }; var mode by rememberSaveable { mutableStateOf<String?>(null) }; var menu by remember { mutableStateOf(false) }
    if (s == null || tokens == null) { if (s == null) Box(Modifier.fillMaxWidth(), Alignment.Center) { Spin() }; return }
    if (!s.hasKey) { Column(verticalArrangement = Arrangement.spacedBy(10.dp)) { T("Add your Anthropic API key in Settings to use Claude.", 15, color = h.quiet); Push("Open Settings", small = true) { n.settings("claude") } }; return }
    val m = model ?: s.model; val md = if (modes) mode ?: s.mode else "standard"; val price = s.price(m, md, tokens.first, tokens.second, count)
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        T(price, 15, color = h.quiet, digits = true)
        Push(label, icon, if (main) Push_.MAIN else Push_.PLAIN, Modifier.fillMaxWidth(), enabled && !busy && price.isNotEmpty() && count > 0) { go(m, md) }
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(18.dp), Alignment.CenterVertically) { Box { Link("Change model") { menu = true }; Choices(menu, { menu = false }) {
            for (x in if (modes) s.modes else s.modes.filter { it.id == "standard" }.ifEmpty { listOf(ClaudeMode("standard", "Standard")) }) { if (modes) T(x.name, 13, 600, h.quiet, Modifier.padding(start = 16.dp, top = 8.dp, bottom = 4.dp)); for (y in s.models) Choice("${y.name}  ${s.cost(y.id, x.id, tokens.first, tokens.second, count)?.let(ClaudeSettings::money).orEmpty()}", on = y.id == m && x.id == md) { menu = false; model = y.id; mode = x.id } } } }; more() }
    }
}

private val stressed = listOf("Mentioned in passing", "Covered briefly", "Taught properly", "Stressed", "Stressed hard")
/** Five dots for how much the professor stressed something. */
@Composable fun Stress(level: Int?) { val e = (level ?: 1).coerceIn(1, 5); val h = hue; Row(Modifier.semantics { contentDescription = stressed[e - 1] }, Arrangement.spacedBy(3.dp)) { for (i in 1..5) Box(Modifier.size(7.dp).background(if (i <= e) h.accent else h.ink.copy(.16f), CircleShape)) } }
/** A moment in a lecture. It opens the lecture there. */
@Composable fun MomentChip(recording: String, m: Moment) { val n = nav; Value(clock(m.t) + (m.note?.trim()?.ifEmpty { null }?.let { "  $it" } ?: ""), label = "Play from") { n.push(Page.Lecture(recording, m.t)) } }
/** A lecture that covers something, and the moments it does. */
@Composable fun TaughtIn(l: ClassTopics.Lecture) { val n = nav; val h = hue
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(3.dp)) {
        Row(Modifier.fillMaxWidth().clickable { n.push(Page.Lecture(l.recordingId)) }.heightIn(min = 44.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { T(listOf(Day.format(l.date, Day.SHORT), l.title?.ifEmpty { null } ?: "Lecture").joinToString(", "), 15, 600, lines = 2, modifier = Modifier.weight(1f)); Stress(l.emphasis); Symbol("chevron_right", 20.dp, h.quiet) }
        if (l.exam == true) T("On a test", 14, 600, h.late); l.why?.trim()?.ifEmpty { null }?.let { T(it.replaceFirstChar(Char::uppercase), 14, color = h.quiet) }
        if (l.moments.isNotEmpty()) Wrap { for (m in l.moments) MomentChip(l.recordingId, m) }
    } }

/** What a topic is, what it connects to, and every moment that covers it. */
@Composable fun TopicAbout(t: ClassTopics.Topic, all: ClassTopics, modifier: Modifier = Modifier, close: (() -> Unit)? = null, pick: (String) -> Unit, renamed: (String) -> Unit) {
    val h = hue; var naming by remember(t.id) { mutableStateOf(false) }; var merge by remember(t.id) { mutableStateOf<String?>(null) }; val joined = remember(t.id, all) { all.related(t.id) }
    fun rename(to: String) { store.act { ask { send<JsonObject>("PATCH", "/topics/${t.id}", element(mapOf("name" to to))) }?.let { renamed((it["id"] as? JsonPrimitive)?.contentOrNull ?: t.id) } } }
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) { if (close != null) T(t.name, 20, 700, title = true, modifier = Modifier.weight(1f)) else T(listOf(t.label, t.length).joinToString(", "), 14, color = h.quiet, modifier = Modifier.weight(1f)); BarIcon("edit", "Rename ${t.name}", h.quiet) { naming = true }; if (close != null) BarIcon("close", "Close", h.quiet, onClick = close) }
            t.description?.ifEmpty { null }?.let { T(it, 15, color = h.quiet) }
            if (close != null) T(listOfNotNull(t.label, "${t.length} over ${plural(t.lectures.size, "lecture")}", if (t.exam) "came up for a test" else null).joinToString(", "), 14, color = h.quiet)
        }
        if (joined.isNotEmpty()) Labeled("Connected to") { Wrap { for ((o, how) in joined) Column(Modifier.press(scale = .98f) { pick(o.id) }.background(h.ink.copy(.05f), RoundedCornerShape(16.dp)).padding(horizontal = 14.dp, vertical = 10.dp), Arrangement.spacedBy(2.dp)) { T(o.name, 15, 600); if (how.isNotEmpty()) T(how, 14, color = h.quiet) } } }
        Labeled("In lectures") { Column(Modifier.padding(start = 4.dp), Arrangement.spacedBy(10.dp)) { for (l in t.lectures) TaughtIn(l) } }
    }
    if (naming) Naming("Rename topic", t.name, "Name", { naming = false }) { x -> if (all.topics.any { it.id != t.id && it.name.equals(x, true) }) merge = x else rename(x) }
    merge?.let { x -> Ask("Merge these two topics?", "There's already one named $x. This can't be undone.", { merge = null }) { Push("Merge", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { merge = null; rename(x) }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { merge = null } } }
}

/** A class's topics: a list by how much each was stressed, or a map of how they connect. */
@Composable fun TopicsPart(k: Klass, t: ClassTopics?, set: (ClassTopics) -> Unit, failed: Boolean = false, wanted: String = "") {
    val h = hue; val path = "/classes/${k.id}/topics"; val scope = rememberCoroutineScope(); var s by remember { mutableStateOf<ClaudeSettings?>(null) }; var view by rememberSaveable { mutableStateOf("list") }; var sort by rememberSaveable { mutableStateOf(ClassTopics.Sort.STRESS) }; var find by rememberSaveable { mutableStateOf("") }; var open by rememberSaveable { mutableStateOf<String?>(null) }; var on by rememberSaveable { mutableStateOf<String?>(null) }; var withLectures by rememberSaveable { mutableStateOf(false) }; var tagging by rememberSaveable { mutableStateOf(false) }; var busy by remember { mutableStateOf("") }; var menu by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { runCatching { store.get<ClaudeSettings>("/claude/settings") }.onSuccess { s = it } }
    LaunchedEffect((t?.queued ?: 0) > 0) { while ((t?.queued ?: 0) > 0) { delay(30_000); runCatching { store.send<ClassTopics>("POST", "$path/check") }.onSuccess { set(it); if (it.queued == 0) return@LaunchedEffect } } }
    LaunchedEffect(wanted, t != null) { if (wanted.isNotEmpty()) t?.topics?.firstOrNull { it.name.equals(wanted, true) }?.let { open = it.id; on = it.id } }
    if (t == null) return Empty(if (failed) "Couldn't load this class's topics." else "Loading…")
    fun reload(to: String) { scope.launch { runCatching { store.fresh<ClassTopics>(path) }.onSuccess { set(it); open = to; on = to } } }
    Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
        Sheet(pad = 16.dp, gap = 14.dp) {
            T(if (t.topics.isNotEmpty()) "${plural(t.topics.size, "topic")} from ${plural(t.transcribed - t.untagged - t.queued, "lecture")}" else if (t.transcribed > 0) "No topics yet." else "Needs a transcript first.", color = h.quiet)
            if (t.queued > 0) Row(verticalAlignment = Alignment.CenterVertically) { Spin(); T("Tagging ${plural(t.queued, "lecture")}.", color = h.quiet) }
            if (t.transcribed > 0 && t.queued == 0 || t.topics.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                if (t.transcribed > 0 && t.queued == 0) Push(if (t.untagged > 0) "Tag ${plural(t.untagged, "lecture")}" else "Tag again", "sell", modifier = Modifier.weight(1f)) { tagging = !tagging }
                if (t.topics.isNotEmpty()) Push(if (busy == "notes") "Getting…" else "Obsidian", "download", modifier = Modifier.weight(1f), enabled = busy.isEmpty()) { busy = "notes"; scope.launch { try { pass("/classes/${k.id}/obsidian.zip", "${k.name} notes.zip", "application/zip", true) } finally { busy = "" } } } }
            if (tagging && t.queued == 0) { val again = t.untagged == 0; val e = if (again) t.estimateAll else t.estimateNew; val n = e?.count ?: 1; Hairline(0.dp)
                AskClaude(s, e?.let { it.inputTokens to it.outputTokens }, if (again) "Tag all $n again" else "Tag ${plural(n, "new lecture")}", "sell", busy == "tag", count = n) { model, mode -> busy = "tag"; scope.launch { store.ask { send<ClassTopics>("POST", path, element(mapOf("model" to model, "mode" to mode, "retag" to again))) }?.let { set(it); tagging = false }; busy = "" } } }
            if (t.queued == 0) t.error?.ifEmpty { null }?.let { Trouble(it) }
        }
        if (t.topics.isEmpty()) return@Column
        Segmented(listOf("list" to "By topic", "map" to "Concept map"), view, Modifier.fillMaxWidth()) { view = it }
        if (view == "list") {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) { Row(Modifier.weight(1f).heightIn(min = 46.dp).background(h.row, CircleShape).padding(horizontal = 15.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Symbol("search", 21.dp, h.quiet); Entry(find, "Find a topic", Modifier.weight(1f), bare = true, keyboard = KeyboardOptions(imeAction = ImeAction.Search, autoCorrectEnabled = false)) { find = it }; if (find.isNotEmpty()) X("Clear", 30.dp) { find = "" } }
                Box { Round("swap_vert", "Sort, ${sort.label}") { menu = true }; Choices(menu, { menu = false }) { for (x in ClassTopics.Sort.entries) Choice(x.label, on = x == sort) { menu = false; sort = x } } } }
            val rows = remember(t, sort, find) { t.sorted(sort, find) }
            if (rows.isEmpty()) Empty("Nothing matches “${find.trim()}”.") else Rows(rows, 16.dp, id = { it.id }) { x -> val isOpen = open == x.id; val turn by androidx.compose.animation.core.animateFloatAsState(if (isOpen) 180f else 0f)
                Column(Modifier.animateContentSize()) { Row(Modifier.fillMaxWidth().clickable { open = if (isOpen) null else x.id }.heightIn(min = 62.dp).padding(start = 16.dp, end = 12.dp, top = 10.dp, bottom = 10.dp).semantics(true) { stateDescription = "${x.label}, ${if (isOpen) "open" else "closed"}" }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(x.name, 16, 600, lines = 2); if (x.exam) T("On a test", 14, 600, h.late); T("${plural(x.lectures.size, "lecture")}, ${x.length}", 14, color = h.quiet, lines = 1) }
                    Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(6.dp)) { T(x.label, 13, 500, h.quiet, lines = 1); Meter(x.level, h.tint(k.color)) }; Symbol("keyboard_arrow_down", 22.dp, h.quiet, modifier = Modifier.rotate(turn)) }
                    if (isOpen) TopicAbout(x, t, Modifier.padding(start = 16.dp, end = 12.dp, bottom = 16.dp), pick = { open = it; find = "" }, renamed = ::reload) } }
        } else {
            Sheet { Line("Show lectures") { Switch(withLectures, "Show lectures") { withLectures = it } } }
            ConceptMap(t, h.tint(k.color), on, withLectures, k.id, Modifier.fillMaxWidth().height(380.dp)) { on = it }
            if (t.topics.any { it.exam }) T("Red rings came up for a test.", 14, color = h.aside, modifier = Modifier.padding(horizontal = 4.dp))
            val x = t.topics.firstOrNull { it.id == on }; if (x == null) Empty("Choose a topic") else Sheet(pad = 16.dp) { TopicAbout(x, t, close = { on = null }, pick = { on = it }, renamed = ::reload) }
        }
    }
}
@Composable fun Meter(level: Int, color: Color, wide: Dp = 70.dp) = Box(Modifier.size(wide, 6.dp).background(hue.ink.copy(.1f), CircleShape)) { Box(Modifier.width(maxOf(6f, wide.value * level.coerceIn(0, 100) / 100).dp).fillMaxHeight().background(color, CircleShape)) }

/** The map. Drag to move it, pinch or scroll to zoom, tap a topic to read about it, or a lecture's small dot to open it. */
@Composable fun ConceptMap(all: ClassTopics, color: Color, on: String?, withLectures: Boolean, seed: String, modifier: Modifier, pick: (String?) -> Unit) {
    val n = nav; val h = hue; val one = LocalDensity.current.density; val ruler = rememberTextMeasurer(200); val face = LocalFaces.current.text; val choose by rememberUpdatedState(pick)
    val g by produceState(TopicGraph(emptyList(), emptyList()), all.topics.map { it.id }, all.links, withLectures) { value = withContext(Dispatchers.Default) { TopicGraph.laid(TopicGraph.of(all, withLectures), seed) } }
    var size by remember { mutableStateOf(IntSize.Zero) }; var scale by remember { mutableFloatStateOf(1f) }; var at by remember { mutableStateOf(Offset.Zero) }; var whole by remember { mutableFloatStateOf(1f) }
    fun fit() { val (s, x, y) = g.fit(size.width / one - 44, size.height / one - 50); scale = s; whole = s; at = Offset(x - 6, y - 5) }
    LaunchedEffect(g, size) { fit() }
    fun spot(v: TopicGraph.Node) = Offset(size.width / 2f + (at.x + v.x * scale) * one, size.height / 2f + (at.y + v.y * scale) * one)
    fun round(v: TopicGraph.Node) = v.r * sqrt(scale).coerceIn(.8f, 1.6f) * one
    fun zoom(by: Float, near: Offset = Offset(size.width / 2f, size.height / 2f)) { val old = scale; scale = (scale * by).coerceIn(.25f, 6f); val k = scale / old; val p = Offset((near.x - size.width / 2f) / one, (near.y - size.height / 2f) / one); at = p + (at - p) * k }
    val lit = remember(g, on) { on?.takeIf { id -> g.nodes.any { it.id == id } }?.let(g::near) }; val by = remember(g) { g.nodes.associateBy { it.id } }; val s = RoundedCornerShape(20.dp)
    Box(modifier.clip(s).background(h.solid).border(1.dp, h.line, s)) {
        Canvas(Modifier.fillMaxSize().onSizeChanged { size = it }.semantics { contentDescription = "Concept map. " + all.topics.take(5).joinToString(", ") { it.name } + ". By topic has the full list." }
            .pointerInput(g) { detectTapGestures { p -> val v = g.nodes.minByOrNull { (spot(it) - p).getDistance() }; if (v == null || (spot(v) - p).getDistance() > maxOf(22 * one, round(v) + 8 * one)) choose(null) else if (v.recording != null) n.push(Page.Lecture(v.recording!!)) else choose(v.id) } }
            // One finger scrolls the page until you've zoomed in. The map can't be dragged out of sight.
            .pointerInput(g) { awaitEachGesture { awaitFirstDown(false); do { val e = awaitPointerEvent(); val two = e.changes.count { it.pressed } > 1; if (two || scale > whole * 1.05f || e.changes.any { it.type == PointerType.Mouse }) { val by = e.calculateZoom(); val pan = e.calculatePan(); if (by != 1f) zoom(by, e.calculateCentroid()); if (pan != Offset.Zero) { val x = size.width / one * .6f * maxOf(1f, scale / whole); val y = size.height / one * .6f * maxOf(1f, scale / whole); at = (at + pan / one).let { Offset(it.x.coerceIn(-x, x), it.y.coerceIn(-y, y)) }; e.changes.forEach { it.consume() } } } } while (e.changes.any { it.pressed }) } }
            .pointerInput(g) { awaitPointerEventScope { while (true) { val e = awaitPointerEvent(); if (e.type == PointerEventType.Scroll) e.changes.firstOrNull()?.let { c -> zoom(exp(-c.scrollDelta.y * .12f), c.position); c.consume() } } } }) {
            for (e in g.edges) { val a = by[e.from] ?: continue; val b = by[e.to] ?: continue; val mine = lit != null && (e.from == on || e.to == on)
                drawLine(if (mine) color else h.ink.copy(if (lit != null) .05f else if (e.lecture) .12f else .25f), spot(a), spot(b), (if (mine) 1.6f else 1f) * (if (e.lecture) .8f else minOf(2.4f, .9f + (e.weight - 1) * .5f)) * one, pathEffect = if (e.lecture) PathEffect.dashPathEffect(floatArrayOf(3 * one, 3 * one)) else null) }
            for (v in g.nodes) { val p = spot(v); val r = round(v); val dim = lit != null && v.id !in lit; val a = if (dim) .18f else 1f
                if (v.isTopic) { if (v.exam) drawCircle(h.late.copy(.7f * a), r + 3.5f * one, p, style = Stroke(1.5f * one)); drawCircle(h.solid, r, p); drawCircle(color.copy((.35f + v.level / 100f * .65f) * a), r, p); if (v.id == on) drawCircle(h.ink, r, p, style = Stroke(2 * one)) } else drawCircle(h.ink.copy(.35f * a), r, p) }
            // Names go over the dots, the most stressed first. One that would cover another waits until you zoom in.
            val names = mutableListOf<Rect>(); for (v in g.nodes.sortedByDescending { (if (it.id == on) 1000 else 0) + it.level }) if (if (lit != null) v.id in lit else v.isTopic && (v.level >= 30 || scale > 1.25f || g.nodes.size < 14)) { val p = spot(v); val t = ruler.measure(if (v.label.length > 34) v.label.take(32) + "…" else v.label, words(face, if (v.isTopic) 12.0 else 10.5, if (v.isTopic && (v.level >= 60 || v.id == on)) 600 else 450, if (v.isTopic) h.ink else h.quiet), maxLines = 1)
                val w = t.size.width.toFloat(); val high = t.size.height.toFloat(); val gap = round(v) + 3 * one + if (v.exam) 3 * one else 0f; val spots = listOf(Offset(p.x - w / 2, p.y + gap), Offset(p.x - w / 2, p.y - gap - high), Offset(p.x + gap, p.y - high / 2), Offset(p.x - gap - w, p.y - high / 2)).map { Rect(it, Size(w, high)) }.filter { b -> b.left >= 0 && b.right <= this.size.width }
                fun hits(b: Rect) = g.nodes.count { o -> val q = spot(o); val d = round(o); b.overlaps(Rect(q.x - d, q.y - d, q.x + d, q.y + d)) }
                val b = spots.filter { b -> names.none { it.overlaps(b) } }.minByOrNull(::hits) ?: continue; names += b
                drawText(t, h.solid, b.topLeft, drawStyle = Stroke(4 * one, join = StrokeJoin.Round)); drawText(t, topLeft = b.topLeft, drawStyle = Fill) }
        }
        Column(Modifier.align(Alignment.BottomEnd).padding(10.dp).raised(RoundedCornerShape(23.dp))) { BarIcon("add", "Zoom in") { zoom(1.33f) }; BarIcon("remove", "Zoom out") { zoom(1 / 1.33f) }; BarIcon("fit_screen", "Fit everything") { fit() } }
    }
}

/** The moments in lectures that cover what an assignment is about. Hidden when its class has no topics or lectures. */
@Composable fun FromLectures(a: Assignment) {
    val n = nav; val h = hue; val path = "/assignments/${a.id}"; val scope = rememberCoroutineScope(); var x by remember(a.id) { mutableStateOf<LectureLinks?>(null) }; var s by remember { mutableStateOf<ClaudeSettings?>(null) }; var busy by remember { mutableStateOf(false) }; var menu by remember { mutableStateOf(false) }
    LaunchedEffect(a.id, a.title, a.description) { x = x ?: store.recall("$path/lectures"); runCatching { store.fresh<LectureLinks>("$path/lectures") }.onSuccess { x = it }; if (s == null) runCatching { store.get<ClaudeSettings>("/claude/settings") }.onSuccess { s = it } }
    val l = x ?: return; if (l.allTopics.isEmpty() && l.recent.isEmpty()) return; val left = l.allTopics.filter { t -> l.topics.none { it.id == t.id } }; val model = s?.models?.firstOrNull { it.id == MATCHER }
    Part("From your lectures") { Sheet(pad = 16.dp, gap = 14.dp) {
        if (l.topics.isEmpty()) T(if (l.allTopics.isNotEmpty()) "No matching topics yet." else "This class's lectures aren't tagged yet.", color = h.quiet)
        if (l.allTopics.isEmpty()) Push("Tag them", "sell", small = true) { n.push(Page.Class(a.classId, "Topics")) }
        for (t in l.topics) key(t.id) { Column(verticalArrangement = Arrangement.spacedBy(3.dp)) { Row(verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f)) { T(t.name, 16, 600); T(t.from, 14, color = h.quiet) }; X("Remove ${t.name}") { store.act { ask { send<LectureLinks>("DELETE", "$path/topics/${t.id}") }?.let { x = it } } } }; t.description?.ifEmpty { null }?.let { T(it, 14, color = h.quiet) }; for (y in t.lectures) TaughtIn(y) } }
        if (l.allTopics.isNotEmpty()) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) {
            if (s?.hasKey == true && model != null && l.estimate != null) { val c = s?.cost(MATCHER, "standard", l.estimate!!.inputTokens, l.estimate!!.outputTokens)
                Push("Match with ${model.name}" + (c?.let { ", ${ClaudeSettings.money(it)}" } ?: ""), "auto_awesome", small = true, enabled = !busy && c != null) { busy = true; scope.launch { store.ask { send<LectureLinks>("POST", "$path/lectures/match", element(mapOf("model" to MATCHER))) }?.let { x = it; store.say(if ((it.matched ?: 0) > 0) "Claude added ${plural(it.matched!!, "topic")}." else "Claude didn't find any more topics that fit.") }; busy = false } } }
            if (left.isNotEmpty()) Box { Push("Add", "add", small = true) { menu = true }; Choices(menu, { menu = false }) { for (t in left) Choice(t.name) { menu = false; store.act { ask { send<LectureLinks>("POST", "$path/topics", element(mapOf("topic_id" to t.id))) }?.let { x = it } } } } } }
        if (l.recent.isNotEmpty()) Labeled("In the two weeks before it's due") { Column { for (r in l.recent) Row(Modifier.fillMaxWidth().clickable { n.push(Page.Lecture(r.recordingId)) }.heightIn(min = 46.dp).padding(horizontal = 4.dp, vertical = 6.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Column(Modifier.weight(1f)) { T("${Day.format(r.date, Day.SHORT)}, ${r.title?.ifEmpty { null } ?: "Lecture"}", 15, 600, lines = 1); if (r.topics.isNotEmpty()) T(r.topics.joinToString(", "), 14, color = h.quiet, lines = 1) }; Symbol("chevron_right", 20.dp, h.quiet) } } }
    } }
}
private const val MATCHER = "claude-haiku-5-5"
