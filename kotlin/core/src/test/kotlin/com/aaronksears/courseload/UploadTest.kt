package com.aaronksears.courseload

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.IOException

/** A stand-in for backend/app/routers/recordings.py, with the same piece rules. */
class FakeServer : Http {
    class Part(val rec: String, val startedAt: String) { val data = ByteArrayOutputStream(); var chunks = 0; var last = 0; var done = false; var duration = 0.0 }
    val recordings = linkedMapOf<String, JSONObject>()
    val parts = linkedMapOf<String, Part>()
    val marks = mutableMapOf<String, JSONArray>()
    var offline = false
    var loseReplyTo: String? = null // do the work for this method, then drop the connection once
    var during: (() -> Unit)? = null // runs in the middle of the next piece

    override fun send(method: String, path: String, json: JSONObject?, body: ByteArray?): Reply {
        if (offline) throw IOException("offline")
        val r = handle(method, path, json, body)
        if (loseReplyTo == method) { loseReplyTo = null; throw IOException("connection lost") }
        return r
    }

    private fun handle(method: String, path: String, json: JSONObject?, body: ByteArray?): Reply {
        val p = path.trim('/').split("/")
        return when {
            method == "POST" && path == "/recordings" -> { val id = "r${recordings.size + 1}"; recordings[id] = json!!; marks[id] = JSONArray(); Reply(200, """{"id":"$id"}""") }
            method == "POST" && p.last() == "parts" -> {
                if (p[1] !in recordings) return Reply(404, "{}")
                val id = "p${parts.size + 1}"; parts[id] = Part(p[1], json!!.getString("started_at").removeSuffix("Z")); Reply(200, """{"id":"$id"}""")
            }
            method == "PUT" -> {
                val part = parts[p[1]] ?: return Reply(404, "{}")
                val i = p[3].toInt()
                during?.let { during = null; it() }
                if (part.done) return Reply(409, """{"detail":"This part is already finished"}""")
                if (i == part.chunks - 1) return if (body!!.size == part.last) Reply(200, "{}") else Reply(409, """{"detail":"Piece doesn't match the one already saved"}""")
                if (i != part.chunks) return Reply(409, """{"expected":${part.chunks},"size":${part.data.size()}}""")
                part.data.write(body!!); part.chunks++; part.last = body.size; Reply(200, "{}")
            }
            p.last() == "finish" -> { parts[p[1]]!!.apply { done = true; duration = json!!.getDouble("duration_sec") }; Reply(200, "{}") }
            method == "GET" -> Reply(200, JSONObject().put("marks", marks[p[1]]).put("parts", JSONArray(parts.filter { it.value.rec == p[1] }.map { (id, x) ->
                JSONObject().put("id", id).put("started_at", x.startedAt).put("duration_sec", x.duration) })).toString())
            method == "PATCH" -> { marks[p[1]] = json!!.getJSONArray("marks"); Reply(200, "{}") }
            method == "DELETE" -> { parts.remove(p[1]); Reply(200, "{}") }
            else -> Reply(405, "{}")
        }
    }
}

class UploadTest {
    @get:Rule val tmp = TemporaryFolder()
    private lateinit var store: JournalStore
    private val server = FakeServer()
    private val new = NewRecording("c1", "Lecture 3", "lecture", "2027-01-14")

    @Before fun setUp() { store = JournalStore(tmp.newFolder()) }

    private fun part(audio: ByteArray, finished: Boolean = true, marks: List<Double> = emptyList(), at: Long = 1_800_000_000_000, n: NewRecording = new): PartJournal {
        val j = PartJournal(Target(null, n, n.title, "Biology", null), "me", at, finished = finished, durationSec = 60.0, marks = marks)
        store.save(j)
        store.audio(j.id).writeBytes(audio)
        return j
    }
    private fun bytes(n: Int) = ByteArray(n) { (it * 31 + it / 7).toByte() }
    private fun marksOf(rid: String) = server.marks[rid]!!.let { a -> (0 until a.length()).map { a.getDouble(it) } }

    @Test fun sendsEverythingInPiecesThenForgetsIt() {
        val audio = bytes(18 * 1024 * 1024)
        val j = part(audio, marks = listOf(5.0))
        assertEquals("r1", PartUpload(store, server).run(j.id))
        val p = server.parts["p1"]!!
        assertArrayEquals(audio, p.data.toByteArray())
        assertEquals(3, p.chunks)
        assertTrue(p.done)
        assertEquals(listOf(5.0), marksOf("r1"))
        assertTrue(store.all().isEmpty())
        assertFalse(store.audio(j.id).exists())
    }

    @Test fun noSignalKeepsItAndALaterTrySucceeds() {
        val j = part(bytes(1000))
        server.offline = true
        assertThrows(IOException::class.java) { PartUpload(store, server).run(j.id) }
        assertEquals(1, store.all().size)
        server.offline = false
        assertEquals("r1", PartUpload(store, server).run(j.id))
    }

    @Test fun aLostReplyNeverDuplicatesAudio() {
        val audio = bytes(10 * 1024 * 1024)
        val j = part(audio)
        server.loseReplyTo = "PUT"
        assertThrows(IOException::class.java) { PartUpload(store, server).run(j.id) }
        PartUpload(store, server).run(j.id)
        assertArrayEquals(audio, server.parts["p1"]!!.data.toByteArray())
        assertTrue(server.parts["p1"]!!.done)
    }

    @Test fun aLostReplyWhileTheFileGrewStillLinesUp() {
        val audio = bytes(3_000_000)
        val j = part(audio.copyOf(1_000_000), finished = false)
        server.loseReplyTo = "PUT"
        assertThrows(IOException::class.java) { PartUpload(store, server).run(j.id) }
        store.audio(j.id).writeBytes(audio) // more was recorded, so the retried piece is a different size
        store.update(j.id) { it.copy(finished = true) }
        PartUpload(store, server).run(j.id)
        assertArrayEquals(audio, server.parts["p1"]!!.data.toByteArray())
    }

    @Test fun marksAreNotAddedTwice() {
        val j = part(bytes(1000), marks = listOf(1.0, 2.5))
        server.loseReplyTo = "PATCH"
        assertThrows(IOException::class.java) { PartUpload(store, server).run(j.id) }
        PartUpload(store, server).run(j.id)
        assertEquals(listOf(1.0, 2.5), marksOf("r1"))
    }

    @Test fun aSecondPartJoinsTheSameRecordingAndItsMarksMoveAlong() {
        PartUpload(store, server).run(part(bytes(1000), marks = listOf(10.0)).id)
        PartUpload(store, server).run(part(bytes(1000), marks = listOf(4.0), at = 1_800_000_600_000).id)
        assertEquals(1, server.recordings.size)
        assertEquals(listOf(10.0, 64.0), marksOf("r1"))
    }

    @Test fun uploadsWhileRecordingButNeverFinishesEarly() {
        val j = part(bytes(600 * 1024), finished = false)
        assertNull(PartUpload(store, server).run(j.id))
        assertEquals(600 * 1024, server.parts["p1"]!!.data.size())
        assertFalse(server.parts["p1"]!!.done)
        store.audio(j.id).appendBytes(bytes(1000)) // too little to bother sending yet
        PartUpload(store, server).run(j.id)
        assertEquals(1, server.parts["p1"]!!.chunks)
    }

    @Test fun aMarkAndStopDuringAPieceAreKept() {
        val j = part(bytes(700 * 1024), finished = false)
        server.during = { store.update(j.id) { it.copy(finished = true, durationSec = 58.0, marks = listOf(7.0)) } }
        assertEquals("r1", PartUpload(store, server).run(j.id))
        assertEquals(listOf(7.0), marksOf("r1"))
        assertEquals(58.0, server.parts["p1"]!!.duration, 0.0)
    }

    @Test fun aRecordingDeletedOnTheServerKeepsItsAudio() {
        val j = part(bytes(1000))
        store.update(j.id) { it.copy(recordingId = "gone") }
        assertNull(PartUpload(store, server).run(j.id))
        assertTrue(store.all().isEmpty())
        assertTrue(store.audio(j.id).exists())
    }

    @Test fun anEmptyRecordingIsDropped() {
        val j = part(ByteArray(0))
        assertNull(PartUpload(store, server).run(j.id))
        assertTrue(server.recordings.isEmpty() && store.all().isEmpty())
    }

    @Test fun aCrashLeavesAPartThatFinishesWithTheAudioItHas() {
        val frame = Adts.header(100) + ByteArray(100)
        val j = part(ByteArrayOutputStream().apply { repeat(469) { write(frame) }; write(frame, 0, 50) }.toByteArray(), finished = false)
        JournalStore(store.dir).recover(activeId = null)
        val r = store.get(j.id)!!
        assertTrue(r.finished)
        assertEquals(469 * 1024 / 48000.0, r.durationSec, 1e-9)
    }

    @Test fun recoverLeavesTheRecordingInProgressAlone() {
        val j = part(bytes(10), finished = false)
        store.recover(activeId = j.id)
        assertFalse(store.get(j.id)!!.finished)
    }

    @Test fun journalsSurviveARoundTrip() {
        val j = part(bytes(1), marks = listOf(1.5)).copy(lastError = "x", partId = "p")
        store.save(j)
        assertEquals(j, JournalStore(store.dir).get(j.id))
        val bare = j.copy(target = Target("r9", null, "T", "C", "#fff"), partId = null)
        store.save(bare)
        assertEquals(bare, store.get(j.id))
    }
}
