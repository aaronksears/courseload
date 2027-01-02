@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)

package com.aaronksears.courseload.frost

import android.content.Context
import android.graphics.Bitmap
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.view.ViewGroup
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import androidx.compose.ui.viewinterop.AndroidView
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private val notes get() = Planner.notes
/** Runs something that says what went wrong in its message. */
private fun tell(work: suspend () -> Unit) { store.act { try { work() } catch (e: CancellationException) { throw e } catch (e: Exception) { say(e.message ?: "That didn't work. Try again.", true) } } }

/** Every note, one semester at a time and one class at a time. A class folds away with a tap on its name. */
@Composable fun Notes() {
    val n = nav; val d = data; val h = hue; val s by notes.now.collectAsState(); val awake = resumed(); var text by rememberSaveable { mutableStateOf("") }; var picked by rememberSaveable { mutableStateOf<String?>(null) }; var menu by remember { mutableIntStateOf(0) }; var deleted by remember { mutableStateOf<List<NoteItem>?>(null) }
    var shut by remember { mutableStateOf(Prefs.text("notes.shut").orEmpty().split("|").filter { it.isNotEmpty() }.toSet()) }; var blank by rememberSaveable { mutableStateOf(emptyList<String>()) }; val term = picked ?: s.currentTerm; val q = text.trim(); val find = q.isNotEmpty(); val today = Day.today
    LaunchedEffect(awake) { if (awake) notes.refresh() }
    fun has(t: String?) = t?.contains(q, true) == true
    val view = remember(s, d.classes, term, q, today) {
        val pages = s.pages.filter { (d.klass(it.classId)?.term ?: it.term) == term }; val found = pages.filter { !find || has(it.name) || has(it.text) }; val typed = s.notes.values.filter { it.term == term }; fun days(l: List<HandPage>) = l.filter { it.kind == "lecture" && !it.blank }.map { it.classId to it.date }.toSet()
        val hits = days(found); val here = typed.filter { !find || it.isLecture && it.classId to it.date in hits || has(it.name) || has(s.text(it.id)) || has(it.preview) }; val drawn = HandPage.loose(found, typed); val inked = days(pages)
        object { val here = here; val drawn = drawn; val inked = inked; val terms = (s.folders.filter { it.kind == "term" }.map { it.term } + term).distinct().sortedByDescending(::termKey); val written = typed.count { it.written || it.isLecture && it.classId to it.date in inked } + HandPage.loose(pages, typed).count { !it.blank }
            val keys = (here.map { it.classId } + drawn.map { it.classId }).distinct().sortedWith(compareBy({ it == null }, { d.klass(it)?.name ?: "" })) }
    }
    fun make(k: Klass?) { menu = 0; val id = notes.create(k?.id, k?.term ?: term); if (id == null) store.say("Couldn't make a note. Check your connection.", true) else n.push(Page.Note(id, true)) }
    LongScroller({ TopBar() }, { notes.refresh() }) {
        item("head") { Head("Notes", if (!s.loaded) "Loading…" else "${view.written} ${if (view.written == 1) "note" else "notes"}" + if (term.isEmpty()) "" else " in $term", Modifier.padding(bottom = 18.dp)) }
        item("find") { Row(Modifier.padding(bottom = 20.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Row(Modifier.weight(1f).heightIn(min = 46.dp).background(h.row, CircleShape).padding(horizontal = 15.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Symbol("search", 21.dp, h.quiet); Entry(text, "Find in your notes", Modifier.weight(1f), bare = true, keyboard = KeyboardOptions(imeAction = ImeAction.Search, autoCorrectEnabled = false)) { text = it }; if (text.isNotEmpty()) X("Clear", 30.dp) { text = "" } }
            if (view.terms.size > 1) Box { Round("calendar_month", "Semester") { menu = 1 }; Choices(menu == 1, { menu = 0 }) { for (t in view.terms) Choice(t.ifEmpty { "No Semester" }, on = t == term) { menu = 0; picked = t } } }
            Box { Round("edit_square", "New note") { if (s.loaded) menu = 2 }; Choices(menu == 2, { menu = 0 }) { Choice("General Note", "description") { make(null) }; MenuLine(); for (k in d.visibleClasses) Choice(k.name, dot = h.tint(k.color)) { make(k) } } } } }
        if (s.unsupported) item("old") { Empty("Your server needs an update.") }
        else if (!s.loaded) item("wait") { if (s.unreachable) Empty("Couldn't load your notes. Check your connection.") else Box(Modifier.fillMaxWidth().padding(top = 30.dp), Alignment.Center) { Spin() } }
        else if (view.keys.isEmpty()) item("none") { Empty(if (find) "Nothing matches." else "No notes yet.") }
        for (k in view.keys) { val key = k ?: "general"; val list = view.here.filter { it.classId == k }; val drawn = view.drawn.filter { it.classId == k }; val days = view.inked.filter { it.first == k }.map { it.second }.toSet(); val g = NoteGroups(list, today, key in blank || find, days); val open = find || key !in shut
            item(key) { Column(Modifier.padding(bottom = 22.dp).panel().animateContentSize()) { val count = list.count { it.written || it.isLecture && it.date in days } + drawn.count { !it.blank }
                Row(Modifier.fillMaxWidth().press(if (open) "Fold" else "Unfold", scale = .99f) { shut = if (key in shut) shut - key else shut + key; Prefs.put("notes.shut", shut.sorted().joinToString("|")) }.heightIn(min = 44.dp).padding(horizontal = 5.dp).semantics { heading() }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Row(Modifier.weight(1f), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { T(d.klass(k)?.name ?: if (k == null) "General" else "Class", 19, 700, title = true, lines = 1, modifier = Modifier.weight(1f, false)); Symbol(if (open) "keyboard_arrow_down" else "chevron_right", 21.dp, h.quiet) }; T("$count", 16, color = h.quiet, digits = true) }
                if (open) Sheet { val rows: List<Any> = (g.own.map { (it.updatedAt ?: "9") to it } + drawn.map { (it.updatedAt ?: "9") to it }).sortedByDescending { it.first }.map { it.second } + g.lectures.reversed()
                    if (rows.isEmpty()) Box(Modifier.heightIn(min = 54.dp).padding(horizontal = 16.dp), Alignment.CenterStart) { T("Nothing written yet.", color = h.quiet) }
                    rows.forEachIndexed { i, x -> if (i > 0) Hairline(66.dp); if (x is NoteItem) { val hand = if (x.isLecture) s.hand(k, x.date) else null; val hit = if (find) hand?.said?.firstOrNull { has(it) } else null; val next = x.date == g.next && !x.written
                        NoteRow(x.name, hit ?: if (next && hand == null) (if (x.date == today) "Today" else "Next class") else x.preview.ifEmpty { if (hand != null) hand.said.firstOrNull() ?: "Handwritten" else "Blank" }, x.date, if (x.isLecture) "calendar_today" else "description", x.written || hand != null, hand != null) { n.push(if (hand != null && (!x.written || hit != null)) Page.Hand(hand.id) else Page.Note(x.id)) } }
                        else if (x is HandPage) NoteRow(x.name, (if (find) x.said.firstOrNull { has(it) } else null) ?: x.said.firstOrNull() ?: if (x.blank) "Blank" else "Handwritten", x.date, "draw", !x.blank) { n.push(Page.Hand(x.id)) } }
                    if (g.blank > 0 && !find) { Hairline(16.dp); Box(Modifier.fillMaxWidth().clickable { blank = if (key in blank) blank - key else blank + key }.heightIn(min = 48.dp), Alignment.Center) { T(if (key in blank) "Hide blank ones" else "Show ${g.blank} blank ${if (g.blank == 1) "one" else "ones"}", 15, 600, h.accent) } } } } } }
        if (s.loaded) item("bin") { Column(verticalArrangement = Arrangement.spacedBy(14.dp)) { Push(if (deleted == null) "Recently deleted" else "Hide recently deleted", "delete", small = true) { if (deleted != null) deleted = null else tell { deleted = notes.recentlyDeleted() } }
            deleted?.let { l -> if (l.isEmpty()) Empty("Nothing deleted in the last 30 days.") else Rows(l, 16.dp, id = { it.id }) { x -> Row(Modifier.fillMaxWidth().heightIn(min = 62.dp).padding(start = 16.dp, end = 12.dp, top = 8.dp, bottom = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Column(Modifier.weight(1f)) { T(x.name, 16, 600, lines = 1); T(listOf(d.klass(x.classId)?.name ?: "General", x.preview).filter { it.isNotEmpty() }.joinToString(", "), 14, color = h.quiet, lines = 1) }; Push("Restore", small = true) { tell { notes.restore(x.id); deleted = deleted?.filter { it.id != x.id } } } } } } } }
    }
}
@Composable internal fun NoteRow(name: String, line: String, date: String, icon: String, written: Boolean, hand: Boolean = false, open: () -> Unit) { val h = hue
    Row(Modifier.fillMaxWidth().clickable(onClick = open).heightIn(min = 62.dp).padding(horizontal = 14.dp, vertical = 8.dp).semantics(true) {}, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Box(Modifier.size(38.dp).background(if (written) h.accent.copy(.13f) else h.line, RoundedCornerShape(11.dp)), Alignment.Center) { Symbol(icon, 21.dp, if (written) h.accent else h.quiet) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(name, 16, 600, if (written) h.ink else h.quiet, lines = 1); Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) { if (hand) Symbol("draw", 16.dp, h.quiet, label = "Handwritten"); T(line, 14, color = h.quiet, lines = 1) } }
        T(Day.format(date, Day.SHORT), 14, color = h.quiet, digits = true, lines = 1) } }

/** One note: to read, or to write in. */
@Composable fun NotePage(p: Page.Note) {
    val n = nav; val d = data; val h = hue; val s by notes.now.collectAsState(); val awake = resumed(); var id by rememberSaveable { mutableStateOf(p.id) }; var other by rememberSaveable { mutableStateOf<String?>(null) }; var reading by rememberSaveable { mutableStateOf<Boolean?>(null) }; var over by rememberSaveable { mutableStateOf("") }; val tools = remember { NoteTools() }; val note = s.notes[id]; val text = s.text(id)
    LaunchedEffect(awake) { while (awake) { notes.refresh(false); delay(10_000) } } // changes from Obsidian or another device show up while it's open
    LaunchedEffect(note != null) { if (note != null && reading == null) { reading = !p.fresh && text.isNotBlank(); if (p.fresh) over = "name" } }
    // After a clash, typing carries on in the copy.
    val before = remember { s.moved[p.id] }; LaunchedEffect(s.moved[id]) { s.moved[id]?.takeIf { it != before }?.let { other = id; id = it } }
    LaunchedEffect(note?.classId) { n.tone = note?.classId }
    LaunchedEffect(reading, note == null) { if (n.page == p) n.writing = reading == false && note != null }
    DisposableEffect(Unit) { onDispose { store.act { notes.flush() }; if (n.page != p) { n.writing = false; if (n.page !is Page.Lecture) n.tone = null } } }
    val klass = d.klass(note?.classId); val lecture = note?.isLecture == true && note.classId != null
    val top: @Composable () -> Unit = { Back { tools.done(); n.pop() }; if (note != null) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Push(if (reading == false) "Done" else "Edit", kind = if (reading == false) Push_.MAIN else Push_.PLAIN, small = true) { if (reading == false) { tools.done(); reading = true } else { reading = false; over = "focus" } }
        Box { var open by remember { mutableStateOf(0) }; Round("more_horiz", "Note options") { open = 1 }; Choices(open > 0, { open = 0 }) { if (open == 2) { fun go(k: Klass?) { open = 0; if (k?.id != note.classId) tell { notes.move(id, k?.id, k?.term ?: note.term) } }; Choice("General", on = note.classId == null) { go(null) }; for (k in d.classes.filter { it.id == note.classId || it.term == note.term || it.archived != true }) Choice(k.name, on = k.id == note.classId, dot = h.tint(k.color)) { go(k) } }
            else { Choice("Rename", "edit") { open = 0; over = "name" }; if (!lecture) Choice("Kept In", "folder", more = true) { open = 2 }; MenuLine(); Choice("Delete", "delete", bad = true) { open = 0; over = "delete" } } } } } }
    val banners: @Composable () -> Unit = { @Composable fun banner(t: String, button: String, go: () -> Unit) = Row(Modifier.fillMaxWidth().background(h.row, RoundedCornerShape(16.dp)).padding(start = 14.dp, end = 6.dp), verticalAlignment = Alignment.CenterVertically) { T(t, 14, modifier = Modifier.weight(1f).padding(vertical = 10.dp)); Link(button, go) }
        if (note?.deletedAt != null) banner("This note was deleted. Writing in it brings it back.", "Restore") { tell { notes.restore(id) } }; other?.let { o -> banner("Also changed somewhere else. Your version is this one, ${note?.title}.", "See the other") { tools.done(); n.push(Page.Note(o, beside = true)) } } }
    val head: @Composable (Boolean) -> Unit = { big -> if (note != null) Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
        T(listOf(klass?.name ?: "General", if (lecture) note.number?.let { "Lecture $it" } ?: "" else note.term).filter { it.isNotEmpty() }.joinToString(", "), 14, 600, h.onChosen, lines = 1); T(note.name, if (big) 28 else 20, 700, title = true, lines = if (big) 4 else 1)
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { T(Day.format(note.date, Day.SHORT), 14, color = h.quiet, lines = 1); val hand = if (lecture) s.hand(note.classId, note.date) else null; @Composable fun link(icon: String, t: String, go: () -> Unit) = Row(Modifier.press(onClick = go).heightIn(min = 36.dp), Arrangement.spacedBy(5.dp), Alignment.CenterVertically) { Symbol(icon, 17.dp, h.accent); T(t, 14, 600, h.accent, lines = 1) }
            if (lecture) link("graphic_eq", "Lecture page") { n.lecture(note.classId!!, note.date) }; if (hand != null) link("draw", "Handwriting") { n.push(Page.Hand(hand.id)) }; Spacer(Modifier.weight(1f)); Status(s.state(id)) } } }
    if (note == null) return Scroller(top) { if (s.loaded) Empty("Note not found. It may be under Recently deleted.") else Box(Modifier.fillMaxWidth(), Alignment.Center) { Spin() } }
    if (reading != false) Scroller(top, { notes.refresh(false) }, gap = 16.dp) { banners(); head(true); Sheet(pad = 18.dp) { if (text.isBlank()) T("Nothing written yet.", color = h.quiet) else androidx.compose.foundation.text.selection.SelectionContainer { NoteView(text) { notes.type(id, NoteText.toggleTask(notes.now.value.text(id), it)) } } } }
    else { val typing = WindowInsets.ime.getBottom(LocalDensity.current) > 0
        Column(Modifier.fillMaxSize().statusBarsPadding().imePadding().padding(horizontal = 16.dp).padding(top = 6.dp, bottom = if (typing) 8.dp else LocalFoot.current), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) { top() }; head(false); banners()
            Box(Modifier.widthIn(max = 700.dp).weight(1f).fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(h.solid)) { Editor(id, text, tools); NoteBar(tools, Modifier.align(Alignment.BottomCenter)) } } }
    LaunchedEffect(over, reading) { if (over == "focus" && reading == false) { delay(250); tools.focus(); over = "" } }
    when (over) {
        "name" -> Naming(if (p.fresh) "Name this note" else "Rename note", if (p.fresh && note.title == "Untitled") "" else note.title, "Exam 1 ideas", { over = if (reading == false) "focus" else "" }) { tell { notes.rename(id, it) } }
        "delete" -> Ask("Delete this note?", "It's deleted in Obsidian too. You can get it back for 30 days.", { over = "" }) { Push("Delete", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { over = ""; tools.done(); tell { notes.delete(id); if (n.page == p) n.pop() } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { over = "" } }
    }
}
@Composable private fun Status(s: Saving) { val h = hue; @Composable fun bad(icon: String, t: String) = Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) { Symbol(icon, 16.dp, h.late); T(t, 13, 500, h.late, lines = 2) }
    when (s) { Saving.Saved -> T("Saved", 13, color = h.quiet, lines = 1); Saving.Sending -> T("Saving", 13, color = h.quiet, lines = 1); Saving.Waiting -> bad("cloud_off", "Kept on this phone"); is Saving.Refused -> bad("warning", s.why) } }

@Composable private fun Editor(id: String, text: String, tools: NoteTools) { val h = hue; val pen = LocalFaces.current.math as DroidPen; val one = LocalDensity.current.density
    // One editor for the whole page: after a clash the cursor and keyboard stay, and typing goes on in your copy.
    run { AndroidView({ c -> val symbols = listOf("sym0.ttf", "sym1.ttf").map { android.graphics.Typeface.createFromAsset(c.assets, it) }
        android.widget.ScrollView(c).apply { isFillViewport = true; isVerticalScrollBarEnabled = false; clipToPadding = false
            addView(NoteEdit(c, tools, pen, symbols).apply { val e = (16 * one).toInt(); setPadding(e, e, e, (76 * one).toInt()); covered = (66 * one).toInt(); tools.view = this }, android.view.ViewGroup.LayoutParams(-1, -2)) } },
        Modifier.fillMaxSize().graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent { drawContent(); drawRect(Brush.verticalGradient(listOf(Color.Transparent, Color.Black), 0f, 14.dp.toPx()), size = Size(size.width, 14.dp.toPx()), blendMode = BlendMode.DstIn) }, // lines fade out under the top edge
        onRelease = { if (tools.view === it.getChildAt(0)) tools.view = null }) { v -> val e = v.getChildAt(0) as NoteEdit; e.changed = { Planner.notes.type(id, it) }; e.colors(h); e.show(text) } }
}
/** The formatting buttons, just above the keyboard. While the cursor is in a formula, how it will look sits over them. */
@Composable private fun NoteBar(t: NoteTools, modifier: Modifier) { val h = hue; var colors by remember { mutableStateOf(false) }
    @Composable fun RowScope.tool(name: String, icon: String, on: Boolean = false, go: () -> Unit) = Box(Modifier.weight(1f).fillMaxHeight().press(onClick = go).semantics { contentDescription = name; selected = on }, Alignment.Center) { Box(Modifier.fillMaxWidth().height(36.dp).background(if (on) h.accent.copy(.17f) else Color.Transparent, CircleShape), Alignment.Center) { Symbol(icon, 22.dp, if (on) h.accent else h.ink) } }
    Capped(1.15f) { Column(modifier.padding(horizontal = 8.dp, vertical = 8.dp).fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        t.formula?.let { f -> Box(Modifier.raised(RoundedCornerShape(18.dp), 8.dp).padding(horizontal = 16.dp, vertical = 9.dp)) { if (f.isBlank()) T("x^2   \\frac{a}{b}   \\sqrt{x}", 14, color = h.quiet) else Formula(f, 22.dp) } }
        if (colors) Row(Modifier.raised(CircleShape, 8.dp).padding(horizontal = 8.dp)) { for (c in NoteText.Highlight.entries) { val on = t.on.highlight == c; Box(Modifier.press { colors = false; t.style(NoteText.Style.Color(c)) }.size(46.dp).semantics { contentDescription = "${c.label.replaceFirstChar(Char::uppercase)} highlight"; selected = on }, Alignment.Center) { Box(Modifier.size(28.dp).background(c.swatch, CircleShape).border(if (on) 2.5.dp else 1.dp, h.ink.copy(if (on) .9f else .2f), CircleShape)) } } }
        Row(Modifier.fillMaxWidth().height(50.dp).raised(CircleShape, 8.dp).padding(horizontal = 8.dp)) {
            tool("Heading", "format_size") { t.line(NoteMarkdown.Tool.HEADING) }; tool("Bold", "format_bold", t.on.bold) { t.style(NoteText.Style.Bold) }; tool("Italic", "format_italic", t.on.italic) { t.style(NoteText.Style.Italic) }; tool("Highlight", "format_ink_highlighter", colors || t.on.highlight != null) { colors = !colors }
            tool("Bulleted list", "format_list_bulleted") { t.line(NoteMarkdown.Tool.BULLET) }; tool("Numbered list", "format_list_numbered") { t.line(NoteMarkdown.Tool.NUMBER) }; tool("Checklist", "checklist") { t.line(NoteMarkdown.Tool.TASK) }; tool("Code", "code", t.code) { t.mark(NoteText.Kind.CODE) }; tool("Formula", "function", t.formula != null) { t.mark(NoteText.Kind.MATH) } }
    } } }

// Handwriting, to read

/** A page's PDF, kept on the device once it's been opened. */
private suspend fun pdf(c: android.content.Context, p: HandPage): File { val dir = File(c.filesDir, "pages/hand").apply { mkdirs() }; val f = File(dir, "${p.id}.${p.inkRev}.pdf")
    if (!f.exists()) { val t = File(f.path + ".new"); store.fetch("/drawings/${p.id}/pdf?rev=${p.inkRev}", t); t.renameTo(f); dir.listFiles()?.filter { it.name.startsWith(p.id + ".") && it != f }?.forEach { it.delete() } }; return f }
private class Leaf(val image: ImageBitmap)
/** Draws the PDF's pages `wide` pixels across. */
private suspend fun leaves(f: File, wide: Int, most: Int = Int.MAX_VALUE, tall: Float = 8f): List<Leaf> = withContext(Dispatchers.IO) { ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY).use { fd -> PdfRenderer(fd).use { r -> (0 until minOf(r.pageCount, most)).map { i -> r.openPage(i).use { p -> val k = wide.toFloat() / p.width
    val b = android.graphics.Bitmap.createBitmap(wide, minOf((p.height * k).toInt(), (wide * tall).toInt()).coerceAtLeast(1), android.graphics.Bitmap.Config.ARGB_8888); b.eraseColor(-1); p.render(b, null, android.graphics.Matrix().apply { setScale(k, k) }, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY); Leaf(b.asImageBitmap()) } } } } }

@Composable fun HandPeek(p: HandPage) { val c = LocalContext.current; val top by produceState<Leaf?>(null, p.id, p.inkRev) { value = try { leaves(pdf(c, p), 1000, 1, .9f).firstOrNull() } catch (e: CancellationException) { throw e } catch (e: Exception) { null } }; top?.let { Image(it.image, "Handwriting", Modifier.fillMaxSize(), Alignment.TopStart, ContentScale.FillWidth) } }

/** A handwritten page. Pinch to look closer. */
@Composable fun HandPageView(id: String) { val n = nav; val c = LocalContext.current; val s by notes.now.collectAsState(); val p = s.pages.firstOrNull { it.id == id }; val awake = resumed(); var wide by remember { mutableIntStateOf(0) }; var trouble by remember { mutableStateOf<String?>(null) }; var zoom by remember { mutableFloatStateOf(1f) }; val across = rememberScrollState(); val down = rememberLazyListState(); val scope = rememberCoroutineScope()
    LaunchedEffect(awake) { while (awake) { notes.refresh(false); delay(10_000) } }; LaunchedEffect(p?.classId) { n.tone = p?.classId }; DisposableEffect(Unit) { onDispose { if (n.page !is Page.Lecture && n.page !is Page.Note && n.page != Page.Hand(id)) n.tone = null } }
    val pages by produceState(emptyList<Leaf>(), p?.inkRev, wide) { if (p == null || wide == 0) return@produceState; try { value = leaves(pdf(c, p), (wide * 1.6f).toInt().coerceAtMost(2000)); trouble = null } catch (e: CancellationException) { throw e } catch (e: Exception) { if (value.isEmpty()) trouble = if (e is java.io.IOException) "Can't reach your server right now." else "This page couldn't be opened." } }
    Column(Modifier.fillMaxSize().statusBarsPadding().padding(top = 6.dp), Arrangement.spacedBy(10.dp)) { Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Back { n.pop() }; Column(Modifier.weight(1f)) { T(p?.name ?: "", 19, 700, title = true, lines = 1); p?.let { T(listOf(data.klass(it.classId)?.name ?: "General", Day.format(it.date, Day.SHORT)).joinToString(", "), 14, color = hue.quiet, lines = 1) } } }
        Box(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 8.dp).padding(bottom = LocalFoot.current + 8.dp).clip(RoundedCornerShape(20.dp)).background(Color.White).onSizeChanged { wide = it.width }, Alignment.Center) {
            if (trouble != null) T(trouble!!, color = Color(0xFF4A4E66), align = TextAlign.Center, modifier = Modifier.padding(24.dp)) else if (pages.isEmpty()) Spin()
            else { val one = LocalDensity.current; Box(Modifier.fillMaxSize().pointerInput(Unit) { awaitEachGesture { awaitFirstDown(false); do { val e = awaitPointerEvent(androidx.compose.ui.input.pointer.PointerEventPass.Initial); if (e.changes.count { it.pressed } > 1) { val by = e.calculateZoom(); val at = e.calculateCentroid(false); val move = e.calculatePan(); val old = zoom; zoom = (old * by).coerceIn(1f, 5f); val k = zoom / old; val dx = (across.value + at.x) * k - at.x - move.x - across.value; val dy = (down.firstVisibleItemScrollOffset + at.y) * (k - 1) - move.y; scope.launch { across.scrollBy(dx) }; down.dispatchRawDelta(dy); e.changes.forEach { it.consume() } } } while (e.changes.any { it.pressed }) } }.horizontalScroll(across)) {
                LazyColumn(Modifier.width(with(one) { (wide * zoom).toDp() }).fillMaxHeight(), down) { items(pages.size) { i -> val b = pages[i].image; Image(b, "Handwriting, page ${i + 1}", Modifier.fillMaxWidth().aspectRatio(b.width.toFloat() / b.height), contentScale = ContentScale.FillBounds, filterQuality = FilterQuality.High) } } } } } }
}
