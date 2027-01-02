@file:OptIn(ExperimentalMaterial3Api::class)

package com.aaronksears.courseload.frost

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.PowerManager
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.*
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.ui.RecordHint
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.time.LocalDateTime

/** What the screens need from the activity. */
class Host(val web: WebHost, val batteryOk: () -> Boolean, val askBattery: () -> Unit, val leave: () -> Unit, val classic: () -> Unit, val bars: (light: Boolean, back: Int) -> Unit)
val LocalHost = staticCompositionLocalOf<Host> { error("No host") }
/** The room the tabs take at the bottom. */
val LocalFoot = compositionLocalOf { 0.dp }

/** The time now, again at every minute. */
@Composable fun minute(every: Long = 60_000): LocalDateTime { val t by produceState(LocalDateTime.now()) { while (true) { delay(every - System.currentTimeMillis() % every); value = LocalDateTime.now() } }; return t }
val LocalDateTime.minutes get() = hour * 60 + minute
@Composable fun resumed(): Boolean { val s by LocalLifecycleOwner.current.lifecycle.currentStateAsState(); return s.isAtLeast(Lifecycle.State.RESUMED) }

@Composable private fun saving(): Boolean {
    val c = LocalContext.current; val pm = remember { c.getSystemService(PowerManager::class.java) }; var on by remember { mutableStateOf(pm.isPowerSaveMode) }
    DisposableEffect(Unit) { val r = object : BroadcastReceiver() { override fun onReceive(c: Context, i: Intent) { on = pm.isPowerSaveMode } }; c.registerReceiver(r, IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)); onDispose { c.unregisterReceiver(r) } }
    return on
}

/** The app in the new style: the iPhone app's layout, with Frost where it has glass. */
@Composable fun Frost(host: Host) {
    val c = LocalContext.current; val looks = Planner.looks; val n = Planner.nav; val d by store.data.collectAsState(); val session by Session.state.collectAsState(); val awake = resumed()
    val dark = when (looks.mode) { Mode.AUTO -> isSystemInDarkTheme(); Mode.LIGHT -> false; Mode.DARK -> true }
    val hues = remember(dark, looks.palette, looks.backdrop) { Hues(dark, looks.palette, looks.backdrop) }; val faces = remember { faces(c.assets) }; val touched = remember { Touched() }
    val still = remember(awake) { Settings.Global.getFloat(c.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }; val resting = saving() || still || !awake
    SideEffect { host.bars(!dark, hues.page.toArgb()) }
    LaunchedEffect(session?.token, awake) { if (awake && session != null) { store.load(); runCatching { store.get<Made>("/preferences/glass-palettes") }.onSuccess { looks.made(it.palettes) } } }
    CompositionLocalProvider(LocalHues provides hues, LocalFaces provides faces, LocalStill provides still, LocalData provides d, LocalNav provides n, LocalHost provides host, LocalParty provides touched, LocalOwn provides { m, on -> OwnPicture(m, on) }) { Dress { Frame(n, !resting) } }
}

@Composable private fun Frame(n: Nav, moving: Boolean) {
    val looks = Planner.looks; val h = hue; val page = n.page; val now = minute(); val d = data; val host = LocalHost.current; val typing = WindowInsets.ime.getBottom(LocalDensity.current) > 0
    val inks = remember(h, now.hour, page, n.tone, d.classes) { Inks.make(h.dark, TimeOfDay.at(now.hour), h.palette, if (page is Page.Work) d.klass(d.assignment(page.id)?.classId)?.color else if (page is Page.Lecture || page is Page.Note || page is Page.Hand || page is Page.Class || page is Page.Missed || page == Page.Home && n.place == Place.LECTURES) d.klass((page as? Page.Class)?.id ?: (page as? Page.Missed)?.klass ?: n.tone)?.color else null) }
    BackHandler { when {
        n.recording -> n.recording = false
        page is Page.Classic && n.webBack(host.web) -> {}
        n.stack.size > 1 -> n.pop(); n.place != Place.TODAY -> n.pick(Place.TODAY); else -> host.leave()
    } }
    var party by remember { mutableStateOf<Party?>(null) }; val touched = LocalParty.current; val dark by rememberUpdatedState(h)
    LaunchedEffect(Unit) { store.finished.collect { a -> if (a == null) return@collect; store.finished.value = null; val all = store.data.value; Finish.of(a, all.work)?.let { f -> party = Party(f, f.classes.map { dark.tint(all.klass(it)?.color) }, touched.touched?.takeIf { System.currentTimeMillis() - touched.time < 1500 }) } } }
    val stage = remember { EffectStage() }
    Box(Modifier.fillMaxSize().semantics { isTraversalGroup = true }) {
        Background(inks, looks.backdrop, looks.tune(h.dark), moving && !n.recording)
        val meeting = if (d.loaded) Schedule.classMeeting(now, d.classes.map { it.info }) else null; val rec by Recorder.state.collectAsState(); val heard = LecturePlayer.rec?.takeIf { r -> !rec.active && page is Page.Lecture && r.parts.any { it.playable } }; val strip = rec.active || !n.writing && (heard != null || meeting != null)
        LaunchedEffect(rec.active) { if (rec.active) LecturePlayer.pause() }
        val edge = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() + 10.dp; val foot = edge + (if (n.writing) 0.dp else 62.dp) + if (strip) 62.dp else 0.dp
        val keep = rememberSaveableStateHolder(); val side = WindowInsets.displayCutout.only(WindowInsetsSides.Horizontal)
        CompositionLocalProvider(LocalFoot provides if (typing) 0.dp else foot) {
            AnimatedContent(Triple(n.place, n.stack.size, page), Modifier.fillMaxSize().windowInsetsPadding(side), contentKey = { Triple(it.first, it.second, (it.third as? Page.Work)?.id ?: (it.third as? Page.Lecture)?.id ?: (it.third as? Page.Note)?.id ?: (it.third as? Page.Hand)?.id ?: (it.third as? Page.Class)?.id ?: (it.third as? Page.Missed)?.run { klass + date }) }, transitionSpec = {
                val deeper = targetState.second - initialState.second; val same = targetState.first == initialState.first
                if (same && deeper != 0) (fadeIn(tween(200)) + slideInHorizontally(tween(280, easing = FastOutSlowInEasing)) { it / 7 * deeper.coerceIn(-1, 1) }) togetherWith (fadeOut(tween(110)) + slideOutHorizontally(tween(280, easing = FastOutSlowInEasing)) { -it / 9 * deeper.coerceIn(-1, 1) })
                else fadeIn(tween(170)) togetherWith fadeOut(tween(100))
            }) { (place, depth, p) -> keep.SaveableStateProvider("$place$depth${(p as? Page.Work)?.id ?: (p as? Page.Lecture)?.id ?: (p as? Page.Note)?.id ?: (p as? Page.Hand)?.id ?: (p as? Page.Class)?.id ?: (p as? Page.Missed)?.run { klass + date } ?: ""}") { when (p) {
                Page.Home -> when (place) { Place.WEEK -> Week(); Place.LECTURES -> Lectures(); Place.NOTES -> Notes(); else -> Effects(looks.effect, looks.backdrop, moving && !n.recording, stage) { Today() } }; is Page.Note -> NotePage(p); is Page.Hand -> HandPageView(p.id); is Page.Class -> ClassPage(p.id); is Page.Missed -> MissedPage(p); is Page.Lecture -> LecturePage(p); Page.All -> All(); Page.Search -> Search(); is Page.Work -> WorkPage(p.id); is Page.Classic -> Classic(p, p === page)
            } } }
        }
        AnimatedVisibility(!typing, Modifier.align(Alignment.BottomCenter), enter = fadeIn() + slideInVertically { it / 2 }, exit = fadeOut(tween(80))) {
            Column(Modifier.widthIn(max = 520.dp).fillMaxWidth().windowInsetsPadding(side).padding(horizontal = 14.dp).padding(bottom = edge), Arrangement.spacedBy(8.dp)) { if (heard != null) PlayerStrip(heard) else if (strip) Strip(rec, meeting); if (!n.writing) Tabs(n) }
        }
        Cheer(party, foot + 18.dp) { party = null }
        AnimatedVisibility(n.recording, enter = slideInVertically(tween(300, easing = FastOutSlowInEasing)) { it } + fadeIn(), exit = slideOutVertically(tween(240)) { it } + fadeOut()) { RecordPage { n.recording = false } }
        when (val o = n.over) { null -> {}; Over.Add -> AddSheet { n.over = null }; Over.Looks -> LooksSheet { n.over = null }; is Over.Work -> WorkSheet(o.id) { if (n.over === o) n.over = null }; is Over.Form -> FormSheet(o.edit, o.start) { if (n.over === o) n.over = null } }
        // Sheets are windows of their own, so they show it again themselves.
        Toast(Modifier.align(Alignment.BottomCenter).padding(bottom = (if (n.recording) edge else foot) + 12.dp).imePadding())
    }
}

/** A short message above the tabs. */
@Composable fun Toast(modifier: Modifier = Modifier) {
    val note by store.notice.collectAsState(); var last by remember { mutableStateOf<Notice?>(null) }; note?.let { last = it }
    LaunchedEffect(note) { note?.let { delay(if (it.label != null) 7000 else if (it.error) 5000 else 3000); if (store.notice.value === it) store.notice.value = null } }
    AnimatedVisibility(note != null, modifier.padding(horizontal = 14.dp).widthIn(max = 520.dp), enter = fadeIn() + slideInVertically(spring(.75f, 500f)) { it }, exit = fadeOut() + slideOutVertically { it / 2 }) { last?.let { m ->
        Row(Modifier.fillMaxWidth().raised(RoundedCornerShape(24.dp), 10.dp).clickable(remember { MutableInteractionSource() }, null, onClickLabel = "Dismiss") { store.notice.value = null }.heightIn(min = 54.dp).padding(start = 16.dp, end = 10.dp, top = 6.dp, bottom = 6.dp).semantics { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Symbol(if (m.error) "warning" else "check_circle", 22.dp, if (m.error) hue.late else hue.accent, true); T(m.text, 15, 500, lines = 3, modifier = Modifier.weight(1f)); m.label?.let { Link(it) { store.notice.value = null; m.run() } }
        } } }
}

@Composable private fun Tabs(n: Nav) = Capped(1.15f) {
    val h = hue; val at by animateFloatAsState(n.place.ordinal.let { if (it > 1) it + 1 else it }.toFloat(), if (LocalStill.current) snap() else spring(.8f, 480f))
    BoxWithConstraints(Modifier.fillMaxWidth().height(62.dp).raised(CircleShape, 10.dp).padding(5.dp).selectableGroup()) {
        val w = maxWidth / 5
        Box(Modifier.offset { IntOffset((w.toPx() * at).toInt(), 0) }.size(w, 52.dp).background(h.chosen, CircleShape))
        Row(Modifier.fillMaxSize()) { for (i in 0..4) {
            if (i == 2) { Box(Modifier.weight(1f).fillMaxHeight().press { n.over = Over.Add }.semantics { contentDescription = "Add an assignment" }, Alignment.Center) { Box(Modifier.size(46.dp).background(h.accent, CircleShape), Alignment.Center) { Symbol("add", 28.dp, h.onAccent, true) } }; continue }
            val p = Place.entries[if (i > 2) i - 1 else i]; val on = p == n.place; val color = if (on) h.onChosen else h.quiet
            Column(Modifier.weight(1f).fillMaxHeight().selectable(on, remember { MutableInteractionSource() }, null, role = Role.Tab) { n.recording = false; n.pick(p) }, Arrangement.Center, Alignment.CenterHorizontally) { Symbol(p.icon, 24.dp, color, on); T(p.label, 11, if (on) 600 else 500, color, lines = 1) }
        } }
    }
}

/** The class that's meeting, or the lecture being recorded. */
@Composable private fun Strip(rec: RecorderState, meeting: ClassInfo?) = Capped(1.2f) {
    val n = nav; val h = hue; val on = rec.phase == Phase.RECORDING
    Row(Modifier.press(scale = .98f) { n.record(if (rec.active) null else RecordHint(meeting?.id, null, null)) }.fillMaxWidth().height(54.dp).raised(CircleShape, 9.dp).padding(start = 18.dp, end = 7.dp), Arrangement.spacedBy(11.dp), Alignment.CenterVertically) {
        if (rec.active) { Pulse(on); T(if (on) "Recording" else "Paused", 16, 600, lines = 1); T(rec.target?.className ?: "", 14, color = h.quiet, lines = 1, modifier = Modifier.weight(1f)); T(clock(rec.elapsed), 16, 600, digits = true, lines = 1, modifier = Modifier.padding(end = 12.dp)) }
        else if (meeting != null) {
            val s = Schedule.minutes(meeting.startTime) ?: 0; val m = LocalDateTime.now().minutes
            Box(Modifier.size(11.dp).background(h.tint(meeting.color), CircleShape)); Column(Modifier.weight(1f)) { T(meeting.name, 15, 600, lines = 1); T(if (m < s) "Starts at ${BlockTime.clock(s)}" else "Now, until ${BlockTime.clock(Schedule.minutes(meeting.endTime) ?: 0)}", 13, color = h.quiet, lines = 1) }
            Row(Modifier.height(40.dp).background(record, CircleShape).padding(horizontal = 15.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) { Symbol("mic", 20.dp, Color.White, true); T("Record", 15, 600, Color.White, lines = 1) }
        }
    }
}
@Composable fun Pulse(on: Boolean) { val a = if (on && !LocalStill.current) rememberInfiniteTransition().animateFloat(1f, .35f, infiniteRepeatable(tween(900), RepeatMode.Reverse)).value else 1f; Box(Modifier.size(12.dp).graphicsLayer { alpha = a }.background(if (on) hue.late else hue.quiet, CircleShape)) }

/** A page that scrolls, with its buttons floating at the top. */
@Composable fun Scroller(top: @Composable () -> Unit, refresh: (suspend () -> Unit)? = null, scroll: ScrollState = rememberScrollState(), gap: Dp = 24.dp, over: @Composable BoxScope.() -> Unit = {}, content: @Composable ColumnScope.() -> Unit) =
    Stage(top, refresh, { scroll.value }, { scroll.animateScrollTo(0) }, over) { edge, room ->
        Column(edge.verticalScroll(scroll).imePadding(), horizontalAlignment = Alignment.CenterHorizontally) { Column(Modifier.widthIn(max = 700.dp).fillMaxWidth().padding(room), Arrangement.spacedBy(gap), content = content) }
    }
/** The same for long lists, which only draw what's on screen. */
@Composable fun LongScroller(top: @Composable () -> Unit, refresh: (suspend () -> Unit)? = null, list: LazyListState = rememberLazyListState(), content: LazyListScope.() -> Unit) =
    Stage(top, refresh, { if (list.firstVisibleItemIndex > 0) 9999 else list.firstVisibleItemScrollOffset }, { list.animateScrollToItem(0) }) { edge, room -> Box(edge, Alignment.TopCenter) { LazyColumn(Modifier.widthIn(max = 700.dp).fillMaxSize().imePadding(), list, room, content = content) } }

@Composable private fun Stage(top: @Composable () -> Unit, refresh: (suspend () -> Unit)?, far: () -> Int, home: suspend () -> Unit, over: @Composable BoxScope.() -> Unit = {}, inside: @Composable (Modifier, PaddingValues) -> Unit) {
    val n = nav; val head = WindowInsets.statusBars.asPaddingValues().calculateTopPadding(); var busy by remember { mutableStateOf(false) }; val scope = rememberCoroutineScope(); val pull = rememberPullToRefreshState(); var seen by rememberSaveable { mutableIntStateOf(n.top) }
    LaunchedEffect(n.top) { if (n.top != seen) { seen = n.top; home() } }
    val foot = LocalFoot.current
    val body = @Composable {
        inside(Modifier.fillMaxSize().graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
            drawContent(); val a = head.toPx(); val b = a + 60.dp.toPx(); val t = (far() / 40.dp.toPx()).coerceIn(0f, 1f) // what scrolls under the buttons fades out
            if (t > 0) drawRect(Brush.verticalGradient(0f to Color.Black.copy(1 - t), a / b to Color.Black.copy(1 - .94f * t), .75f to Color.Black.copy(1 - .6f * t), 1f to Color.Black, endY = b), size = Size(size.width, b), blendMode = BlendMode.DstIn)
            val f = foot.toPx(); if (f > 0) drawRect(Brush.verticalGradient(0f to Color.Black, .8f to Color.Black.copy(.08f), 1f to Color.Transparent, startY = size.height - f - 6.dp.toPx(), endY = size.height), Offset(0f, size.height - f - 6.dp.toPx()), blendMode = BlendMode.DstIn) // and under the tabs
        }, PaddingValues(start = 16.dp, end = 16.dp, top = head + 64.dp, bottom = foot + 24.dp))
    }
    Box(Modifier.fillMaxSize()) {
        if (refresh == null) body() else PullToRefreshBox(busy, { busy = true; scope.launch { try { refresh() } finally { busy = false } } }, Modifier.fillMaxSize(), pull, indicator = { PullToRefreshDefaults.Indicator(pull, busy, Modifier.align(Alignment.TopCenter).padding(top = head + 50.dp), containerColor = hue.solid, color = hue.accent) }) { body() }
        Row(Modifier.fillMaxWidth().padding(top = head + 6.dp).padding(horizontal = 16.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) { top() }
        over()
    }
}

/** Semester menu on the left; search and record on the right. */
@Composable fun TopBar(more: @Composable ColumnScope.(close: () -> Unit) -> Unit = {}) {
    val n = nav; val d = data; var open by remember { mutableStateOf(false) }; val session = remember(d.terms) { d.terms.filter { it.archived != true && it.hasDates && it.startDate!! <= Day.today && Day.today <= it.lastDay!! }.maxByOrNull { it.startDate!! }?.name }
    Box(Modifier.widthIn(max = 220.dp)) {
        Capped { Row(Modifier.press { open = true }.height(46.dp).raised().padding(start = 17.dp, end = 11.dp).semantics { role = Role.DropdownList }, Arrangement.spacedBy(3.dp), Alignment.CenterVertically) {
            T(when { d.filter == "all" -> "All Classes"; d.filter == "archived" -> "Archived"; d.filter.startsWith("term:") -> d.filter.drop(5); else -> session ?: "Current Classes" }, 15, 600, hue.accent, lines = 1, modifier = Modifier.weight(1f, false)); Symbol("expand_more", 20.dp, hue.accent) } }
        Choices(open, { open = false }) {
            fun pick(f: String) { open = false; store.setFilter(f) }
            Choice("Current Classes", on = d.filter == "current") { pick("current") }; Choice("All Classes", on = d.filter == "all") { pick("all") }; if (d.classes.any { it.archived == true }) Choice("Archived", on = d.filter == "archived") { pick("archived") }
            if (d.termNames.isNotEmpty()) { MenuLine(); for (t in d.termNames) Choice(t, on = d.filter == "term:$t") { pick("term:$t") } }
            MenuLine(); more { open = false }; Choice("Colors and Background", "palette") { open = false; n.over = Over.Looks }; Choice("Settings", "settings") { open = false; n.classic("/settings", "Settings") }
        }
    }
    Bar { BarIcon("search", "Search") { n.push(Page.Search) }; BarIcon("mic", "Record") { n.record() } }
}
@Composable fun Back(tap: () -> Unit) = Round("arrow_back", "Back", onClick = tap)
