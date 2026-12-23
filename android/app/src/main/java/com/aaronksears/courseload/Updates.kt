package com.aaronksears.courseload

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.provider.Settings
import androidx.core.content.IntentCompat
import kotlinx.coroutines.flow.MutableStateFlow
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/** New builds of this app from the CourseLoad server (backend/app/routers/androidapp.py). */
object Updates {
    data class Build(val build: Int, val notes: String, val size: Long, val sha256: String)

    val available = MutableStateFlow<Build?>(null)
    val problem = MutableStateFlow<String?>(null)

    /** Blocking. */
    fun check() {
        val r = Api.current()?.send("GET", "/android/latest") ?: return
        if (!r.ok) { available.value = null; return } // a server from before this app
        val o = r.json
        val b = o.optInt("build", 0)
        available.value = if (b > BuildConfig.VERSION_CODE) Build(b, o.optString("notes"), o.optLong("size"), o.optString("sha256")) else null
    }

    /** Blocking. Downloads it, checks it arrived whole, and hands it to Android, which asks before installing. */
    fun install(context: Context) {
        val b = available.value ?: return
        check(!Recorder.state.value.active) { "Stop the recording first. Updating restarts the app." }
        if (!context.packageManager.canRequestPackageInstalls()) {
            context.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            throw IllegalStateException("Allow CourseLoad to install its updates, then try again.")
        }
        problem.value = null
        val server = Session.state.value?.server ?: return
        val apk = File(context.cacheDir, "update.apk")
        try {
            val c = URL("$server/android/CourseLoad.apk").openConnection() as HttpURLConnection
            c.connectTimeout = 15_000
            c.readTimeout = 60_000
            check(c.responseCode == 200) { "The update couldn't be downloaded." }
            val hash = MessageDigest.getInstance("SHA-256")
            c.inputStream.use { input ->
                apk.outputStream().use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) { val n = input.read(buf); if (n < 0) break; hash.update(buf, 0, n); out.write(buf, 0, n) }
                }
            }
            check(hash.digest().joinToString("") { "%02x".format(it) } == b.sha256) { "The download was incomplete. Try again." }

            // Android itself refuses an update that isn't signed with the same key.
            val installer = context.packageManager.packageInstaller
            val id = installer.createSession(PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply { setAppPackageName(context.packageName) })
            installer.openSession(id).use { s ->
                s.openWrite("app", 0, apk.length()).use { out -> apk.inputStream().use { it.copyTo(out) }; s.fsync(out) }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or if (android.os.Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
                s.commit(PendingIntent.getBroadcast(context, 0, Intent(context, InstallReceiver::class.java), flags).intentSender)
            }
        } finally {
            apk.delete()
        }
    }
}

class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -1)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION ->
                IntentCompat.getParcelableExtra(intent, Intent.EXTRA_INTENT, Intent::class.java)?.let { context.startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
            PackageInstaller.STATUS_SUCCESS, PackageInstaller.STATUS_FAILURE_ABORTED -> Updates.problem.value = null
            PackageInstaller.STATUS_FAILURE_CONFLICT, PackageInstaller.STATUS_FAILURE_INCOMPATIBLE ->
                Updates.problem.value = "Android refused this update. It may have been built with a different signing key."
            else -> Updates.problem.value = "The update didn't install. ${intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: ""}".trim()
        }
    }
}
