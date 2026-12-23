package com.aaronksears.courseload

import android.Manifest
import android.app.Notification
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map

/** Keeps a recording going with the screen off or another app open, and shows its controls. */
class RecorderService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var wake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            PAUSE -> Recorder.pause()
            RESUME -> Recorder.resume()
            MARK -> Recorder.mark()
            STOP -> scope.launch(Dispatchers.IO) { Recorder.stop() }
            else -> begin()
        }
        return START_NOT_STICKY // if the phone kills us, the audio is safe and the next launch closes it
    }

    private fun begin() {
        try {
            ServiceCompat.startForeground(this, ID, notification(Recorder.state.value), ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        } catch (e: Exception) {
            scope.launch(Dispatchers.IO) { Recorder.stop("Android didn't let the recording start. Keep the app open and try again.") }
            return
        }
        if (!Recorder.state.value.active) return stopSelf()
        if (wake != null) return
        wake = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "CourseLoad:recording")
            .apply { setReferenceCounted(false); @Suppress("WakelockTimeout") acquire() } // released when the recording ends
        scope.launch {
            Recorder.state.map { listOf(it.phase, it.marks, it.target) }.distinctUntilChanged().collect {
                val s = Recorder.state.value
                if (s.active) notify(this@RecorderService, ID, notification(s))
            }
        }
        scope.launch {
            while (true) { delay(15_000); if (Prefs.flag("uploadDuringClass", true)) Uploader.kick() }
        }
    }

    override fun onDestroy() {
        scope.cancel()
        wake?.release()
        super.onDestroy()
    }

    private fun notification(s: RecorderState): Notification {
        val t = s.target
        val b = NotificationCompat.Builder(this, App.CH_RECORDING)
            .setSmallIcon(R.drawable.ic_mic)
            .setContentTitle(t?.title ?: "Recording")
            .setSubText(t?.className)
            .setContentText(when (s.phase) {
                Phase.PAUSED -> "Paused at ${clock(s.elapsed)}"
                Phase.INTERRUPTED -> "Waiting for the microphone, at ${clock(s.elapsed)}"
                else -> if (s.marks > 0) "Recording, ${s.marks} marked" else "Recording"
            })
            .setContentIntent(PendingIntent.getActivity(this, 0, MainActivity.record(this), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            .setOngoing(true).setOnlyAlertOnce(true).setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_STOPWATCH)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setRequestPromotedOngoing(true) // Android 16 and later: a timer in the status bar and on the lock screen
        if (s.phase == Phase.RECORDING) {
            b.setUsesChronometer(true).setShowWhen(true).setWhen(System.currentTimeMillis() - (s.elapsed * 1000).toLong())
        } else b.setShowWhen(false)
        if (s.phase == Phase.PAUSED) b.addAction(R.drawable.ic_play, "Resume", action(RESUME, 1)) else b.addAction(R.drawable.ic_pause, "Pause", action(PAUSE, 2))
        b.addAction(R.drawable.ic_star, "Mark", action(MARK, 3))
        b.addAction(R.drawable.ic_square, "Stop", action(STOP, 4))
        return b.build()
    }

    private fun action(name: String, code: Int) =
        PendingIntent.getService(this, code, Intent(this, RecorderService::class.java).setAction(name), PendingIntent.FLAG_IMMUTABLE)

    companion object {
        private const val ID = 1
        const val PAUSE = "pause"
        const val RESUME = "resume"
        const val MARK = "mark"
        const val STOP = "stop"

        fun notify(context: Context, id: Int, n: Notification) {
            if (ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED ||
                android.os.Build.VERSION.SDK_INT < 33) NotificationManagerCompat.from(context).notify(id, n)
        }

        fun alert(title: String, text: String) {
            val c = App.instance
            notify(c, 2, NotificationCompat.Builder(c, App.CH_ALERTS).setSmallIcon(R.drawable.ic_mic).setContentTitle(title)
                .setContentText(text).setStyle(NotificationCompat.BigTextStyle().bigText(text)).setAutoCancel(true)
                .setContentIntent(PendingIntent.getActivity(c, 0, MainActivity.record(c), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)).build())
        }
    }
}
