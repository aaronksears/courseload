package com.aaronksears.courseload.frost

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import kotlinx.coroutines.launch

@Composable private fun Pill(text: String, missing: Boolean = false, dot: Color? = null, open: () -> Unit) = Row(Modifier.press(onClick = open).raised(lift = 4.dp).heightIn(min = 44.dp).padding(horizontal = 14.dp, vertical = 6.dp), Arrangement.spacedBy(7.dp), Alignment.CenterVertically) {
    if (dot != null) Box(Modifier.size(10.dp).background(dot, CircleShape)); T(text, 15, 600, if (missing) hue.late else hue.ink, lines = 1, digits = true, modifier = Modifier.weight(1f, false)); Symbol("expand_more", 17.dp, hue.quiet) }

/** One line of typing becomes an assignment. What you pick from the chips wins over what was typed. */
@Composable fun AddSheet(close: () -> Unit) = Up(close, true) { hide ->
    val d = data; val n = nav; val h = hue; val classes = remember(d.classes) { d.classes.filter { it.archived != true } }; var text by remember { mutableStateOf("") }; var error by remember { mutableStateOf<String?>(null) }; var busy by remember { mutableStateOf(false) }; val focus = remember { FocusRequester() }; val scope = rememberCoroutineScope()
    var klass by remember { mutableStateOf<String?>(null) }; var day by remember { mutableStateOf<String?>(null) }; var time by remember { mutableStateOf<String?>(null) }; var type by remember { mutableStateOf<Kind?>(null) }; var points by remember { mutableStateOf<String?>(null) }; var open by remember { mutableStateOf("") }
    val read = remember(text, classes) { QuickAdd.parse(text, classes) }
    val x = read.copy(title = read.title.ifEmpty { if (read.foundType) Kind.of(read.type).label else "" }, classId = klass ?: read.classId ?: classes.singleOrNull()?.id, dueDate = day ?: read.dueDate, dueTime = time ?: read.dueTime, type = type?.raw ?: read.type, points = points ?: read.points)
    fun add() {
        error = if (x.title.isEmpty()) "Type what the assignment is." else if (x.classId == null) "Pick a class." else if (x.dueDate.isEmpty()) "Pick a due date." else null
        if (error != null || busy) return; busy = true
        scope.launch { try {
            val a = store.create(x.classId!!, patch("title" to x.title, "due_date" to x.dueDate, "due_time" to x.dueTime, "type" to x.type, "points" to x.points))
            if (a == null) { error = store.notice.value?.text ?: "Couldn't add that one."; store.notice.value = null } // it shows here instead
            else hide { store.say("Added ${a.title} to ${store.data.value.klass(a.classId)?.name ?: ""}, due ${Day.inline(a.dueDate)}", "Undo") { store.act { delete(a.id) } } }
        } finally { busy = false } }
    }
    SheetBar("Quick add", { Link("Cancel") { hide {} } }) { if (classes.isNotEmpty()) Push("Add", kind = Push_.MAIN, small = true, enabled = !busy) { add() } }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 20.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(16.dp)) {
        if (classes.isEmpty()) { Empty("Add a class first."); Push("Set Up a Semester", kind = Push_.MAIN, modifier = Modifier.fillMaxWidth()) { hide { n.push(Page.Setup()) } }; return@Column }
        LaunchedEffect(Unit) { focus.requestFocus() }
        Entry(text, "Bio lab report Thu 11:59", Modifier.fillMaxWidth().focusRequester(focus), size = 18, weight = 500, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done), actions = KeyboardActions { add() }) { text = it; error = null }
        Wrap {
            val k = d.klass(x.classId)
            Box { Pill(k?.name ?: "Pick a class", k == null, k?.let { h.tint(it.color) }) { open = "class" }; Choices(open == "class", { open = "" }) { for (c in classes) Choice(c.name, on = c.id == x.classId, dot = h.tint(c.color)) { klass = c.id; open = ""; error = null } } }
            Pill(if (x.dueDate.isEmpty()) "Pick a date" else Day.pretty(x.dueDate), x.dueDate.isEmpty()) { open = "day" }; Pill(Day.time(x.dueTime) ?: "") { open = "time" }
            Box { Pill(Kind.of(x.type).label) { open = "type" }; Choices(open == "type", { open = "" }) { for (t in Kind.entries) Choice(t.label, t.icon, t.raw == x.type) { type = t; open = "" } } }
            Pill(if (x.points.isEmpty()) "Points" else "${x.points} pts") { open = "points" }
        }
        if (x.title.isNotEmpty()) T("Title: ${x.title}", 15, color = h.quiet); error?.let { Trouble(it) }
        Row(Modifier.fillMaxWidth(), Arrangement.Start) { Link("More details") { hide { n.over = Over.Form(null, x) } } }
    }
    if (open == "day") PickDate(x.dueDate.ifEmpty { null }, { open = "" }) { day = it; error = null }; if (open == "time") PickTime(x.dueTime, { open = "" }) { time = it }
    if (open == "points") { var v by remember { mutableStateOf(x.points) }; Ask("Points", close = { open = "" }) { Entry(v, "10", Modifier.fillMaxWidth(), keyboard = KeyboardOptions(keyboardType = KeyboardType.Decimal)) { v = it }; Push("Done", kind = Push_.MAIN, modifier = Modifier.fillMaxWidth()) { points = v.trim(); open = "" } } }
}

/** Everything about an assignment, new or not. */
@Composable fun FormSheet(edit: Assignment?, from: QuickAdd?, close: () -> Unit) = Up(close, true) { hide ->
    val d = data; val h = hue; val scope = rememberCoroutineScope(); val classes = remember(d.classes) { d.classes.filter { it.archived != true } }
    var title by remember { mutableStateOf(edit?.title ?: from?.title ?: "") }; var klass by remember { mutableStateOf(edit?.classId ?: from?.classId ?: classes.singleOrNull()?.id) }; var kind by remember { mutableStateOf(edit?.kind ?: Kind.of(from?.type ?: "homework")) }
    var due by remember { mutableStateOf(edit?.dueDate ?: from?.dueDate?.ifEmpty { null } ?: Day.today) }; var time by remember { mutableStateOf(if (edit != null) edit.dueTime?.ifEmpty { null } else from?.dueTime ?: "23:59") }; var points by remember { mutableStateOf(edit?.points ?: from?.points ?: "") }
    var preferred by remember { mutableStateOf(edit?.preferredDate) }; var notes by remember { mutableStateOf(edit?.description ?: "") }; var all by remember { mutableStateOf(false) }; var error by remember { mutableStateOf<String?>(null) }; var busy by remember { mutableStateOf(false) }
    var template by remember { mutableStateOf<Template?>(null) }; var repeat by remember { mutableStateOf(Repeat.NONE) }; var days by remember { mutableStateOf(emptySet<Int>()) }; var until by remember { mutableStateOf<String?>(null) }; var picking by remember { mutableStateOf("") }; var naming by remember { mutableStateOf<String?>(null) }
    val own = days.ifEmpty { setOf(Day.date(due)!!.dayOfWeek.value - 1) }
    fun lead(t: Template?) { t?.leadDays?.takeIf { it > 0 }?.let { preferred = Day.add(-it, due) } }
    fun pick(t: Template) { if (t == template) { template = null; return }; val before = template; template = t; if (title.isBlank() || title == (before?.title?.ifEmpty { null } ?: before?.name)) title = t.title?.ifEmpty { null } ?: t.name
        kind = Kind.of(t.type); t.description?.ifEmpty { null }?.let { notes = it }; t.points?.ifEmpty { null }?.let { points = it }; t.dueTime?.ifEmpty { null }?.let { time = it }; lead(t) }
    fun save() {
        error = if (title.isBlank()) "Give the assignment a name." else if (klass == null) "Pick which class this belongs to." else if (repeat != Repeat.NONE && until == null) "Pick the date the repeats end." else null
        if (error != null || busy) return; busy = true; val t = title.trim()
        // The server wants "" for what was left empty, and only dates can be null.
        val body = patch("title" to t, "type" to kind.raw, "due_date" to due, "due_time" to time.orEmpty(), "points" to points.trim(), "description" to notes.trim(), "preferred_date" to preferred)
        scope.launch { try {
            val said: String? = if (edit != null) { var ok = store.update(edit.id, body); if (ok && all && edit.seriesId != null) ok = store.updateSeries(edit.seriesId!!, edit.dueDate, body - listOf("due_date", "preferred_date")); if (ok) "Saved" else null }
            else if (repeat != Repeat.NONE) store.createSeries(klass!!, body + patch("repeat" to mapOf("freq" to repeat.raw, "weekdays" to if (repeat.isWeekly) own.sorted() else emptyList<Int>(), "until" to until), "template_id" to template?.id)).size.takeIf { it > 0 }?.let { "Added $it assignments" }
            else (if (template != null) store.applyTemplate(template!!.id, klass!!, body) else store.create(klass!!, body))?.let { "Added ${it.title}" }
            if (said == null) { error = store.notice.value?.text ?: "That couldn't be saved."; store.notice.value = null } else hide { store.say(said) }
        } finally { busy = false } }
    }
    SheetBar(if (edit == null) "New assignment" else "Edit assignment", { Link("Cancel") { hide {} } }) { Push(if (edit != null) "Save" else if (repeat != Repeat.NONE) "Add series" else "Add", kind = Push_.MAIN, small = true, enabled = !busy) { save() } }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 28.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(20.dp)) {
        error?.let { Trouble(it) }
        if (edit == null && d.templates.isNotEmpty()) Labeled("Start from a template") { Wrap { for (t in d.templates) Chip(t.name, t == template) { pick(t) } } }
        Labeled("Title") { Entry(title, "Problem Set 4", Modifier.fillMaxWidth(), keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) { title = it } }
        Labeled("Class") { val k = d.klass(klass); if (edit != null) Row(Modifier.padding(start = 4.dp), Arrangement.spacedBy(9.dp), Alignment.CenterVertically) { Box(Modifier.size(11.dp).background(h.tint(k?.color), CircleShape)); T(k?.name ?: "", 16, 600) } else Box { Pill(k?.name ?: "Pick a class", k == null, k?.let { h.tint(it.color) }) { picking = "class" }; Choices(picking == "class", { picking = "" }) { for (c in classes) Choice(c.name, on = c.id == klass, dot = h.tint(c.color)) { klass = c.id; picking = "" } } } }
        Labeled("Type") { Wrap { for (t in Kind.entries) Chip(t.label, t == kind, icon = t.icon) { kind = t } } }
        Sheet { DateLine("Due date", due) { it?.let { x -> due = x; lead(template) } }; Hairline(16.dp); Line("Due time") { Value(Day.time(time) ?: "Add", time == null, "Due time") { picking = "time" }; if (time != null) X("Clear due time") { time = null } }; Hairline(16.dp); DateLine("My preferred date", preferred, true) { preferred = it }; Hairline(16.dp)
            Line("Points") { Entry(points, "10", Modifier.width(110.dp).padding(end = 6.dp).semantics { contentDescription = "Points" }, bare = true, end = true, keyboard = KeyboardOptions(keyboardType = KeyboardType.Decimal)) { points = it } } }
        Labeled("Description") { Entry(notes, "Notes", Modifier.fillMaxWidth(), single = false, lines = 4, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) { notes = it } }
        if (edit == null) Labeled("Repeats") { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { Wrap { for (r in Repeat.entries) Chip(r.label, r == repeat) { repeat = r } }
            if (repeat.isWeekly) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(5.dp)) { Repeat.letters.forEachIndexed { i, l -> val on = i in own; Box(Modifier.weight(1f).press(role = Role.Checkbox) { days = (if (on) own - i else own + i) }.semantics { selected = on }.selected(on = on).height(44.dp), Alignment.Center) { Capped(1.1f) { T(l, 15, if (on) 700 else 500, if (on) h.onChosen else h.ink, lines = 1) } } } }
            if (repeat != Repeat.NONE) { Sheet { DateLine("Until", until) { until = it } }; until?.let { u -> val l = repeat.dates(Day.date(due)!!, Day.date(u)!!, own); T("Makes ${l.size} assignments, the last due ${Day.inline(l.last().toString())}. Number them with {n}.", 14, color = h.quiet) } } } }
        if (edit?.seriesId != null) Sheet { Line("Also change the later ones") { Switch(all, "Also change the later ones in this series") { all = it } } }
        if (edit == null) Row { Link("Save as template") { naming = title.replace("{n}", "").trim() } }
    }
    if (picking == "time") PickTime(time, { picking = "" }) { time = it }
    naming?.let { v -> Ask("Save as template", "Keeps everything but the dates.", { naming = null }) { Entry(v, "Name", Modifier.fillMaxWidth()) { naming = it }; Push("Save", kind = Push_.MAIN, modifier = Modifier.fillMaxWidth(), enabled = v.isNotBlank()) { naming = null; val lead = preferred?.let { Day.between(it, due) }?.takeIf { it > 0 }; store.act { saveTemplate(patch("name" to v.trim(), "title" to title.trim(), "type" to kind.raw, "description" to notes.trim(), "points" to points.trim(), "due_time" to time.orEmpty(), "lead_days" to lead))?.let { say("Saved ${it.name}") } } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { naming = null } } }
}
