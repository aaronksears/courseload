package com.aaronksears.courseload

import org.json.JSONArray
import org.json.JSONObject
import java.io.RandomAccessFile
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneOffset
import java.time.temporal.ChronoUnit

class Reply(val status: Int, val text: String) {
    val ok get() = status in 200..299
    val json: JSONObject get() = runCatching { JSONObject(text) }.getOrDefault(JSONObject())
    val detail: String get() = json.opt("detail") as? String ?: ""
}

class HttpError(val status: Int, message: String) : Exception(message)

interface Http {
    fun send(method: String, path: String, json: JSONObject? = null, body: ByteArray? = null): Reply
}

fun Http.ok(method: String, path: String, json: JSONObject? = null): Reply = send(method, path, json).also {
    if (!it.ok) throw HttpError(it.status, it.detail.ifEmpty { "Server error ${it.status}" })
}

/** Sends one part: the same steps and piece sizes as ios/App/Uploader.swift. */
class PartUpload(private val store: JournalStore, private val http: Http, /** "android" or "windows". */ private val source: String = "android") {
    /** Returns the recording's id once everything has arrived, or null if there's more to do. */
    fun run(id: String): String? {
        var j = store.get(id) ?: return null

        // A recording that stopped before any audio was saved has nothing to upload.
        if (j.finished && j.uploadedBytes == 0L && store.audio(id).length() == 0L) {
            j.partId?.let { runCatching { http.send("DELETE", "/parts/$it") } }
            store.remove(id)
            return null
        }

        // 1. The recording on the server.
        val rid = j.recordingId ?: j.target.recordingId ?: j.target.new?.let { n ->
            store.serverId(n.key) ?: http.ok("POST", "/recordings", JSONObject()
                .put("class_id", n.classId ?: JSONObject.NULL).put("title", n.title).put("kind", n.kind).put("date", n.date))
                .json.getString("id").also { store.rememberServerId(n.key, it) }
        } ?: return null
        if (j.recordingId == null) j = store.update(id) { it.copy(recordingId = rid) } ?: return null

        // 2. This part of it.
        val pid = j.partId ?: run {
            val r = http.send("POST", "/recordings/$rid/parts", JSONObject()
                .put("source", source).put("original_name", "recording.aac").put("content_type", "audio/aac")
                .put("started_at", Instant.ofEpochMilli(j.startedAt).truncatedTo(ChronoUnit.SECONDS).toString()))
            if (r.status == 404) { store.orphan(id); return null }
            if (!r.ok) throw HttpError(r.status, r.detail.ifEmpty { "Server error ${r.status}" })
            r.json.getString("id")
        }
        if (j.partId == null) j = store.update(id) { it.copy(partId = pid) } ?: return null

        // 3. The audio, in pieces.
        while (!j.finishedOnServer) {
            j = store.get(id) ?: return null
            val left = store.audio(id).length() - j.uploadedBytes
            if (left <= 0 || (!j.finished && left < MIN_PIECE)) break // wait for more audio
            val data = ByteArray(minOf(left, PIECE).toInt())
            RandomAccessFile(store.audio(id), "r").use { it.seek(j.uploadedBytes); it.readFully(data) }
            var r = http.send("PUT", "/parts/$pid/chunks/${j.chunks}", body = data)
            // The last reply was lost and the piece has grown since, so it isn't the one the
            // server has. Asking for a piece far ahead makes it say where it really is.
            if (r.status == 409 && !r.json.has("expected") && "finished" !in r.detail) {
                r = http.send("PUT", "/parts/$pid/chunks/${j.chunks + 1000}", body = ByteArray(0))
            }
            j = when {
                r.status == 200 -> store.update(id) {
                    it.copy(uploadedBytes = it.uploadedBytes + data.size, chunks = it.chunks + 1, lastError = null)
                }
                // A reply was lost: carry on from where the server is.
                r.status == 409 && r.json.has("expected") -> store.update(id) {
                    it.copy(chunks = r.json.getInt("expected"), uploadedBytes = r.json.getLong("size"))
                }
                r.status == 409 && "finished" in r.detail -> store.update(id) { it.copy(uploadedBytes = store.audio(id).length()) } // already finished there
                r.status == 404 -> { store.orphan(id); return null }
                else -> throw HttpError(r.status, r.detail.ifEmpty { "Upload failed" })
            } ?: return null
        }

        // 4. Finish, then add the marks on the recording's whole timeline.
        j = store.get(id) ?: return null
        if (!j.finished || store.audio(id).length() > j.uploadedBytes) return null
        if (!j.finishedOnServer) {
            val r = http.send("POST", "/parts/$pid/finish", JSONObject().put("duration_sec", j.durationSec))
            if (!r.ok && r.status != 404) throw HttpError(r.status, r.detail.ifEmpty { "Server error ${r.status}" })
            j = store.update(id) { it.copy(finishedOnServer = true) } ?: return null
        }
        if (j.marks.isNotEmpty()) {
            val rec = http.ok("GET", "/recordings/$rid").json
            val have = rec.optJSONArray("marks") ?: JSONArray()
            val old = (0 until have.length()).map { have.getDouble(it) }
            val parts = rec.getJSONArray("parts").let { a -> (0 until a.length()).map { a.getJSONObject(it) } }
            val myStart = parts.firstOrNull { it.getString("id") == pid }?.let { utc(it.optString("started_at")) } ?: j.startedAt
            val offset = parts.filter { it.getString("id") != pid && (utc(it.optString("started_at")) ?: Long.MIN_VALUE) < myStart }
                .sumOf { it.optDouble("duration_sec", 0.0) }
            val mine = j.marks.map { offset + it }.filter { m -> old.none { Math.abs(it - m) < 0.05 } } // not twice after a lost reply
            if (mine.isNotEmpty()) http.ok("PATCH", "/recordings/$rid", JSONObject().put("marks", JSONArray(old + mine)))
        }
        store.remove(id)
        return rid
    }

    companion object {
        const val PIECE = 8L * 1024 * 1024
        const val MIN_PIECE = 512L * 1024

        /** The server stores times in UTC without a zone ("2027-01-14T17:02:11.5"). */
        fun utc(s: String?): Long? = runCatching {
            LocalDateTime.parse(s!!.removeSuffix("Z").substringBefore("+")).toInstant(ZoneOffset.UTC).toEpochMilli()
        }.getOrNull()
    }
}
