package com.aaronksears.courseload

import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.UUID

/** A recording that's created on the server when there's a connection. */
data class NewRecording(val classId: String?, val title: String, val kind: String, val date: String,
                        val key: String = UUID.randomUUID().toString())

/** What a recording is for: a part of one already on the server, or a new one. */
data class Target(val recordingId: String?, val new: NewRecording?, val title: String, val className: String, val color: String?)

/**
 * One piece of audio and what's left to send. Saved next to its audio as <id>.json,
 * so nothing is lost to a crash, a dead battery or a classroom with no signal.
 */
data class PartJournal(
    val target: Target,
    val account: String, // whose recording this is, so it never uploads to someone else's account
    val startedAt: Long,
    val id: String = UUID.randomUUID().toString(),
    val recordingId: String? = null,
    val partId: String? = null,
    val uploadedBytes: Long = 0,
    val chunks: Int = 0,
    val finished: Boolean = false,
    val finishedOnServer: Boolean = false,
    val durationSec: Double = 0.0,
    val marks: List<Double> = emptyList(), // seconds into this part
    val lastError: String? = null,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("id", id).put("account", account).put("startedAt", startedAt)
        .put("recordingId", recordingId).put("partId", partId)
        .put("uploadedBytes", uploadedBytes).put("chunks", chunks)
        .put("finished", finished).put("finishedOnServer", finishedOnServer)
        .put("durationSec", durationSec).put("marks", JSONArray(marks)).put("lastError", lastError)
        .put("target", JSONObject()
            .put("recordingId", target.recordingId).put("title", target.title)
            .put("className", target.className).put("color", target.color)
            .put("new", target.new?.let {
                JSONObject().put("key", it.key).put("classId", it.classId).put("title", it.title).put("kind", it.kind).put("date", it.date)
            }))

    companion object {
        private fun JSONObject.str(k: String): String? = if (isNull(k)) null else getString(k)

        fun fromJson(o: JSONObject): PartJournal {
            val t = o.getJSONObject("target")
            val n = t.optJSONObject("new")
            val m = o.getJSONArray("marks")
            return PartJournal(
                target = Target(t.str("recordingId"),
                    n?.let { NewRecording(it.str("classId"), it.getString("title"), it.getString("kind"), it.getString("date"), it.getString("key")) },
                    t.getString("title"), t.getString("className"), t.str("color")),
                account = o.getString("account"), startedAt = o.getLong("startedAt"), id = o.getString("id"),
                recordingId = o.str("recordingId"), partId = o.str("partId"),
                uploadedBytes = o.getLong("uploadedBytes"), chunks = o.getInt("chunks"),
                finished = o.getBoolean("finished"), finishedOnServer = o.getBoolean("finishedOnServer"),
                durationSec = o.getDouble("durationSec"), marks = (0 until m.length()).map { m.getDouble(it) },
                lastError = o.str("lastError"),
            )
        }
    }
}

/** The recordings folder. The recorder and the uploader both change journals, so every change is made here under one lock. */
class JournalStore(val dir: File) {
    init { dir.mkdirs() }

    fun audio(id: String) = File(dir, "$id.aac")
    private fun file(id: String) = File(dir, "$id.json")
    private val keys = File(dir, "recording-keys")

    @Synchronized fun all(): List<PartJournal> = (dir.listFiles { f -> f.name.endsWith(".json") } ?: emptyArray())
        .mapNotNull { f -> runCatching { PartJournal.fromJson(JSONObject(f.readText())) }.getOrNull() }
        .sortedBy { it.startedAt }

    @Synchronized fun get(id: String): PartJournal? =
        file(id).takeIf { it.exists() }?.let { runCatching { PartJournal.fromJson(JSONObject(it.readText())) }.getOrNull() }

    @Synchronized fun save(j: PartJournal) = write(file(j.id), j.toJson().toString())

    /** Change the newest saved copy, so a mark or Stop made during an upload isn't overwritten by it. */
    @Synchronized fun update(id: String, change: (PartJournal) -> PartJournal): PartJournal? =
        get(id)?.let(change)?.also(::save)

    @Synchronized fun remove(id: String) {
        file(id).delete()
        audio(id).delete()
    }

    /** The recording was deleted on the server. Keep the audio, stop trying. */
    @Synchronized fun orphan(id: String) { file(id).renameTo(File(dir, "$id.json.orphaned")) }

    /** Parts left unfinished by a crash or a dead battery: close them with the audio they have. */
    @Synchronized fun recover(activeId: String?) {
        for (j in all()) if (!j.finished && j.id != activeId) {
            save(j.copy(finished = true, durationSec = Adts.scan(audio(j.id)).seconds))
        }
    }

    /** Which server recording a new recording became, so later parts of it join the same one. */
    @Synchronized fun serverId(key: String): String? =
        if (keys.exists()) JSONObject(keys.readText()).optString(key).ifEmpty { null } else null

    @Synchronized fun rememberServerId(key: String, id: String) {
        val o = if (keys.exists()) runCatching { JSONObject(keys.readText()) }.getOrDefault(JSONObject()) else JSONObject()
        write(keys, o.put(key, id).toString())
    }

    /** All of it or none of it: written beside the old file, then swapped in. */
    private fun write(f: File, text: String) {
        val tmp = File(dir, "${f.name}.tmp")
        FileOutputStream(tmp).use { it.write(text.toByteArray()); it.fd.sync() }
        Files.move(tmp.toPath(), f.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
    }
}

/** What the recorder should start with. */
data class RecordHint(val classId: String?, val recordingId: String?, val title: String?)
/** What's recorded here and hasn't reached the server. */
data class Uploads(val waiting: Int = 0, val bytes: Long = 0, val text: String = "")
