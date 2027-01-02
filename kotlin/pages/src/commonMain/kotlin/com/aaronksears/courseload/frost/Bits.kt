@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)

package com.aaronksears.courseload.frost

import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.isSecondaryPressed
import androidx.compose.ui.composed
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.launch

val store get() = device.store
val LocalData = staticCompositionLocalOf { Data() }
val data: Data @Composable @ReadOnlyComposable get() = LocalData.current

/** Text in tight places grows with the phone's text size only this far. */
@Composable fun Capped(most: Float = 1.25f, content: @Composable () -> Unit) { val d = LocalDensity.current; CompositionLocalProvider(LocalDensity provides Density(d.density, minOf(d.fontScale, most)), content = content) }
val large: Boolean @Composable @ReadOnlyComposable get() = LocalDensity.current.fontScale >= 1.45f

/** Material's own pieces (sheets, menus, date pickers) in this style's colors and letters. */
@Composable fun Dress(content: @Composable () -> Unit) {
    val h = hue; val f = LocalFaces.current.text; val base = if (h.dark) darkColorScheme() else lightColorScheme(); val t = Typography()
    val type = remember(f) { Typography(t.displayLarge.copy(fontFamily = f), t.displayMedium.copy(fontFamily = f), t.displaySmall.copy(fontFamily = f), t.headlineLarge.copy(fontFamily = f), t.headlineMedium.copy(fontFamily = f), t.headlineSmall.copy(fontFamily = f), t.titleLarge.copy(fontFamily = f), t.titleMedium.copy(fontFamily = f), t.titleSmall.copy(fontFamily = f), t.bodyLarge.copy(fontFamily = f), t.bodyMedium.copy(fontFamily = f), t.bodySmall.copy(fontFamily = f), t.labelLarge.copy(fontFamily = f), t.labelMedium.copy(fontFamily = f), t.labelSmall.copy(fontFamily = f)) }
    MaterialTheme(base.copy(primary = h.accent, onPrimary = h.onAccent, primaryContainer = h.chosen, onPrimaryContainer = h.onChosen, secondaryContainer = h.accent.copy(.18f), onSecondaryContainer = h.onChosen, tertiaryContainer = h.accent.copy(.18f), onTertiaryContainer = h.onChosen, surface = h.page, onSurface = h.ink, onSurfaceVariant = h.quiet, surfaceContainer = h.solid, surfaceContainerLow = h.page, surfaceContainerHigh = h.solid, surfaceContainerHighest = h.ink.copy(.08f), background = h.page, onBackground = h.ink, error = h.late, outline = h.quiet, outlineVariant = h.line), typography = type, content = content)
}

/** A sheet that comes up from the bottom. Half the screen first unless it's `tall`. */
@Composable fun Up(close: () -> Unit, tall: Boolean = false, scrim: Boolean = true, content: @Composable ColumnScope.(hide: (() -> Unit) -> Unit) -> Unit) {
    if (desk && LocalInline.current) return CompositionLocalProvider(LocalInline provides false) { Column(Modifier.padding(top = 12.dp)) { content { then -> close(); then() } } }
    if (desk) return Card(close, content)
    val s = rememberModalBottomSheetState(skipPartiallyExpanded = tall); val scope = rememberCoroutineScope()
    val hide: (() -> Unit) -> Unit = { then -> scope.launch { try { s.hide() } finally { close(); then() } }; Unit }
    ModalBottomSheet(close, sheetState = s, sheetMaxWidth = 640.dp, shape = RoundedCornerShape(topStart = 30.dp, topEnd = 30.dp), containerColor = hue.page, contentColor = hue.ink, scrimColor = if (scrim) Color.Black.copy(if (hue.dark) .5f else .28f) else Color.Transparent,
        contentWindowInsets = { BottomSheetDefaults.modalWindowInsets.only(WindowInsetsSides.Top) },
        dragHandle = { Box(Modifier.padding(top = 10.dp, bottom = 6.dp).size(38.dp, 5.dp).background(hue.ink.copy(.2f), CircleShape)) }) { Box { Column { content(hide) }; Toast(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 12.dp)) } }
}
/** Where a PC's sheet opens from: the spot you clicked, or the middle of the window. In the window's pixels. */
class Anchor(val at: androidx.compose.ui.geometry.Offset?, val wide: Dp = 470.dp, /** Under the spot, ending at it: for the buttons at the top right. */ val below: Boolean = false)
/** On a PC, a sheet can be part of the page instead of a window over it. */
val LocalInline = compositionLocalOf { false }
val LocalAnchor = compositionLocalOf { Anchor(null) }
/** What Esc closes on a PC, the newest first. */
object Escape { private val all = ArrayList<() -> Unit>(); fun go(): Boolean { val f = all.lastOrNull() ?: return false; f(); return true }
    @Composable fun Closes(close: () -> Unit) { val now by rememberUpdatedState(close); DisposableEffect(Unit) { val f = { now() }; all += f; onDispose { all -= f } } } }
@Composable private fun Card(close: () -> Unit, content: @Composable ColumnScope.(hide: (() -> Unit) -> Unit) -> Unit) { val a = LocalAnchor.current; val shape = RoundedCornerShape(26.dp); val h = hue
    Escape.Closes(close); val hide: (() -> Unit) -> Unit = { then -> close(); then() }
    val card = @Composable { most: Dp -> Snug { CompositionLocalProvider(LocalAnchor provides Anchor(null)) { Box(Modifier.width(a.wide).heightIn(max = most).dropShadow(shape, androidx.compose.ui.graphics.shadow.Shadow(34.dp, Color.Black, offset = DpOffset(0.dp, 12.dp), alpha = if (h.dark) .5f else .22f)).clip(shape).background(h.page).border(1.dp, h.line, shape)) { Column(Modifier.padding(top = 16.dp)) { content(hide) }; Toast(Modifier.align(Alignment.BottomCenter).padding(bottom = 12.dp)) } } } }
    val tall = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() }
    if (a.at == null) androidx.compose.ui.window.Dialog(close, androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false)) { card(tall * .9f) }
    else androidx.compose.ui.window.Popup(remember(a) { Beside(a.at, a.below) }, close, androidx.compose.ui.window.PopupProperties(focusable = true)) { Box(Modifier.padding(14.dp)) { card(minOf(tall * .86f, 720.dp)) } }
}
/** To the right of the pointer if there's room, otherwise to its left, and always inside the window. */
private class Beside(val at: androidx.compose.ui.geometry.Offset, val below: Boolean) : androidx.compose.ui.window.PopupPositionProvider {
    override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize): IntOffset { val w = popupContentSize.width; val x = at.x.toInt(); val right = x + 10; if (below) return IntOffset((x - w).coerceIn(0, maxOf(0, windowSize.width - w)), at.y.toInt().coerceIn(0, maxOf(0, windowSize.height - popupContentSize.height)))
        return IntOffset((if (right + w <= windowSize.width) right else x - 10 - w).coerceIn(0, maxOf(0, windowSize.width - w)), (at.y.toInt() - popupContentSize.height / 4).coerceIn(0, maxOf(0, windowSize.height - popupContentSize.height))) }
}
/** A right click, which does what holding does on a phone. */
fun Modifier.aside(go: (() -> Unit)?): Modifier = if (go == null) this else composed { val act by rememberUpdatedState(go); pointerInput(Unit) { awaitPointerEventScope { while (true) { val e = awaitPointerEvent(); if (e.type == androidx.compose.ui.input.pointer.PointerEventType.Press && e.buttons.isSecondaryPressed) { e.changes.forEach { it.consume() }; act() } } } } }

/** A sheet's own top line: close or cancel, its name, and what it's for. */
@Composable fun SheetBar(title: String, left: @Composable () -> Unit, right: @Composable () -> Unit = {}) = Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(bottom = 12.dp).heightIn(min = 46.dp)) { CompositionLocalProvider(LocalFirm provides true) {
    Box(Modifier.align(Alignment.CenterStart)) { left() }; T(title, 17, 600, lines = 1, align = TextAlign.Center, title = true, fit = true, modifier = Modifier.align(Alignment.Center).padding(horizontal = 84.dp)); Box(Modifier.align(Alignment.CenterEnd)) { right() } } }

/** A menu that opens where you touched. */
@Composable fun Choices(open: Boolean, close: () -> Unit, content: @Composable ColumnScope.() -> Unit) = DropdownMenu(open, close, shape = RoundedCornerShape(20.dp), containerColor = hue.solid, shadowElevation = 10.dp, border = BorderStroke(1.dp, hue.line)) { Escape.Closes(close); Snug { Column { content() } } }
@Composable fun Choice(text: String, icon: String? = null, on: Boolean = false, bad: Boolean = false, dot: Color? = null, more: Boolean = false, pick: () -> Unit) =
    DropdownMenuItem({ T(text, if (desk) 15 else 16, if (on) 600 else 400, if (bad) hue.late else hue.ink) }, pick, Modifier.widthIn(min = 210.dp).heightIn(min = if (desk) 38.dp else 48.dp).semantics { if (on) selected = true },
        leadingIcon = if (dot != null) ({ Box(Modifier.size(12.dp).background(dot, CircleShape)) }) else if (icon != null) ({ Symbol(icon, 22.dp, if (bad) hue.late else hue.accent) }) else null, trailingIcon = if (on) ({ Symbol("check", 20.dp, hue.accent) }) else if (more) ({ Symbol("chevron_right", 20.dp, hue.quiet) }) else null)
@Composable fun MenuLine() = Box(Modifier.padding(vertical = 6.dp).fillMaxWidth().height(1.dp).background(hue.line))

@Composable fun Ask(title: String, text: String? = null, close: () -> Unit, buttons: @Composable ColumnScope.() -> Unit) = BasicAlertDialog(close) { Escape.Closes(close); Snug {
    Column(Modifier.widthIn(max = 380.dp).background(hue.page, RoundedCornerShape(30.dp)).verticalScroll(rememberScrollState()).padding(22.dp), Arrangement.spacedBy(10.dp)) { T(title, 20, 700, title = true); if (text != null) T(text, 15, color = hue.quiet); Spacer(Modifier.height(4.dp)); buttons() } } }

@Composable fun PickDate(day: String?, close: () -> Unit, pick: (String) -> Unit) {
    val s = rememberDatePickerState((Day.date(day ?: Day.today) ?: java.time.LocalDate.now()).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
    Escape.Closes(close); DatePickerDialog(close, { Push("Done", kind = Push_.MAIN, modifier = Modifier.padding(end = 8.dp, bottom = 8.dp), small = true) { s.selectedDateMillis?.let { pick(Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().toString()) }; close() } }, dismissButton = { Link("Cancel", close) }, shape = RoundedCornerShape(30.dp), colors = DatePickerDefaults.colors(containerColor = hue.page)) { DatePicker(s, showModeToggle = true, title = null, colors = DatePickerDefaults.colors(containerColor = hue.page)) }
}
@Composable fun PickTime(time: String?, close: () -> Unit, pick: (String) -> Unit) {
    val m = BlockTime.minutes(time) ?: (23 * 60 + 59); val s = rememberTimePickerState(m / 60 % 24, m % 60, device.clock24); var typed by remember { mutableStateOf(false) }
    BasicAlertDialog(close) { Escape.Closes(close); Column(Modifier.background(hue.page, RoundedCornerShape(30.dp)).verticalScroll(rememberScrollState()).padding(22.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        if (typed) TimeInput(s) else TimePicker(s)
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) { Link(if (typed) "Clock" else "Type it") { typed = !typed }; Spacer(Modifier.weight(1f)); Link("Cancel", close); Spacer(Modifier.width(12.dp)); Push("Done", kind = Push_.MAIN, small = true) { pick(BlockTime.hhmm(s.hour * 60 + s.minute)); close() } } } }
}

/** A row that scrolls sideways, all the way to the edges of the screen. */
@Composable fun Sideways(gap: Dp, edge: Dp = 16.dp, content: @Composable RowScope.() -> Unit) = Row(Modifier.layout { m, c -> val e = edge.roundToPx(); val p = m.measure(c.copy(minWidth = c.maxWidth + e * 2, maxWidth = c.maxWidth + e * 2)); layout(c.maxWidth, p.height) { p.place(-e, 0) } }.horizontalScroll(rememberScrollState()).padding(horizontal = edge), Arrangement.spacedBy(gap), content = content)

/** A label on the left and something to tap on the right. */
@Composable fun Line(label: String, modifier: Modifier = Modifier, end: @Composable RowScope.() -> Unit) = Row(modifier.fillMaxWidth().heightIn(min = 54.dp).padding(start = 16.dp, end = 12.dp), verticalAlignment = Alignment.CenterVertically) { T(label, modifier = Modifier.weight(1f).padding(end = 10.dp)); end() }
@Composable fun Value(text: String, empty: Boolean = false, label: String? = null, tap: () -> Unit) = Box(Modifier.press(onClick = tap).minimumInteractive().background(hue.accent.copy(.1f), CircleShape).heightIn(min = 38.dp).padding(horizontal = 14.dp, vertical = 6.dp).semantics { if (label != null) contentDescription = "$label, $text" }, Alignment.Center) { T(text, 15, if (empty) 500 else 600, hue.onChosen, lines = 1, digits = true) }
@Composable fun DateLine(label: String, day: String?, clear: Boolean = false, set: (String?) -> Unit) { var open by remember { mutableStateOf(false) }
    Line(label) { Value(day?.let(Day::pretty) ?: "Add", day == null, label) { open = true }; if (clear && day != null) X("Clear $label") { set(null) } }; if (open) PickDate(day, { open = false }) { set(it) } }
@Composable fun X(label: String, size: Dp = 40.dp, tap: () -> Unit) = Box(Modifier.press(onClick = tap).size(size, 44.dp).semantics { contentDescription = label }, Alignment.Center) { Symbol("close", 20.dp, hue.quiet) }
@Composable fun Labeled(label: String, content: @Composable () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { T(label, 14, 600, hue.quiet, Modifier.padding(start = 4.dp)); content() }
@Composable fun Wrap(content: @Composable () -> Unit) = FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { content() }
@Composable fun Trouble(text: String) = Row(Modifier.semantics(true) { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Symbol("warning", 20.dp, hue.late, true); T(text, 15, 500, hue.late) }

/** One assignment on a line. Tap it to open it, hold it for more, or on Week hold and drag it to another day. */
@Composable fun WorkRow(a: Assignment, dated: Boolean = false, planned: Boolean = false, inClass: Boolean = false, end: (@Composable () -> Unit)? = null) {
    val n = nav; val k = data.klass(a.classId); val today = Day.today; val late = !a.isDone && a.dueDate < today; val h = hue; val color = h.tint(k?.color); var menu by remember { mutableStateOf(false) }; val haptic = LocalHapticFeedback.current; val carrying = LocalCarry.current != null
    val right = if (late || dated) Day.pretty(a.dueDate) else if (a.dueDate != a.plannedDate) "Due " + Day.inline(a.dueDate) else Day.time(a.dueTime) ?: "Any time"
    val more = if (a.isDone) null else if (a.effectiveProgress > 0) "${a.effectiveProgress}%" else if (a.work == WorkStatus.IN_PROGRESS) "Started" else null
    val under = if (end == null) (if (inClass) a.kind.label else k?.name ?: "") else if (planned && a.plannedDate != a.dueDate && a.plannedDate >= today) "Planned ${Day.format(a.plannedDate, "EEE")}, due ${Day.format(a.dueDate, Day.SHORT)}" else "Due " + Day.inline(a.dueDate)
    Row(Modifier.fillMaxWidth().padding(end = 14.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.weight(1f).carried(a.id, a.title, color), verticalAlignment = Alignment.CenterVertically) {
            WorkRing(a, color)
            Row(Modifier.weight(1f).aside { menu = true }.combinedClickable(onLongClickLabel = "More", onLongClick = if (carrying) null else ({ haptic.performHapticFeedback(HapticFeedbackType.LongPress); menu = true })) { n.over = Over.Work(a.id) }.heightIn(min = 62.dp).padding(vertical = 9.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(a.title, 16, 600, if (a.isDone) h.quiet else h.ink, lines = 2, strike = a.isDone); T(under, 14, color = if (end != null && late) h.late else h.quiet, lines = 1)
                    if (large && end == null) T(listOfNotNull(right, more).joinToString(", "), 14, color = if (late) h.late else h.quiet) }
                if (!large && end == null) Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(2.dp)) { T(right, 14, color = if (late) h.late else h.quiet, lines = 1, digits = true); if (more != null) T(more, 14, color = h.quiet, lines = 1, digits = true) }
                if (menu) WorkMenu(a) { menu = false }
            }
        }
        if (end != null) { Spacer(Modifier.width(8.dp)); end() }
    }
}
@Composable fun WorkRing(a: Assignment, color: Color, size: Dp = 26.dp, room: DpSize = DpSize(54.dp, 54.dp)) { val ink = hue.tint(data.klass(a.classId)?.color); val party = LocalParty.current
    Ring(a, color, size, room) { next, at -> party.touched = at; party.time = System.currentTimeMillis(); if (next == WorkStatus.DONE) drops.tryEmit(Drop(at, ink)); store.act { setStatus(a.id, next) } } }
/** The circle that was tapped last, where a celebration starts. */
class Touched { var touched: androidx.compose.ui.geometry.Offset? = null; var time = 0L }
val LocalParty = staticCompositionLocalOf { Touched() }

@Composable fun WorkMenu(a: Assignment, close: () -> Unit) { val n = nav; var days by remember { mutableStateOf(false) }
    Choices(true, close) {
        if (days) { for (i in 0..6) { val d = Day.add(i, Day.today); Choice(if (i < 2) Day.pretty(d) else Day.format(d, "EEEE, MMM d"), on = a.plannedDate == d) { close(); WeekPlan.move(a, d)?.let { store.act { update(a.id, it) } } } }
            if (a.scheduledDate != null) { MenuLine(); Choice("The Day It's Due") { close(); WeekPlan.move(a, null)?.let { store.act { update(a.id, it) } } } }
        } else { Choice("Open", "open_in_new") { close(); n.over = Over.Work(a.id) }; MenuLine(); for (s in WorkStatus.entries) Choice(s.label, on = a.work == s) { close(); store.act { setStatus(a.id, s) } }; MenuLine(); Choice("Do It On", "event", more = true) { days = true } }
    }
}

@Composable fun Tick(on: Boolean, label: String, room: DpSize = DpSize(54.dp, 52.dp), tap: () -> Unit) = Box(Modifier.size(room).clickable(remember { MutableInteractionSource() }, null, role = Role.Checkbox, onClick = tap).semantics { contentDescription = label; stateDescription = if (on) "Done" else "Not done" }, Alignment.Center) {
    val s = RoundedCornerShape(7.dp); Box(Modifier.size(23.dp).background(if (on) hue.accent else Color.Transparent, s).border(2.dp, if (on) hue.accent else hue.quiet, s), Alignment.Center) { if (on) Symbol("check", 17.dp, hue.onAccent, true) } }

/** To-dos with a line to add one. */
@Composable fun Todos(list: List<Todo>, day: String?, dated: Boolean = false) {
    var editing by remember { mutableStateOf<Todo?>(null) }; var text by remember { mutableStateOf("") }; val h = hue; val focus = remember { FocusRequester() }; val haptic = LocalHapticFeedback.current
    Sheet {
        for (t in list) key(t.id) { Row(Modifier.fillMaxWidth().padding(end = 14.dp).carried(t.dragId, t.title), verticalAlignment = Alignment.CenterVertically) {
            Tick(t.isDone, t.title) { if (!t.isDone) haptic.performHapticFeedback(HapticFeedbackType.Confirm); store.act { updateTodo(t.id, patch("status" to if (t.isDone) "not_started" else "done")) } }
            Row(Modifier.weight(1f).clickable { editing = t }.heightIn(min = 52.dp).padding(vertical = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { T(t.title, color = if (t.isDone) h.quiet else h.ink, strike = t.isDone, modifier = Modifier.weight(1f)); if (dated && t.date != null) T(Day.pretty(t.date!!), 14, color = if (t.isLate) h.late else h.quiet) } }
            Hairline() }
        Row(Modifier.fillMaxWidth().clickable(remember { MutableInteractionSource() }, null) { focus.requestFocus() }.heightIn(min = 52.dp).padding(end = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.width(54.dp), Alignment.Center) { Symbol("add", 23.dp, h.accent) }
            Entry(text, "Add a to-do", Modifier.weight(1f).focusRequester(focus), bare = true, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done), actions = KeyboardActions { val t = text.trim(); if (t.isNotEmpty()) { text = ""; store.act { if (createTodo(t, day) == null && text.isEmpty()) text = t } } }) { text = it } }
    }
    editing?.let { TodoSheet(it) { editing = null } }
}
@Composable fun Go(text: String, end: String = "", tap: () -> Unit) = Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(hue.row).clickable(onClick = tap).heightIn(min = 56.dp).padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { T(text, 16, 600, modifier = Modifier.weight(1f)); T(end, 16, color = hue.quiet); Symbol("chevron_right", 20.dp, hue.quiet) }
