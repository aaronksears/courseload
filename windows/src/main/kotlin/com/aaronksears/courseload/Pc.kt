package com.aaronksears.courseload

import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.Keep
import com.aaronksears.courseload.look.LookStore
import com.sun.jna.Library
import com.sun.jna.Native
import com.sun.jna.Structure
import com.sun.jna.platform.win32.Crypt32Util
import java.io.File
import java.io.IOException
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import java.time.Duration
import java.util.Base64
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.swing.Swing
import org.json.JSONArray
import org.json.JSONObject

/** This computer: where the app keeps things, and what Windows says about power and motion. */
object Pc {
    val windows = System.getProperty("os.name").startsWith("Windows")
    val build = System.getProperty("courseload.build")?.toIntOrNull() ?: 1
    /** Kept until you sign out, and never in the app's own folder (CourseLoad, beside this one), which installing and uninstalling can empty. Only your own Windows account can read this folder. */
    val home: File = (System.getProperty("courseload.home") ?: System.getenv("COURSELOAD_HOME"))?.let(::File) ?: if (windows) File(System.getenv("LOCALAPPDATA") ?: (System.getProperty("user.home") + "\\AppData\\Local"), "CourseLoad Data") else File(System.getProperty("user.home"), "Library/Application Support/CourseLoad for Windows")
    val files = File(home, "data").apply { mkdirs() }
    /** Can be thrown away. */
    val cache = File(home, "cache").apply { mkdirs() }
    /** Fonts and the icon, beside the app. */
    val parts: File get() = File(System.getProperty("compose.application.resources.dir") ?: "build/parts/common")
    val fonts: File get() = System.getProperty("courseload.fonts")?.let(::File) ?: File(parts, "fonts")

    /** All of it or none of it: written beside the old file, then swapped in. */
    fun write(f: File, text: String) { f.parentFile.mkdirs(); val t = File(f.path + ".new"); t.writeText(text); t.replace(f) }

    @Suppress("FunctionName") private interface Kernel : Library { fun SetThreadExecutionState(flags: Int): Int; fun GetSystemPowerStatus(s: Power): Boolean }
    @Suppress("FunctionName") private interface User : Library { fun SystemParametersInfoW(what: Int, n: Int, out: IntArray, flags: Int): Boolean }
    @Structure.FieldOrder("ac", "flag", "percent", "saver", "left", "full") class Power : Structure() { @JvmField var ac: Byte = 0; @JvmField var flag: Byte = 0; @JvmField var percent: Byte = 0; @JvmField var saver: Byte = 0; @JvmField var left = 0; @JvmField var full = 0 }
    private val kernel by lazy { if (windows) Native.load("kernel32", Kernel::class.java) else null }
    private val user by lazy { if (windows) Native.load("user32", User::class.java) else null }
    /** While it's on, the PC doesn't go to sleep by itself. It belongs to the thread that asks. */
    fun awake(on: Boolean) { runCatching { kernel?.SetThreadExecutionState(if (on) 0x80000001.toInt() else 0x80000000.toInt()) } }
    /** Battery saver is on. */
    val saving: Boolean get() = runCatching { kernel?.let { k -> Power().let { k.GetSystemPowerStatus(it) && it.saver.toInt() == 1 } } }.getOrNull() ?: false
    /** Animations are turned off in Windows' settings. */
    val still: Boolean get() = runCatching { user?.let { u -> IntArray(1).let { u.SystemParametersInfoW(0x1042, 0, it, 0) && it[0] == 0 } } }.getOrNull() ?: false
}

/** Settings, in one small file. */
object Prefs {
    private val file = File(Pc.files, "settings.json")
    private val all: JSONObject by lazy { runCatching { JSONObject(file.readText()) }.getOrDefault(JSONObject()) }
    @Synchronized fun text(key: String): String? = all.opt(key) as? String
    @Synchronized fun flag(key: String, default: Boolean) = all.optBoolean(key, default)
    @Synchronized fun put(key: String, value: String?) { if (value == null) all.remove(key) else all.put(key, value); save() }
    @Synchronized fun put(key: String, value: Boolean) { all.put(key, value); save() }
    private fun save() { runCatching { Pc.write(file, all.toString()) } }
}

/** Who's signed in. The sign-in is encrypted so only this Windows account can read it. */
object Session {
    data class State(val server: String, val username: String, val token: String)
    val state = MutableStateFlow(load())
    /** Ties recordings and offline copies to the account that made them. */
    val account: String? get() = state.value?.let { "${it.username.lowercase()}@${it.server}" }
    val agent = "CourseLoad-Windows/${Pc.build}"
    /** The recording for each class and day, newest first. */
    @Volatile var heard: Map<Pair<String, String>, String> = emptyMap(); private set

    private fun seal(s: String) = Base64.getEncoder().encodeToString(s.toByteArray().let { if (Pc.windows) Crypt32Util.cryptProtectData(it) else it })
    private fun unseal(s: String) = Base64.getDecoder().decode(s).let { if (Pc.windows) Crypt32Util.cryptUnprotectData(it) else it }.decodeToString()
    internal fun load(): State? = runCatching { JSONObject(unseal(Prefs.text("sign-in") ?: return null)).let { State(it.getString("server"), it.getString("username"), it.getString("token")) } }.getOrNull()

    /** Blocking. Throws with a message worth showing. */
    fun signIn(server: String, username: String, password: String) {
        val r = try { Api(server, null, agent).send("POST", "/auth/token", JSONObject().put("username", username).put("password", password)) } catch (e: IOException) { throw IOException("Can't reach that address. Check it, and your internet connection.") }
        if (r.status == 401) throw HttpError(401, "That username or password isn't right.")
        if (!r.ok) throw HttpError(r.status, r.detail.ifEmpty { "That address answered, but it doesn't look like a CourseLoad server." })
        val token = r.json.optString("token").ifEmpty { throw HttpError(500, "That address doesn't look like a CourseLoad server.") }
        val name = r.json.optJSONObject("user")?.optString("username")?.ifEmpty { null } ?: username
        Prefs.put("server", server); Prefs.put("sign-in", seal(JSONObject().put("server", server).put("username", name).put("token", token).toString()))
        state.value = State(server, name, token)
    }
    fun signOut() { Prefs.put("sign-in", null); heard = emptyMap(); state.value = null }
    fun remember(all: List<ClassRecording>) { heard = all.filter { it.classId != null }.associate { (it.classId!! to it.date) to it.id } }
    private val web by lazy { HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).connectTimeout(Duration.ofSeconds(15)).followRedirects(HttpClient.Redirect.NEVER).build() }
    init { Api.line = { url, method, headers, data, to -> val r = HttpRequest.newBuilder(URI(url)).timeout(Duration.ofSeconds(60)).method(method, if (data == null) HttpRequest.BodyPublishers.noBody() else HttpRequest.BodyPublishers.ofByteArray(data)).apply { headers.forEach(::header) }.build()
        try { val a = web.send(r, HttpResponse.BodyHandlers.ofInputStream()); val type = a.headers().firstValue("Content-Type").orElse(null); a.body().use { s -> if (to != null && a.statusCode() == 200) { to.outputStream().use { s.copyTo(it) }; Api.Answer(200, type, "") } else Api.Answer(a.statusCode(), type, s.readBytes().decodeToString()) } } catch (e: InterruptedException) { Thread.currentThread().interrupt(); throw IOException("Stopped") } } }
    fun api(): Api? = state.value?.let { Api(it.server, it.token, agent) }
}

/** What every page shares: classes and assignments, notes, and colors. */
object Planner {
    private val main = CoroutineScope(SupervisorJob() + Dispatchers.Swing.immediate)
    val looks by lazy { LookStore(object : Keep { override fun get(key: String) = Prefs.text(key); override fun put(key: String, value: String?) = Prefs.put(key, value) }) }
    val store by lazy { Store(Line, Box, main) }
    /** What's typed is kept apart from the offline copy, so clearing one never loses the other. */
    val notes by lazy { NoteStore(Line, File(Pc.files, "notes").apply { mkdirs() }, "windows", main) }
    fun accountChanged() { Player.close(); if (notes.now.value.user.isNotEmpty()) notes.signedOut(); store.accountChanged(); Uploader.kick() }

    private object Line : Wire {
        private suspend fun <T> api(work: (Api) -> T): T = withContext(Dispatchers.IO) { work(Session.api() ?: throw IOException("Signed out")) }
        override suspend fun send(method: String, path: String, body: String?) = api { it.send(method, path, body?.let(::JSONObject)) }
        override suspend fun upload(path: String, files: List<Upload>) = api { it.upload(path, files) }
        override suspend fun upload(path: String, files: List<Upload>, fields: Map<String, String>) = api { it.upload(path, files, fields) }
        override suspend fun bytes(method: String, path: String, type: String, body: ByteArray) = api { it.bytes(method, path, type, body) }
        override suspend fun download(path: String, to: File) { val r = api { it.download(path, to) }; if (!r.ok) throw HttpError(r.status, r.detail) }
    }
    private object Box : Shelf {
        private val file = File(Pc.files, "planner.json"); private val pages = File(Pc.files, "pages")
        override val account get() = Session.account
        override fun read() = runCatching { file.readText() }.getOrNull()
        @Synchronized override fun write(text: String) { runCatching { Pc.write(file, text) } }
        override fun clear() { file.delete(); pages.deleteRecursively() }
        private fun page(who: String, path: String): File { val h = { s: String -> MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).joinToString("") { "%02x".format(it) }.take(32) }; return File(pages, "${h(who)}/${h(path)}") }
        override fun kept(who: String, path: String) = runCatching { page(who, path).readText() }.getOrNull()
        override fun keep(who: String, path: String, text: String) { if (who == account) runCatching { val f = page(who, path); Pc.write(f, text); val all = f.parentFile.listFiles().orEmpty(); if (all.size > 600) all.sortedBy { it.lastModified() }.take(150).forEach { it.delete() } } }
        override var filter: String get() = Prefs.text("semester") ?: "current"; set(v) = Prefs.put("semester", v)
    }
}
