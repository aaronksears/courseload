package com.aaronksears.courseload.core

import com.aaronksears.courseload.HttpError
import com.aaronksears.courseload.Reply
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import java.io.File
import java.io.IOException
import java.net.URLEncoder

/** A file to attach: its name, type and bytes. */
class Upload(val name: String, val type: String, val bytes: ByteArray)

/** The signed-in server. Throws IOException when it can't be reached. */
interface Wire {
    suspend fun send(method: String, path: String, body: String? = null): Reply
    suspend fun upload(path: String, files: List<Upload>): Reply
    suspend fun download(path: String, to: File)
    /** Files for a class, with the other fields its form has. */
    suspend fun upload(path: String, files: List<Upload>, fields: Map<String, String>): Reply = upload(path, files)
    /** Plain bytes: a piece of a recording, or a photo. */
    suspend fun bytes(method: String, path: String, type: String, body: ByteArray): Reply = throw UnsupportedOperationException()
}

/** Where the offline copy is kept on this device. */
interface Shelf {
    /** Whose sign-in this is, or null when signed out. */
    val account: String?
    fun read(): String?
    fun write(text: String)
    fun clear()
    var filter: String
    /** The last answer to one page's request, for when there's no signal. `clear` empties these too. */
    fun kept(who: String, path: String): String? = null
    fun keep(who: String, path: String, text: String) {}
}

/** A short message, with a button like "Undo" if there's something to do about it. */
class Notice(val text: String, val error: Boolean = false, val label: String? = null, val run: () -> Unit = {})

@Serializable data class Data(
    val account: String = "", val classes: List<Klass> = emptyList(), val assignments: List<Assignment> = emptyList(), val templates: List<Template> = emptyList(),
    val terms: List<Term> = emptyList(), val todos: List<Todo> = emptyList(), val blocks: Map<String, WorkBlock> = emptyMap(), val events: Map<String, List<CalEvent>> = emptyMap(),
    /** It has loaded at least once, now or on an earlier day. */
    val loaded: Boolean = false,
    /** The server couldn't be reached, so this is the saved copy. */
    @kotlinx.serialization.Transient val offline: Boolean = false,
    /** "current" (not archived), "all", "archived" or "term:<name>". */
    @kotlinx.serialization.Transient val filter: String = "current",
) {
    private val byId by lazy { classes.associateBy { it.id } }
    private val jobs by lazy { assignments.associateBy { it.id } }
    fun klass(id: String?) = byId[id]
    fun assignment(id: String?) = jobs[id]
    val visibleClasses by lazy { classes.filter { when { filter == "all" -> true; filter == "archived" -> it.archived == true; filter.startsWith("term:") -> it.term == filter.drop(5); else -> it.archived != true } } }
    val work by lazy { visibleClasses.map { it.id }.toSet().let { ids -> assignments.filter { it.classId in ids } } }
    /** Newest semester first. */
    val termNames by lazy { classes.mapNotNull { it.term?.ifEmpty { null } }.distinct().sortedByDescending(::termKey) }
    fun blocksOn(day: String) = blocks.values.filter { it.date == day }.sortedBy { it.start }
    /** Unfinished work that isn't planned for a day, soonest first. */
    fun others(day: String) = work.filter { it.plannedDate != day && !it.isDone }.sortedWith(compareBy({ it.plannedDate }, { it.title }))
    fun day(day: String, today: String = Day.today) = DayPlan(day, today, visibleClasses, terms, events[day].orEmpty(), blocksOn(day), work)
}

/**
 * Everything the screens show: loaded from the server, kept on the device for offline use, and changed right away. A change shows
 * at once, goes to the server, and is put back with a message if the server refuses it. The same rules as ios/Core/Store.swift.
 * Everything here runs on `scope`'s one thread.
 */
class Store(private val wire: Wire, @PublishedApi internal val shelf: Shelf, val scope: CoroutineScope, @PublishedApi internal val disk: CoroutineDispatcher = Dispatchers.IO) {
    private val now = MutableStateFlow(Data(filter = shelf.filter))
    val data: StateFlow<Data> = now.asStateFlow()
    val notice = MutableStateFlow<Notice?>(null)
    /** The assignment you just finished, for a small celebration. Empty again if it couldn't be saved. */
    val finished = MutableStateFlow<Assignment?>(null)
    private val d get() = now.value
    /** Goes up at every sign-in and sign-out, so an answer for the last account is never shown to the next. */
    private var turn = 0

    init { restore() }

    /** Runs a change that outlives the screen that asked for it. */
    fun act(work: suspend Store.() -> Unit): Job = scope.launch { work() }

    fun say(text: String, error: Boolean = false) { notice.value = Notice(text, error) }
    fun say(text: String, label: String, run: () -> Unit) { notice.value = Notice(text, label = label, run = run) }

    // Loading

    private fun restore() {
        val saved = shelf.account?.let { who -> shelf.read()?.let { runCatching { json.decodeFromString<Data>(it) }.getOrNull() }?.takeIf { it.account == who } }
        now.value = (saved ?: Data(account = shelf.account.orEmpty())).copy(filter = shelf.filter)
    }
    /** After signing in or out: nothing from the last account may show. */
    fun accountChanged() {
        if (shelf.account.orEmpty() == d.account) return
        turn++; lines.clear(); finished.value = null; notice.value = null
        shelf.clear(); setFilter("current"); restore()
    }

    suspend fun load() {
        if (shelf.account == null) return
        try {
            coroutineScope {
                val c = async { get<List<Klass>>("/classes") }; val a = async { get<List<Assignment>>("/assignments") }; val t = async { get<List<Term>>("/terms") }
                val tp = async { optional { get<List<Template>>("/templates") } }; val td = async { optional { get<List<Todo>>("/todos") } } // an older server has none
                val classes = c.await(); val work = a.await(); val terms = t.await(); val templates = tp.await(); val todos = td.await()
                now.update { o ->
                    // A change still on its way stays as you made it.
                    o.copy(classes = classes, assignments = work.map { n -> if (n.id in lines) o.assignment(n.id) ?: n else n }, terms = terms,
                        templates = templates ?: o.templates, todos = todos ?: o.todos, loaded = true, offline = false)
                }
            }
            if (d.filter.startsWith("term:") && d.filter.drop(5) !in d.termNames) setFilter("current")
            keep()
        } catch (e: IOException) { now.update { it.copy(offline = true) } } catch (e: CancellationException) { throw e } catch (e: Exception) { say(words(e), true) }
    }
    fun setFilter(f: String) { shelf.filter = f; now.update { it.copy(filter = f) } }

    /** Work blocks and calendar events for some days. */
    suspend fun loadDays(from: String, to: String) = coroutineScope {
        launch { optional { get<List<WorkBlock>>("/blocks?start=$from&end=$to") }?.let { l -> now.update { o -> o.copy(blocks = o.blocks.filterValues { it.date < from || it.date > to } + l.associateBy { it.id }) } } }
        launch { optional { get<PersonSchedule>("/schedule?view=week&start=$from&end=$to") }?.let { p -> val old = Day.add(-14, Day.today); now.update { o -> o.copy(events = o.events.filterKeys { it >= old } + p.days.associate { it.date to it.events }) } } }
    }.join().also { keep() }

    private suspend fun <T> optional(work: suspend () -> T): T? = try { work() } catch (e: CancellationException) { throw e } catch (e: Exception) { null }

    // Assignments

    /** Changes to one assignment that are still on their way, and how it was last saved. */
    private class Line(var saved: Assignment) { var last: Job? = null; var waiting = 0 }
    private val lines = mutableMapOf<String, Line>()

    /** It changes on screen first. If the server says no, it goes back and a message explains. */
    suspend fun update(id: String, p: Patch): Boolean {
        val before = d.assignment(id) ?: return false
        val after = WeekPlan.applied(p, before)
        replace(after)
        // Celebrated right away, like the change itself.
        val done = !before.isDone && after.isDone
        if (done) finished.value = after else if (before.isDone && !after.isDone && finished.value?.id == id) finished.value = null
        // Changes to one assignment go to the server one at a time, in the order they were made.
        val line = lines.getOrPut(id) { Line(before) }; val earlier = line.last
        val send = scope.async { earlier?.join(); runCatching { send<Assignment>("PUT", "/assignments/$id", JsonObject(p)) } }
        line.last = send; line.waiting++
        val answer = send.await()
        answer.onSuccess { line.saved = it }
        line.waiting--
        // Only the last answer is shown, so an earlier one can't undo a newer tap.
        if (line.waiting == 0 && lines[id] === line) { lines.remove(id); replace(line.saved) }
        return answer.fold({ saved ->
            // Finishing a study session moves its exam's progress.
            val exam = saved.studyForId
            if (exam != null && "status" in p) optional { get<Assignment>("/assignments/$exam") }?.let { if (exam !in lines) replace(it) }
            keep(); true
        }, { e -> if (done && finished.value?.id == id) finished.value = null; failed(e) })
    }
    suspend fun setStatus(id: String, s: WorkStatus) { d.assignment(id)?.let { WeekPlan.status(it, s) }?.let { update(id, it) } }

    suspend fun create(classId: String, body: Patch): Assignment? = attempt { send<Assignment>("POST", "/assignments/class/$classId", JsonObject(body)).also(::add) }
    suspend fun createSeries(classId: String, body: Patch): List<Assignment> = attempt { send<List<Assignment>>("POST", "/assignments/class/$classId/series", JsonObject(body)).onEach(::add) }.orEmpty()
    suspend fun applyTemplate(id: String, classId: String, body: Patch): Assignment? = attempt { send<Assignment>("POST", "/templates/$id/apply", JsonObject(body + patch("class_id" to classId))).also(::add) }
    suspend fun saveTemplate(body: Patch): Template? = attempt { send<Template>("POST", "/templates", JsonObject(body)).also { t -> now.update { it.copy(templates = it.templates + t) } } }

    suspend fun delete(id: String, withSessions: Boolean = false): Boolean {
        val parent = d.assignment(id)?.studyForId
        return removing({ it.id == id || withSessions && it.studyForId == id }) {
            ok("DELETE", "/assignments/$id" + if (withSessions) "?with_sessions=true" else "")
            // The exam's sessions stay, as ordinary items.
            if (!withSessions) now.update { o -> o.copy(assignments = o.assignments.map { if (it.studyForId == id) it.copy(studyForId = null) else it }) }
            if (parent != null) optional { get<Assignment>("/assignments/$parent") }?.let(::replace)
        }
    }
    suspend fun updateSeries(series: String, from: String, body: Patch) = attempt { send<List<Assignment>>("PUT", "/assignments/series/$series?from_date=$from", JsonObject(body)).forEach(::replace) } != null
    suspend fun deleteSeries(series: String, from: String?) = removing({ it.seriesId == series && (from == null || it.dueDate >= from) }) { ok("DELETE", "/assignments/series/$series" + if (from != null) "?from_date=$from" else "") }

    private suspend fun removing(which: (Assignment) -> Boolean, work: suspend () -> Unit): Boolean {
        val gone = d.assignments.withIndex().filter { which(it.value) }
        now.update { o -> o.copy(assignments = o.assignments.filterNot(which)) }
        if (attempt(work) != null) return true
        now.update { o -> o.copy(assignments = o.assignments.toMutableList().apply { for ((i, a) in gone) if (none { it.id == a.id }) add(minOf(i, size), a) }) }
        return false
    }
    private fun add(a: Assignment) = now.update { o -> if (o.assignment(a.id) != null) o else o.copy(assignments = o.assignments + a) }
    private fun replace(a: Assignment) = now.update { o -> o.copy(assignments = o.assignments.map { if (it.id == a.id) a else it }) }

    // Checklists. Each answer is the whole assignment again.

    suspend fun addStep(a: String, title: String) = steps(a, "POST", "/assignments/$a/subtasks", patch("title" to title)) { it }
    suspend fun updateStep(a: String, step: String, p: Patch) = steps(a, "PUT", "/subtasks/$step", p) { l -> l.map { if (it.id == step) it.with(p) else it } }
    suspend fun deleteStep(a: String, step: String) = steps(a, "DELETE", "/subtasks/$step", null) { l -> l.filter { it.id != step } }
    suspend fun orderSteps(a: String, ids: List<String>) = steps(a, "PUT", "/assignments/$a/subtasks/order", patch("ids" to ids)) { l -> ids.mapNotNull { i -> l.firstOrNull { it.id == i } } }
    private suspend fun steps(a: String, method: String, path: String, body: Patch?, show: (List<Subtask>) -> List<Subtask>): Boolean {
        val before = d.assignment(a) ?: return false
        replace(before.copy(subtasks = show(before.subtasks.orEmpty())))
        val saved = attempt { send<Assignment>(method, path, body?.let(::JsonObject)) }
        // Put back only the steps, in case something else about it changed meanwhile.
        replace(saved ?: (d.assignment(a) ?: return false).copy(subtasks = before.subtasks))
        return saved != null
    }

    // Files

    suspend fun files(a: String): List<AssignmentFile>? = optional { get<List<AssignmentFile>>("/assignments/$a/files") }
    suspend fun attach(a: String, files: List<Upload>) = attempt { check(guarded { wire.upload("/assignments/$a/files", files) }) } != null
    suspend fun deleteFile(f: AssignmentFile) = attempt { ok("DELETE", "/files/${f.id}") } != null
    suspend fun download(f: AssignmentFile, to: File) = attempt { wire.download("/files/${f.id}?download=true", to) } != null

    // Planning

    /** Moves an assignment or a to-do to a day. False when it's already there. */
    fun plan(id: String, day: String): Boolean {
        val t = d.todos.firstOrNull { it.dragId == id }
        if (t != null) { if (t.date == day) return false; act { updateTodo(t.id, patch("date" to day)) }; return true }
        val a = d.assignment(id) ?: return false; val p = WeekPlan.move(a, day) ?: return false
        act {
            if (!update(id, p)) return@act
            val where = if (day == Day.today && a.dueDate >= day) "today" else Day.format(day, "EEEE")
            say(if (a.dueDate < day) "Moved to $where. That's after it's due, ${Day.inline(a.dueDate)}." else "Moved to $where.", "Undo") { act { update(id, WeekPlan.undo(p, a)) } }
        }
        return true
    }
    /** Takes it off the day it was planned for, back to the day it's due. */
    fun putBack(id: String, from: String): Boolean {
        val a = d.assignment(id) ?: return false
        if (a.plannedDate != from || a.dueDate == from) return false
        val p = WeekPlan.move(a, null) ?: return false
        act { if (update(id, p)) say("Moved back to the day it's due.", "Undo") { act { update(id, WeekPlan.undo(p, a)) } } }
        return true
    }

    // Study plans

    suspend fun previewPlan(exam: String, body: Patch): List<PlanPreview.Session> = send<PlanPreview>("POST", "/assignments/$exam/study-plan/preview", JsonObject(body)).sessions
    suspend fun savePlan(exam: String, body: Patch) = changed { send("POST", "/assignments/$exam/study-plan", JsonObject(body)) }
    suspend fun respread(exam: String, sunday: Boolean) = changed { send("POST", "/assignments/$exam/study-plan/respread", JsonObject(patch("skip_weekdays" to StudyPlan.skip(sunday), "today" to Day.today))) }
    private suspend fun changed(work: suspend () -> WorkChanged): Boolean { val c = attempt(work) ?: return false; val new = c.assignments.associateBy { it.id }
        now.update { o -> val old = o.assignments.map { it.id }.toSet(); o.copy(assignments = o.assignments.filter { it.id !in c.deleted }.map { new[it.id] ?: it } + c.assignments.filter { it.id !in old }) }; keep(); return true }

    // Blocks of time

    suspend fun createBlock(body: Patch): WorkBlock? = attempt { send<WorkBlock>("POST", "/blocks", JsonObject(body)).also(::put) }
    suspend fun updateBlock(id: String, p: Patch): Boolean {
        val before = d.blocks[id] ?: return false
        put(before.with(p))
        val saved = attempt { send<WorkBlock>("PUT", "/blocks/$id", JsonObject(p)) }
        put(saved ?: before); return saved != null
    }
    suspend fun deleteBlock(id: String): Boolean {
        val before = d.blocks[id] ?: return false
        now.update { it.copy(blocks = it.blocks - id) }
        if (attempt { ok("DELETE", "/blocks/$id") } != null) return true
        put(before); return false
    }
    private fun put(b: WorkBlock) = now.update { it.copy(blocks = it.blocks + (b.id to b)) }

    // To-dos

    suspend fun createTodo(title: String, date: String?): Todo? = attempt { send<Todo>("POST", "/todos", JsonObject(patch("title" to title) + if (date != null) patch("date" to date) else emptyMap())).also { t -> todos { it + t } } }
    suspend fun updateTodo(id: String, p: Patch): Boolean {
        val before = d.todos.firstOrNull { it.id == id } ?: return false
        fun swap(t: Todo) = todos { l -> l.map { if (it.id == id) t else it } }
        swap(before.with(p))
        val saved = attempt { send<Todo>("PUT", "/todos/$id", JsonObject(p)) }
        swap(saved ?: before); return saved != null
    }
    /** Deletes a to-do and offers to put it back where it was. */
    suspend fun removeTodo(t: Todo): Boolean {
        val next = d.todos.getOrNull(d.todos.indexOfFirst { it.id == t.id } + 1)?.id
        if (attempt { ok("DELETE", "/todos/${t.id}") } == null) return false
        todos { l -> l.filter { it.id != t.id } }; keep()
        say("Deleted ${t.title}.", "Undo") { act {
            val new = createTodo(t.title, t.date) ?: return@act
            if (t.isDone) updateTodo(new.id, patch("status" to t.status))
            if (next != null && d.todos.any { it.id == next }) {
                val ids = Todo.moving(new.id, next, d.todos).map { it.id }
                optional { send<List<Todo>>("PUT", "/todos/order", JsonObject(patch("ids" to ids))) }?.let { l -> todos { l } }
            }
        } }
        return true
    }
    private fun todos(f: (List<Todo>) -> List<Todo>) = now.update { it.copy(todos = f(it.todos)) }

    // Classes

    /** The server replaces everything it knows about a class, so it gets its own answer back with just this changed. */
    suspend fun archive(id: String, on: Boolean): Boolean = attempt { val now = get<JsonObject>("/classes/$id"); send<Klass>("PUT", "/classes/$id", JsonObject(now + patch("archived" to on))) }?.let { k -> this.now.update { d -> d.copy(classes = d.classes.map { if (it.id == id) k else it }) }; keep(); true } ?: false
    suspend fun deleteClass(id: String): Boolean { if (attempt { ok("DELETE", "/classes/$id") } == null) return false; now.update { d -> d.copy(classes = d.classes.filter { it.id != id }, assignments = d.assignments.filter { it.classId != id }) }; keep(); return true }
    /** Sends only what changed: the rest goes back as the server had it. */
    suspend fun updateClass(id: String, p: Patch): Klass? = attempt { val now = get<JsonObject>("/classes/$id"); send<Klass>("PUT", "/classes/$id", JsonObject(now + p)) }?.also(::put)
    suspend fun createClass(p: Patch): Klass? = attempt { send<Klass>("POST", "/classes", JsonObject(p)) }?.also(::put)
    private fun put(k: Klass) { now.update { d -> d.copy(classes = if (d.classes.any { it.id == k.id }) d.classes.map { if (it.id == k.id) k else it } else d.classes + k) }; keep() }
    suspend fun archiveTerm(term: String, on: Boolean = true): Boolean { if (attempt { ok("POST", "/classes/archive-term", JsonObject(patch("term" to term, "archived" to on))) } == null) return false
        now.update { d -> d.copy(classes = d.classes.map { if ((it.term ?: "") == term) it.copy(archived = on) else it }) }; keep(); return true }

    /** Saves a semester under its old name. Null when it worked, "" when another one already has the new name, and otherwise what went wrong. */
    suspend fun saveTerm(name: String, p: Patch): String? = try { send<Term>("PUT", "/terms/${escaped(name)}", JsonObject(p)); load(); null }
        catch (e: CancellationException) { throw e } catch (e: Exception) { if (e is HttpError && e.status == 409) "" else words(e) }
    suspend fun deleteTerm(name: String): Boolean = attempt { ok("DELETE", "/terms/${escaped(name)}") }.let { if (it != null) load(); it != null }
    suspend fun saveTemplate(id: String, p: Patch): Boolean = attempt { send<Template>("PUT", "/templates/$id", JsonObject(p)) }?.let { t -> now.update { d -> d.copy(templates = d.templates.map { if (it.id == id) t else it }) }; keep(); true } ?: false
    suspend fun deleteTemplate(id: String): Boolean { if (attempt { ok("DELETE", "/templates/$id") } == null) return false; now.update { d -> d.copy(templates = d.templates.filter { it.id != id }) }; keep(); return true }
    /** A calendar was added, removed or had events hidden: forget every saved day, then load this week. */
    suspend fun calendarsChanged() { now.update { it.copy(events = emptyMap()) }; val w = Day.weekStart(Day.today); loadDays(w, Day.add(6, w)) }

    suspend fun importWork(id: String?, f: Upload): Imported? { val csv = f.name.substringAfterLast('.', "").lowercase() in listOf("csv", "tsv", "txt"); val edge = "CourseLoad-" + java.util.UUID.randomUUID()
        val body = "--$edge\r\nContent-Disposition: form-data; name=\"file\"; filename=\"${f.name.replace(Regex("[\"\r\n]"), "'")}\"\r\nContent-Type: ${if (csv) "text/csv" else "text/xml"}\r\n\r\n".toByteArray() + f.bytes + "\r\n--$edge--\r\n".toByteArray()
        return attempt { reply<Imported> { bytes("POST", if (id == null) "/import/csv" else "/import/class/$id/${if (csv) "csv" else "xml"}", "multipart/form-data; boundary=$edge", body) } }?.also { load() } }

    // Plumbing

    suspend inline fun <reified T> get(path: String): T = send("GET", path)
    suspend inline fun <reified T> send(method: String, path: String, body: JsonElement? = null): T { val text = answer(method, path, body); return withContext(disk) { json.decodeFromString<T>(text) } }
    @PublishedApi internal suspend fun answer(method: String, path: String, body: JsonElement?): String = check(guarded { wire.send(method, path, body?.toString()) }).text
    /** What this answered last time, kept on the device. Null if it never has. */
    suspend inline fun <reified T> recall(path: String): T? { val who = shelf.account ?: return null; return withContext(disk) { shelf.kept(who, path)?.let { runCatching { json.decodeFromString<T>(it) }.getOrNull() } } }
    /** Asks the server, and keeps the answer for `recall`. */
    suspend inline fun <reified T> fresh(path: String): T { val who = shelf.account; val text = answer("GET", path, null); return withContext(disk) { json.decodeFromString<T>(text).also { if (who != null) shelf.keep(who, path, text) } } }
    /** Sends files or plain bytes, and reads the answer. */
    suspend inline fun <reified T> reply(crossinline work: suspend Wire.() -> Reply): T { val text = sent { work() }; return withContext(disk) { json.decodeFromString<T>(text) } }
    suspend fun sent(work: suspend Wire.() -> Reply): String = check(guarded { wire.work() }).text
    /** Runs something that can fail. If it does, a message says why and this is null. */
    suspend fun <T : Any> ask(work: suspend Store.() -> T): T? = attempt { work() }
    /** The same words a failed change shows. */
    fun why(e: Throwable) = words(e)
    suspend fun ok(method: String, path: String, body: JsonElement? = null) { answer(method, path, body) }
    /** Saves something from the server to a file here. */
    suspend fun fetch(path: String, to: File) = wire.download(path, to)
    private suspend fun guarded(work: suspend () -> Reply): Reply { val t = turn; val r = work(); if (t != turn) throw CancellationException("Another account signed in"); return r }
    private fun check(r: Reply): Reply {
        if (r.ok) return r
        // Either {"detail": "words"} or a list of what was wrong with the form.
        val detail = runCatching { json.parseToJsonElement(r.text).jsonObject["detail"] }.getOrNull()
        val text = (detail as? JsonPrimitive)?.contentOrNull ?: ((detail as? JsonArray)?.firstOrNull() as? JsonObject)?.get("msg")?.jsonPrimitive?.contentOrNull
        throw HttpError(r.status, text.orEmpty().removePrefix("Value error, "))
    }

    private suspend fun <T : Any> attempt(work: suspend () -> T): T? = try { work().also { keep() } } catch (e: Exception) { failed(e); null }
    private fun failed(e: Throwable): Boolean {
        if (e is CancellationException) throw e
        if (e is IOException) now.update { it.copy(offline = true) }
        say(words(e), true); return false
    }
    private fun words(e: Throwable) = when {
        e is IOException -> "Can't reach your server right now."
        e is HttpError && e.status == 401 -> "Your sign-in ended. Sign in again."
        e is HttpError -> e.message!!.ifEmpty { "Server error ${e.status}" }
        else -> "The server sent something this app doesn't understand."
    }

    private var saving: Job? = null
    private fun keep() {
        val who = shelf.account ?: return
        saving?.cancel()
        // Several changes in a row are written once.
        saving = scope.launch { delay(300); val text = d.copy(account = who); withContext(disk) { val s = json.encodeToString(Data.serializer(), text); withContext(NonCancellable) { if (shelf.account == who) shelf.write(s) } } }
    }

    companion object { fun escaped(s: String): String = URLEncoder.encode(s, "UTF-8").replace("+", "%20") }
}
