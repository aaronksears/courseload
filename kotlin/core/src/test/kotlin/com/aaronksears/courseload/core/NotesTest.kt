package com.aaronksears.courseload.core

import com.aaronksears.courseload.Reply
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.io.IOException
import java.nio.file.Files

/** The same cases as ios/tools/note-tests, against a small stand-in for the server's rules (backend/app/notes.py). */
class NotesTest {
    private class Server : Wire {
        class N(var title: String, var body: String, var rev: Int, var seen: Int, var classId: String?, var kind: String = "note", var date: String = "2027-01-06", var number: Int? = null, var deleted: Boolean = false)
        val all = linkedMapOf<String, N>(); var rev = 1; var user = "me"; var down = false; var lose = false; var during: (() -> Unit)? = null
        init { all["lec"] = N("2027-01-06 Bio", "", 1, 1, "c", "lecture", number = 1) }
        private fun out(id: String): JsonObject { val n = all.getValue(id); return buildJsonObject { put("id", id); put("class_id", n.classId); put("term", "Winter 2027"); put("kind", n.kind); put("date", n.date); put("number", n.number); put("title", n.title); put("body_rev", n.rev); put("body", n.body); put("written", n.body.isNotEmpty()); put("deleted_at", if (n.deleted) "2027-01-06" else null) } }
        fun elsewhere(id: String, text: String) { all.getValue(id).apply { body = text; this.rev++; seen = ++this@Server.rev } }
        fun gone(id: String) { all.getValue(id).apply { deleted = true; seen = ++this@Server.rev } }
        private fun answer(method: String, path: String, b: JsonObject?): Reply {
            fun saved(id: String, copy: String? = null) = Reply(200, buildJsonObject { put("note", out(id)); put("copy", copy?.let(::out) ?: JsonNull) }.toString())
            fun str(k: String) = (b?.get(k) as? JsonPrimitive)?.contentOrNull
            val id = path.removePrefix("/notes/").substringBefore('/')
            return when {
                path.startsWith("/notes/changes") -> { val since = path.substringAfter("since=").toInt(); val l = if (user != "me") emptyList() else all.filter { it.value.seen > since && !(since == 0 && it.value.deleted) }.keys
                    Reply(200, buildJsonObject { put("user", user); put("rev", rev); put("full", since == 0); putJsonArray("notes") { l.forEach { add(out(it)) } } }.toString()) }
                path.startsWith("/notes?deleted") || path == "/notes" && method == "GET" -> { val d = "deleted" in path; Reply(200, buildJsonObject { put("current_term", "Winter 2027"); putJsonArray("notes") { if (user == "me") all.filter { it.value.deleted == d }.keys.forEach { add(JsonObject(out(it) - if (d) "" else "body")) } } }.toString()) }
                path == "/drawings" -> Reply(200, """{"drawings":[{"id":"h","kind":"lecture","class_id":"c","date":"2027-01-06","text":"vectors"}]}""")
                path == "/notes" -> { val new = str("id")!!; val old = all[new]; if (old == null) all[new] = N(str("title")!!, str("body")!!, 1, ++rev, str("class_id")) else if (old.body != str("body")) { old.body = str("body")!!; old.rev++; old.seen = ++rev } /* sent twice */; saved(new) }
                path.endsWith("/restore") -> { all.getValue(id).apply { deleted = false; seen = ++this@Server.rev }; saved(id) }
                id !in all -> Reply(404, """{"detail":"Not found"}""")
                method == "DELETE" -> { gone(id); saved(id) }
                str("body") != null -> { val n = all.getValue(id); val text = str("body")!!; if (text.length > 1_000_000) return Reply(413, """{"detail":"This note is too big."}""")
                    if (text == n.body) return saved(id)
                    if (b!!["base_rev"]!!.jsonPrimitive.int != n.rev) { all["copy"] = N(n.title + " (copy)", text, 1, ++rev, n.classId); return saved(id, "copy") }
                    n.body = text; n.rev++; n.deleted = false; n.seen = ++rev; saved(id) }
                else -> { all.getValue(id).apply { str("title")?.let { title = it }; if ("class_id" in b!!) classId = str("class_id"); seen = ++this@Server.rev }; saved(id) }
            }
        }
        override suspend fun send(method: String, path: String, body: String?): Reply { if (down) throw IOException(); val r = answer(method, path, body?.let { Json.parseToJsonElement(it).jsonObject })
            if (method != "GET") { during?.let { during = null; it() }; if (lose) { lose = false; throw IOException() } }; yield(); return r }
        override suspend fun upload(path: String, files: List<Upload>) = Reply(200, "[]")
        override suspend fun download(path: String, to: File) {}
    }
    private class World(val server: Server, private val scope: CoroutineScope) { val dir: File = Files.createTempDirectory("notes").toFile(); var store = make(); private fun make() = NoteStore(server, dir, "android", scope, 60_000, scope.coroutineContext[kotlin.coroutines.ContinuationInterceptor] as CoroutineDispatcher)
        val s get() = store.now.value
        suspend fun reopen() { store.settled(); store = make() } }
    private fun world(test: suspend World.() -> Unit) = runBlocking { val scope = CoroutineScope(coroutineContext + Job()); val w = World(Server(), scope); try { withTimeout(20_000) { w.store.refresh(); w.test() } } finally { scope.cancel(); w.dir.deleteRecursively() } }

    @Test fun `typing is saved and changes elsewhere show up`() = world {
        assertEquals("Lecture 1", s.notes["lec"]!!.name); assertEquals("h", s.hand("c", "2027-01-06")?.id)
        store.type("lec", "typed"); assertEquals(Saving.Sending, s.state("lec")); store.flush(); assertEquals(Saving.Saved, s.state("lec")); assertEquals("typed", server.all["lec"]!!.body)
        server.elsewhere("lec", "from Obsidian"); store.refresh(); assertEquals("from Obsidian", s.text("lec"))
        server.all["lec"]!!.number = 2; store.refresh(); assertEquals("Lecture 2", s.notes["lec"]!!.name); assertEquals("from Obsidian", s.text("lec"))
    }
    @Test fun `no signal keeps everything through a restart`() = world {
        server.down = true; store.type("lec", "typed offline"); val new = store.create("c", "Winter 2027")!!; store.type(new, "made offline"); store.rename(new, "Exam ideas"); store.flush(); assertEquals(Saving.Waiting, s.state("lec"))
        reopen(); store.refresh(); assertEquals("typed offline", s.text("lec")); assertEquals("made offline", s.text(new)); assertEquals("Exam ideas", s.notes[new]!!.title)
        server.down = false; store.refresh(); store.flush(); assertEquals("typed offline", server.all["lec"]!!.body); assertEquals("made offline", server.all[new]!!.body); assertEquals("Exam ideas", server.all[new]!!.title); assertTrue(s.drafts.isEmpty())
    }
    @Test fun `a new note made twice by a lost answer is one note`() = world {
        server.lose = true; val id = store.create(null, "Winter 2027", "Twice")!!; store.flush(); store.type(id, "text"); store.flush(); store.flush(); store.refresh()
        assertEquals(1, s.notes.values.count { it.title.startsWith("Twice") }); assertEquals("text", s.text(id)); assertTrue(s.moved.isEmpty())
    }
    @Test fun `changed in both places keeps both, and typing goes on in the copy`() = world {
        server.elsewhere("lec", "theirs"); store.type("lec", "mine"); server.during = { store.type("lec", "mine, and more") }; store.flush()
        assertEquals("copy", s.moved["lec"]); assertEquals("theirs", s.text("lec")); assertEquals("mine, and more", s.text("copy")); store.flush(); assertEquals("mine, and more", server.all["copy"]!!.body); assertEquals("theirs", server.all["lec"]!!.body)
    }
    @Test fun `writing brings back a note deleted elsewhere`() = world {
        store.type("lec", "still writing"); server.gone("lec"); store.refresh(); store.flush(); assertEquals("still writing", server.all["lec"]!!.body); assertFalse(server.all["lec"]!!.deleted)
        store.type("lec", "again"); server.all -= "lec"; store.flush(); store.flush(); assertEquals("again", server.all["lec"]!!.body)
    }
    @Test fun `delete, restore and move`() = world {
        store.delete("lec"); assertNull(s.notes["lec"]); assertEquals(listOf("lec"), store.recentlyDeleted().map { it.id }); store.restore("lec"); assertNotNull(s.notes["lec"])
        store.move("lec", null, "Winter 2027"); assertNull(s.notes["lec"]!!.classId); server.gone("lec"); store.refresh(); assertNull(s.notes["lec"])
    }
    @Test fun `too big is kept here and says why`() = world { store.type("lec", "x".repeat(1_100_000)); store.flush(); assertEquals(Saving.Refused("This note is too big."), s.state("lec")); store.type("lec", "small"); store.flush(); assertEquals(Saving.Saved, s.state("lec")) }
    @Test fun `someone else never sees unsent typing, and it waits for its owner`() = world {
        server.down = true; store.type("lec", "private"); store.flush(); store.signedOut(); server.user = "you"; server.down = false; store.refresh(); store.flush(); assertNull(s.notes["lec"]); assertEquals("", s.text("lec")); assertEquals("", server.all["lec"]!!.body)
        store.signedOut(); server.user = "me"; store.refresh(); store.flush(); assertEquals("private", server.all["lec"]!!.body)
    }
    @Test fun `blank lecture notes are counted, not listed`() {
        fun n(id: String, date: String, written: Boolean) = NoteItem(id, "c", kind = "lecture", date = date, written = written)
        val g = NoteGroups(listOf(n("1", "2027-01-04", true), n("2", "2027-01-06", false), n("3", "2027-01-08", false), n("4", "2027-01-11", false), n("5", "2027-01-05", false), NoteItem("o", "c")), "2027-01-07", drawn = setOf("2027-01-05"))
        assertEquals(listOf("1", "5", "3"), g.lectures.map { it.id }); assertEquals(2, g.blank); assertEquals("2027-01-08", g.next); assertEquals(listOf("o"), g.own.map { it.id })
    }
}
