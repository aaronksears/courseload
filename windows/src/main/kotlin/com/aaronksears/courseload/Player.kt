package com.aaronksears.courseload

import androidx.compose.runtime.*
import com.aaronksears.courseload.core.Recording
import com.aaronksears.courseload.frost.Sound
import java.io.File
import java.util.concurrent.LinkedBlockingQueue
import javax.sound.sampled.*
import kotlinx.coroutines.*
import kotlinx.coroutines.swing.Swing

/** Plays a lecture's parts as one long recording. Each part is kept in the cache once it's here, so it opens at once the next time. */
object Player : Sound {
    override val rates = listOf(1f, 1.25f, 1.5f, 2f)
    override var rec by mutableStateOf<Recording?>(null); private set
    override var time by mutableDoubleStateOf(0.0); private set
    override var playing by mutableStateOf(false); private set
    override var rate by mutableFloatStateOf(1f); private set
    /** Waiting for the sound to arrive. */
    var fetching by mutableStateOf(false); private set
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Swing.immediate)
    private val dir = File(Pc.cache, "audio").apply { mkdirs() }
    private val coming = HashMap<String, Deferred<File>>()
    private var run: Turn? = null

    override fun show(r: Recording, className: String?) { val old = rec; val parts = { x: Recording -> x.parts.map { it.id to it.playable } }; rec = r
        if (old?.id != r.id) { stop(); time = 0.0 } else if (parts(old) != parts(r)) stop()
        r.parts.firstOrNull { it.playable }?.let { p -> scope.launch { runCatching { part(p.id) } } } } // so it's ready by the time you press Play
    override fun close() { stop(); rec = null; time = 0.0 }
    private fun stop() { run?.end(); run = null; playing = false; fetching = false }

    override fun toggle() { if (playing) pause() else seek(if (rec?.let { time >= it.total - 1 } == true) 0.0 else time, true) }
    override fun pause() { stop() }
    override fun skip(by: Double) = seek(time + by, playing)
    override fun speed(r: Float) { rate = r; if (playing) seek(time, true) }
    override fun seek(t: Double, play: Boolean) { val r = rec ?: return; val (part, into) = r.spot(t) ?: return
        if (play && Recorder.state.value.active) { Planner.store.say("Stop recording before playing a lecture back.", true); return }
        stop(); time = r.offsets[part] + into; if (play) { playing = true; start(r, part, into) } }

    private fun start(r: Recording, part: Int, into: Double) { fetching = true; val turn = Turn(rate); run = turn
        scope.launch { try { val f = part(r.parts[part].id); if (run !== turn) return@launch; fetching = false
            r.parts.drop(part + 1).firstOrNull { it.playable }?.let { n -> scope.launch { runCatching { part(n.id) } } }
            turn.play(f, into, { at -> scope.launch { if (run === turn) time = r.offsets[part] + at } }) { e -> scope.launch { if (run !== turn) return@launch
                if (e != null) { stop(); Planner.store.say("Couldn't play this lecture.", true); return@launch }
                val next = r.parts.indices.firstOrNull { it > part && r.parts[it].playable }; if (next != null) { time = r.offsets[next]; start(r, next, 0.0) } else { time = r.total; stop() } } }
        } catch (e: CancellationException) { throw e } catch (e: Exception) { if (run === turn) { stop(); Planner.store.say("Couldn't play this lecture. Check your connection.", true) } } } }

    private suspend fun part(id: String): File = coming.getOrPut(id) { scope.async { val f = File(dir, id)
        if (!f.exists()) { val t = File(dir, "$id.new"); Planner.store.fetch("/parts/$id/audio", t); withContext(Dispatchers.IO) { java.nio.file.Files.move(t.toPath(), f.toPath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING); tidy(f) } } else f.setLastModified(System.currentTimeMillis()); f } }
        .let { try { it.await() } catch (e: Exception) { coming.remove(id); throw e } finally { if (it.isCompleted) coming.remove(id) } }
    /** Keeps about 20 hours of lectures, the newest ones. */
    private fun tidy(keep: File) { var left = 900L * 1024 * 1024; for (f in dir.listFiles().orEmpty().sortedByDescending { it.lastModified() }) { left -= f.length(); if (left < 0 && f != keep) f.delete() } }

    /** One stretch of playing, on a thread of its own. */
    private class Turn(private val speed: Float) { @Volatile private var over = false; @Volatile private var line: SourceDataLine? = null
        fun end() { over = true; line?.let { l -> Thread { runCatching { l.stop(); l.flush() } }.start() } }
        fun play(f: File, from: Double, at: (Double) -> Unit, done: (Exception?) -> Unit) { Thread({ try { go(f, from, at); if (!over) done(null) } catch (e: Exception) { if (!over) done(e) } }, "player").apply { isDaemon = true }.start() }
        private fun go(f: File, from: Double, at: (Double) -> Unit) { listen(f).use { p -> p.seek(from); val format = AudioFormat(p.rate.toFloat(), 16, p.channels, true, false)
            val l = AudioSystem.getSourceDataLine(format); l.open(format, p.rate * p.channels * 2 / 4); line = l; try { l.start(); val s = Stretch(p.rate, p.channels, speed.toDouble()); var told = 0L
                while (!over) { val x = s.feed(p.next() ?: break); if (x.isNotEmpty()) { val b = ByteArray(x.size * 2); for (i in x.indices) { b[i * 2] = x[i].toByte(); b[i * 2 + 1] = (x[i].toInt() shr 8).toByte() }; var w = 0; while (w < b.size && !over) { val n = l.write(b, w, b.size - w); if (n <= 0) break; w += n } }
                    val now = System.currentTimeMillis(); if (now - told > 150) { told = now; at(from + l.longFramePosition / p.rate.toDouble() * speed) } }
                if (!over) l.drain() } finally { l.close() } } }
    }
}
