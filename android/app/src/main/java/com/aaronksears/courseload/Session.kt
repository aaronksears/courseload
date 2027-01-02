package com.aaronksears.courseload

import android.content.Context
import android.content.SharedPreferences
import androidx.core.content.edit
import kotlinx.coroutines.flow.MutableStateFlow
import org.json.JSONObject
import java.io.IOException
import java.time.LocalDate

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
            Api(server, null, agent).send("POST", "/auth/token", JSONObject().put("username", username).put("password", password))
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

private val agent = "CourseLoad-Android/${BuildConfig.VERSION_CODE}"
/** The signed-in server, or null. */
fun Api.Companion.current(): Api? = Session.state.value?.let { Api(it.server, it.token, agent) }
