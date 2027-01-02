package com.aaronksears.courseload

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager

class App : Application() {
    override fun onCreate() {
        super.onCreate()
        instance = this
        com.aaronksears.courseload.frost.device = com.aaronksears.courseload.frost.Droid
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CH_RECORDING, "Recording", NotificationManager.IMPORTANCE_LOW)
            .apply { description = "Shown while a lecture is being recorded, with its controls"; setShowBadge(false) })
        nm.createNotificationChannel(NotificationChannel(CH_DIGEST, "Morning digest", NotificationManager.IMPORTANCE_DEFAULT))
        nm.createNotificationChannel(NotificationChannel(CH_ALERTS, "Recording problems", NotificationManager.IMPORTANCE_HIGH)
            .apply { description = "If a recording stops or the microphone is taken away" })
        nm.createNotificationChannel(NotificationChannel(CH_DOWNLOADS, "Downloads", NotificationManager.IMPORTANCE_LOW).apply { setShowBadge(false) })
        Uploader.start()
        Digest.schedule()
    }

    companion object {
        lateinit var instance: App private set
        const val CH_RECORDING = "recording"
        const val CH_DIGEST = "digest"
        const val CH_ALERTS = "alerts"
        const val CH_DOWNLOADS = "downloads"
    }
}
