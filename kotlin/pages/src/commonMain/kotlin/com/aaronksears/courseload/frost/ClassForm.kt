package com.aaronksears.courseload.frost

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.focus.onFocusChanged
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
import kotlinx.coroutines.launch
import kotlinx.serialization.json.*

// Adding a class or changing one, and its picture (ios/App/Native/ClassPage.swift, ios/App/B/GlassIcons.swift).

/** Ten class colors, and one more you make. */
@Composable fun ClassDots(hex: String, name: String = "Color", set: (String) -> Unit) { var more by remember { mutableStateOf(false) }; val h = hue; val own = hex.isNotEmpty() && ClassColors.all.none { it.equals(hex, true) }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { Wrap { ClassColors.all.forEachIndexed { i, c -> val on = c.equals(hex, true); Box(Modifier.press(role = Role.RadioButton) { set(c) }.size(44.dp).semantics { contentDescription = "$name ${i + 1}"; selected = on }.border(2.5.dp, if (on) h.accent else Color.Transparent, CircleShape), Alignment.Center) { Box(Modifier.size(34.dp).background(h.tint(c), CircleShape)) } }
        Box(Modifier.press { more = !more }.size(44.dp).semantics { contentDescription = "Another color"; selected = own }.border(2.5.dp, if (own) h.accent else Color.Transparent, CircleShape), Alignment.Center) { Box(Modifier.size(34.dp).background(if (own) h.tint(hex) else h.ink.copy(.08f), CircleShape), Alignment.Center) { if (!own) Symbol(if (more) "close" else "palette", 20.dp, h.accent) } } }
        if (more) SoftColors(hex.ifEmpty { ClassColors.all[0] }, .125) { set(it) } } }
/** The seven days as round switches. */
@Composable fun DayDots(on: Set<Int>, set: (Set<Int>) -> Unit) = Capped(1.1f) { Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(5.dp)) { for (i in 0..6) { val yes = i in on; Box(Modifier.weight(1f), Alignment.Center) { Box(Modifier.press(role = Role.Checkbox) { set(if (yes) on - i else on + i) }.size(44.dp).selected(on = yes).semantics { contentDescription = MeetDays.names[i]; selected = yes }, Alignment.Center) { T(MeetDays.all[i], 15, if (yes) 700 else 500, if (yes) hue.onChosen else hue.ink) } } } } }
@Composable fun TimeLine(label: String, time: String, first: String, set: (String) -> Unit) { var open by remember { mutableStateOf(false) }
    Line(label) { Value(Day.time(time) ?: "Add", time.isEmpty(), label) { open = true }; if (time.isNotEmpty()) X("Clear $label") { set("") } }; if (open) PickTime(time.ifEmpty { first }, { open = false }, set) }
/** A label and a place to type under it. */
@Composable fun Field(label: String, text: String, hint: String, modifier: Modifier = Modifier, tall: Int = 1, kind: KeyboardType = KeyboardType.Text, caps: KeyboardCapitalization = KeyboardCapitalization.Sentences, secret: Boolean = false, set: (String) -> Unit) { val web = kind == KeyboardType.Uri || secret
    Column(modifier, Arrangement.spacedBy(8.dp)) { T(label, 14, 600, hue.quiet, Modifier.padding(start = 4.dp)); if (secret) Secret(text, hint, set = set) else Entry(text, hint, Modifier.fillMaxWidth(), single = tall == 1, lines = tall, keyboard = KeyboardOptions(if (web) KeyboardCapitalization.None else caps, !web, kind)) { set(it) } } }
@Composable fun Secret(text: String, hint: String, modifier: Modifier = Modifier, actions: androidx.compose.foundation.text.KeyboardActions = androidx.compose.foundation.text.KeyboardActions.Default, set: (String) -> Unit) { var on by remember { mutableStateOf(false) }; val h = hue; val shape = RoundedCornerShape(16.dp)
    androidx.compose.foundation.text.BasicTextField(text, set, modifier.fillMaxWidth().onFocusChanged { on = it.isFocused }.semantics { contentDescription = hint; password() }, textStyle = words(LocalFaces.current.text, 16.0, 400, h.ink), cursorBrush = SolidColor(h.accent), singleLine = true, visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Password, imeAction = ImeAction.Done), keyboardActions = actions) { f ->
        Box(Modifier.fillMaxWidth().heightIn(min = 52.dp).background(h.solid.copy(if (h.dark) .7f else .9f), shape).border(if (on) 2.dp else 1.dp, if (on) h.accent else h.line, shape).padding(horizontal = 15.dp, vertical = 14.dp), Alignment.CenterStart) { if (text.isEmpty()) T(hint, 16, color = h.quiet, lines = 1); f() } } }

@Composable fun ClassForm(k: Klass?, close: () -> Unit, made: (Klass) -> Unit = {}) {
    val d = data; val h = hue; val scope = rememberCoroutineScope(); val used = d.classes.mapNotNull { it.color }.toSet()
    var c by remember { mutableStateOf(k ?: Klass("", "", color = ClassColors.all.firstOrNull { it !in used } ?: ClassColors.all[0], term = if (d.filter.startsWith("term:")) d.filter.drop(5) else d.classes.lastOrNull { it.archived != true }?.term.orEmpty())) }
    var days by remember { mutableStateOf(MeetDays.of(c.meetingDays)) }; var newTerm by remember { mutableStateOf(d.termNames.isEmpty() && d.terms.isEmpty()) }; var more by remember { mutableStateOf(!c.summaryInstructions.isNullOrEmpty()) }; var icons by remember { mutableStateOf(false) }; var wrong by remember { mutableStateOf("") }; var busy by remember { mutableStateOf(false) }
    val terms = (d.terms.map { it.name } + d.termNames + listOfNotNull(c.term)).filter { it.isNotEmpty() }.distinct()
    Up(close, tall = true) { hide -> SheetBar(if (k == null) "New class" else "Edit class", { Link("Cancel") { hide {} } }) { Push(if (k == null) "Add" else "Save", kind = Push_.MAIN, small = true, enabled = !busy) {
        val name = c.name.trim(); val site = webAddress(c.siteUrl.orEmpty()); val s = BlockTime.minutes(c.startTime?.ifEmpty { null }); val e = BlockTime.minutes(c.endTime?.ifEmpty { null })
        wrong = if (name.isEmpty()) "Give the class a name." else if (!c.siteUrl.isNullOrBlank() && site == null) "That course site doesn't look like a web address." else if (s != null && e != null && e <= s) "The class ends before it starts." else ""
        if (wrong.isEmpty()) { busy = true; scope.launch { fun t(x: String?) = x?.trim().orEmpty()
            val p = patch("name" to name, "class_number" to t(c.classNumber), "section" to t(c.section), "professor" to t(c.professor), "location" to t(c.location), "room" to t(c.room), "meeting_days" to MeetDays.text(days), "start_time" to t(c.startTime), "end_time" to t(c.endTime), "term" to t(c.term), "credits" to t(c.credits), "notes" to c.notes.orEmpty(), "site_url" to site.orEmpty(), "nicknames" to t(c.nicknames), "summary_instructions" to c.summaryInstructions.orEmpty(), "color" to t(c.color), "icon" to t(c.icon), "icon_color" to t(c.iconColor))
            val saved = if (k == null) store.createClass(p) else store.updateClass(k.id, p); busy = false
            if (saved != null) { if (saved.icon.orEmpty() != t(c.icon) || saved.iconColor.orEmpty() != t(c.iconColor)) store.say("Class saved. Update the server to choose its icon.", true); hide { made(saved) } } } } } }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 30.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(18.dp)) {
            if (wrong.isNotEmpty()) Trouble(wrong)
            Field("Name", c.name, "Organic Chemistry II", caps = KeyboardCapitalization.Words) { c = c.copy(name = it); wrong = "" }
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { Field("Number", c.classNumber.orEmpty(), "CHEM 352", Modifier.weight(1.4f), caps = KeyboardCapitalization.Characters) { c = c.copy(classNumber = it) }; Field("Section", c.section.orEmpty(), "003", Modifier.weight(1f)) { c = c.copy(section = it) } }
            Field("Professor", c.professor.orEmpty(), "Dr. Alvarez", caps = KeyboardCapitalization.Words) { c = c.copy(professor = it) }
            if (newTerm) Field("Semester", c.term.orEmpty(), "Winter 2027", caps = KeyboardCapitalization.Words) { c = c.copy(term = it) } else Sheet { PickLine("Semester", c.term?.ifEmpty { null } ?: "None", terms.map { it to it } + ("" to "None") + ("+" to "New semester…"), c.term.orEmpty()) { if (it == "+") { newTerm = true; c = c.copy(term = "") } else c = c.copy(term = it) } }
            Labeled("Days") { DayDots(days) { days = it } }
            Sheet { TimeLine("Starts", c.startTime.orEmpty(), "09:00") { c = c.copy(startTime = it); wrong = "" }; Hairline(16.dp); TimeLine("Ends", c.endTime.orEmpty(), "10:15") { c = c.copy(endTime = it); wrong = "" } }
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { Field("Building", c.location.orEmpty(), "Chemistry Hall", Modifier.weight(1.6f), caps = KeyboardCapitalization.Words) { c = c.copy(location = it) }; Field("Room", c.room.orEmpty(), "204", Modifier.weight(1f)) { c = c.copy(room = it) } }
            Labeled("Color") { ClassDots(c.color.orEmpty()) { c = c.copy(color = it) } }
            Labeled("Icon") { val i = ClassIcon.of(c); Row(Modifier.fillMaxWidth().clip(rowShape).background(h.row).clickable { icons = true }.heightIn(min = 60.dp).padding(horizontal = 14.dp), Arrangement.spacedBy(13.dp), Alignment.CenterVertically) { Tile(c, 38.dp); T(if (c.icon.isNullOrEmpty()) "Automatic (${i.name.lowercase()})" else i.name, modifier = Modifier.weight(1f)); Symbol("chevron_right", 20.dp, h.quiet) } }
            Field("Credits", c.credits.orEmpty(), "4", kind = KeyboardType.Decimal) { c = c.copy(credits = it) }
            Field("Course site", c.siteUrl.orEmpty(), "https://canvas.school.edu/courses/1234", kind = KeyboardType.Uri) { c = c.copy(siteUrl = it); wrong = "" }
            Field("Nicknames", c.nicknames.orEmpty(), "orgo, ochem", caps = KeyboardCapitalization.None) { c = c.copy(nicknames = it) }
            Field("Notes", c.notes.orEmpty(), "Textbook, office hours, syllabus links", tall = 3) { c = c.copy(notes = it) }
            Part("Lecture summary instructions", open = more, fold = { more = !more }) { Entry(c.summaryInstructions.orEmpty(), "Your usual instructions", Modifier.fillMaxWidth(), single = false, lines = 5, size = 15) { c = c.copy(summaryInstructions = it) } } } }
    if (icons) IconSheet(c, { icons = false }) { c = it }
}

/** Every icon, and a color for the icon alone. Until you choose, it's guessed from the class's name and takes the class's color. */
@Composable private fun IconSheet(k: Klass, close: () -> Unit, set: (Klass) -> Unit) = Up(close, tall = true) { hide -> val h = hue; val now = ClassIcon.of(k); val (back, mark) = h.tile(k); val own = !k.icon.isNullOrEmpty()
    SheetBar("Class icon", {}) { Push("Done", kind = Push_.MAIN, small = true) { hide {} } }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 30.dp).navigationBarsPadding(), Arrangement.spacedBy(22.dp)) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { Tile(k, 62.dp); Column(Modifier.weight(1f)) { T(k.name.ifEmpty { "This class" }, 17, 600, lines = 1); T(if (own) now.name else "Automatic", 15, color = h.quiet) }; if (own) Push("Automatic", small = true) { set(k.copy(icon = "")) } }
        Labeled("Icon color") { Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { ClassDots(k.iconColor.orEmpty(), "Icon color") { set(k.copy(iconColor = it)) }; if (!k.iconColor.isNullOrEmpty()) Link("Match the class") { set(k.copy(iconColor = "")) } } }
        for ((name, list) in ClassIcon.groups) Labeled(name) { Wrap { for (i in list) { val on = i.id == now.id; Box(Modifier.press(role = Role.RadioButton) { set(k.copy(icon = i.id)) }.size(52.dp).background(if (on) back else h.ink.copy(.05f), RoundedCornerShape(15.dp)).semantics { contentDescription = i.name; selected = on }, Alignment.Center) { Symbol(i.symbol, 27.dp, if (on) mark else h.ink, on) } } } }
    } }
