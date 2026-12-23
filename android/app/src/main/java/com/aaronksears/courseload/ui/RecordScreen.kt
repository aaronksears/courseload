package com.aaronksears.courseload.ui

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.aaronksears.courseload.*
import com.aaronksears.courseload.R
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter

/** What a Record button on a web page asked for. */
data class RecordHint(val classId: String?, val recordingId: String?, val title: String?)

@Composable fun RecordScreen(hint: RecordHint?, batteryOk: Boolean, onBattery: () -> Unit, onOpen: (String) -> Unit) {
    val rec by Recorder.state.collectAsState()
    val up by Uploader.state.collectAsState()
    Box(Modifier.fillMaxSize().background(pal.paper), contentAlignment = Alignment.TopCenter) {
        Column(Modifier.widthIn(max = 620.dp).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 20.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Column {
                Small(LocalDate.now().format(DateTimeFormatter.ofPattern("EEEE, MMMM d")))
                Title(if (rec.active) "Recording" else "Record")
            }
            if (rec.active) Live(rec) else {
                rec.notice?.let { Problem(it) }
                rec.saved?.let { Saved(it, onOpen) }
                Start(hint)
                if (!batteryOk) Battery(onBattery)
            }
            if (up.waiting > 0) Uploads(up)
        }
    }
}

@Composable private fun Start(hint: RecordHint?) {
    val context = LocalContext.current
    val data by Session.data.collectAsState()
    val classes = remember(data) { data.classes.filter { !it.archived } }
    var now by remember { mutableStateOf(LocalDateTime.now()) }
    LaunchedEffect(Unit) { while (true) { delay(30_000); now = LocalDateTime.now() } }
    val meeting = Schedule.classMeeting(now, classes)

    var chosen by remember(hint) { mutableStateOf(hint?.classId) } // null: follow the timetable. "": no class.
    var kind by remember { mutableStateOf("lecture") }
    var typed by remember(hint) { mutableStateOf(hint?.title?.takeIf { hint.recordingId == null }) }
    val classId = chosen ?: meeting?.id ?: ""
    val klass = classes.firstOrNull { it.id == classId }
    val today = now.toLocalDate()
    val sameDay = buildList {
        hint?.recordingId?.let { add(RecordingInfo(it, hint.classId, hint.title ?: "this recording", "")) }
        addAll(data.recordings.filter { it.date == today.toString() && (it.classId ?: "") == classId && it.id != hint?.recordingId })
    }
    var addTo by remember(hint, classId) { mutableStateOf(hint?.recordingId?.takeIf { hint.classId == null || hint.classId == classId }) }
    val existing = sameDay.firstOrNull { it.id == addTo }
    val title = typed ?: Schedule.title(klass, kind, data.terms, today)
    var error by remember { mutableStateOf<String?>(null) }

    fun start() {
        val name = klass?.name ?: "No class"
        val t = title.trim().ifEmpty { Schedule.title(klass, kind, data.terms, today) }
        val target = if (existing != null) Target(existing.id, null, existing.title, name, klass?.color)
            else Target(null, NewRecording(klass?.id, t, kind, today.toString()), t, name, klass?.color)
        error = try { Recorder.start(context, target); null } catch (e: IllegalStateException) { e.message }
    }
    // Notifications are asked for too, for the lock-screen controls. Recording works without them.
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { start() }

    Card {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) { Ico(R.drawable.ic_mic, 18.dp); Title("New recording", 21) }
        meeting?.let {
            Row(Modifier.clip(CircleShape).background(pal.wash).padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Dot(it.color); Spacer(Modifier.width(8.dp))
                Small("Meeting now: ${it.name}, ${Schedule.timeRange(it)}", color = pal.ink)
            }
        }
        Labeled("Class") {
            Menu(klass?.name ?: "No class", klass?.color, listOf("" to "No class") + classes.map { it.id to it.name }, classId) { chosen = it }
        }
        if (sameDay.isNotEmpty()) Labeled("Save to") {
            Menu(existing?.let { "Add to ${it.title}" } ?: "A new recording", null, listOf("" to "A new recording") + sameDay.map { it.id to "Add to ${it.title}" }, addTo ?: "") { addTo = it.ifEmpty { null } }
        }
        if (existing == null) {
            Labeled("Kind") {
                Row(Modifier.fillMaxWidth().clip(CircleShape).background(pal.wash).padding(4.dp)) {
                    for ((k, l) in listOf("lecture" to "Lecture", "review" to "Review", "other" to "Other")) {
                        Box(Modifier.weight(1f).heightIn(min = 44.dp).clip(CircleShape).background(if (kind == k) pal.ink else Color.Transparent)
                            .selectable(kind == k, role = Role.RadioButton) { kind = k; typed = null }, contentAlignment = Alignment.Center) {
                            Text(l, color = if (kind == k) pal.paper else pal.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }
            }
            Labeled("Title") {
                Field(title, { typed = it }, "Title", Modifier.onFocusChanged { if (it.isFocused && typed == null) typed = title },
                    KeyboardOptions(capitalization = KeyboardCapitalization.Sentences))
            }
        }
        error?.let { Problem(it) }
        Btn("Start recording", R.drawable.ic_mic, Look.RECORD, Modifier.fillMaxWidth(), tall = true) {
            ask.launch(if (Build.VERSION.SDK_INT >= 33) arrayOf(Manifest.permission.RECORD_AUDIO, Manifest.permission.POST_NOTIFICATIONS) else arrayOf(Manifest.permission.RECORD_AUDIO))
        }
        Small("Recording keeps going with the screen off, and saves on this phone first, so it works with no signal.")
    }
}

@Composable private fun Live(rec: RecorderState) {
    val scope = rememberCoroutineScope()
    val haptics = LocalHapticFeedback.current
    var confirm by remember { mutableStateOf(false) }
    val on = rec.phase == Phase.RECORDING
    val tone = if (!on) pal.muted else if (pal.dark) pal.danger else RecordRed
    Card {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
            rec.target?.let {
                Row(verticalAlignment = Alignment.CenterVertically) { Dot(it.color); Spacer(Modifier.width(8.dp)); Label(it.className) }
                Title(it.title, 24, align = TextAlign.Center)
            }
            Row(Modifier.clip(CircleShape).background(tone.copy(alpha = 0.14f)).padding(horizontal = 12.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(8.dp).clip(CircleShape).background(tone)); Spacer(Modifier.width(6.dp))
                Text(when (rec.phase) { Phase.PAUSED -> "Paused"; Phase.INTERRUPTED -> "Waiting for the microphone"; else -> "Recording" }, color = tone, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            }
            Text(clock(rec.elapsed), fontSize = 60.sp, lineHeight = 68.sp, fontWeight = FontWeight.SemiBold, color = if (on) pal.ink else pal.muted, maxLines = 1,
                style = LocalTextStyle.current.copy(fontFeatureSettings = "tnum"))
            Row(Modifier.fillMaxWidth().height(44.dp).clearAndSetSemantics { }, horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
                for (l in rec.levels) Box(Modifier.weight(1f).height((44 * l.coerceIn(0.08f, 1f)).dp).clip(CircleShape).background(tone.copy(alpha = 0.35f + 0.65f * l)))
            }
            rec.notice?.let { Problem(it) }
            if (rec.notice == null) Small(if (rec.phase == Phase.PAUSED) "Nothing is recorded until you resume." else "You can turn the screen off or use other apps. Recording keeps going.", align = TextAlign.Center)
        }
        Btn(if (rec.marks == 0) "Mark important" else "Mark important (${rec.marks})", R.drawable.ic_star, modifier = Modifier.fillMaxWidth(), tall = true) {
            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
            scope.launch(Dispatchers.IO) { Recorder.mark() }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            if (rec.phase == Phase.PAUSED) Btn("Resume", R.drawable.ic_play, Look.GHOST, Modifier.weight(1f)) { Recorder.resume() }
            else Btn("Pause", R.drawable.ic_pause, Look.GHOST, Modifier.weight(1f)) { Recorder.pause() }
            Btn("Stop", R.drawable.ic_square, Look.DANGER, Modifier.weight(1f)) { confirm = true }
        }
    }
    if (confirm) AlertDialog({ confirm = false }, containerColor = pal.surface,
        title = { Title("Stop recording?", 22) },
        text = { Small("It's saved on this phone and uploads when there's a connection.") },
        confirmButton = { Btn("Stop and save", look = Look.DANGER) { confirm = false; scope.launch(Dispatchers.IO) { Recorder.stop() } } },
        dismissButton = { Btn("Keep recording", look = Look.GHOST) { confirm = false } })
}

@Composable private fun Saved(j: PartJournal, onOpen: (String) -> Unit) {
    val done by Uploader.done.collectAsState()
    Card {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Ico(R.drawable.ic_circle_check, 20.dp, pal.success); Spacer(Modifier.width(8.dp))
            Title("Saved ${clock(j.durationSec)}", 20, Modifier.weight(1f))
            Box(Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button) { Recorder.dismissSaved() }, contentAlignment = Alignment.Center) { Ico(R.drawable.ic_x, 18.dp, pal.muted, "Dismiss") }
        }
        val rid = done[j.id]
        Small("${j.target.title}, ${j.target.className}. " + if (rid == null) "It's safe on this phone and will upload on its own." else "Uploaded. The transcript appears once the Mac has worked through it.")
        if (rid != null) Btn("Open it", look = Look.GHOST) { Recorder.dismissSaved(); onOpen("/recordings/$rid") }
    }
}

@Composable private fun Battery(onBattery: () -> Unit) = Card {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) { Ico(R.drawable.ic_battery, 18.dp); Title("Long recordings", 20) }
    Small("Android may stop an app to save battery. Let CourseLoad run without limits, so a long lecture isn't cut off.")
    Btn("Allow long recordings", look = Look.GHOST, modifier = Modifier.fillMaxWidth(), onClick = onBattery)
    if (Build.MANUFACTURER.equals("samsung", true)) Small("On a Samsung, also add CourseLoad in Settings > Battery > Background usage limits > Never auto sleeping apps.")
}

@Composable private fun Uploads(up: Uploader.State) = Card(pad = 16.dp) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(38.dp).clip(CircleShape).background(pal.accent.copy(alpha = 0.16f)), contentAlignment = Alignment.Center) { Ico(R.drawable.ic_cloud_upload, 18.dp, pal.accent) }
        Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
            Text(if (up.waiting == 1) "1 recording to upload" else "${up.waiting} recordings to upload", fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Small(up.text.ifEmpty { "%.1f MB to send".format(up.bytes / 1048576.0) })
        }
        Btn("Retry", look = Look.GHOST) { Uploader.kick() }
    }
}

@Composable private fun Labeled(label: String, content: @Composable () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) { Label(label); content() }

@Composable private fun Dot(hex: String?) {
    val c = runCatching { Color(android.graphics.Color.parseColor(hex)) }.getOrDefault(pal.accent)
    Box(Modifier.size(10.dp).clip(CircleShape).background(c))
}

@Composable private fun Menu(label: String, dot: String?, options: List<Pair<String, String>>, selected: String, onPick: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        Row(Modifier.field().clickable(role = Role.DropdownList) { open = true }.padding(horizontal = 14.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            if (dot != null) { Dot(dot); Spacer(Modifier.width(8.dp)) }
            Text(label, Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
            Ico(R.drawable.ic_chevron_down, 18.dp, pal.muted)
        }
        DropdownMenu(open, { open = false }, containerColor = pal.surface, border = androidx.compose.foundation.BorderStroke(1.dp, pal.line)) {
            for ((id, name) in options) DropdownMenuItem({ Text(name, color = pal.ink) }, { open = false; onPick(id) },
                trailingIcon = if (id == selected) ({ Ico(R.drawable.ic_check, 18.dp, pal.accent, "Selected") }) else null)
        }
    }
}
