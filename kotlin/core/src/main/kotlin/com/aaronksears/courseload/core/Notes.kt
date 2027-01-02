package com.aaronksears.courseload.core

import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.*
import java.io.File
import java.io.IOException
import java.util.UUID

@Serializable data class NoteItem(val id: String, val classId: String? = null, val term: String = "", val kind: String = "note", val date: String = "", val number: Int? = null, val scheduled: Boolean = false, val path: String = "",
    val title: String = "", val written: Boolean = false, val preview: String = "", val bodyRev: Int = 0, val updatedAt: String? = null, val deletedAt: String? = null, val body: String? = null) {
    val isLecture get() = kind == "lecture"
    /** A lecture note you renamed shows its own name; one named by CourseLoad shows its lecture number. */
    val name get() = if (!isLecture || !title.startsWith(date)) title else number?.let { "Lecture $it" } ?: "Lecture notes"
}
@Serializable data class NoteFolder(val id: String, val kind: String = "", val term: String = "", val classId: String? = null)

/** A handwritten page. Android only reads them. */
@Serializable data class HandPage(val id: String, val kind: String = "page", val classId: String? = null, val term: String = "", val date: String = "", val number: Int? = null, val title: String = "", val blank: Boolean = false, val text: String = "", val inkRev: Int = 0, val updatedAt: String? = null) {
    val name get() = if (kind == "lecture" && title.isEmpty()) number?.let { "Lecture $it" } ?: "Lecture notes" else title.ifEmpty { "Untitled" }
    val said get() = text.split("\n").filter { it.isNotBlank() }
    companion object {
        /** The ones listed by themselves: your own pages, and a lecture's when it has no typed note to share a row with. */
        fun loose(pages: List<HandPage>, beside: List<NoteItem>): List<HandPage> { val typed = beside.filter { it.isLecture }.map { it.classId to it.date }.toSet(); return pages.filter { it.kind == "page" || it.kind == "lecture" && !it.blank && it.classId to it.date !in typed } }
    }
}

/** Typing the server doesn't have yet. It stays on the device until it does. */
@Serializable data class Draft(val user: String, val body: String, /** The version it was typed on top of. */ val base: Int, /** A note made here that the server hasn't seen. */ val new: New? = null) { @Serializable data class New(val classId: String? = null, val term: String, val title: String) }

sealed interface Saving { data object Saved : Saving; data object Sending : Saving; data object Waiting : Saving; data class Refused(val why: String) : Saving }

data class NotesNow(val user: String = "", val notes: Map<String, NoteItem> = emptyMap(), val folders: List<NoteFolder> = emptyList(), val currentTerm: String = "", val drafts: Map<String, Draft> = emptyMap(),
    /** After a clash, typing carries on in the other copy: old note -> copy. */
    val moved: Map<String, String> = emptyMap(), val refused: Map<String, String> = emptyMap(), val unreachable: Boolean = false, val loaded: Boolean = false, /** The server is from before notes. */ val unsupported: Boolean = false, val pages: List<HandPage> = emptyList()) {
    fun draft(id: String) = drafts[id]?.takeIf { it.user == user }
    fun text(id: String) = draft(id)?.body ?: notes[id]?.body ?: ""
    fun lecture(classId: String?, date: String) = notes.values.firstOrNull { it.isLecture && it.classId == classId && it.date == date }
    fun hand(classId: String?, date: String) = pages.filter { it.kind == "lecture" && it.classId == classId && it.date == date && !it.blank }.minByOrNull { it.id }
    fun state(id: String): Saving = refused[id]?.let { Saving.Refused(it) } ?: if (draft(id) == null) Saving.Saved else if (unreachable) Saving.Waiting else Saving.Sending
}

/**
 * Your notes, kept on the device so they open with no signal, and saved as you type without losing anything: the same rules as
 * ios/Core/NoteStore.swift and the website's lib/notes.js. Everything here runs on `scope`'s one thread.
 */
class NoteStore(private val wire: Wire, private val folder: File, private val client: String, private val scope: CoroutineScope, private val wait: Long = 800, private val disk: CoroutineDispatcher = Dispatchers.IO.limitedParallelism(1)) {
    private val state = MutableStateFlow(NotesNow()); val now: StateFlow<NotesNow> = state.asStateFlow()
    private val s get() = state.value
    private var rev = 0; private var session = 0 // goes up on sign-out, so late answers are ignored
    private var sending: Job? = null; private var sendingId: String? = null; private var timer: Job? = null; private var refreshing: Job? = null; private var fails = 0

    @Serializable private data class Cache(val user: String, val rev: Int, val notes: List<NoteItem>, val folders: List<NoteFolder>, val currentTerm: String, val pages: List<HandPage> = emptyList())
    init { folder.mkdirs()
        read<Cache>(CACHE)?.let { c -> rev = c.rev; state.value = NotesNow(c.user, c.notes.associateBy { it.id }, c.folders, c.currentTerm, loaded = true, pages = c.pages) }
        read<Map<String, Draft>>(DRAFTS)?.let { d -> state.update { it.copy(drafts = d) } } }
    private inline fun <reified T> read(name: String): T? = runCatching { json.decodeFromString<T>(File(folder, name).readText()) }.getOrNull()
    private val disks = mutableListOf<Job>()
    private fun write(name: String, text: () -> String) { disks.removeAll { it.isCompleted }; disks += scope.launch(disk) { runCatching { val f = File(folder, name); val t = File(folder, "$name.new"); java.io.FileOutputStream(t).use { it.write(text().toByteArray()); it.fd.sync() }; t.renameTo(f) } } }
    private fun saveCache() { val x = s; val r = rev; write(CACHE) { json.encodeToString(Cache(x.user, r, x.notes.values.toList(), x.folders, x.currentTerm, x.pages)) } }
    private fun saveDrafts() { val d = s.drafts; write(DRAFTS) { json.encodeToString(d) } }
    /** Everything typed so far is on the disk. */
    suspend fun settled() = disks.toList().joinAll()

    /** Signing out clears the notes. Typing that was never sent stays, and goes when that person signs in again. */
    fun signedOut() { session++; timer?.cancel(); refreshing?.cancel(); refreshing = null; rev = 0; state.value = NotesNow(drafts = s.drafts); scope.launch(disk) { File(folder, CACHE).delete() } }

    private suspend fun call(method: String, path: String, body: JsonElement? = null) = wire.send(method, path, body?.toString())

    @Serializable private data class Changes(val user: String? = null, val rev: Int, val full: Boolean = false, val folders: List<NoteFolder> = emptyList(), val notes: List<NoteItem> = emptyList())
    @Serializable private data class Listing(val notes: List<NoteItem> = emptyList(), val currentTerm: String = "")
    @Serializable private data class Pages(val drawings: List<HandPage> = emptyList())
    private inline fun <reified T> parse(text: String): T? = runCatching { json.decodeFromString<T>(text) }.getOrNull()

    /** Gets what changed. `names` also refreshes lecture numbers, which move when the semester's dates do, and the handwritten pages. */
    suspend fun refresh(names: Boolean = true) {
        val t = refreshing ?: scope.launch { load(names) }.also { refreshing = it }; t.join(); if (refreshing === t) refreshing = null
        if (s.drafts.isNotEmpty()) schedule(0)
    }
    private suspend fun load(names: Boolean) { val started = session
        try {
            var r = call("GET", "/notes/changes?since=$rev"); if (started != session) return
            state.update { it.copy(unreachable = false, unsupported = r.status == 404) }
            if (r.status != 200) return; var c = parse<Changes>(r.text) ?: return
            if (c.user != null && c.user != s.user) {
                if (rev != 0) { state.update { it.copy(notes = emptyMap(), pages = emptyList()) }; rev = 0; r = call("GET", "/notes/changes?since=0"); if (started != session || r.status != 200) return; c = parse<Changes>(r.text) ?: return }
                state.update { it.copy(user = c.user.orEmpty()) }
            }
            val next = (if (c.full) s.notes.filterKeys { s.draft(it) != null } else s.notes).toMutableMap()
            // One being typed in stays open; saving it brings it back.
            for (n in c.notes) if (n.deletedAt == null || s.draft(n.id) != null) next[n.id] = n else next -= n.id
            val changed = c.rev != rev || c.full || !s.loaded; rev = c.rev
            state.update { it.copy(notes = if (changed) next else it.notes, folders = c.folders, loaded = true) }
            if (names || changed) { val a = call("GET", "/notes"); if (started != session || a.status != 200) return; val l = parse<Listing>(a.text) ?: return
                state.update { o -> o.copy(currentTerm = l.currentTerm, notes = o.notes + l.notes.mapNotNull { n -> o.notes[n.id]?.takeIf { it.bodyRev == n.bodyRev }?.let { n.id to n.copy(body = it.body) } }) } }
            val d = call("GET", "/drawings"); if (started != session) return; val before = s.pages; if (d.status == 200) parse<Pages>(d.text)?.let { p -> state.update { it.copy(pages = p.drawings.filter { x -> x.kind != "file" }) } }
            if (names || changed || s.pages != before) saveCache()
        } catch (e: IOException) { if (started == session) state.update { it.copy(unreachable = true) } }
    }

    fun type(id: String, body: String) {
        val n = s.notes[id] ?: return; val old = s.draft(id); if (body == (old?.body ?: n.body.orEmpty())) return
        state.update { it.copy(refused = it.refused - id, drafts = if (body == n.body.orEmpty() && old?.new == null && sendingId != id && n.deletedAt == null) it.drafts - id else it.drafts + (id to Draft(it.user, body, old?.base ?: n.bodyRev, old?.new))) }
        saveDrafts(); schedule(wait)
    }
    private fun schedule(ms: Long) { timer?.cancel(); timer = scope.launch { delay(ms); scope.launch { flush() } } }

    /** Sends everything that's waiting, one note at a time. */
    suspend fun flush() {
        sending?.join(); if (sending?.isActive == true) return
        val t = scope.launch { sendAll() }; sending = t; t.join(); if (sending === t) sending = null
        if (s.drafts.keys.any { s.draft(it) != null && it !in s.refused }) { schedule(if (s.unreachable) listOf(3000L, 10_000, 30_000)[minOf(fails, 2)] else wait); if (s.unreachable) fails++ } else fails = 0
    }
    @Serializable private data class Answer(val note: NoteItem, val copy: NoteItem? = null)
    private suspend fun sendAll() { val started = session
        for (id in s.drafts.keys.sorted()) { val d = s.draft(id) ?: continue; if (id in s.refused) continue; sendingId = id
            try {
                val r = try { if (d.new == null) call("PATCH", "/notes/$id", buildJsonObject { put("body", d.body); put("client", client); put("base_rev", d.base) })
                    else call("POST", "/notes", buildJsonObject { put("body", d.body); put("client", client); put("id", id); put("title", d.new.title); if (d.new.classId != null) put("class_id", d.new.classId) else put("term", d.new.term) })
                } catch (e: IOException) { if (started == session) state.update { it.copy(unreachable = true) }; return }
                if (started != session) return; state.update { it.copy(unreachable = false) }
                val a = if (r.status in 200..299) parse<Answer>(r.text) else null
                if (a == null) {
                    val n = s.notes[id]
                    // Gone for good on the server, but there's writing here: make it again.
                    if (r.status == 404 && d.new == null && n != null) state.update { o -> o.copy(drafts = o.drafts + (id to (o.drafts[id] ?: d).copy(new = Draft.New(n.classId, n.term, n.title)))) }
                    else if (r.status in 400..499 && r.status !in listOf(401, 408, 429)) state.update { it.copy(refused = it.refused + (id to r.detail.ifEmpty { "The server didn't accept it." })) }
                    else { state.update { it.copy(unreachable = true) }; return } // it has a problem of its own; try again later
                    saveDrafts(); continue
                }
                state.update { o -> val later = o.drafts[id]?.takeIf { it.body != d.body }
                    // Changed somewhere else too: that version kept the note, and this text is beside it.
                    if (a.copy != null) o.copy(notes = o.notes + (id to a.note) + (a.copy.id to a.copy), moved = o.moved + (id to a.copy.id), drafts = o.drafts - id + if (later != null) mapOf(a.copy.id to Draft(d.user, later.body, a.copy.bodyRev)) else emptyMap())
                    else o.copy(notes = o.notes + (id to a.note), drafts = if (later != null) o.drafts + (id to Draft(d.user, later.body, a.note.bodyRev)) else o.drafts - id) }
                saveDrafts(); saveCache()
            } finally { sendingId = null } }
    }

    /** A new note, which works with no signal: the server hears about it when it can. */
    fun create(classId: String?, term: String, title: String = "Untitled", today: String = Day.today): String? { if (s.user.isEmpty()) return null; val id = UUID.randomUUID().toString()
        state.update { it.copy(notes = it.notes + (id to NoteItem(id, classId, term, date = today, path = (if (classId == null) "General/" else "") + "$title.md", title = title, body = "")), drafts = it.drafts + (id to Draft(it.user, "", 0, Draft.New(classId, term, title)))) }
        saveDrafts(); saveCache(); schedule(0); return id }

    /** Says what went wrong in its message. */
    private suspend fun ask(method: String, path: String, body: JsonElement? = null): NoteItem {
        val r = try { call(method, path, body) } catch (e: IOException) { throw Exception(AWAY) }
        return (if (r.status in 200..299) parse<Answer>(r.text)?.note else null) ?: throw Exception(r.detail.ifEmpty { "That didn't work. Try again." }) }
    private fun put(n: NoteItem) { state.update { it.copy(notes = it.notes + (n.id to n)) }; saveCache() }
    /** The note for a class on a day, made if there isn't one. */
    suspend fun openLecture(classId: String, date: String): String = s.lecture(classId, date)?.id ?: ask("POST", "/notes/lecture", buildJsonObject { put("class_id", classId); put("date", date) }).also(::put).id
    private suspend fun change(id: String, body: JsonObject) { flush(); if (s.draft(id)?.new != null) throw Exception(AWAY); put(ask("PATCH", "/notes/$id", body)) }
    suspend fun rename(id: String, title: String) { val d = s.draft(id)
        if (d?.new != null && sendingId != id) { state.update { it.copy(drafts = it.drafts + (id to d.copy(new = d.new.copy(title = title))), notes = it.notes + (id to it.notes.getValue(id).copy(title = title))) }; saveDrafts(); saveCache(); schedule(0) } // the server doesn't know it yet
        else change(id, buildJsonObject { put("title", title) }) }
    suspend fun move(id: String, classId: String?, term: String) = change(id, buildJsonObject { put("class_id", classId); if (classId == null) put("term", term) })
    suspend fun delete(id: String) { flush(); if (s.draft(id)?.new == null) ask("DELETE", "/notes/$id"); state.update { it.copy(drafts = it.drafts - id, notes = it.notes - id, refused = it.refused - id) }; saveDrafts(); saveCache() }
    suspend fun restore(id: String) { put(ask("POST", "/notes/$id/restore")) }
    suspend fun recentlyDeleted(): List<NoteItem> = try { parse<Listing>(call("GET", "/notes?deleted=true").also { if (it.status != 200) throw IOException() }.text)!!.notes } catch (e: IOException) { throw Exception("Couldn't load deleted notes. Check your connection.") }

    private companion object { const val CACHE = "notes-cache.json"; const val DRAFTS = "note-drafts.json"; const val AWAY = "Can't reach your server right now." }
}

/** A class's notes in two lists: your own, then the lecture notes with writing in them and the next class's. `blank` counts the lecture notes left out. */
class NoteGroups(notes: List<NoteItem>, today: String, showAll: Boolean = false, /** The days with handwriting, which count as written. */ private val drawn: Set<String> = emptySet()) {
    private val all = notes.filter { it.isLecture }.sortedWith(compareBy({ it.date }, { it.title })); val next = all.firstOrNull { it.date >= today }?.date
    private fun empty(n: NoteItem) = !n.written && n.date !in drawn && n.date != next
    val own = notes.filter { !it.isLecture }.sortedByDescending { it.updatedAt ?: "9" }; val lectures = all.filter { showAll || !empty(it) }; val blank = all.count(::empty)
}
