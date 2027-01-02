package com.aaronksears.courseload

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.Uri
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.Manifest
import android.view.View
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.lifecycle.lifecycleScope
import com.aaronksears.courseload.frost.Frost
import com.aaronksears.courseload.frost.Host
import com.aaronksears.courseload.ui.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.io.IOException

private enum class Tab(val label: String, val icon: Int, val path: String?) {
    HOME("Home", R.drawable.ic_home, "/"), WEEK("Week", R.drawable.ic_calendar_days, "/week"),
    DAY("Day", R.drawable.ic_calendar_clock, "/day"), RECORD("Record", R.drawable.ic_mic, null)
}

/** The website with a native tab bar, and a native Record tab that works with no signal. */
class MainActivity : ComponentActivity() {
    private lateinit var web: WebHost
    private var recording by mutableStateOf(false) // the Record tab is showing
    private var webTab by mutableStateOf<Tab?>(Tab.HOME)
    private var hint by mutableStateOf<RecordHint?>(null)
    private var suggested by mutableStateOf<String?>(null)
    private var requesting by mutableStateOf(false) // asking for an account, before signing in
    private var webColors by mutableStateOf<Palette?>(null)
    private var batteryOk by mutableStateOf(true)
    private var opened: Session.State? = null
    private var firstPath = "/"
    private var lastRescue = 0L

    val pickFiles = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { web.picked(it.data) }
    private val askNotifications = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted -> afterPermission?.invoke(granted); afterPermission = null }
    private var afterPermission: ((Boolean) -> Unit)? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        webColors = Palette.parse(Prefs.text("colors"))
        web = WebHost(this, ::fromPage)
        web.onCleared = { Planner.web.cleared() }
        if (savedInstanceState == null) route(intent)
        getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(online)
        if (Recorder.state.value.active) Planner.nav.recording = true
        recording = recording || Recorder.state.value.active || savedInstanceState?.getBoolean("recording") == true

        setContent {
            val session by Session.state.collectAsState()
            val palette = webColors.takeIf { session != null } ?: if (isSystemInDarkTheme()) Palette.forest else Palette.sage
            val frost by Planner.frost.collectAsState()
            LaunchedEffect(session) { sessionChanged(session) }
            if (session != null && frost) return@setContent Frost(host)
            SideEffect {
                window.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(android.graphics.Color.rgb(palette.paper.red, palette.paper.green, palette.paper.blue)))
                WindowCompat.getInsetsController(window, window.decorView).apply { isAppearanceLightStatusBars = !palette.dark; isAppearanceLightNavigationBars = !palette.dark }
            }
            CourseLoadTheme(palette) {
                if (session == null && !requesting) SignIn(suggested) { address -> requesting = true; web.open(address, null, "/register") }
                else Shell(signedIn = session != null)
            }
        }
    }

    private val host by lazy { Host(web, { batteryOk }, ::askBattery, { moveTaskToBack(true) }, { recording = false; webTab = Tab.HOME; Planner.use(false); web.send("state", JSONObject().put("state", state())); web.reopen("/") }) { light, back ->
        window.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(back))
        WindowCompat.getInsetsController(window, window.decorView).apply { isAppearanceLightStatusBars = light; isAppearanceLightNavigationBars = light }
    } }
    /** The website's page that's showing in the new style. */
    private val classicPath get() = if (frosted) (Planner.nav.page as? com.aaronksears.courseload.frost.Page.Classic)?.at else null
    private val frosted get() = Planner.frost.value && Session.state.value != null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        route(intent)
        if (frosted) { if (intent.hasExtra(PATH)) Planner.nav.open(firstPath); firstPath = "/"; return }
        if (opened != null && firstPath != "/") { web.go(firstPath); firstPath = "/" }
    }

    private fun route(i: Intent) {
        when {
            i.action == RECORD -> showRecord(null)
            i.data?.scheme == "courseload" -> suggested = i.data?.getQueryParameter("server")?.let { ServerAddress.parse(it).getOrNull() }
            i.hasExtra(PATH) -> { firstPath = i.getStringExtra(PATH)?.takeIf { it.startsWith("/") && !it.startsWith("//") } ?: "/"; recording = false }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putBoolean("recording", recording)
    }

    override fun onStart() {
        super.onStart()
        showing = true
        batteryOk = getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName)
        retry()
        Uploader.kick()
        lifecycleScope.launch(Dispatchers.IO) {
            runCatching { Session.refresh() }
            runCatching { Updates.check() }
            if (Digest.on) runCatching { Digest.refresh() }
        }
    }

    override fun onResume() {
        super.onResume()
        if (Updates.allowing) { Updates.allowing = false; if (packageManager.canRequestPackageInstalls()) lifecycleScope.launch(Dispatchers.IO) { Updates.start(this@MainActivity) } }
    }

    override fun onStop() { super.onStop(); showing = false; if (frosted) Planner.store.act { Planner.notes.flush() } }

    /** Back online: load the page again instead of waiting for "Try again". */
    private val online = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) { runOnUiThread { retry() } }
    }

    private fun retry() {
        val s = Session.state.value ?: return
        if (web.failed) web.open(s.server, s.token, classicPath ?: "/")
    }

    override fun onDestroy() {
        getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(online)
        (web.view.parent as? ViewGroup)?.removeView(web.view)
        web.view.destroy()
        super.onDestroy()
    }

    private fun sessionChanged(s: Session.State?) {
        if (s == opened) return
        if (opened != null || s == null) Planner.accountChanged()
        if (s == null) web.clear() else {
            requesting = false
            if (frosted && firstPath != "/") { Planner.nav.open(firstPath); firstPath = "/" }
            web.open(s.server, s.token, classicPath ?: firstPath)
            firstPath = "/"
        }
        opened = s
    }

    private fun showRecord(h: RecordHint?) {
        hint = h
        recording = true
        if (frosted) Planner.nav.record(h)
        lifecycleScope.launch(Dispatchers.IO) { runCatching { Session.refresh() } }
    }

    // Messages from the website (frontend/src/lib/androidApp.js).
    private fun fromPage(type: String, m: JSONObject, reply: (Any?, String?) -> Unit) {
        fun str(k: String) = if (m.isNull(k)) null else m.optString(k).ifEmpty { null }
        fun background(work: () -> Any?) = lifecycleScope.launch(Dispatchers.IO) {
            try { reply(work(), null) } catch (e: Exception) { reply(null, if (e is IOException) "Can't reach your server right now." else e.message ?: "That didn't work.") }
        }
        when (type) {
            "page" -> if (frosted) Planner.web.arrived(str("path") ?: "/", web) else Tab.entries.firstOrNull { it.path != null && it.path == str("path") }?.let { webTab = it } ?: run { if (str("path") == "/settings") webTab = null }
            "colors" -> { val c = m.optJSONObject("colors")?.toString(); Palette.parse(c)?.let { webColors = it; Prefs.put("colors", c); web.view.setBackgroundColor(android.graphics.Color.rgb(it.paper.red, it.paper.green, it.paper.blue)) } }
            "record" -> if (Recorder.state.value.active) { recording = true; Planner.nav.recording = true } else showRecord(RecordHint(str("classId"), str("recordingId"), str("title")))
            "print" -> web.print()
            "signedOut" -> Session.signOut()
            "needSignIn" -> if (Session.state.value == null) { requesting = false; web.clear() } else rescueSignIn()
            "state" -> reply(state(), null)
            "settings.set" -> {
                for (k in listOf("allowMobileData", "uploadDuringClass")) if (m.has(k)) { Prefs.put(k, m.getBoolean(k)); if (Uploader.state.value.waiting > 0) Uploader.schedule() }
                if (m.has("frost")) { recording = false; Planner.nav.recording = false; Planner.use(m.getBoolean("frost")); webTab = null; web.send("state", JSONObject().put("state", state())) }
                if (!m.has("digest")) return reply(state(), null)
                if (!m.getBoolean("digest")) { Prefs.put("digest", false); Digest.schedule(); return reply(state(), null) }
                allowNotifications { ok ->
                    if (!ok) return@allowNotifications reply(null, "Notifications are off for CourseLoad. Turn them on in Android's Settings, under Apps, CourseLoad.")
                    Prefs.put("digest", true)
                    background { Digest.refresh(); state() }
                }
            }
            "digest.refresh" -> background { Digest.refresh() }
            "digest.test" -> background { Digest.show(test = true) }
            "battery" -> { askBattery(); reply(true, null) }
            "update.check" -> background { Updates.check(); check(Updates.available.value != null) { "You have the newest build." }; true }
            "update.install" -> background { Updates.install(this); true }
            else -> reply(null, "This app needs an update to do that.")
        }
    }

    private fun state() = JSONObject()
        .put("build", BuildConfig.VERSION_CODE).put("version", BuildConfig.VERSION_NAME)
        .put("frost", Planner.frost.value).put("digest", Digest.on).put("batteryOk", getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName))
        .put("allowMobileData", Prefs.flag("allowMobileData", true)).put("uploadDuringClass", Prefs.flag("uploadDuringClass", true))
        .put("update", Updates.available.value?.let { JSONObject().put("build", it.build).put("notes", it.notes) })

    /** The page lost its sign-in but the app may still have one: use it, and only sign out if the server says it's over. */
    private fun rescueSignIn() {
        val s = Session.state.value ?: return
        lifecycleScope.launch(Dispatchers.IO) {
            val status = runCatching { (Api.current() ?: return@launch).send("GET", "/auth/me").status }.getOrDefault(0)
            runOnUiThread {
                val recent = System.currentTimeMillis() - lastRescue < 10_000
                lastRescue = System.currentTimeMillis()
                when {
                    status == 401 || (status == 200 && recent) -> Session.signOut()
                    status == 200 -> web.open(s.server, s.token)
                    else -> web.failed = true // no signal
                }
            }
        }
    }

    private fun allowNotifications(then: (Boolean) -> Unit) {
        if (android.os.Build.VERSION.SDK_INT < 33) return then(true)
        afterPermission = then
        askNotifications.launch(Manifest.permission.POST_NOTIFICATIONS)
    }

    @SuppressLint("BatteryLife") // a two-hour recording is what this exemption is for
    private fun askBattery() {
        runCatching { startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))) }
            .onFailure { startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) }
    }

    @Composable private fun Shell(signedIn: Boolean) {
        val update by Updates.available.collectAsState()
        val problem by Updates.problem.collectAsState()
        var hidden by remember { mutableIntStateOf(Prefs.sp.getInt("updateLater", 0)) }
        val typing = WindowInsets.ime.getBottom(androidx.compose.ui.platform.LocalDensity.current) > 0
        BackHandler {
            when {
                recording && signedIn -> recording = false
                requesting -> { requesting = false; web.clear() }
                web.view.canGoBack() && !web.failed -> web.view.goBack()
                else -> moveTaskToBack(true)
            }
        }
        Column(Modifier.fillMaxSize().background(pal.paper).windowInsetsPadding(WindowInsets.statusBars.union(WindowInsets.displayCutout).only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal))) {
            Box(Modifier.weight(1f).fillMaxWidth()) {
                AndroidView({ web.view.also { (it.parent as? ViewGroup)?.removeView(it) } }, Modifier.fillMaxSize().then(if (typing || !signedIn) Modifier.imePadding() else Modifier)) {
                    // Covered by another screen: hide it from touch and screen readers too.
                    it.visibility = if (web.failed || (recording && signedIn)) View.INVISIBLE else View.VISIBLE
                }
                if (web.failed) Unreachable(signedIn)
                if (recording && signedIn) RecordScreen(hint, batteryOk, ::askBattery) { path -> recording = false; web.go(path) }
            }
            if (signedIn && !typing) {
                (problem ?: update?.takeIf { it.build != hidden }?.let { "An update is ready." })?.let { text ->
                    UpdateBar(text, onLater = { Updates.problem.value = null; update?.let { hidden = it.build; Prefs.sp.edit().putInt("updateLater", it.build).apply() } })
                }
                TabBar()
            } else if (!typing) Spacer(Modifier.windowInsetsBottomHeight(WindowInsets.navigationBars))
        }
    }

    @Composable private fun UpdateBar(text: String, onLater: () -> Unit) {
        var busy by remember { mutableStateOf(false) }
        Row(Modifier.fillMaxWidth().background(pal.wash).padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Small(text, Modifier.weight(1f), pal.ink)
            Btn("Later", look = Look.GHOST, onClick = onLater)
            Btn(if (busy) "Downloading…" else "Update", enabled = !busy) {
                busy = true
                lifecycleScope.launch(Dispatchers.IO) {
                    Updates.start(this@MainActivity)
                    busy = false
                }
            }
        }
    }

    @Composable private fun Unreachable(signedIn: Boolean) {
        Column(Modifier.fillMaxSize().background(pal.paper).padding(32.dp), Arrangement.spacedBy(16.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
            Ico(R.drawable.ic_wifi_off, 32.dp, pal.muted)
            Title("Can't reach CourseLoad", 24, align = TextAlign.Center)
            Small(if (signedIn) "You can still record. It uploads when you're back online." else "Check the address and your connection.", align = TextAlign.Center)
            Btn("Try again") { if (signedIn) retry() else { requesting = false; web.failed = false } }
            if (signedIn) Btn("Record", R.drawable.ic_mic, Look.GHOST) { showRecord(null) }
        }
    }

    @Composable private fun TabBar() {
        val rec by Recorder.state.collectAsState()
        val data by Session.data.collectAsState()
        Column(Modifier.background(pal.paper)) {
            Box(Modifier.fillMaxWidth().height(1.dp).background(pal.line))
            Row(Modifier.fillMaxWidth().navigationBarsPadding().heightIn(min = 64.dp), Arrangement.Center, Alignment.CenterVertically) {
                Row(Modifier.widthIn(max = 580.dp).padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    for (t in listOf(Tab.HOME, Tab.WEEK, null, Tab.DAY, Tab.RECORD)) {
                        if (t == null) Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                            val on = data.classes.isNotEmpty() && !web.failed
                            Box(Modifier.size(54.dp).clip(CircleShape).background(if (on) pal.accent else pal.accent.copy(alpha = 0.4f))
                                .clickable(on, role = Role.Button) { recording = false; web.send("quickAdd") }, contentAlignment = Alignment.Center) {
                                Ico(R.drawable.ic_plus, 26.dp, pal.accentInk, "Add an assignment")
                            }
                        } else {
                            val on = if (t == Tab.RECORD) recording else !recording && webTab == t
                            val live = t == Tab.RECORD && rec.active
                            Column(Modifier.weight(1f).selectable(on, role = Role.Tab) {
                                if (t == Tab.RECORD) { if (!recording) showRecord(null) } else { recording = false; webTab = t; web.go(t.path!!) }
                            }.padding(vertical = 6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                                Box(Modifier.size(56.dp, 32.dp).clip(CircleShape).background(if (live) RecordRed else if (on) pal.ink else Color.Transparent), contentAlignment = Alignment.Center) {
                                    Ico(t.icon, 19.dp, if (live) Color.White else if (on) pal.paper else pal.ink.copy(alpha = 0.6f))
                                }
                                Text(if (live) clock(rec.elapsed) else t.label, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, color = if (on) pal.ink else pal.ink.copy(alpha = 0.6f))
                            }
                        }
                    }
                }
            }
        }
    }

    companion object {
        @Volatile var showing = false
        const val RECORD = "com.aaronksears.courseload.RECORD"
        const val PATH = "path"
        fun record(c: Context) = Intent(c, MainActivity::class.java).setAction(RECORD).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
    }
}
