package com.aaronksears.courseload

import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.focus.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.input.key.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.frost.*
import com.aaronksears.courseload.look.*
import kotlinx.coroutines.delay

@kotlinx.serialization.Serializable private data class About(val id: String, val name: String, val classId: String, val lectures: Int = 0)
@kotlinx.serialization.Serializable private data class Topics_(val topics: List<About>? = null)
private class Item(val id: String, val title: String, val detail: String = "", val end: String = "", val icon: String, val color: Color? = null, val run: () -> Unit)

/** The server marks the words it found with brackets. */
private fun clean(t: String) = t.replace(Regex("\\[([^\\]]*)]"), "$1").replace(Regex("(^|\\s)#+ "), "$1").replace(Regex("\\s+"), " ").trim()
/** Ctrl-K: a few letters go to a page, class or assignment, or run a command. The words are looked up in topics, transcripts and notes too. */
@Composable fun Jump(n: Nav) { val d = data; val h = hue; val s by device.notes.now.collectAsState(); var q by remember { mutableStateOf("") }; var at by remember { mutableIntStateOf(0) }; var found by remember { mutableStateOf<Found?>(null) }; var topics by remember { mutableStateOf(emptyList<About>()) }; var busy by remember { mutableStateOf(false) }; val focus = remember { FocusRequester() }; val list = rememberLazyListState(); val find = q.trim(); fun name(id: String?) = d.klass(id)?.name.orEmpty()
    LaunchedEffect(Unit) { focus.requestFocus() }; LaunchedEffect(find) { at = 0; if (find.length < 2) { found = null; topics = emptyList(); busy = false; return@LaunchedEffect }; busy = true; delay(220); try { val path = "/search?q=${Store.escaped(find)}"; found = runCatching { store.get<Found>(path) }.getOrNull(); topics = runCatching { store.get<Topics_>(path).topics.orEmpty() }.getOrDefault(emptyList()) } finally { busy = false } }
    val words = find.lowercase().split(' ').filter { it.isNotEmpty() }; fun score(t: String, more: String = ""): Int { val a = t.lowercase(); if (!words.all { it in a || it in more.lowercase() }) return 9; return if (a.startsWith(words[0])) 0 else if (a.split(' ').any { it.startsWith(words[0]) }) 1 else 2 }
    val places = listOf("Today" to Page.Home, "Week" to Page.Week, "Day" to Page.Day, "Assignments" to Page.All, "Recordings" to Page.Lectures, "Notes" to Page.Notes, "Settings" to Page.Settings()).zip(listOf("sunny", "calendar_month", "calendar_view_day", "checklist", "graphic_eq", "sticky_note_2", "settings")).map { (p, icon) -> Item("page:" + p.first, p.first, end = "Page", icon = icon) { n.push(p.second) } } + d.visibleClasses.map { k -> Item("class:" + k.id, k.name, end = "Class", icon = "", color = h.tint(k.color)) { n.push(Page.Class(k.id)) } } +
        listOf(Item("add", "New Assignment", end = "Command", icon = "add") { n.over = Over.Add }, Item("record", "New Recording", end = "Command", icon = "mic") { n.record() }, Item("setup", "Set Up a Semester", end = "Command", icon = "date_range") { n.push(Page.Setup()) }, Item("looks", "Colors and Background", end = "Command", icon = "palette") { n.over = Over.Looks }, Item("reload", "Reload", end = "Command", icon = "refresh") { store.act { load() } })
    val groups = if (words.isEmpty()) listOf("" to places) else { val mine = d.work.map { it to score(it.title, name(it.classId)) }.filter { it.second < 9 }.sortedWith(compareBy({ it.second }, { it.first.isDone }, { it.first.dueDate })).map { it.first }.take(5); val notes = s.notes.values.filter { it.deletedAt == null && score(it.name, name(it.classId)) < 9 }.sortedBy { score(it.name) }.take(4)
        listOf("Go to" to places.map { it to score(it.title, it.end) }.filter { it.second < 9 }.sortedBy { it.second }.map { it.first }.take(5), "Topics" to topics.take(4).map { t -> Item("topic:" + t.id, t.name, listOf(name(t.classId), "${t.lectures} ${if (t.lectures == 1) "lecture" else "lectures"}").filter { it.isNotEmpty() }.joinToString(", "), icon = "sell") { n.push(Page.Class(t.classId, "Topics", t.name)) } },
            "Said in lectures" to found?.lectures.orEmpty().take(6).mapIndexed { i, l -> Item("said:$i", l.title.ifEmpty { "Lecture" }, clean(l.snippet), clock(l.start), "graphic_eq") { n.push(Page.Lecture(l.recordingId, l.start)) } },
            "Your notes" to (notes.map { x -> Item("note:" + x.id, x.name, name(x.classId), Day.format(x.date, Day.SHORT), "sticky_note_2") { n.push(Page.Note(x.id)) } } + found?.notes.orEmpty().filter { f -> notes.none { it.id == f.id } }.map { x -> Item("note:" + x.id, s.notes[x.id]?.name ?: x.title.ifEmpty { "Note" }, x.snippet?.let(::clean) ?: name(x.classId), x.date?.let { Day.format(it, Day.SHORT) }.orEmpty(), "sticky_note_2") { n.push(Page.Note(x.id)) } } + s.pages.filter { it.name.contains(find, true) || it.text.contains(find, true) }.take(4).map { p -> Item("hand:" + p.id, p.name, "Handwritten", Day.format(p.date, Day.SHORT), "draw") { n.push(Page.Hand(p.id)) } }).take(8),
            "Assignments" to (mine + found?.assignments.orEmpty().mapNotNull { d.assignment(it.id) }.filter { it !in mine }).take(6).map { a -> Item("work:" + a.id, a.title, name(a.classId), if (a.isDone) "Done" else Day.pretty(a.dueDate), a.kind.icon) { n.push(Page.Work(a.id)) } }).filter { it.second.isNotEmpty() } }
    val all = groups.flatMap { it.second }; fun run(i: Int) { val x = all.getOrNull(i) ?: return; jumping = false; x.run() }
    LaunchedEffect(find, found, topics) { if (at == 0) list.scrollToItem(0) }
    LaunchedEffect(at) { var i = at; var seen = 0; for (g in groups) { if (g.first.isNotEmpty()) i++; if (at < seen + g.second.size) break; seen += g.second.size }; val v = list.layoutInfo.visibleItemsInfo; if (v.isNotEmpty() && (i <= v.first().index || i >= v.last().index)) list.animateScrollToItem(maxOf(0, i - 4)) }
    val shape = RoundedCornerShape(24.dp)
    Box(Modifier.fillMaxSize().clickable(remember { MutableInteractionSource() }, null) { jumping = false }, Alignment.TopCenter) { Column(Modifier.padding(top = 96.dp).width(620.dp).dropShadow(shape, Shadow(30.dp, Color.Black, offset = DpOffset(0.dp, 14.dp), alpha = if (h.dark) .5f else .2f)).clip(shape).background(h.page).border(1.dp, h.line, shape).clickable(remember { MutableInteractionSource() }, null) {}.semantics { paneTitle = "Search" }) {
        Row(Modifier.height(58.dp).padding(horizontal = 20.dp), Arrangement.spacedBy(11.dp), Alignment.CenterVertically) { Symbol("search", 21.dp, h.quiet); Entry(q, "Search", Modifier.weight(1f).focusRequester(focus).onPreviewKeyEvent { e -> if (e.type != KeyEventType.KeyDown) false else when (e.key) { Key.DirectionDown -> { at = (at + 1).coerceIn(0, maxOf(0, all.size - 1)); true }; Key.DirectionUp -> { at = maxOf(0, at - 1); true }; Key.Enter, Key.NumPadEnter -> { run(at); true }; Key.Escape -> { jumping = false; true }; else -> false } }, size = 19, bare = true) { q = it }; if (busy) Spin() }
        Box(Modifier.fillMaxWidth().height(1.dp).background(h.line))
        LazyColumn(Modifier.heightIn(max = 470.dp), list, PaddingValues(9.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) { var i = 0
            for ((g, l) in groups) { if (g.isNotEmpty()) item { key("g:$g") { T(g, 12, 600, h.quiet, Modifier.padding(start = 12.dp, top = 7.dp, bottom = 2.dp).semantics { heading() }) } }; for (x in l) { val mine = i++; item { val on = mine == at; key(x.id) { Row(Modifier.fillMaxWidth().height(if (x.detail.isEmpty()) 38.dp else 48.dp).clip(small).background(if (on) h.accent.copy(.16f) else Color.Transparent).clickable { run(mine) }.semantics { selected = on }.padding(horizontal = 12.dp), Arrangement.spacedBy(11.dp), Alignment.CenterVertically) { Box(Modifier.width(20.dp), Alignment.Center) { if (x.color != null) Box(Modifier.size(11.dp).background(x.color, CircleShape)) else Symbol(x.icon, 18.dp, h.accent) }
                Column(Modifier.weight(1f)) { T(x.title, 14, 500, lines = 1); if (x.detail.isNotEmpty()) T(x.detail, 12, color = h.quiet, lines = 1) }; T(x.end, 12, color = h.quiet, digits = true, lines = 1) } } } } }
            if (all.isEmpty()) item { key("none") { Box(Modifier.fillMaxWidth().padding(26.dp), Alignment.Center) { T(if (busy) "Looking…" else "Nothing matches “$find”", 13, color = h.quiet) } } } } } } }
