package com.aaronksears.courseload.frost

import android.view.View
import android.view.ViewGroup
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.aaronksears.courseload.clock
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import kotlinx.coroutines.delay
import kotlinx.serialization.Serializable

/** A page this style doesn't have yet: the website's, under this style's buttons, and marked as Classic. */
@Composable fun Classic(p: Page.Classic, live: Boolean) {
    val n = nav; val web = LocalHost.current.web; val root = n.stack.size == 1
    DisposableEffect(p) { n.show(web, p); onDispose { store.act { load() } } } // it may have changed something
    LaunchedEffect(p) { delay(4000); n.settled() }
    Column(Modifier.fillMaxSize().statusBarsPadding().imePadding()) {
        Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 10.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            if (!root) Back { if (!n.webBack(web)) n.pop() }; Row(Modifier.weight(1f), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { T(p.title, if (root) 28 else 19, 700, lines = 1, title = true, fit = true, modifier = Modifier.weight(1f, false)); Box(Modifier.background(hue.sheet, CircleShape).padding(horizontal = 10.dp, vertical = 4.dp)) { T("Classic", 12, 600, hue.quiet, lines = 1) } }
            if (root) { Bar { BarIcon("search", "Search") { n.push(Page.Search) }; BarIcon("mic", "Record") { n.record() } } }
        }
        Box(Modifier.weight(1f).fillMaxWidth().padding(bottom = if (LocalFoot.current > 0.dp) LocalFoot.current + 8.dp else 0.dp).padding(horizontal = 8.dp).clip(RoundedCornerShape(24.dp)).background(hue.solid)) {
            if (live) AndroidView({ web.view.also { (it.parent as? ViewGroup)?.removeView(it) } }, Modifier.fillMaxSize(), onRelease = {}) { it.visibility = if (web.failed) View.INVISIBLE else View.VISIBLE }
            if (web.failed) Column(Modifier.fillMaxSize().padding(28.dp), Arrangement.spacedBy(14.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) { Symbol("wifi_off", 34.dp, hue.quiet); T("Can't reach CourseLoad", 21, 700, align = TextAlign.Center); Push("Try again", kind = Push_.MAIN) { web.reopen(p.at) } }
        }
    }
}

@Serializable private data class Said(val recordingId: String, val title: String = "", val classId: String? = null, val date: String = "", val start: Double = 0.0, val snippet: String = "")
@Serializable private data class Written(val id: String, val title: String = "", val classId: String? = null, val date: String? = null, val snippet: String? = null)
@Serializable private data class Only(val id: String)
@Serializable private data class Found(val assignments: List<Only> = emptyList(), val lectures: List<Said> = emptyList(), val notes: List<Written>? = null)
private class Hit(val id: String, val icon: String, val title: String, val detail: String, val end: String = "", val klass: Klass? = null, val run: () -> Unit)

/** Finds classes, assignments, notes, and words said in lectures. */
@Composable fun Search() {
    val n = nav; val d = data; var q by rememberSaveable { mutableStateOf("") }; var found by remember { mutableStateOf<Found?>(null) }; var busy by remember { mutableStateOf(false) }; val focus = remember { FocusRequester() }; val s = q.trim()
    LaunchedEffect(Unit) { if (q.isEmpty()) focus.requestFocus() }
    LaunchedEffect(s) { if (s.length < 2) { found = null; busy = false; return@LaunchedEffect }; busy = true; delay(250); try { found = runCatching { store.get<Found>("/search?q=${Store.escaped(s)}") }.getOrNull() } finally { busy = false } }
    val words = s.lowercase().split(' ').filter { it.isNotEmpty() }; fun fits(vararg t: String?) = words.all { w -> t.any { it?.lowercase()?.contains(w) == true } }
    val groups = if (words.isEmpty()) emptyList() else buildList {
        add("Classes" to d.classes.filter { fits(it.name, it.classNumber, it.nicknames) }.take(5).map { k -> Hit(k.id, "", k.name, k.classNumber ?: "", klass = k) { n.classic("/classes/${k.id}", k.name) } })
        val mine = d.assignments.filter { fits(it.title, d.klass(it.classId)?.name) }.sortedWith(compareBy({ it.isDone }, { it.dueDate })).take(12)
        add("Assignments" to (mine + found?.assignments.orEmpty().mapNotNull { d.assignment(it.id) }.filter { it !in mine }).take(20).map { a -> Hit(a.id, a.kind.icon, a.title, d.klass(a.classId)?.name ?: "", if (a.isDone) "Done" else Day.pretty(a.dueDate)) { n.over = Over.Work(a.id) } })
        add("Notes" to found?.notes.orEmpty().take(8).map { Hit(it.id, "sticky_note_2", it.title.ifEmpty { "Note" }, it.snippet ?: d.klass(it.classId)?.name ?: "", it.date?.let { t -> Day.format(t, Day.SHORT) } ?: "") { n.classic("/notes/${it.id}", "Note") } })
        add("Said in lectures" to found?.lectures.orEmpty().take(8).mapIndexed { i, l -> Hit("$i", "graphic_eq", l.title.ifEmpty { "Lecture" }, l.snippet, clock(l.start)) { n.classic("/recordings/${l.recordingId}?t=${l.start.toInt()}", "Lecture") } })
    }.filter { it.second.isNotEmpty() }
    Scroller({ Back { n.pop() } }) {
        Entry(q, "Search everything", Modifier.focusRequester(focus), size = 17, keyboard = KeyboardOptions(imeAction = ImeAction.Search, autoCorrectEnabled = false)) { q = it }
        for ((name, hits) in groups) key(name) { Part(name) { Rows(hits, 60.dp, id = { it.id }) { x -> Row(Modifier.fillMaxWidth().clickable(onClick = x.run).heightIn(min = 58.dp).padding(end = 16.dp, top = 9.dp, bottom = 9.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.width(60.dp), Alignment.Center) { if (x.klass != null) Tile(x.klass, 36.dp) else Symbol(x.icon, 24.dp, hue.accent) }
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { T(x.title, 16, 600, lines = 1); if (x.detail.isNotEmpty()) T(x.detail.replace(Regex("\\s+"), " "), 14, color = hue.quiet, lines = 2) }; if (x.end.isNotEmpty()) T(x.end, 14, color = hue.quiet, digits = true, lines = 1, modifier = Modifier.padding(start = 10.dp)) } } } }
        if (words.isNotEmpty() && groups.isEmpty() && !busy) Empty("Nothing matches “$s”.")
    }
}
