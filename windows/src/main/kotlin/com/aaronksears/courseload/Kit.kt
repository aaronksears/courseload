@file:OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)

package com.aaronksears.courseload

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.frost.*
import com.aaronksears.courseload.look.*

// The Mac app's pieces (mac/Sources/CourseLoad/B), in its own sizes. What a PC shares with the phone sits in Snug.

/** Where the mouse last went down, in the window's pixels. Pop-ups open beside it. */
object Mouse { var at = Offset.Zero }
/** The page's own keys, for when nothing is being typed. */
object Keys { var page: ((KeyEvent) -> Boolean)? = null }
@Composable fun PageKeys(go: (KeyEvent) -> Boolean) { val now by rememberUpdatedState(go); DisposableEffect(Unit) { val mine: (KeyEvent) -> Boolean = { now(it) }; Keys.page = mine; onDispose { if (Keys.page === mine) Keys.page = null } } }
/** The assignment or other thing the arrow keys have reached. */
object Picked_ { var id by mutableStateOf<String?>(null) }

val big = RoundedCornerShape(18.dp); val small = RoundedCornerShape(11.dp)
@Composable fun Modifier.sheet() = clip(big).background(hue.sheet).border(1.dp, hue.line, big)
@Composable fun Modifier.page() = clip(big).background(hue.page.copy(if (hue.dark) .86f else .9f)).border(1.dp, hue.line, big)
/** An outline under the pointer, and a stronger one on what the keys have chosen. */
@Composable fun Modifier.lit(on: Boolean = false, shape: Shape = small): Modifier { val s = remember { MutableInteractionSource() }; val over by s.collectIsHoveredAsState(); val a by animateFloatAsState(if (on) 1f else if (over) .45f else 0f); return hoverable(s).border(if (on) 2.dp else 1.dp, hue.accent.copy(a), shape) }

/** A page's big title and the line under it, with its buttons in line with the title. */
@Composable fun Title(title: String, line: String, size: Int = 40, end: @Composable RowScope.() -> Unit = {}) = Row(Modifier.fillMaxWidth().padding(bottom = 6.dp), Arrangement.spacedBy(10.dp)) {
    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { T(title, size, 700, title = true, lines = 1, fit = true, tight = -.02, modifier = Modifier.semantics { heading() }); if (line.isNotEmpty()) T(line, 15, color = hue.aside, lines = 2) }
    Row(Modifier.padding(top = (size * .2f).dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { end() } }
@Composable fun Panel(title: String, modifier: Modifier = Modifier, end: @Composable () -> Unit = {}, content: @Composable ColumnScope.() -> Unit) = Perch(title, modifier) { Column(Modifier.fillMaxWidth().sheet().padding(14.dp), Arrangement.spacedBy(10.dp)) {
    Row(Modifier.fillMaxWidth().heightIn(min = 24.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) { T(title, 17, 700, title = true, lines = 1, modifier = Modifier.padding(start = 4.dp).semantics { heading() }); end() }; content() } }
@Composable fun Quiet(text: String) = T(text, 13, color = hue.quiet, modifier = Modifier.padding(horizontal = 4.dp, vertical = 6.dp))

@Composable fun PillButton(text: String, enabled: Boolean = true, main: Boolean = false, tall: Dp = 36.dp, go: () -> Unit) = Box(Modifier.press(enabled = enabled, onClick = go).height(tall).then(if (main) Modifier.background(hue.accent, CircleShape) else Modifier.raised(CircleShape, 5.dp)).padding(horizontal = 15.dp), Alignment.Center) { T(text, 13, 600, if (main) hue.onAccent else hue.ink, lines = 1) }
@Composable fun RoundIcon(icon: String, label: String, enabled: Boolean = true, size: Dp = 36.dp, go: () -> Unit) = Box(Modifier.press(enabled = enabled, onClick = go).size(size).raised(CircleShape, 5.dp).semantics { contentDescription = label }, Alignment.Center) { Symbol(icon, size * .53f, hue.ink) }
/** A button that opens a menu: three dots, or a name with an arrow. */
@Composable fun MoreMenu(label: String, icon: String = "more_horiz", items: @Composable ColumnScope.(close: () -> Unit) -> Unit) { var open by remember { mutableStateOf(false) }; Box { RoundIcon(icon, label) { open = true }; Choices(open, { open = false }) { items { open = false } } } }
@Composable fun PillMenu(text: String, label: String, modifier: Modifier = Modifier, size: Int = 13, flat: Boolean = false, items: @Composable ColumnScope.(close: () -> Unit) -> Unit) { var open by remember { mutableStateOf(false) }
    Box(modifier, propagateMinConstraints = true) { Row(Modifier.press { open = true }.height(36.dp).then(if (flat) Modifier else Modifier.raised(CircleShape, 5.dp)).padding(start = if (flat) 2.dp else 15.dp, end = 9.dp).semantics { contentDescription = "$label, $text"; role = Role.DropdownList }, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) { T(text, size, if (size > 14) 700 else 500, lines = 1, modifier = Modifier.weight(1f, false)); Symbol("expand_more", 17.dp, hue.quiet) }
        Choices(open, { open = false }) { items { open = false } } } }
@Composable fun ClassMenu(only: String, set: (String) -> Unit) { val d = data; val h = hue; PillMenu(d.klass(only)?.name ?: "All classes", "Class", Modifier.widthIn(max = 210.dp)) { close -> Choice("All classes", on = only.isEmpty()) { close(); set("") }; MenuLine(); for (k in d.visibleClasses) Choice(k.name, on = k.id == only, dot = h.tint(k.color)) { close(); set(k.id) } } }
/** Words to look for. */
@Composable fun Finder(text: String, hint: String, modifier: Modifier = Modifier, set: (String) -> Unit) = Row(modifier.height(36.dp).background(hue.solid.copy(.9f), CircleShape).border(1.dp, hue.line, CircleShape).padding(horizontal = 12.dp), Arrangement.spacedBy(7.dp), Alignment.CenterVertically) { Symbol("search", 17.dp, hue.quiet); Entry(text, hint, Modifier.weight(1f), size = 13, bare = true, set = set); if (text.isNotEmpty()) Box(Modifier.press { set("") }.size(22.dp).semantics { contentDescription = "Clear" }, Alignment.Center) { Symbol("close", 14.dp, hue.quiet) } }

/** What's folded away, remembered on this PC. */
object Folds { private val all = mutableStateMapOf<String, Boolean>().apply { Prefs.text("folds")?.split("|")?.filter { it.isNotEmpty() }?.forEach { put(it, true) } }
    fun shut(key: String) = all[key] == true
    fun set(key: String, on: Boolean) { if (on) all[key] = true else all.remove(key); Prefs.put("folds", all.keys.joinToString("|")) } }
@Composable fun FoldHead(name: String, count: Int, shut: Boolean, color: Color? = null, size: Int = 17, modifier: Modifier = Modifier, toggle: () -> Unit) { val turn by animateFloatAsState(if (shut) 0f else 90f)
    Row(modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).clickable(remember { MutableInteractionSource() }, null, onClickLabel = if (shut) "Open" else "Fold", onClick = toggle).padding(horizontal = 4.dp, vertical = 2.dp).semantics(true) { heading() }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        if (color != null) Box(Modifier.size(if (size > 14) 11.dp else 9.dp).background(color, CircleShape)); T(name, size, if (size > 14) 700 else 600, if (size > 14) hue.ink else hue.quiet, lines = 1, title = size > 14, modifier = Modifier.weight(1f, false)); T("$count", 13, color = hue.quiet, digits = true); Symbol("chevron_right", 16.dp, hue.quiet, modifier = Modifier.rotate(turn)) } }

private fun ring(n: Nav, a: Assignment) { Picked_.id = a.id; n.over = Over.Work(a.id) }
private fun brief(t: String) = t.replace(Regex("\\s*AM$"), "a").replace(Regex("\\s*PM$"), "p")
/** One assignment on the week. `tight` is for narrow columns. */
@Composable fun WorkCard(a: Assignment, modifier: Modifier = Modifier, tight: Boolean = false, due: Boolean = false, back: Color = hue.row) { val k = data.klass(a.classId); val h = hue; val color = h.tint(k?.color); val part = a.effectiveProgress > 0 && !a.isDone; val time = Day.time(a.dueTime).orEmpty()
    val name = @Composable { T(a.title, if (tight) 11.5 else 13, 600, if (a.isDone) h.quiet else h.ink, strike = a.isDone, lines = if (tight) 5 else 3) }
    Box(modifier.fillMaxWidth().clip(small).background(back).padding(horizontal = if (tight) 7.dp else 11.dp, vertical = if (tight) 9.dp else 10.dp)) {
        if (tight) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { name(); Row(Modifier.offset(x = (-3).dp), Arrangement.spacedBy(3.dp), Alignment.CenterVertically) { WorkRing(a, color, 17.dp, DpSize(23.dp, 23.dp)); T(if (part) "${a.effectiveProgress}%" else brief(time), 11, color = h.quiet, digits = true, lines = 1, fit = true) } }
        else Row(Modifier.offset(x = (-3).dp), Arrangement.spacedBy(5.dp)) { Box(Modifier.offset(y = (-3).dp)) { WorkRing(a, color, 17.dp, DpSize(23.dp, 23.dp)) }; Column(verticalArrangement = Arrangement.spacedBy(2.dp)) { name(); if (k != null) T(k.name, 12, color = h.quiet, lines = 1)
            if (due) T("Due " + Day.format(a.dueDate, Day.SHORT), 12, color = if (a.dueDate < Day.today) h.late else h.quiet, lines = 1) else if (time.isNotEmpty()) T(time, 12, color = h.quiet, digits = true, lines = 1); if (part || a.work == WorkStatus.IN_PROGRESS) T(if (part) "${a.effectiveProgress}% done" else "Started", 12, color = h.quiet, digits = true, lines = 1) } } } }
/** Opens an assignment beside the pointer, and its menu on a right click. */
@Composable fun Modifier.opens(a: Assignment, key: String = a.id): Modifier { val n = nav; var menu by remember { mutableStateOf(false) }; if (menu) Box { WorkMenu(a) { menu = false } }
    return lit(Picked_.id == key).aside { menu = true }.clickable(remember { MutableInteractionSource() }, null, onClickLabel = "Open") { ring(n, a); Picked_.id = key } }
/** An assignment on one wide line. */
@Composable fun WideRow(a: Assignment, inClass: Boolean = false, dated: Boolean = false) { val k = data.klass(a.classId); val h = hue; val late = !a.isDone && a.dueDate < Day.today
    Box { Row(Modifier.fillMaxWidth().clip(small).background(h.row).opens(a).padding(start = 8.dp, end = 12.dp, top = 8.dp, bottom = 8.dp), Arrangement.spacedBy(7.dp), Alignment.CenterVertically) { WorkRing(a, h.tint(k?.color), 20.dp, DpSize(28.dp, 28.dp))
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(a.title, 13, 600, if (a.isDone) h.quiet else h.ink, lines = 2, strike = a.isDone); T(if (inClass) a.kind.label else k?.name ?: "", 12, color = h.quiet, lines = 1) }
        if (!a.isDone && (a.effectiveProgress > 0 || a.work == WorkStatus.IN_PROGRESS)) T(if (a.effectiveProgress > 0) "${a.effectiveProgress}%" else "Started", 12, color = h.quiet, digits = true, lines = 1)
        T(if (late) "Due " + Day.inline(a.dueDate) else if (dated) Day.pretty(a.dueDate) + (Day.time(a.dueTime)?.let { ", $it" } ?: "") else if (a.isDone) "Done" else if (a.dueDate != a.plannedDate) "Due " + Day.inline(a.dueDate) else Day.time(a.dueTime) ?: "Any time", 12, color = if (late) h.late else h.quiet, digits = true, lines = 1, align = androidx.compose.ui.text.style.TextAlign.End, modifier = Modifier.widthIn(min = 92.dp)) } } }
/** Moves it on: not started, in progress, done. */
fun step(a: Assignment) { val next = when (a.work) { WorkStatus.NOT_STARTED -> WorkStatus.IN_PROGRESS; WorkStatus.IN_PROGRESS -> WorkStatus.DONE; WorkStatus.DONE -> WorkStatus.NOT_STARTED }; store.act { setStatus(a.id, next) } }
/** How full a day is: a drop of ink for each thing in it. */
@Composable fun InkDots(all: List<Pair<Color, Boolean>>) { val shown = if (all.size > 7) all.take(6) else all; val mix = if (hue.dark) BlendMode.Screen else BlendMode.Multiply
    Row(Modifier.height(20.dp).clearAndSetSemantics { contentDescription = "${all.size} planned" }, Arrangement.spacedBy(5.dp), Alignment.CenterVertically) { Canvas(Modifier.size((if (shown.isEmpty()) 0 else 8 + 12 * shown.size).dp, 20.dp).graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }) { val r = 10.dp.toPx(); shown.forEachIndexed { i, (c, done) -> drawCircle(c.copy(if (done) .3f else .9f), r, Offset(r + i * 12.dp.toPx(), center.y), blendMode = mix) } }
        if (all.size > shown.size) T("+${all.size - shown.size}", 11, 600, hue.quiet) } }
/** A page that scrolls as one. */
@Composable fun Whole(scroll: ScrollState = rememberScrollState(), gap: Dp = 18.dp, content: @Composable ColumnScope.() -> Unit) = Column(Modifier.fillMaxSize().verticalScroll(scroll).padding(start = 26.dp, end = 26.dp, top = 16.dp, bottom = 26.dp + LocalFoot.current), Arrangement.spacedBy(gap), content = content)
/** Whose week or day it is, when someone in the family shares theirs. */
@Composable fun WhoseMenu() { val l = sharing; if (l.isNotEmpty()) Box(Modifier.width((85 * (l.size + 2)).coerceAtMost(460).dp)) { Snug { WhosePicker() } } }
