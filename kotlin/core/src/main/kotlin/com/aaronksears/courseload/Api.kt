package com.aaronksears.courseload

import com.aaronksears.courseload.core.Upload
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.util.UUID

/** Talks to the CourseLoad server with the app's sign-in token. Blocking. */
class Api(val server: String, val token: String?, private val agent: String) : Http {
    override fun send(method: String, path: String, json: JSONObject?, body: ByteArray?): Reply =
        call(method, path, json?.toString()?.toByteArray() ?: body, if (json != null) "application/json" else "application/octet-stream")

    private fun call(method: String, path: String, data: ByteArray?, type: String, to: File? = null): Reply {
        line?.let { l -> val h = buildMap { put("User-Agent", agent); token?.let { put("Authorization", "Bearer $it") }; if (data != null) put("Content-Type", type) }; val a = l("$server/api$path", method, h, data, to); if (a.status == 200 && to != null) return Reply(200, ""); return read(a.status, a.type, a.text) }
        val c = URL("$server/api$path").openConnection() as HttpURLConnection
        try {
            c.requestMethod = method
            c.connectTimeout = 15_000
            c.readTimeout = 60_000
            c.instanceFollowRedirects = false // never carry the token to another address
            c.setRequestProperty("User-Agent", agent)
            token?.let { c.setRequestProperty("Authorization", "Bearer $it") }
            if (data != null) {
                c.doOutput = true
                c.setFixedLengthStreamingMode(data.size)
                c.setRequestProperty("Content-Type", type)
                c.outputStream.use { it.write(data) }
            }
            val status = c.responseCode
            if (to != null && status == 200) { to.outputStream().use { out -> c.inputStream.use { it.copyTo(out) } }; return Reply(status, "") }
            val text = (if (status >= 400) c.errorStream else c.inputStream)?.use { it.readBytes().decodeToString() } ?: ""
            return read(status, c.contentType, text)
        } finally {
            c.disconnect()
        }
    }

    private fun read(status: Int, type: String?, text: String): Reply {
        // A sign-in page or an error page from something in front of the server.
        if (type?.contains("text/html") == true || status in 300..399) throw HttpError(if (status in 200..399) 502 else status, "The server isn't answering properly right now.")
        return Reply(status, text)
    }

    /** Attaches files, the way a web form does. */
    fun upload(path: String, files: List<Upload>, fields: Map<String, String> = emptyMap()): Reply {
        val edge = "CourseLoad-${UUID.randomUUID()}"; val out = ByteArrayOutputStream()
        for ((k, v) in fields) out.write("--$edge\r\nContent-Disposition: form-data; name=\"$k\"\r\n\r\n$v\r\n".toByteArray())
        for (f in files) {
            val name = f.name.replace(Regex("[\"\r\n]"), "'")
            out.write("--$edge\r\nContent-Disposition: form-data; name=\"files\"; filename=\"$name\"\r\nContent-Type: ${f.type}\r\n\r\n".toByteArray()); out.write(f.bytes); out.write("\r\n".toByteArray())
        }
        out.write("--$edge--\r\n".toByteArray())
        return call("POST", path, out.toByteArray(), "multipart/form-data; boundary=$edge")
    }
    fun bytes(method: String, path: String, type: String, body: ByteArray): Reply = call(method, path, body, type)
    fun download(path: String, to: File): Reply = call("GET", path, null, "", to)

    class Answer(val status: Int, val type: String?, val text: String)
    companion object {
        /** Another way to reach the web, for computers: Java's own can't send PATCH there. Takes the address, method, headers and body, and writes a 200 to the file if there is one. */
        @Volatile var line: ((String, String, Map<String, String>, ByteArray?, File?) -> Answer)? = null
    }
}

/** Turns what someone types into a server address, or explains what's wrong with it. */
object ServerAddress {
    fun parse(typed: String): Result<String> = runCatching {
        val t = typed.trim().trimEnd('/')
        require(t.isNotEmpty()) { "Enter your CourseLoad address." }
        val hasScheme = "://" in t
        val u = runCatching { URI(if (hasScheme) t else "https://$t") }.getOrNull()
        val host = u?.host?.lowercase()
        require(u != null && host != null && u.scheme.lowercase() in listOf("http", "https") && u.userInfo == null) { "That address doesn't look right." }
        val scheme = if (!hasScheme && isHome(host)) "http" else u.scheme.lowercase()
        // Over plain http anyone on the way could read the password, so only at home.
        require(scheme == "https" || isHome(host)) { "Use https:// for this address, so your password stays private." }
        "$scheme://$host" + if (u.port > 0) ":${u.port}" else ""
    }

    fun isHome(host: String): Boolean {
        if (host == "localhost" || host.endsWith(".local") || host.endsWith(".lan") || host.endsWith(".home.arpa") || '.' !in host) return true
        val p = host.split(".").map { it.toIntOrNull() ?: return false }
        return p.size == 4 && (p[0] == 10 || p[0] == 127 || (p[0] == 192 && p[1] == 168) || (p[0] == 172 && p[1] in 16..31) || (p[0] == 100 && p[1] in 64..127))
    }
}
