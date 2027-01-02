package com.aaronksears.courseload

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime

/**
 * The morning digest as this phone's own notification. The next week of digests is
 * kept on the phone, so it still arrives with no signal, and is fetched again just
 * before showing when there is one.
 */
object Digest {
    val on get() = Prefs.flag("digest", false)

    /** Blocking. */
    fun refresh() {
        val api = Api.current() ?: return
        Prefs.put("digests", api.ok("GET", "/digest/upcoming?days=7").text)
        schedule()
    }

    private fun saved(): JSONObject? = runCatching { JSONObject(Prefs.text("digests")!!) }.getOrNull()

    /** When the next digest should show: today at its time, or tomorrow. */
    fun next(time: String, zone: ZoneId, now: ZonedDateTime, lastShown: String?): ZonedDateTime? {
        val at = runCatching { LocalTime.parse(time) }.getOrNull() ?: return null
        val local = now.withZoneSameInstant(zone)
        val today = local.toLocalDate()
        val t = today.atTime(at).atZone(zone)
        return if (t > local && lastShown != today.toString()) t else today.plusDays(1).atTime(at).atZone(zone)
    }

    fun schedule() {
        val c = App.instance
        val alarms = c.getSystemService(AlarmManager::class.java)
        val intent = PendingIntent.getBroadcast(c, 0, Intent(c, DigestReceiver::class.java).setAction(SHOW), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        alarms.cancel(intent)
        val d = saved()
        if (!on || Session.state.value == null || d == null || !d.optBoolean("enabled")) return
        val at = next(d.optString("time"), zone(d), ZonedDateTime.now(), Prefs.text("digestShown")) ?: return
        val ms = at.toInstant().toEpochMilli()
        // Without an exact alarm, Android may hold the digest for up to an hour.
        if (Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()) alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, ms, intent)
        else alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, ms, intent)
    }

    private fun zone(d: JSONObject) = runCatching { ZoneId.of(d.optString("timezone")) }.getOrDefault(ZoneId.systemDefault())

    /** Blocking. */
    fun show(test: Boolean = false) {
        runCatching { refresh() }
        val d = saved() ?: return
        val today = LocalDate.now(zone(d)).toString()
        if (!test && (!on || !d.optBoolean("enabled") || Prefs.text("digestShown") == today)) return
        val list = d.optJSONArray("digests") ?: return
        val one = (0 until list.length()).map { list.getJSONObject(it) }.firstOrNull { it.optString("date") == today } ?: return
        if (!test) Prefs.put("digestShown", today)
        val c = App.instance
        val open = Intent(c, MainActivity::class.java).putExtra(MainActivity.PATH, "/day").addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        RecorderService.notify(c, 3, NotificationCompat.Builder(c, App.CH_DIGEST).setSmallIcon(R.drawable.ic_books)
            .setContentTitle(one.optString("title")).setContentText(one.optString("body"))
            .setStyle(NotificationCompat.BigTextStyle().bigText(one.optString("body"))).setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(c, 3, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)).build())
    }

    const val SHOW = "com.aaronksears.courseload.DIGEST"
}

/** Android closes the app to update it, and not every phone opens it again. */
private suspend fun updated(c: Context) {
    kotlinx.coroutines.delay(4_000)
    if (MainActivity.showing) return
    RecorderService.notify(c, 4, NotificationCompat.Builder(c, App.CH_DOWNLOADS).setSmallIcon(R.drawable.ic_books).setContentTitle("CourseLoad is updated").setAutoCancel(true)
        .setContentIntent(PendingIntent.getActivity(c, 4, Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)).build())
}

/** The digest's alarm. Also sets it again after a restart, an update or a clock change. */
class DigestReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val result = goAsync()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                if (intent.action == Digest.SHOW) withTimeoutOrNull(9_000) { kotlinx.coroutines.runInterruptible { Digest.show() } }
                Digest.schedule()
                if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) updated(context)
            } finally {
                result.finish()
            }
        }
    }
}
