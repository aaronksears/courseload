package com.aaronksears.courseload.frost

import kotlinx.coroutines.delay
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.Day
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import com.aaronksears.courseload.RecordHint
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/** Starts a recording, and shows the one that's going. The recorder itself is the same in both styles (Recorder.kt). */
@Composable fun RecordPage(close: () -> Unit) {
    val rec by Recorder.state.collectAsState(); val up by Uploader.state.collectAsState(); val n = nav; val host = LocalHost.current; val looks = Planner.looks; val h = hue; val klass = data.classes.firstOrNull { it.name == rec.target?.className }; var dark by remember { mutableStateOf(false) }; var was by remember { mutableStateOf(rec.active) }
    LaunchedEffect(rec.active) { if (rec.active && !was && device.flag("startDark", false)) dark = true; was = rec.active }
    LaunchedEffect(Unit) { launch(Dispatchers.IO) { runCatching { Session.refresh() } } }
    Box(Modifier.fillMaxSize().clickable(remember { MutableInteractionSource() }, null) {}) {
        Background(remember(h, klass) { Inks.make(h.dark, TimeOfDay.at(java.time.LocalTime.now().hour), h.palette, klass?.color) }, looks.backdrop, looks.tune(h.dark), false)
        Column(Modifier.fillMaxSize().systemBarsPadding().imePadding().padding(horizontal = 16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Row(Modifier.fillMaxWidth().padding(top = 6.dp)) { Round("keyboard_arrow_down", if (rec.active) "Back to the app. It keeps recording" else "Close", onClick = close); if (rec.active) { Spacer(Modifier.weight(1f)); Round("dark_mode", "Dark screen") { dark = true } } }
            if (rec.active) Live(rec, klass) else Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).widthIn(max = 620.dp).padding(top = 14.dp, bottom = 24.dp), Arrangement.spacedBy(18.dp)) {
                Head("Record", Day.format(Day.today, Day.FULL)); rec.notice?.let { Trouble(it) }; rec.saved?.let { Saved(it) { path -> n.recording = false; n.open(path) } }
                Start(n.hint)
                if (!host.batteryOk()) Sheet(pad = 16.dp, gap = 10.dp) { T("Long recordings", 17, 600); T("Stops Android from cutting off a long lecture.", 15, color = h.quiet); Push("Allow long recordings", "battery_charging_full", modifier = Modifier.fillMaxWidth()) { host.askBattery() }; if (Build.MANUFACTURER.equals("samsung", true)) T("Also add CourseLoad in Settings > Battery > Background usage limits > Never auto sleeping apps.", 14, color = h.quiet) }
                if (up.waiting > 0) Sheet(pad = 14.dp) { Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Symbol("cloud_upload", 24.dp, h.accent); Column(Modifier.weight(1f)) { T(if (up.waiting == 1) "1 recording to upload" else "${up.waiting} recordings to upload", 16, 600); T(up.text.ifEmpty { "%.1f MB to send".format(up.bytes / 1048576.0) }, 14, color = h.quiet) }; Push("Retry", small = true) { Uploader.kick() } } }
            }
        }
    }
    if (dark) DarkRoom(rec) { dark = false }
}

/** A nearly black screen for class: dim, with a big mark button, and the brightness all the way down. Hold to leave, so a brush of the hand doesn't. */
@Composable private fun DarkRoom(rec: RecorderState, leave: () -> Unit) {
    val red = Color(0xFFB34536); val scope = rememberCoroutineScope(); val haptic = LocalHapticFeedback.current; var flash by remember { mutableStateOf(false) }; var held by remember { mutableStateOf(false) }; val window = androidx.activity.compose.LocalActivity.current?.window; val on = rec.phase == Phase.RECORDING
    LaunchedEffect(rec.active) { if (!rec.active) leave() }; androidx.activity.compose.BackHandler {}
    DisposableEffect(window) { val w = window ?: return@DisposableEffect onDispose {}; val before = w.attributes.screenBrightness; val bars = androidx.core.view.WindowCompat.getInsetsController(w, w.decorView); fun light(v: Float) { w.attributes = w.attributes.apply { screenBrightness = v } }
        light(0f); bars.hide(androidx.core.view.WindowInsetsCompat.Type.systemBars()); onDispose { light(before); bars.show(androidx.core.view.WindowInsetsCompat.Type.systemBars()) } }
    Column(Modifier.fillMaxSize().background(Color.Black).clickable(remember { MutableInteractionSource() }, null) {}.safeDrawingPadding().padding(24.dp), Arrangement.spacedBy(24.dp), Alignment.CenterHorizontally) { Spacer(Modifier.weight(1f))
        Capped(1f) { T(clock(rec.elapsed), 54, 400, red, digits = true, lines = 1) }
        Row(Modifier.width(140.dp).height(18.dp).clearAndSetSemantics {}, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) { for (l in rec.levels.takeLast(16)) Box(Modifier.weight(1f).height((18 * l.coerceIn(.12f, 1f)).dp).background(red.copy(.7f), CircleShape)) }
        if (!on) T(if (rec.phase == Phase.PAUSED) "Paused" else "Waiting for the microphone", 14, color = red); Spacer(Modifier.weight(1f))
        Column(Modifier.press { haptic.performHapticFeedback(HapticFeedbackType.Confirm); scope.launch(Dispatchers.IO) { Recorder.mark() }; flash = true; scope.launch { delay(400); flash = false } }.size(220.dp, 150.dp).background(red.copy(if (flash) .3f else .1f), RoundedCornerShape(28.dp)), Arrangement.spacedBy(8.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) { Symbol("star", 36.dp, red, true); T(if (rec.marks == 0) "Mark this" else "Marked ${rec.marks}", 15, color = red) }
        Row(horizontalArrangement = Arrangement.spacedBy(36.dp), verticalAlignment = Alignment.CenterVertically) { val paused = rec.phase == Phase.PAUSED; Box(Modifier.press { if (paused) Recorder.resume() else Recorder.pause() }.size(54.dp).semantics { contentDescription = if (paused) "Go on recording" else "Pause" }, Alignment.Center) { Symbol(if (paused) "play_arrow" else "pause", 28.dp, red, true) }
            Box(Modifier.pointerInput(Unit) { awaitEachGesture { awaitFirstDown(); held = true; val up = withTimeoutOrNull(800) { waitForUpOrCancellation(); true }; held = false; if (up == null) leave() } }.semantics { role = Role.Button; onClick("Leave the dark screen") { leave(); true } }.heightIn(min = 54.dp).background(red.copy(if (held) .3f else .1f), CircleShape).padding(horizontal = 22.dp), Alignment.Center) { T(if (held) "Keep holding" else "Hold to exit", 14, color = red) } } }
}

@Composable private fun Start(hint: RecordHint?) {
    val c = LocalContext.current; val h = hue; val d by Session.data.collectAsState(); val classes = remember(d) { d.classes.filter { !it.archived } }; val now = minute(30_000); val today = now.toLocalDate(); val meeting = Schedule.classMeeting(now, classes)
    var chosen by remember(hint) { mutableStateOf(hint?.classId) } // null follows the timetable, "" is no class
    var kind by remember { mutableStateOf("lecture") }; var typed by remember(hint) { mutableStateOf(hint?.title?.takeIf { hint.recordingId == null }) }; var menu by remember { mutableStateOf("") }; var error by remember { mutableStateOf<String?>(null) }
    val id = chosen ?: meeting?.id ?: ""; val k = classes.firstOrNull { it.id == id }
    val same = buildList { hint?.recordingId?.let { add(RecordingInfo(it, hint.classId, hint.title ?: "this recording", "")) }; addAll(d.recordings.filter { it.date == today.toString() && (it.classId ?: "") == id && it.id != hint?.recordingId }) }
    var into by remember(hint, id) { mutableStateOf(hint?.recordingId?.takeIf { hint.classId == null || hint.classId == id }) }; val old = same.firstOrNull { it.id == into }; val title = typed ?: Schedule.title(k, kind, d.terms, today)
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        val t = title.trim().ifEmpty { Schedule.title(k, kind, d.terms, today) }; val name = k?.name ?: "No class"
        error = try { Recorder.start(c, if (old != null) Target(old.id, null, old.title, name, k?.color) else Target(null, NewRecording(k?.id, t, kind, today.toString()), t, name, k?.color)); null } catch (e: IllegalStateException) { e.message }
    }
    @Composable fun Pick(label: String, value: String, key: String, dot: Color?, options: List<Pair<String, String>>, on: String, set: (String) -> Unit) = Line(label) { Box(Modifier.weight(2f), Alignment.CenterEnd) { Row(Modifier.press { menu = key }.heightIn(min = 44.dp).semantics { role = Role.DropdownList }, Arrangement.spacedBy(7.dp), Alignment.CenterVertically) { if (dot != null) Box(Modifier.size(10.dp).background(dot, CircleShape)); T(value, 16, 600, lines = 1, modifier = Modifier.weight(1f, false)); Symbol("expand_more", 20.dp, h.quiet) }
        Choices(menu == key, { menu = "" }) { for ((i, s) in options) Choice(s, on = i == on, dot = if (key == "class") h.tint(classes.firstOrNull { it.id == i }?.color).takeIf { i.isNotEmpty() } else null) { menu = ""; set(i) } } } }
    Sheet { Pick("Class", k?.name ?: "No class", "class", k?.let { h.tint(it.color) }, classes.map { it.id to it.name } + ("" to "No class"), id) { chosen = it }
        if (same.isNotEmpty()) { Hairline(16.dp); Pick("Save to", old?.let { "Add to ${it.title}" } ?: "A new recording", "into", null, listOf("" to "A new recording") + same.map { it.id to "Add to ${it.title}" }, into ?: "") { into = it.ifEmpty { null } } } }
    if (old == null) { Segmented(listOf("lecture" to "Lecture", "review" to "Review", "other" to "Other"), kind, Modifier.fillMaxWidth()) { kind = it; typed = null }
        Labeled("Title") { Entry(title, "Title", Modifier.fillMaxWidth().onFocusChanged { if (it.isFocused && typed == null) typed = title }, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) { typed = it } } }
    error?.let { Trouble(it) }
    // Notifications are asked for too, for the lock-screen controls. Recording works without them.
    Push("Start recording", "mic", Push_.RECORD, Modifier.fillMaxWidth()) { ask.launch(if (Build.VERSION.SDK_INT >= 33) arrayOf(Manifest.permission.RECORD_AUDIO, Manifest.permission.POST_NOTIFICATIONS) else arrayOf(Manifest.permission.RECORD_AUDIO)) }
}

@Composable private fun ColumnScope.Live(rec: RecorderState, klass: com.aaronksears.courseload.core.Klass?) {
    val h = hue; val scope = rememberCoroutineScope(); val haptic = LocalHapticFeedback.current; var stopping by remember { mutableStateOf(false) }; val on = rec.phase == Phase.RECORDING; val tint = if (on) h.tint(klass?.color ?: rec.target?.color) else h.quiet
    Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()), Arrangement.Center, Alignment.CenterHorizontally) {
        if (klass != null) Tile(klass, 58.dp); Spacer(Modifier.height(14.dp)); T(rec.target?.className ?: "", 21, 700, align = TextAlign.Center); T(rec.target?.title ?: "", 16, color = h.quiet, align = TextAlign.Center, lines = 2); Spacer(Modifier.height(24.dp))
        Capped(1f) { T(clock(rec.elapsed), 76, 700, if (on) h.ink else h.quiet, digits = true, lines = 1, fit = true, align = TextAlign.Center) }
        Row(Modifier.padding(top = 10.dp).fillMaxWidth().widthIn(max = 420.dp).height(56.dp).clearAndSetSemantics {}, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) { for (l in rec.levels) Box(Modifier.weight(1f).height((56 * l.coerceIn(.08f, 1f)).dp).background(tint.copy(.35f + .65f * l.coerceIn(0f, 1f)), CircleShape)) }
        Row(Modifier.padding(top = 14.dp).panel().padding(horizontal = 6.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Pulse(on); T(when (rec.phase) { Phase.PAUSED -> "Paused"; Phase.INTERRUPTED -> "Waiting for the microphone"; else -> "Recording" }, 15, 500, if (on) h.late else h.quiet) }
        rec.notice?.let { Box(Modifier.padding(top = 10.dp)) { Trouble(it) } }; if (rec.marks > 0) Row(Modifier.padding(top = 16.dp), Arrangement.spacedBy(7.dp), Alignment.CenterVertically) { Symbol("star", 19.dp, h.accent, true); T(if (rec.marks == 1) "1 marked moment" else "${rec.marks} marked moments", 15, 500) }
    }
    Row(Modifier.fillMaxWidth().widthIn(max = 460.dp).padding(bottom = 22.dp, top = 12.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        val paused = rec.phase == Phase.PAUSED; Round(if (paused) "play_arrow" else "pause", if (paused) "Go on recording" else "Pause", color = h.ink, size = 60.dp, fill = true) { if (paused) Recorder.resume() else Recorder.pause() }
        Push("Mark this", "star", Push_.MAIN, Modifier.weight(1f).heightIn(min = 60.dp)) { haptic.performHapticFeedback(HapticFeedbackType.Confirm); scope.launch(Dispatchers.IO) { Recorder.mark() } }
        Round("stop", "Stop and save", color = h.late, size = 60.dp, fill = true) { stopping = true }
    }
    if (stopping) Ask("Stop recording?", close = { stopping = false }) { Push("Stop and save", kind = Push_.RECORD, modifier = Modifier.fillMaxWidth()) { stopping = false; scope.launch(Dispatchers.IO) { Recorder.stop() } }; Push("Keep recording", modifier = Modifier.fillMaxWidth()) { stopping = false } }
}

@Composable private fun Saved(j: PartJournal, open: (String) -> Unit) { val done by Uploader.done.collectAsState(); val id = done[j.id]
    Sheet(pad = 14.dp) { Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Symbol("check_circle", 26.dp, hue.accent, true); Column(Modifier.weight(1f)) { T("Saved ${clock(j.durationSec)}", 17, 600); T("${j.target.title}, ${j.target.className}. " + if (id == null) "Uploads when you're online." else "Uploaded.", 14, color = hue.quiet) }; if (id != null) Push("Open", small = true) { Recorder.dismissSaved(); open("/recordings/$id") }; X("Dismiss") { Recorder.dismissSaved() } } } }
