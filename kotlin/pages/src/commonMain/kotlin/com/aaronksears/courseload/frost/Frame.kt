@file:OptIn(ExperimentalMaterial3Api::class)

package com.aaronksears.courseload.frost

import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import java.time.LocalDateTime
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The room the tabs take at the bottom. */
val LocalFoot = compositionLocalOf { 0.dp }

/** The time now, again at every minute. */
@Composable fun minute(every: Long = 60_000): LocalDateTime { val t by produceState(LocalDateTime.now()) { while (true) { delay(every - System.currentTimeMillis() % every); value = LocalDateTime.now() } }; return t }
val LocalDateTime.minutes get() = hour * 60 + minute
/** The app is in front, so it may ask the server for news. */
@Composable fun resumed() = device.awake()

/** A short message above the tabs. */
@Composable fun Toast(modifier: Modifier = Modifier) {
    val note by store.notice.collectAsState(); var last by remember { mutableStateOf<Notice?>(null) }; note?.let { last = it }
    LaunchedEffect(note) { note?.let { delay(if (it.label != null) 7000 else if (it.error) 5000 else 3000); if (store.notice.value === it) store.notice.value = null } }
    AnimatedVisibility(note != null, modifier.padding(horizontal = 14.dp).widthIn(max = 520.dp), enter = fadeIn() + slideInVertically(spring(.75f, 500f)) { it }, exit = fadeOut() + slideOutVertically { it / 2 }) { last?.let { m ->
        Row(Modifier.fillMaxWidth().raised(RoundedCornerShape(24.dp), 10.dp).clickable(remember { MutableInteractionSource() }, null, onClickLabel = "Dismiss") { store.notice.value = null }.heightIn(min = 54.dp).padding(start = 16.dp, end = 10.dp, top = 6.dp, bottom = 6.dp).semantics { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Symbol(if (m.error) "warning" else "check_circle", 22.dp, if (m.error) hue.late else hue.accent, true); T(m.text, 15, 500, lines = 3, modifier = Modifier.weight(1f)); m.label?.let { Link(it) { store.notice.value = null; m.run() } }
        } } }
}

@Composable fun Pulse(on: Boolean, moving: Boolean = true) { val a = if (on && moving && !LocalStill.current) rememberInfiniteTransition().animateFloat(1f, .35f, infiniteRepeatable(tween(900), RepeatMode.Reverse)).value else 1f; Box(Modifier.size(12.dp).graphicsLayer { alpha = a }.background(if (on) hue.late else hue.quiet, CircleShape)) }

/** How wide a page's column gets. */
private val wide: Dp @Composable @ReadOnlyComposable get() = if (desk) 900.dp else 700.dp
/** A page that scrolls, with its buttons floating at the top. */
@Composable fun Scroller(top: @Composable () -> Unit, refresh: (suspend () -> Unit)? = null, scroll: ScrollState = rememberScrollState(), gap: Dp = 24.dp, over: @Composable BoxScope.() -> Unit = {}, content: @Composable ColumnScope.() -> Unit) =
    Stage(top, refresh, { scroll.value }, { scroll.animateScrollTo(0) }, over) { edge, room ->
        Column(edge.verticalScroll(scroll).imePadding(), horizontalAlignment = Alignment.CenterHorizontally) { Column(Modifier.widthIn(max = wide).fillMaxWidth().padding(room), Arrangement.spacedBy(gap), content = content) }
    }
/** The same for long lists, which only draw what's on screen. */
@Composable fun LongScroller(top: @Composable () -> Unit, refresh: (suspend () -> Unit)? = null, list: LazyListState = rememberLazyListState(), content: LazyListScope.() -> Unit) =
    Stage(top, refresh, { if (list.firstVisibleItemIndex > 0) 9999 else list.firstVisibleItemScrollOffset }, { list.animateScrollToItem(0) }) { edge, room -> Box(edge, Alignment.TopCenter) { LazyColumn(Modifier.widthIn(max = wide).fillMaxSize().imePadding(), list, room, content = content) } }

@Composable private fun Stage(top: @Composable () -> Unit, refresh: (suspend () -> Unit)?, far: () -> Int, home: suspend () -> Unit, over: @Composable BoxScope.() -> Unit = {}, inside: @Composable (Modifier, PaddingValues) -> Unit) {
    val n = nav; val head = WindowInsets.statusBars.asPaddingValues().calculateTopPadding(); var busy by remember { mutableStateOf(false) }; val scope = rememberCoroutineScope(); val pull = rememberPullToRefreshState(); var seen by rememberSaveable { mutableIntStateOf(n.top) }
    LaunchedEffect(n.top) { if (n.top != seen) { seen = n.top; home() } }
    val foot = LocalFoot.current; var tight by remember { mutableStateOf(false) }; val room = with(LocalDensity.current) { 1240.dp.roundToPx() } // on a PC the buttons sit beside the title if they fit there
    val body = @Composable {
        inside(Modifier.fillMaxSize().graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
            drawContent(); val a = head.toPx(); val b = a + 60.dp.toPx(); val t = (far() / 40.dp.toPx()).coerceIn(0f, 1f) // what scrolls under the buttons fades out
            if (t > 0) drawRect(Brush.verticalGradient(0f to Color.Black.copy(1 - t), a / b to Color.Black.copy(1 - .94f * t), .75f to Color.Black.copy(1 - .6f * t), 1f to Color.Black, endY = b), size = Size(size.width, b), blendMode = BlendMode.DstIn)
            val f = foot.toPx(); if (f > 0) drawRect(Brush.verticalGradient(0f to Color.Black, .8f to Color.Black.copy(.08f), 1f to Color.Transparent, startY = size.height - f - 6.dp.toPx(), endY = size.height), Offset(0f, size.height - f - 6.dp.toPx()), blendMode = BlendMode.DstIn) // and under the tabs
        }, PaddingValues(start = if (desk) 30.dp else 16.dp, end = if (desk) 30.dp else 16.dp, top = if (desk && !tight) 26.dp else head + 64.dp, bottom = foot + 24.dp))
    }
    Box(Modifier.fillMaxSize().onSizeChanged { tight = it.width < room }) {
        if (refresh == null || desk) body() else PullToRefreshBox(busy, { busy = true; scope.launch { try { refresh() } finally { busy = false } } }, Modifier.fillMaxSize(), pull, indicator = { PullToRefreshDefaults.Indicator(pull, busy, Modifier.align(Alignment.TopCenter).padding(top = head + 50.dp), containerColor = hue.solid, color = hue.accent) }) { body() }
        Row(Modifier.fillMaxWidth().padding(top = head + if (desk) 14.dp else 6.dp).padding(horizontal = if (desk) 30.dp else 16.dp), if (desk) Arrangement.End else Arrangement.SpaceBetween, Alignment.CenterVertically) { top() }
        over()
    }
}

/** Semester menu on the left; search and record on the right. */
@Composable fun TopBar(more: @Composable ColumnScope.(close: () -> Unit) -> Unit = {}) {
    if (desk) return // the sidebar and toolbar have these
    val n = nav; val d = data; var open by remember { mutableStateOf(false) }; val session = remember(d.terms) { d.terms.filter { it.archived != true && it.hasDates && it.startDate!! <= Day.today && Day.today <= it.lastDay!! }.maxByOrNull { it.startDate!! }?.name }
    Box(Modifier.widthIn(max = 220.dp)) {
        Capped { Row(Modifier.press { open = true }.height(46.dp).raised().padding(start = 17.dp, end = 11.dp).semantics { role = Role.DropdownList }, Arrangement.spacedBy(3.dp), Alignment.CenterVertically) {
            T(when { d.filter == "all" -> "All Classes"; d.filter == "archived" -> "Archived"; d.filter.startsWith("term:") -> d.filter.drop(5); else -> session ?: "Current Classes" }, 15, 600, hue.accent, lines = 1, modifier = Modifier.weight(1f, false)); Symbol("expand_more", 20.dp, hue.accent) } }
        Choices(open, { open = false }) {
            fun pick(f: String) { open = false; store.setFilter(f) }
            Choice("Current Classes", on = d.filter == "current") { pick("current") }; Choice("All Classes", on = d.filter == "all") { pick("all") }; if (d.classes.any { it.archived == true }) Choice("Archived", on = d.filter == "archived") { pick("archived") }
            if (d.termNames.isNotEmpty()) { MenuLine(); for (t in d.termNames) Choice(t, on = d.filter == "term:$t") { pick("term:$t") } }
            MenuLine(); more { open = false }; Choice("Colors and Background", "palette") { open = false; n.over = Over.Looks }; Choice("Settings", "settings") { open = false; n.settings() }
        }
    }
    Bar { BarIcon("search", "Search") { n.push(Page.Search) }; BarIcon("mic", "Record") { n.record() } }
}
@Composable fun Back(tap: () -> Unit) = if (desk) Unit /* the toolbar has it */ else Round("arrow_back", "Back", onClick = tap)
