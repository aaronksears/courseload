package com.aaronksears.courseload

import android.content.Context
import android.content.SharedPreferences
import androidx.core.content.edit
import kotlinx.coroutines.flow.MutableStateFlow
import com.aaronksears.courseload.core.Upload
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.time.LocalDate
import java.util.UUID

/** Settings and the sign-in, in this app's private storage (and left out of phone backups). */
object Prefs {
    val sp: SharedPreferences by lazy { App.instance.getSharedPreferences("courseload", Context.MODE_PRIVATE) }
    fun text(key: String): String? = sp.getString(key, null)
    fun flag(key: String, default: Boolean) = sp.getBoolean(key, default)
    fun put(key: String, value: String?) = sp.edit { putString(key, value) }
    fun put(key: String, value: Boolean) = sp.edit { putBoolean(key, value) }
}

/** Who's signed in, and what the Record screen needs when there's no signal. */
object Session {
    data class State(val server: String, val username: String, val token: String)
    data class Offline(val classes: List<ClassInfo> = emptyList(), val terms: List<TermInfo> = emptyList(), val recordings: List<RecordingInfo> = emptyList())

    val state = MutableStateFlow(load())
    val data = MutableStateFlow(loadData())

    /** Ties recordings to the account that made them. */
    val account: String? get() = state.value?.let { "${it.username.lowercase()}@${it.server}" }

    private fun load(): State? {
        return State(Prefs.text("server") ?: return null, Prefs.text("username") ?: return null, Prefs.text("token") ?: return null)
    }

    private fun loadData() = Offline(
        runCatching { parseClasses(Prefs.text("classes")!!) }.getOrDefault(emptyList()),
        runCatching { parseTerms(Prefs.text("terms")!!) }.getOrDefault(emptyList()),
        runCatching { parseRecordings(Prefs.text("recordings")!!) }.getOrDefault(emptyList()),
    )

    /** Blocking. Throws with a message worth showing. */
    fun signIn(server: String, username: String, password: String) {
        val r = try {
            Api(server, null).send("POST", "/auth/token", JSONObject().put("username", username).put("password", password))
        } catch (e: IOException) {
            throw IOException("Can't reach that address. Check it, and your internet connection.")
        }
        if (r.status == 401) throw HttpError(401, "That username or password isn't right.")
        if (!r.ok) throw HttpError(r.status, r.detail.ifEmpty { "That address answered, but it doesn't look like a CourseLoad server." })
        val token = r.json.optString("token").ifEmpty { throw HttpError(500, "That address doesn't look like a CourseLoad server.") }
        val name = r.json.optJSONObject("user")?.optString("username")?.ifEmpty { null } ?: username
        Prefs.sp.edit { putString("server", server); putString("username", name); putString("token", token) }
        state.value = State(server, name, token)
        runCatching { refresh() }
        Uploader.kick()
    }

    fun signOut() {
        Prefs.sp.edit { for (k in listOf("token", "classes", "terms", "recordings", "digests", "colors")) remove(k) }
        state.value = null
        data.value = Offline()
        Digest.schedule()
    }

    /** Blocking. Classes, terms and today's recordings, kept for when there's no signal. */
    fun refresh() {
        val api = Api.current() ?: return
        val today = LocalDate.now().toString()
        val classes = api.ok("GET", "/classes").text
        val terms = api.ok("GET", "/terms").text
        val recordings = api.ok("GET", "/recordings?date_from=$today&date_to=$today").text
        if (Api.current()?.token != api.token) return // signed out or switched while loading
        Prefs.sp.edit { putString("classes", classes); putString("terms", terms); putString("recordings", recordings) }
        data.value = loadData()
    }
}

/** Talks to the CourseLoad server with the app's sign-in token. Blocking. */
class Api(private val server: String, val token: String?) : Http {
    override fun send(method: String, path: String, json: JSONObject?, body: ByteArray?): Reply =
        call(method, path, json?.toString()?.toByteArray() ?: body, if (json != null) "application/json" else "application/octet-stream")

    private fun call(method: String, path: String, data: ByteArray?, type: String, to: File? = null): Reply {
        val c = URL("$server/api$path").openConnection() as HttpURLConnection
        try {
            c.requestMethod = method
            c.connectTimeout = 15_000
            c.readTimeout = 60_000
            c.instanceFollowRedirects = false // never carry the token to another address
            c.setRequestProperty("User-Agent", "CourseLoad-Android/${BuildConfig.VERSION_CODE}")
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
            if (c.contentType?.contains("text/html") == true || status in 300..399) {
                // A sign-in page or an error page from something in front of the server.
                throw HttpError(if (status in 200..399) 502 else status, "The server isn't answering properly right now.")
            }
            return Reply(status, text)
        } finally {
            c.disconnect()
        }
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

    companion object {
        fun current(): Api? = Session.state.value?.let { Api(it.server, it.token) }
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
