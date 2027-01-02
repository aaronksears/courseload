package com.aaronksears.courseload.core

import com.aaronksears.courseload.Reply
import kotlinx.coroutines.*
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.io.IOException

class StoreTest {
    private class Box : Shelf { override var account: String? = "me@home"; var text: String? = null; override fun read() = text; override fun write(text: String) { this.text = text }; override fun clear() { text = null }; override var filter = "current" }
    private class Server : Wire {
        val asked = mutableListOf<String>()
        /** Answers waiting to be given, by what was asked. */
        var answer: suspend (String, String, String?) -> Reply = { _, _, _ -> Reply(200, "[]") }
        override suspend fun send(method: String, path: String, body: String?): Reply { asked += "$method $path ${body ?: ""}".trim(); return answer(method, path, body) }
        override suspend fun upload(path: String, files: List<Upload>) = Reply(200, "[]")
        override suspend fun download(path: String, to: File) {}
    }
    private val a = Assignment("a", "c", "Lab", dueDate = "2027-01-14")
    private fun text(x: Assignment) = json.encodeToString(Assignment.serializer(), x)
    private fun saved(vararg l: Assignment) = json.encodeToString(Data.serializer(), Data("me@home", listOf(Klass("c", "Bio")), l.toList(), loaded = true))
    private fun run(box: Box = Box().apply { text = saved(a) }, test: suspend CoroutineScope.(Store, Server, Box) -> Unit) = runBlocking {
        val server = Server(); val scope = CoroutineScope(coroutineContext + Job())
        try { test(Store(server, box, scope, coroutineContext[kotlin.coroutines.ContinuationInterceptor] as CoroutineDispatcher), server, box) } finally { scope.cancel() }
    }

    @Test fun `a change shows at once and goes back when it's refused`() = run { s, server, _ ->
        val hold = CompletableDeferred<Unit>()
        server.answer = { _, _, _ -> hold.await(); Reply(422, """{"detail":[{"msg":"Value error, No."}]}""") }
        val j = launch { assertFalse(s.update("a", patch("status" to "done"))) }; yield()
        assertTrue(s.data.value.assignment("a")!!.isDone); assertEquals("a", s.finished.value?.id)
        hold.complete(Unit); j.join()
        assertFalse(s.data.value.assignment("a")!!.isDone); assertNull(s.finished.value); assertEquals("No.", s.notice.value?.text)
    }
    @Test fun `quick taps are sent in order and an early answer can't undo a later tap`() = run { s, server, _ ->
        val holds = List(2) { CompletableDeferred<Unit>() }; var n = 0
        server.answer = { _, _, b -> val i = n++; holds[i].await(); Reply(200, text(a.copy(status = if (i == 0) "in_progress" else "done"))) }
        val one = launch { s.setStatus("a", WorkStatus.IN_PROGRESS) }; yield(); val two = launch { s.setStatus("a", WorkStatus.DONE) }; repeat(5) { yield() }
        assertEquals(1, server.asked.size); holds[0].complete(Unit); one.join()
        assertTrue("the second tap still shows", s.data.value.assignment("a")!!.isDone)
        holds[1].complete(Unit); two.join(); assertEquals(2, server.asked.size); assertTrue(s.data.value.assignment("a")!!.isDone)
    }
    @Test fun `when the last of two fails it goes back to what was saved`() = run { s, server, _ ->
        var n = 0; server.answer = { _, _, _ -> if (n++ == 0) Reply(200, text(a.copy(status = "in_progress"))) else throw IOException() }
        listOf(launch { s.setStatus("a", WorkStatus.IN_PROGRESS) }, launch { s.setStatus("a", WorkStatus.DONE) }).joinAll()
        assertEquals(WorkStatus.IN_PROGRESS, s.data.value.assignment("a")!!.work); assertTrue(s.data.value.offline)
    }
    @Test fun `loading keeps a change that's still on its way`() = run { s, server, _ ->
        val hold = CompletableDeferred<Unit>()
        server.answer = { m, p, _ -> if (m == "PUT") { hold.await(); Reply(200, text(a.copy(status = "done"))) } else Reply(200, when (p) { "/assignments" -> "[${text(a)}]"; "/classes" -> """[{"id":"c","name":"Bio"}]"""; else -> "[]" }) }
        val j = launch { s.setStatus("a", WorkStatus.DONE) }; yield(); s.load(); assertTrue(s.data.value.assignment("a")!!.isDone); hold.complete(Unit); j.join(); assertTrue(s.data.value.assignment("a")!!.isDone)
    }
    @Test fun `offline shows the saved copy`() = run { s, server, _ -> server.answer = { _, _, _ -> throw IOException() }; s.load(); assertTrue(s.data.value.offline); assertEquals("Lab", s.data.value.work.single().title) }
    @Test fun `another account never sees the last one's work`() = run { s, server, box ->
        val hold = CompletableDeferred<Unit>(); server.answer = { _, _, _ -> hold.await(); Reply(200, text(a.copy(id = "b"))) }
        val j = launch { s.create("c", patch("title" to "x")) }; yield()
        box.account = "her@home"; s.accountChanged(); hold.complete(Unit); j.join()
        assertTrue(s.data.value.assignments.isEmpty()); assertNull(box.text)
    }
    @Test fun `a saved copy from someone else isn't used`() = run(Box().apply { text = saved(a); account = "her@home" }) { s, _, _ -> assertTrue(s.data.value.assignments.isEmpty()) }
    @Test fun `a refused delete comes back in its place`() = run(Box().apply { text = saved(a, a.copy(id = "b"), a.copy(id = "z")) }) { s, server, _ ->
        server.answer = { _, _, _ -> Reply(500, "") }; assertFalse(s.delete("b")); assertEquals("abz", s.data.value.assignments.joinToString("") { it.id })
    }
    @Test fun `moving offers undo and undo clears the day`() = run { s, server, _ ->
        server.answer = { _, _, b -> Reply(200, text(a.with(json.parseToJsonElement(b!!) as Map<String, kotlinx.serialization.json.JsonElement>))) }
        assertTrue(s.plan("a", "2027-01-12")); repeat(20) { yield() }
        assertEquals("2027-01-12", s.data.value.assignment("a")!!.plannedDate); s.notice.value!!.run(); repeat(20) { yield() }
        assertNull(s.data.value.assignment("a")!!.scheduledDate); assertEquals("""PUT /assignments/a {"scheduled_date":null}""", server.asked.last())
    }
    @Test fun `it's written down for next time`() = run { s, server, box -> server.answer = { _, _, _ -> Reply(200, text(a.copy(title = "New"))) }; s.update("a", patch("title" to "New")); delay(500); assertTrue("New" in box.text!!) }
}
