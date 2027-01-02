package com.aaronksears.courseload

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.input.key.*
import androidx.compose.ui.input.pointer.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.frost.*
import com.aaronksears.courseload.look.*
import java.time.LocalTime
import kotlinx.coroutines.*

private class Place_(val page: Page, val name: String, val icon: String)
private val places = listOf(Place_(Page.Home, "Today", "sunny"), Place_(Page.Week, "Week", "calendar_month"), Place_(Page.Day, "Day", "calendar_view_day"), Place_(Page.All, "Assignments", "checklist"), Place_(Page.Lectures, "Recordings", "graphic_eq"), Place_(Page.Notes, "Notes", "sticky_note_2"))
private val parts = listOf("Overview" to "description", "Work" to "checklist", "Lectures" to "graphic_eq", "Topics" to "sell", "Study" to "school")
/** The search panel is open. */
var jumping by mutableStateOf(false)

/** Keys that work anywhere. */
fun anywhere(e: KeyEvent, n: Nav): Boolean { if (e.type != KeyEventType.KeyDown || Session.state.value == null) return false; val ctrl = e.isCtrlPressed || !Pc.windows && e.isMetaPressed
    if (e.isAltPressed && !ctrl && !Typing.now) when (e.key) { Key.DirectionLeft -> { n.pop(); return true }; Key.DirectionRight -> { n.forward(); return true }; else -> {} }
    if (ctrl && !e.isAltPressed) when (e.key) { Key.K -> { jumping = !jumping; return true }; Key.One, Key.Two, Key.Three, Key.Four, Key.Five, Key.Six -> { n.push(places[listOf(Key.One, Key.Two, Key.Three, Key.Four, Key.Five, Key.Six).indexOf(e.key)].page); return true }
        Key.LeftBracket -> { n.pop(); return true }; Key.RightBracket -> { n.forward(); return true }; Key.Comma -> { n.settings(); return true }; Key.A -> if (e.isShiftPressed) { n.over = Over.Add; return true }; Key.N -> if (e.isShiftPressed) { n.record(); return true }; Key.R -> { store.act { load() }; return true }; else -> {} }
    if (e.key == Key.Escape) { if (Escape.go()) return true; if (jumping) { jumping = false; return true }; if (n.side != null && !Typing.now) { n.side = null; return true } }
    return false }
fun here(e: KeyEvent, n: Nav) = !Typing.now && n.over == null && !n.recording && !jumping && Keys.page?.invoke(e) == true

/** Everything in the window. `moving` is off while nothing should animate. */
@Composable fun Root(n: Nav, systemDark: Boolean, front: Boolean, resting: Boolean, still: Boolean, bar: (Color, Boolean) -> Unit = { _, _ -> }) { val looks = Planner.looks; val session by Session.state.collectAsState(); val d by Planner.store.data.collectAsState(); val one = LocalDensity.current
    val dark = when (looks.mode) { Mode.AUTO -> systemDark; Mode.LIGHT -> false; Mode.DARK -> true }; val hues = remember(dark, looks.palette, looks.backdrop) { Hues(dark, looks.palette, looks.backdrop) }; val faces = remember { faces(Pc.fonts) }; val touched = remember { Touched() }
    SideEffect { bar(hues.page, dark) }
    LaunchedEffect(session?.token, front) { if (session != null && front) { store.load(); runCatching { store.get<Made>("/preferences/glass-palettes") }.onSuccess { looks.made(it.palettes) }; runCatching { Session.remember(store.fresh<List<ClassRecording>>("/recordings")) }; withContext(Dispatchers.IO) { runCatching { Updates.check() } } } }
    CompositionLocalProvider(LocalHues provides hues, LocalFaces provides faces, LocalStill provides still, LocalData provides d, LocalNav provides n, LocalParty provides touched, LocalDesk provides one.density * .88f, LocalOwn provides { m, on -> Desk.Own(m, on) }) { Dress { Box(Modifier.fillMaxSize().pointerInput(Unit) { awaitPointerEventScope { while (true) { val e = awaitPointerEvent(PointerEventPass.Initial); if (e.type == PointerEventType.Press) Mouse.at = e.changes[0].position } } }) { if (session == null) SignIn(front && !resting) else Frame(n, front && !resting) } } } }

/** What the recorder is doing. Minimized, only what matters changes: the clock and the sound meter would redraw the whole window for nobody, all lecture long. */
@Composable private fun recorder(): RecorderState { val hidden by Desk.hidden; return produceState(Recorder.state.value, hidden) { Recorder.state.collect { if (!hidden || it.copy(elapsed = value.elapsed, level = value.level) != value) value = it } }.value }
@Composable private fun Frame(n: Nav, moving: Boolean) { val looks = Planner.looks; val h = hue; val d = data; val page = n.page; val now = minute(); val rec = recorder(); val one = LocalDensity.current; val tall = LocalWindowInfo.current.containerSize
    val inks = remember(h, now.hour, page, n.tone, d.classes) { Inks.make(h.dark, TimeOfDay.at(now.hour), h.palette, d.klass(when (page) { is Page.Class -> page.id; is Page.Missed -> page.klass; is Page.Work -> d.assignment(page.id)?.classId; is Page.Guide -> d.assignment(page.exam)?.classId; else -> null })?.color) }
    var party by remember { mutableStateOf<Party?>(null) }; val touched = LocalParty.current; val dark by rememberUpdatedState(h); val stage = remember { EffectStage() }; val keep = rememberSaveableStateHolder(); val urls = LocalUriHandler.current
    LaunchedEffect(Unit) { store.finished.collect { a -> if (a == null) return@collect; store.finished.value = null; val all = store.data.value; if (device.flag("b.celebrate", true)) Finish.of(a, all.work)?.let { f -> party = Party(f, f.classes.map { dark.tint(all.klass(it)?.color) }, touched.touched?.takeIf { System.currentTimeMillis() - touched.time < 1500 }) } } }
    LaunchedEffect(page) { Picked_.id = null; if (page is Page.Classic) { runCatching { urls.openUri(device.server + page.path) }; n.pop() }; if (page == Page.Search) { n.pop(); jumping = true } }
    LaunchedEffect(rec.active) { if (rec.active) Player.pause() }
    Box(Modifier.fillMaxSize().semantics { isTraversalGroup = true }) { Background(inks, looks.backdrop, looks.tune(h.dark), moving)
        Row(Modifier.fillMaxSize()) { Sidebar(n)
            Column(Modifier.weight(1f).fillMaxHeight()) { Toolbar(n, rec)
                Row(Modifier.weight(1f)) { Box(Modifier.weight(1f).fillMaxHeight()) { CompositionLocalProvider(LocalFoot provides if (rec.active) 58.dp else 0.dp) { Pages(n, page, keep, moving, stage) } }
                    n.side?.let { id -> key(id) { Box(Modifier.width(384.dp).fillMaxHeight().padding(end = 26.dp, bottom = 22.dp, top = 16.dp).page()) { CompositionLocalProvider(LocalInline provides true) { Snug { WorkSheet(id) { n.side = null } } } } } } } } }
        if (rec.active) Box(Modifier.align(Alignment.BottomCenter).padding(start = 220.dp, bottom = 16.dp)) { RecordingBar(rec, n) }
        Cheer(party, 40.dp) { party = null }
        Snug { Toast(Modifier.align(Alignment.BottomCenter).padding(start = 250.dp, bottom = if (rec.active) 84.dp else 22.dp)) }
        if (jumping) Jump(n)
        val corner = Offset(tall.width - with(one) { 26.dp.toPx() }, with(one) { 54.dp.toPx() }); val by = remember(n.over) { Mouse.at }
        fun anchor(at: Offset?, wide: Dp, below: Boolean = false) = Anchor(at, wide, below)
        when (val o = n.over) { null -> {}; Over.Add -> CompositionLocalProvider(LocalAnchor provides anchor(corner, 440.dp, true)) { AddSheet { n.over = null } }; Over.Looks -> LooksSheet { n.over = null }; is Over.Work -> CompositionLocalProvider(LocalAnchor provides anchor(by, 440.dp)) { WorkSheet(o.id) { if (n.over === o) n.over = null } }; is Over.Form -> CompositionLocalProvider(LocalAnchor provides anchor(null, 540.dp)) { FormSheet(o.edit, o.start) { if (n.over === o) n.over = null } } }
        if (n.recording) CompositionLocalProvider(LocalAnchor provides anchor(corner, 420.dp, true)) { RecordSheet(n.hint) { n.recording = false } } } }

@Composable private fun Pages(n: Nav, page: Page, keep: androidx.compose.runtime.saveable.SaveableStateHolder, moving: Boolean, stage: EffectStage) { val looks = Planner.looks
    fun name(p: Page) = if (p is Page.Note || p is Page.Hand || p == Page.Notes) "Notes" else if (p is Page.Settings) "Settings" else p::class.simpleName + p.key + if (p is Page.Class) p.part + p.topic else ""
    AnimatedContent(page, Modifier.fillMaxSize(), contentKey = ::name, transitionSpec = { fadeIn(tween(150)) togetherWith fadeOut(tween(80)) }) { p -> keep.SaveableStateProvider(name(p)) { when (p) {
        Page.Home -> Effects(looks.effect, looks.backdrop, moving, stage) { TodayPc() }; Page.Week -> WeekPc(); Page.Day -> DayPc(); Page.All -> WorkPc(); Page.Lectures -> RecordingsPc(); Page.Notes -> NotesPc(null); is Page.Note -> NotesPc(p.id, p.fresh); is Page.Hand -> NotesPc(p.id); is Page.Lecture -> LecturePc(p); is Page.Settings -> SettingsPc(p.part)
        else -> Snug { when (p) { is Page.Class -> ClassPage(p.id, p.part, p.topic); is Page.Guide -> GuidePage(p.exam); is Page.Setup -> SetupPage(); is Page.Missed -> MissedPage(p); is Page.Work -> WorkPage(p.id); else -> {} } } } } } }

// The sidebar

@Composable private fun Sidebar(n: Nav) { val h = hue; val d = data; val page = n.page; val left = remember(d.assignments) { d.assignments.filter { !it.isDone }.groupingBy { it.classId }.eachCount() }
    Column(Modifier.width(220.dp).fillMaxHeight().background(h.page.copy(if (h.dark) .6f else .55f)).drawBehind { drawRect(h.line, Offset(size.width - 1.dp.toPx(), 0f), androidx.compose.ui.geometry.Size(1.dp.toPx(), size.height)) }) {
        Row(Modifier.padding(start = 20.dp, top = 16.dp, bottom = 12.dp), Arrangement.spacedBy(9.dp), Alignment.CenterVertically) { Books(22.dp); T("CourseLoad", 14, 700, title = true) }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 10.dp).semantics { selectableGroup() }, Arrangement.spacedBy(2.dp)) {
            for (p in places) { val on = page == p.page || p.page == Page.Notes && (page is Page.Note || page is Page.Hand); SideRow(on, { n.push(p.page) }) { Symbol(p.icon, 18.dp, if (on) h.onAccent else h.accent, on); T(p.name, 13, if (on) 600 else 400, if (on) h.onAccent else h.ink, lines = 1) } }
            if (d.visibleClasses.isNotEmpty()) T("Classes", 11, 600, h.quiet, Modifier.padding(start = 10.dp, top = 16.dp, bottom = 4.dp).semantics { heading() })
            for (k in d.visibleClasses) key(k.id) { val key = "side:" + k.id; val open = Folds.shut(key); val here = (page as? Page.Class)?.takeIf { it.id == k.id }; val lit = here != null && !open; val code = k.classNumber?.trim().orEmpty(); var menu by remember { mutableStateOf(false) }
                SideRow(lit, { if (here == null || here.part != "Overview") n.push(Page.Class(k.id)) }, 44.dp, Modifier.aside { menu = true }) { Tile(k, 28.dp); Column(Modifier.weight(1f)) { T(code.ifEmpty { k.name }, 13, 600, if (lit) h.onAccent else h.ink, lines = 1); if (code.isNotEmpty()) T(k.name, 11, color = if (lit) h.onAccent else h.quiet, lines = 1) }
                    Box(Modifier.press { Folds.set(key, !open) }.size(24.dp).semantics { contentDescription = (if (open) "Collapse " else "Expand ") + k.name }, Alignment.Center) { Symbol("chevron_right", 16.dp, if (lit) h.onAccent else h.quiet, modifier = Modifier.rotate(if (open) 90f else 0f)) } }
                if (menu) Choices(true, { menu = false }) { Choice("New Assignment", "add") { menu = false; n.over = Over.Form(start = QuickAdd.into(k.id)) }; Choice("Record", "mic") { menu = false; n.record(RecordHint(k.id, null, null)) }; MenuLine(); Choice("Expand All") { menu = false; d.visibleClasses.forEach { Folds.set("side:" + it.id, true) } }; Choice("Collapse All") { menu = false; d.visibleClasses.forEach { Folds.set("side:" + it.id, false) } } }
                if (open) for ((p, icon) in parts) { val on = here?.part == p; SideRow(on, { n.push(Page.Class(k.id, p)) }, 28.dp, Modifier.padding(start = 34.dp)) { Symbol(icon, 15.dp, if (on) h.onAccent else h.accent, on); T(if (p == "Work") "Assignments" else p, 13, if (on) 600 else 400, if (on) h.onAccent else h.ink, lines = 1, modifier = Modifier.weight(1f)); if (p == "Work") left[k.id]?.let { T("$it", 11, 500, if (on) h.onAccent else h.quiet, digits = true) } } } } }
        Row(Modifier.padding(10.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Semesters(Modifier.weight(1f)); RoundIcon("settings", "Settings") { n.settings() } } } }
@Composable private fun SideRow(on: Boolean, go: () -> Unit, tall: Dp = 32.dp, modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) { val s = remember { MutableInteractionSource() }; val over by s.collectIsHoveredAsState(); val h = hue
    Row(modifier.fillMaxWidth().heightIn(min = tall).clip(RoundedCornerShape(9.dp)).background(if (on) h.accent else if (over) h.ink.copy(.06f) else Color.Transparent).hoverable(s).clickable(onClick = go).semantics { selected = on; role = Role.Tab }.padding(start = 10.dp, end = 8.dp, top = 3.dp, bottom = 3.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically, content) }
@Composable private fun Semesters(modifier: Modifier) { val d = data; fun label(f: String) = when { f == "all" -> "All classes"; f == "archived" -> "Archived"; f.startsWith("term:") -> f.drop(5); else -> "Current classes" }
    PillMenu(label(d.filter), "Semester", modifier) { close -> for (f in listOf("current") + d.termNames.map { "term:$it" } + "all" + "archived") Choice(label(f), if (f == "archived") "archive" else if (f == "all") "select_all" else "calendar_today", on = f == d.filter) { close(); store.setFilter(f) } } }

// The toolbar

@Composable private fun Toolbar(n: Nav, rec: RecorderState) { val h = hue
    Row(Modifier.fillMaxWidth().padding(start = 26.dp, end = 26.dp, top = 12.dp).height(38.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Group { ToolIcon("chevron_left", "Back", n.past.isNotEmpty()) { n.pop() }; ToolIcon("chevron_right", "Forward", n.future.isNotEmpty()) { n.forward() } }
        if (n.page == Page.Week || n.page == Page.Day) { val week = n.page == Page.Week; val today = Day.today; val away = if (week) Day.weekStart(n.day) != Day.weekStart(today) else n.day != today; fun step(by: Int) { n.turn = by; n.day = Day.add(if (week) 7 * by else by, n.day) }
            Group { ToolIcon("arrow_back", if (week) "Earlier week" else "Day before") { step(-1) }; T(if (week) Day.weekName(Day.weekStart(n.day)) else Day.pretty(n.day), 13, 500, lines = 1, align = TextAlign.Center, modifier = Modifier.width(112.dp)); ToolIcon("arrow_forward", if (week) "Later week" else "Day after") { step(1) } }
            if (away) PillButton(if (week) "Back to This Week" else "Back to Today") { n.day = today } }
        Spacer(Modifier.weight(1f))
        Group { ToolIcon("search", "Search") { jumping = true }; ToolIcon("mic", "Record", !rec.active) { n.record() } }
        Box(Modifier.press { n.over = Over.Add }.size(52.dp, 38.dp).background(h.accent, CircleShape).semantics { contentDescription = "New assignment" }, Alignment.Center) { Symbol("add", 21.dp, h.onAccent, true) } } }
@Composable private fun Group(content: @Composable RowScope.() -> Unit) = Row(Modifier.height(38.dp).raised(CircleShape, 5.dp).padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically, content = content)
@OptIn(ExperimentalFoundationApi::class) @Composable private fun ToolIcon(icon: String, label: String, enabled: Boolean = true, go: () -> Unit) = TooltipArea({ Box(Modifier.raised(RoundedCornerShape(8.dp), 4.dp).padding(horizontal = 9.dp, vertical = 5.dp)) { T(label, 12) } }, delayMillis = 700) { Box(Modifier.press(enabled = enabled, onClick = go).size(36.dp).semantics { contentDescription = label }, Alignment.Center) { Symbol(icon, 19.dp, hue.ink) } }

// Signing in

@Composable private fun SignIn(moving: Boolean) { val looks = Planner.looks; val h = hue; val scope = rememberCoroutineScope(); val urls = LocalUriHandler.current; var server by remember { mutableStateOf(Prefs.text("server").orEmpty()) }; var user by remember { mutableStateOf("") }; var word by remember { mutableStateOf("") }; var wrong by remember { mutableStateOf("") }; var busy by remember { mutableStateOf(false) }
    fun go() { if (busy || user.isBlank() || word.isEmpty()) return; val at = ServerAddress.parse(server).getOrElse { wrong = it.message.orEmpty(); return }; busy = true; wrong = ""; scope.launch { try { withContext(Dispatchers.IO) { Session.signIn(at, user.trim(), word) }; Planner.accountChanged() } catch (e: CancellationException) { throw e } catch (e: Exception) { wrong = e.message ?: "That didn't work." }; busy = false } }
    val done = androidx.compose.foundation.text.KeyboardActions { go() }
    Box(Modifier.fillMaxSize(), Alignment.Center) { Background(Inks.make(h.dark, TimeOfDay.at(LocalTime.now().hour), h.palette), looks.backdrop, looks.tune(h.dark), moving)
        Snug { Column(Modifier.width(440.dp).clip(RoundedCornerShape(26.dp)).background(h.page.copy(.94f)).border(1.dp, h.line, RoundedCornerShape(26.dp)).padding(28.dp), Arrangement.spacedBy(16.dp)) { Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) { Books(34.dp); T("Sign in to CourseLoad", 24, 700, title = true) }
            Labeled("Server") { Entry(server, "courseload.example.com", Modifier.fillMaxWidth(), actions = done) { server = it } }; Labeled("Username") { Entry(user, "Username", Modifier.fillMaxWidth(), actions = done) { user = it } }; Labeled("Password") { Secret(word, "Password", Modifier.fillMaxWidth(), done) { word = it } }
            if (wrong.isNotEmpty()) Trouble(wrong); Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) { Link("Create an Account") { ServerAddress.parse(server).onSuccess { a -> runCatching { urls.openUri(a) } }.onFailure { wrong = it.message.orEmpty() } }; Push(if (busy) "One moment…" else "Sign In", kind = com.aaronksears.courseload.look.Kind.MAIN, enabled = !busy && user.isNotBlank() && word.isNotEmpty()) { go() } } } } } }

// Recording

private val record = Color(0xFFC2352B)
@Composable private fun Levels(rec: RecorderState, count: Int, tall: Dp, color: Color, modifier: Modifier) { val all = remember { mutableStateListOf<Float>() }; LaunchedEffect(rec) { all += rec.level; while (all.size > 60) all.removeAt(0) }
    Canvas(modifier.height(tall)) { val w = size.width / count; for (i in 0 until count) { val l = all.getOrNull(all.size - count + i) ?: 0f; val t = size.height * l.coerceIn(.1f, 1f); drawRoundRect(color.copy(.35f + .65f * l.coerceIn(0f, 1f)), Offset(i * w + w * .2f, (size.height - t) / 2), androidx.compose.ui.geometry.Size(w * .6f, t), androidx.compose.ui.geometry.CornerRadius(w)) } } }
/** The lecture that's being recorded, over every page. */
@Composable fun RecordingBar(rec: RecorderState, n: Nav) { val h = hue; val scope = rememberCoroutineScope(); val paused = rec.phase == Phase.PAUSED; val k = data.classes.firstOrNull { it.name == rec.target?.className }
    Row(Modifier.height(50.dp).raised(CircleShape, 10.dp).padding(start = 18.dp, end = 7.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Pulse(rec.phase == Phase.RECORDING, !Desk.hidden.value)
        Column(Modifier.widthIn(max = 230.dp)) { T(rec.target?.title ?: "Recording", 13, 600, lines = 1); T(if (paused) "Paused" else if (rec.phase == Phase.INTERRUPTED) "Waiting for the microphone" else rec.target?.className ?: "", 11, color = if (rec.phase == Phase.INTERRUPTED) h.late else h.quiet, lines = 1) }
        Levels(rec, 18, 24.dp, if (paused) h.quiet else h.tint(k?.color), Modifier.width(90.dp)); T(clock(rec.elapsed), 14, 600, digits = true, lines = 1)
        PillButton(if (rec.marks == 0) "Mark" else "Mark (${rec.marks})") { scope.launch(Dispatchers.IO) { Recorder.mark() } }; RoundIcon(if (paused) "play_arrow" else "pause", if (paused) "Go on recording" else "Pause") { if (paused) Recorder.resume() else Recorder.pause() }
        Box(Modifier.press { scope.launch(Dispatchers.IO) { Recorder.stop() }; n.record() }.height(36.dp).background(record, CircleShape).padding(horizontal = 16.dp), Alignment.Center) { T("Stop", 13, 600, Color.White) } } }

@Composable private fun RecordSheet(hint: RecordHint?, close: () -> Unit) = Up(close) { hide -> val rec by Recorder.state.collectAsState(); val n = nav; val h = hue; val up by Uploader.state.collectAsState(); val done by Uploader.done.collectAsState(); val scope = rememberCoroutineScope(); val d = data
    SheetBar(if (rec.active) "Recording" else "New recording", { Round("close", "Close") { Recorder.seen(); hide {} } })
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 18.dp), Arrangement.spacedBy(14.dp)) {
        rec.notice?.let { Trouble(it) }; rec.saved?.let { j -> val id = done[j.id]; Sheet(pad = 14.dp) { Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Symbol("check_circle", 26.dp, h.accent, true); Column(Modifier.weight(1f)) { T("Saved ${clock(j.durationSec)}", 17, 600); T("${j.target.title}, ${j.target.className}. " + if (id == null) "Uploads when you're online." else "Uploaded.", 14, color = h.quiet) }; if (id != null) Push("Open", small = true) { Recorder.seen(); hide { n.push(Page.Lecture(id)) } } } } }
        if (!rec.active) { val now = minute(30_000); val today = now.toLocalDate(); val classes = d.classes.filter { it.archived != true }; val meeting = Schedule.classMeeting(now, classes.map { it.info }); var chosen by remember(hint) { mutableStateOf(hint?.classId) }; val id = chosen ?: meeting?.id ?: ""; val k = classes.firstOrNull { it.id == id }; var kind by remember { mutableStateOf("lecture") }; var typed by remember(hint) { mutableStateOf(hint?.title?.takeIf { hint.recordingId == null }) }; var wrong by remember { mutableStateOf<String?>(null) }; var busy by remember { mutableStateOf(false) }
            var mics by remember { mutableStateOf(emptyList<String>()) }; var mic by remember { mutableStateOf(Prefs.text("mic").orEmpty()) }; var old by remember { mutableStateOf(emptyList<ClassRecording>()) }; var into by remember(hint, id) { mutableStateOf(hint?.recordingId?.takeIf { hint.classId == null || hint.classId == id }.orEmpty()) }
            LaunchedEffect(Unit) { mics = withContext(Dispatchers.IO) { Recorder.mics() }; old = runCatching { store.get<List<ClassRecording>>("/recordings?date_from=$today&date_to=$today") }.getOrDefault(emptyList()) }
            val same = listOfNotNull(hint?.recordingId?.let { it to (hint.title ?: "this recording") }) + old.filter { it.date == today.toString() && (it.classId ?: "") == id && it.id != hint?.recordingId }.map { it.id to it.name }; val title = typed ?: Schedule.title(k?.info, kind, d.terms.map { it.info }, today)
            Sheet { PickLine("Class", k?.name ?: "No class", classes.map { it.id to it.name } + ("" to "No class"), id, { x -> d.klass(x)?.let { h.tint(it.color) } }) { chosen = it }; if (same.isNotEmpty()) { Hairline(16.dp); val o = listOf("" to "A new recording") + same.map { it.first to "Add to ${it.second}" }; PickLine("Save to", o.firstOrNull { it.first == into }?.second ?: o[0].second, o, into) { into = it } }
                if (mics.isNotEmpty()) { Hairline(16.dp); PickLine("Microphone", mic.takeIf { it in mics } ?: "Windows' choice", listOf("" to "Windows' choice") + mics.map { it to it }, mic.takeIf { it in mics }.orEmpty()) { mic = it; Prefs.put("mic", it.ifEmpty { null }) } } }
            if (into.isEmpty()) { Segmented(ClassRecording.kinds, kind, Modifier.fillMaxWidth()) { kind = it; typed = null }; Labeled("Title") { Entry(title, "Title", Modifier.fillMaxWidth()) { typed = it } } }
            wrong?.let { Trouble(it) }
            Push(if (busy) "Starting…" else "Start recording", "mic", com.aaronksears.courseload.look.Kind.RECORD, Modifier.fillMaxWidth(), !busy) { busy = true; wrong = null; val name = k?.name ?: "No class"; val t = title.trim().ifEmpty { Schedule.title(k?.info, kind, d.terms.map { it.info }, today) }; val o = same.firstOrNull { it.first == into }
                scope.launch { try { withContext(Dispatchers.IO) { Recorder.start(if (o != null) Target(o.first, null, o.second, name, k?.color) else Target(null, NewRecording(k?.id, t, kind, today.toString()), t, name, k?.color), mic) }; hide {} } catch (e: CancellationException) { throw e } catch (e: Exception) { wrong = e.message ?: "The recording couldn't start." }; busy = false } } }
        if (up.waiting > 0 && !rec.active) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Symbol("cloud_upload", 22.dp, h.accent); Column(Modifier.weight(1f)) { T(if (up.waiting == 1) "1 recording to upload" else "${up.waiting} recordings to upload", 15, 600); T(up.text.ifEmpty { "%.1f MB to send".format(up.bytes / 1048576.0) }, 13, color = h.quiet) }; Push("Retry", small = true) { Uploader.kick() } } } }
