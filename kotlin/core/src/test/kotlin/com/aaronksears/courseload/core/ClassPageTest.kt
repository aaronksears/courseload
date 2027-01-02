package com.aaronksears.courseload.core

import com.aaronksears.courseload.Reply
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File

class ClassPageTest {
    private val k = Klass("c", "Bio", meetingDays = "M,W", term = "Winter")
    private val term = Term("Winter", "2027-01-04", "2027-01-20", listOf(DayOff("2027-01-11", null, "Holiday")))
    private fun rec(id: String, date: String) = ClassRecording(id, "c", "", "lecture", date, 60.0, "transcribed")
    private fun note(id: String, date: String, words: String = "") = NoteItem(id = id, classId = "c", kind = "lecture", date = date, preview = words, written = words.isNotEmpty())

    @Test fun `meetings skip days off and keep their numbers`() {
        assertEquals(listOf("2027-01-04", "2027-01-06", "2027-01-13", "2027-01-18", "2027-01-20"), Meeting.days(k, term))
        assertEquals(emptyList<String>(), Meeting.days(k, term.copy(endDate = null))); assertEquals(emptyList<String>(), Meeting.days(k.copy(meetingDays = null), term)); assertEquals(emptyList<String>(), Meeting.days(k, null))
    }
    @Test fun `each day is recorded, missed, today, or still to come`() {
        val all = Meeting.all(k, term, listOf(rec("r1", "2027-01-06"), rec("r2", "2027-01-06"), rec("r3", "2027-01-08")), "2027-01-13")
        assertEquals(listOf("MISSED", "RECORDED", "EXTRA", "TODAY", "UPCOMING", "UPCOMING"), all.map { it.state.name }); assertEquals(listOf(1, 2, null, 3, 4, 5), all.map { it.number }); assertEquals(2, all[1].recordings.size)
    }
    @Test fun `days off the schedule are listed only when something was written`() {
        val all = Meeting.all(k, term, emptyList(), "2027-01-13", listOf(note("n1", "2027-01-05"), note("n2", "2027-01-07", "words"), note("n3", "2027-01-06")), setOf("2027-01-09"))
        assertEquals(listOf("2027-01-04", "2027-01-06", "2027-01-07", "2027-01-09", "2027-01-13", "2027-01-18", "2027-01-20"), all.map { it.date }); assertEquals("n3", all[1].note?.id); assertTrue(all[3].drawn)
    }
    @Test fun `days and sites are said plainly`() {
        assertEquals("Monday and Wednesday", k.dayNames); assertEquals("Monday, Wednesday and Friday", k.copy(meetingDays = "F,M,W").dayNames); assertEquals("", k.copy(meetingDays = null).dayNames)
        assertEquals("https://canvas.edu/1", k.copy(siteUrl = "canvas.edu/1").site); assertEquals("http://x.org", k.copy(siteUrl = "http://x.org").site); for (bad in listOf("", "javascript:alert(1)", "not a site", "intent://x")) assertNull(bad, k.copy(siteUrl = bad).site)
    }

    private class Server(val answer: (String, String, String?) -> Reply) : Wire { val sent = mutableListOf<Triple<String, String, String?>>()
        override suspend fun send(method: String, path: String, body: String?): Reply { sent += Triple(method, path, body); return answer(method, path, body) }
        override suspend fun upload(path: String, files: List<Upload>) = Reply(200, "[]"); override suspend fun download(path: String, to: File) {}
        override suspend fun bytes(method: String, path: String, type: String, body: ByteArray): Reply { sent += Triple(method, path, type + "\n" + String(body)); return Reply(200, """{"created":2,"duplicates_skipped":1,"errors":["Row 4: no date"]}""") } }
    private fun run(s: Server, test: suspend (Store) -> Unit) = runBlocking { val scope = CoroutineScope(coroutineContext + Job()); try { test(Store(s, object : Shelf { override val account = "me"; override var filter = "current"; override fun read() = json.encodeToString(Data.serializer(), Data("me", listOf(k), listOf(Assignment("a", "c", "Lab", dueDate = "2027-01-14")), loaded = true)); override fun write(text: String) {}; override fun clear() {} }, scope)) } finally { scope.cancel() } }

    /** The server would empty whatever it isn't sent. */
    @Test fun `archiving sends back everything the server knows`() { val whole = """{"id":"c","name":"Bio","term":"Winter","summary_instructions":"short","something_new":"kept","archived":false}"""
        val s = Server { m, _, b -> Reply(200, if (m == "PUT") b!! else whole) }
        run(s) { store -> assertTrue(store.archive("c", true)); val put = json.parseToJsonElement(s.sent.last().third!!).jsonObject; assertEquals(JsonObject(json.parseToJsonElement(whole).jsonObject + patch("archived" to true)), put); assertEquals(true, store.data.value.klass("c")?.archived) } }
    @Test fun `a class that can't be deleted stays`() { var ok = false; val s = Server { _, _, _ -> if (ok) Reply(200, "{}") else Reply(500, "{}") }
        run(s) { store -> assertFalse(store.deleteClass("c")); assertNotNull(store.data.value.klass("c")); ok = true; assertTrue(store.deleteClass("c")); assertNull(store.data.value.klass("c")); assertTrue(store.data.value.assignments.isEmpty()) } }
    @Test fun `importing sends the file and says what happened`() { val s = Server { _, _, _ -> Reply(200, "[]") }
        run(s) { store -> val r = store.importWork("c", Upload("my \"work\".csv", "text/csv", "title,due".toByteArray()))!!; assertEquals("Imported 2 assignments. 1 already existed. Skipped 1: Row 4: no date", r.words); val sent = s.sent.first { "/import/" in it.second }; assertEquals("/import/class/c/csv", sent.second); assertTrue("name=\"file\"; filename=\"my 'work'.csv\"" in sent.third!!); assertTrue("title,due" in sent.third!!) } }
}
