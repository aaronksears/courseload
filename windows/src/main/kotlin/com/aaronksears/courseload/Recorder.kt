package com.aaronksears.courseload

import com.aaronksears.courseload.core.Day
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.locks.ReentrantLock
import javax.sound.sampled.*
import kotlin.math.*
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import java.io.IOException

enum class Phase { IDLE, RECORDING, PAUSED, INTERRUPTED }
data class RecorderState(val phase: Phase = Phase.IDLE, val elapsed: Double = 0.0, val level: Float = 0f, val marks: Int = 0, val target: Target? = null, val mic: String = "", val notice: String? = null, /** The recording that just ended. */ val saved: PartJournal? = null) { val active get() = phase != Phase.IDLE }

/** Records lectures. Sound goes straight to a file, a piece at a time, so a crash or a dead battery loses nothing. It keeps going while minimized and keeps the PC awake. */
object Recorder {
    val state = MutableStateFlow(RecorderState())
    @Volatile var activeId: String? = null; private set
    private var capture: Capture? = null; private val marks = mutableListOf<Double>()
    private val format = AudioFormat(Adts.SAMPLE_RATE.toFloat(), 16, 1, true, false)
    private val want = DataLine.Info(TargetDataLine::class.java, format)
    /** Microphones by name. Windows' own "primary" one is whichever is the default. */
    fun mics(): List<String> = AudioSystem.getMixerInfo().filter { i -> runCatching { AudioSystem.getMixer(i).isLineSupported(want) }.getOrDefault(false) }.map { it.name }.filter { !it.startsWith("Primary Sound") && it != "Default Audio Device" }.distinct()
    private fun open(mic: String): TargetDataLine { val i = AudioSystem.getMixerInfo().filter { it.name == mic }.firstOrNull { runCatching { AudioSystem.getMixer(it).isLineSupported(want) }.getOrDefault(false) }
        return ((if (i != null) AudioSystem.getMixer(i).getLine(want) else AudioSystem.getLine(want)) as TargetDataLine).apply { open(format, Adts.SAMPLE_RATE * 2 * 2); start() } }

    /** Throws with a message worth showing. Blocking. */
    @Synchronized fun start(target: Target, mic: String) {
        check(capture == null) { "Already recording." }; val account = checkNotNull(Session.account) { "Sign in first." }
        check(Uploader.store.dir.usableSpace > 200L * 1024 * 1024) { "This PC is almost full. Free up some space, then try again." }
        val line = try { open(mic) } catch (e: Exception) { throw IllegalStateException(if (Pc.windows) "CourseLoad can't use the microphone. Check that it's plugged in, and that Settings > Privacy & security > Microphone lets desktop apps use it." else "CourseLoad can't use the microphone.") }
        Player.pause(); val j = PartJournal(target, account, System.currentTimeMillis()); Uploader.store.save(j); marks.clear(); activeId = j.id
        state.value = RecorderState(Phase.RECORDING, target = target, mic = mic); capture = Capture(Uploader.store.audio(j.id), mic, line).also { it.start() }; Uploader.publish()
    }
    fun pause() { capture?.let { it.paused = true; phase() } }
    fun resume() { capture?.let { it.paused = false; phase() } }
    @Synchronized fun mark() { val c = capture ?: return; marks += round(c.seconds * 10) / 10; val all = marks.toList(); activeId?.let { id -> Uploader.store.update(id) { it.copy(marks = all) } }; state.update { it.copy(marks = all.size) } }
    /** Closes the file, then uploads. */
    @Synchronized fun stop(why: String? = null) { val c = capture ?: return; val id = activeId ?: return; c.finish(); capture = null
        val saved = Uploader.store.update(id) { it.copy(finished = true, durationSec = c.seconds, marks = marks.toList()) }; activeId = null
        state.value = RecorderState(notice = why, saved = saved?.takeIf { c.seconds > 0 }); Uploader.kick() }
    fun seen() = state.update { if (it.active) it else RecorderState() }
    private fun phase() { val c = capture ?: return; val p = if (c.paused) Phase.PAUSED else if (c.blocked != null) Phase.INTERRUPTED else Phase.RECORDING; state.update { if (!it.active) it else it.copy(phase = p, notice = c.blocked ?: c.woke) } }
    private fun tick(c: Capture, level: Float) { if (capture !== c) return; phase(); state.update { if (!it.active) it else it.copy(elapsed = c.seconds, level = if (it.phase == Phase.RECORDING) level else 0f) } }

    private class Capture(private val file: File, private val mic: String, private val first: TargetDataLine) {
        @Volatile var paused = false; @Volatile var blocked: String? = null; private set; @Volatile var woke: String? = null; private set; @Volatile private var stopping = false; @Volatile private var samples = 0L
        val seconds get() = samples / Adts.SAMPLE_RATE.toDouble()
        private val thread = Thread(::run, "recorder").apply { priority = Thread.MAX_PRIORITY }
        fun start() = thread.start()
        fun finish() { stopping = true; if (Thread.currentThread() !== thread) thread.join(8_000) }
        private fun run() { Pc.awake(true)
            try { FileOutputStream(file, true).use { out -> val head = ByteArray(Adts.HEADER); squeeze { b, n -> out.write(Adts.header(n, head).copyOf(Adts.HEADER + n).also { b.copyInto(it, Adts.HEADER, 0, n) }) }.use { enc -> var line: TargetDataLine? = first
                while (!stopping) { if (line != null) try { listen(line, enc) } finally { runCatching { line!!.stop(); line!!.close() } }; line = null; if (stopping) break
                    blocked = "The microphone isn't available. Trying again."; tick(this, 0f); Thread.sleep(1_000); line = runCatching { open(mic) }.getOrNull() } }; runCatching { out.fd.sync() } }
            } catch (e: Exception) { val full = file.parentFile.usableSpace < 20L * 1024 * 1024; Thread { stop(if (full) "This PC ran out of space, so the recording stopped. Everything up to then is saved." else "The recording stopped because of a problem with the microphone. Everything up to then is saved.") }.start() } finally { Pc.awake(false) } }
        private fun listen(line: TargetDataLine, enc: Squeeze) { val b = ByteArray(Adts.SAMPLES_PER_FRAME * 2); val s = ShortArray(b.size / 2); var level = 0f; var since = 0; var heard = System.nanoTime(); var clock = System.currentTimeMillis()
            while (!stopping) { val now = System.currentTimeMillis(); if (now - clock > 15_000) { woke = "This PC was asleep until ${Day.time(java.time.LocalTime.now().toString().take(5))}. That part wasn't recorded."; return }; clock = now
                if (line.available() < b.size) { if (System.nanoTime() - heard > 2_500_000_000L) return; Thread.sleep(8); continue } // it was unplugged
                val n = line.read(b, 0, b.size) / 2; if (n <= 0) return; heard = System.nanoTime(); blocked = null; for (i in 0 until n) s[i] = ((b[i * 2].toInt() and 255) or (b[i * 2 + 1].toInt() shl 8)).toShort()
                if (!paused) { enc.write(s, n); samples += n }; level = max(loudness(s, n), level * .8f); since += n; if (since >= Adts.SAMPLE_RATE / 8) { since = 0; tick(this, level) } } }
        private fun loudness(s: ShortArray, n: Int): Float { var t = 0.0; for (i in 0 until n) { val v = s[i] / 32768.0; t += v * v }; return ((20 * log10(max(sqrt(t / n), 1e-6)) + 55) / 50).toFloat().coerceIn(0f, 1f) }
    }
}

/** Sends recordings to the server whenever it can: while recording, and until everything has arrived. What's left waits for the next time the app is open. */
object Uploader {
    val store by lazy { JournalStore(File(Pc.files, "recordings")) }
    val state = MutableStateFlow(Uploads())
    /** Where each finished recording ended up, for its Open button. */
    val done = MutableStateFlow<Map<String, String>>(emptyMap())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO); private val running = ReentrantLock(); @Volatile private var again = false
    fun start() { store.recover(Recorder.activeId); publish(); scope.launch { while (true) { if (store.all().isNotEmpty()) kick(); delay(20_000) } } }
    fun kick() { again = true; scope.launch { while (again && running.tryLock()) try { again = false; pass() } finally { running.unlock() } } }
    private fun pass() { val api = Session.api(); val account = Session.account; val all = store.all(); val mine = all.filter { it.account == account }
        val text = if (all.isEmpty()) "" else if (api == null) "Sign in to upload" else if (mine.isEmpty()) "Recorded with another account. It uploads when that account signs in." else null; if (text != null) return publish(text)
        publish("Uploading"); var failure: String? = null
        for (j in mine) { if (j.id == Recorder.activeId && !Prefs.flag("uploadDuringClass", true)) continue
            try { PartUpload(store, api!!, "windows").run(j.id)?.let { rid -> done.update { it + (j.id to rid) } } } catch (e: Exception) {
                val why = if (e is IOException) "Can't reach your server right now. It will keep trying." else if (e is HttpError && e.status == 401) "Your sign-in has expired. Sign out and in again to upload." else e.message ?: "Upload failed"; store.update(j.id) { it.copy(lastError = why) }; failure = failure ?: why } }
        publish(failure ?: "") }
    fun publish(text: String = state.value.text) { val left = store.all().filter { it.id != Recorder.activeId }; state.value = Uploads(left.size, left.sumOf { maxOf(0, store.audio(it.id).length() - it.uploadedBytes) }, if (left.isEmpty()) "" else text) }
}
