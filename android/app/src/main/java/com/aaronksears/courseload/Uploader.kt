package com.aaronksears.courseload

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import androidx.work.*
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.ReentrantLock

/**
 * Sends recordings to the server whenever it can: while recording, when the
 * connection comes back, when the app opens, and through Android's job scheduler
 * so it finishes even if the app is closed or the phone restarts.
 */
object Uploader {
    data class State(val waiting: Int = 0, val bytes: Long = 0, val text: String = "")

    val store by lazy { JournalStore(File(App.instance.filesDir, "recordings")) }
    val state = MutableStateFlow(State())
    /** Journal id -> server recording id, for the "Open it" button after a recording. */
    val done = MutableStateFlow<Map<String, String>>(emptyMap())

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val running = ReentrantLock() // one upload pass at a time, so no piece is sent twice
    @Volatile private var again = false
    private val net by lazy { App.instance.getSystemService(ConnectivityManager::class.java) }

    fun start() {
        store.recover(activeId = null)
        net.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = kick()
        })
        publish()
        if (store.all().isNotEmpty()) schedule()
    }

    fun kick() {
        again = true
        scope.launch {
            while (again && running.tryLock()) {
                try {
                    again = false
                    pass()
                } finally {
                    running.unlock()
                }
            }
        }
    }

    /** One pass, waiting for any other to end first. True when nothing finished is left to send. */
    fun runNow(): Boolean {
        running.lock()
        try { pass() } finally { running.unlock() }
        return store.all().none { it.finished && it.account == Session.account }
    }

    private fun pass() {
        val api = Api.current()
        val account = Session.account
        val all = store.all()
        val mine = all.filter { it.account == account }
        val text = when {
            all.isEmpty() -> ""
            api == null -> "Sign in to upload"
            mine.isEmpty() -> "Recorded with another account. It uploads when that account signs in."
            net.activeNetwork == null -> "Waiting for a connection"
            net.isActiveNetworkMetered && !Prefs.flag("allowMobileData", true) -> "Waiting for Wi-Fi"
            else -> null
        }
        if (text != null) return publish(text)
        publish("Uploading")
        var failure: String? = null
        for (j in mine) {
            if (j.id == Recorder.activeId && !Prefs.flag("uploadDuringClass", true)) continue
            // One piece that won't upload must not hold up the others behind it.
            try {
                PartUpload(store, api!!).run(j.id)?.let { rid -> done.value += j.id to rid }
            } catch (e: Exception) {
                val why = when {
                    e is IOException -> "Can't reach your server right now. It will keep trying."
                    e is HttpError && e.status == 401 -> "Your sign-in has expired. Sign out and in again to upload."
                    else -> e.message ?: "Upload failed"
                }
                store.update(j.id) { it.copy(lastError = why) }
                failure = failure ?: why
            }
        }
        publish(failure ?: "")
    }

    fun publish(text: String = state.value.text) {
        val left = store.all().filter { it.id != Recorder.activeId } // the one being recorded isn't waiting yet
        state.value = State(left.size, left.sumOf { maxOf(0, store.audio(it.id).length() - it.uploadedBytes) }, if (left.isEmpty()) "" else text)
    }

    /** Hand what's left to Android's job scheduler. */
    fun schedule() {
        val wifiOnly = !Prefs.flag("allowMobileData", true)
        val work = OneTimeWorkRequestBuilder<UploadWorker>()
            .setConstraints(Constraints.Builder().setRequiredNetworkType(if (wifiOnly) NetworkType.UNMETERED else NetworkType.CONNECTED).build())
            .setBackoffCriteria(BackoffPolicy.LINEAR, 30, TimeUnit.SECONDS)
            .build()
        WorkManager.getInstance(App.instance).enqueueUniqueWork("upload", ExistingWorkPolicy.REPLACE, work)
    }
}

class UploadWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        if (Uploader.runNow()) Result.success() else Result.retry()
    }
}
