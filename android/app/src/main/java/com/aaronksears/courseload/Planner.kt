package com.aaronksears.courseload

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.aaronksears.courseload.core.Shelf
import com.aaronksears.courseload.core.Store
import com.aaronksears.courseload.core.Upload
import com.aaronksears.courseload.core.Wire
import com.aaronksears.courseload.frost.Nav
import com.aaronksears.courseload.look.Keep
import com.aaronksears.courseload.look.LookStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.io.IOException

/** What the new style's screens share: which style is on, its colors, and the classes and assignments. */
object Planner {
    /** Classic until you switch. */
    val frost = MutableStateFlow(Prefs.flag("style.frost", false))
    fun use(on: Boolean) { Prefs.put("style.frost", on); frost.value = on }

    val looks by lazy { LookStore(object : Keep { override fun get(key: String) = Prefs.text(key); override fun put(key: String, value: String?) = Prefs.put(key, value) }) }
    val store by lazy { Store(Line, Box, CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)).also { made = true } }
    private var made = false
    /** Something changed here since the website's pages loaded. */
    @Volatile var stale = false
    /** Where you are in the new style. It outlives the activity, so turning on dark mode doesn't send you home. */
    var nav by mutableStateOf(Nav()); private set
    /** Someone signed in or out. */
    fun accountChanged() { nav = Nav(); if (made) store.accountChanged() else if (Session.account == null) Box.clear() }

    private object Line : Wire {
        private suspend fun <T> api(work: (Api) -> T): T = withContext(Dispatchers.IO) { work(Api.current() ?: throw IOException("Signed out")) }
        override suspend fun send(method: String, path: String, body: String?) = api { it.send(method, path, body?.let(::JSONObject)).also { if (method != "GET") stale = true } }
        override suspend fun upload(path: String, files: List<Upload>) = api { it.upload(path, files).also { stale = true } }
        override suspend fun download(path: String, to: File) { val r = api { it.download(path, to) }; if (!r.ok) throw HttpError(r.status, r.detail) }
    }
    /** The offline copy, in the app's private storage and left out of phone backups. */
    private object Box : Shelf {
        private val file get() = File(App.instance.filesDir, "planner.json")
        override val account get() = Session.account
        override fun read() = runCatching { file.readText() }.getOrNull()
        @Synchronized override fun write(text: String) { val t = File(file.path + ".new"); t.writeText(text); t.renameTo(file) }
        override fun clear() { file.delete() }
        override var filter: String get() = Prefs.text("semester") ?: "current"; set(v) = Prefs.put("semester", v)
    }
}
