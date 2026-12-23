package com.aaronksears.courseload

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.*
import androidx.core.content.ContextCompat
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.Executors
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round
import kotlin.math.sqrt

enum class Phase { IDLE, RECORDING, PAUSED, INTERRUPTED }

data class RecorderState(
    val phase: Phase = Phase.IDLE,
    val elapsed: Double = 0.0,
    val levels: List<Float> = List(28) { 0f },
    val marks: Int = 0,
    val target: Target? = null,
    val notice: String? = null,
    val saved: PartJournal? = null, // the recording that just ended
) { val active get() = phase != Phase.IDLE }

/**
 * Records lectures. Audio goes straight to a file on the phone, so a lecture with
 * no signal, a crash or a dead battery isn't lost. RecorderService keeps it going
 * with the screen off.
 */
object Recorder {
    val state = MutableStateFlow(RecorderState())
    @Volatile var activeId: String? = null; private set
    private var capture: Capture? = null
    private val marks = mutableListOf<Double>()

    /** Call with the app open: Android doesn't give out the microphone from the background. */
    @Synchronized fun start(context: Context, target: Target) {
        check(capture == null) { "Already recording." }
        check(ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            "CourseLoad needs the microphone. Allow it in Android's Settings, under Apps, CourseLoad, Permissions."
        }
        val account = checkNotNull(Session.account) { "Sign in first." }
        check(Uploader.store.dir.usableSpace > 200L * 1024 * 1024) { "This phone is almost full. Free up some space, then try again." }
        val j = PartJournal(target, account, System.currentTimeMillis())
        Uploader.store.save(j)
        marks.clear()
        activeId = j.id
        state.value = RecorderState(Phase.RECORDING, target = target)
        capture = Capture(Uploader.store.audio(j.id)).also { it.start() }
        try {
            ContextCompat.startForegroundService(context, Intent(context, RecorderService::class.java))
        } catch (e: Exception) {
            stop()
            throw IllegalStateException("Android didn't let the recording start. Keep the app open and try again.")
        }
        Uploader.publish()
    }

    fun pause() = capture?.let { it.paused = true; phase() }
    fun resume() = capture?.let { it.paused = false; phase() }

    @Synchronized fun mark() {
        val c = capture ?: return
        marks += round(c.seconds * 10) / 10
        val all = marks.toList()
        activeId?.let { id -> Uploader.store.update(id) { it.copy(marks = all) } }
        state.update { it.copy(marks = all.size) }
    }

    /** Closes the file, then uploads. The audio is already on the phone. */
    @Synchronized fun stop(why: String? = null) {
        val c = capture ?: return
        val id = activeId ?: return
        c.finish()
        capture = null
        val saved = Uploader.store.update(id) { it.copy(finished = true, durationSec = c.seconds, marks = marks.toList()) }
        activeId = null
        state.value = RecorderState(notice = why, saved = saved?.takeIf { c.seconds > 0 })
        App.instance.stopService(Intent(App.instance, RecorderService::class.java))
        Uploader.schedule()
        Uploader.kick()
    }

    fun dismissSaved() = state.update { if (it.active) it else RecorderState() }

    private fun phase() {
        val c = capture ?: return
        val p = when { c.paused -> Phase.PAUSED; c.blocked != null -> Phase.INTERRUPTED; else -> Phase.RECORDING }
        state.update { if (!it.active) it else it.copy(phase = p, notice = c.blocked) }
    }

    /** From the recording thread, about four times a second. */
    private fun tick(c: Capture, level: Float) {
        if (capture !== c) return
        phase()
        state.update { if (!it.active) it else it.copy(elapsed = c.seconds, levels = it.levels.drop(1) + (if (it.phase == Phase.RECORDING) level else 0f)) }
    }

    /** The microphone, encoder and file, on their own thread. */
    private class Capture(private val file: File) {
        @Volatile var paused = false
        @Volatile var blocked: String? = null; private set // why no sound is coming in, if it isn't
        @Volatile private var stopping = false
        @Volatile private var samples = 0L
        val seconds get() = samples / Adts.SAMPLE_RATE.toDouble()
        private val thread = Thread(::run, "recorder").apply { priority = Thread.MAX_PRIORITY }
        private val callbacks = Executors.newSingleThreadExecutor()

        fun start() = thread.start()

        fun finish() {
            stopping = true
            if (Thread.currentThread() !== thread) thread.join(5_000)
            callbacks.shutdown()
        }

        private fun run() {
            try {
                Encoder(file).use { enc -> while (!stopping) listen(enc) }
            } catch (e: Exception) {
                // The disk filled up or the encoder failed. What's written so far is safe.
                val full = file.parentFile!!.usableSpace < 20L * 1024 * 1024
                Thread { stop(if (full) "This phone ran out of space, so the recording stopped. Everything up to then is saved."
                    else "The recording stopped because of a problem on this phone. Everything up to then is saved.") }.start()
                RecorderService.alert("Recording stopped", if (full) "This phone ran out of space. Everything up to then is saved." else "Everything up to then is saved. Open CourseLoad to start again.")
            }
        }

        /** Record from one microphone session until we stop or it breaks. */
        @SuppressLint("MissingPermission") // checked in Recorder.start
        private fun listen(enc: Encoder) {
            val min = AudioRecord.getMinBufferSize(Adts.SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            val mic = try {
                AudioRecord(MediaRecorder.AudioSource.MIC, Adts.SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
                    max(min, Adts.SAMPLE_RATE * 2 * 2)) // two seconds, so a busy phone doesn't drop sound
            } catch (e: IllegalArgumentException) { return lost() }
            val watcher = object : AudioManager.AudioRecordingCallback() {
                override fun onRecordingConfigChanged(configs: List<AudioRecordingConfiguration>) {
                    val me = configs.firstOrNull { it.clientAudioSessionId == mic.audioSessionId } ?: return
                    blocked = if (me.isClientSilenced) "Another app or a call is using the microphone. Recording carries on when it's free." else null
                }
            }
            try {
                if (mic.state != AudioRecord.STATE_INITIALIZED) return lost()
                mic.registerAudioRecordingCallback(callbacks, watcher)
                mic.startRecording()
                if (mic.recordingState != AudioRecord.RECORDSTATE_RECORDING) return lost()
                val buf = ShortArray(Adts.SAMPLES_PER_FRAME * 2)
                var level = 0f
                var sinceTick = 0
                var first = true
                while (!stopping) {
                    val n = mic.read(buf, 0, buf.size)
                    if (n < 0) return lost()
                    if (n == 0) continue
                    if (first) { first = false; if (mic.activeRecordingConfiguration?.isClientSilenced != true) blocked = null }
                    if (!paused && blocked == null) {
                        enc.write(buf, n)
                        samples = enc.samples
                    }
                    level = max(loudness(buf, n), level * 0.6f) // quick rise, gentle fall
                    sinceTick += n
                    if (sinceTick >= Adts.SAMPLE_RATE / 4) { sinceTick = 0; tick(this, level) }
                }
            } finally {
                runCatching { mic.unregisterAudioRecordingCallback(watcher) }
                runCatching { mic.stop() }
                mic.release()
            }
        }

        private fun lost() {
            blocked = "The microphone isn't available. Trying again."
            tick(this, 0f)
            Thread.sleep(1_000)
        }

        private fun loudness(buf: ShortArray, n: Int): Float {
            var sum = 0.0
            for (i in 0 until n) { val s = buf[i] / 32768.0; sum += s * s }
            val db = 20 * log10(max(sqrt(sum / n), 1e-6))
            return ((db + 55) / 50).toFloat().coerceIn(0f, 1f) // about -55 dB to -5 dB
        }
    }

    /** Microphone samples in, AAC frames appended to the file. */
    private class Encoder(file: File) : AutoCloseable {
        private val out = FileOutputStream(file, true)
        private val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        private val info = MediaCodec.BufferInfo()
        private var frame = ByteArray(2048)
        private val header = ByteArray(Adts.HEADER)
        var samples = 0L; private set

        init {
            codec.configure(MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, Adts.SAMPLE_RATE, 1).apply {
                setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                setInteger(MediaFormat.KEY_BIT_RATE, Adts.BIT_RATE)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16 * 1024)
            }, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
        }

        fun write(pcm: ShortArray, count: Int) {
            var at = 0
            var tries = 0
            while (at < count) {
                val i = codec.dequeueInputBuffer(100_000)
                if (i >= 0) {
                    val b = codec.getInputBuffer(i)!!.order(java.nio.ByteOrder.nativeOrder())
                    val n = min(count - at, b.remaining() / 2)
                    b.asShortBuffer().put(pcm, at, n)
                    codec.queueInputBuffer(i, 0, n * 2, samples * 1_000_000 / Adts.SAMPLE_RATE, 0)
                    at += n
                    samples += n
                    tries = 0
                } else if (++tries > 50) throw IOException("The encoder stopped answering")
                drain(0)
            }
        }

        private fun drain(waitUs: Long): Boolean {
            while (true) {
                val i = codec.dequeueOutputBuffer(info, waitUs)
                if (i == MediaCodec.INFO_TRY_AGAIN_LATER) return false
                if (i < 0) continue
                if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                    val len = info.size + Adts.HEADER
                    if (frame.size < len) frame = ByteArray(len)
                    Adts.header(info.size, header).copyInto(frame)
                    codec.getOutputBuffer(i)!!.apply { position(info.offset) }.get(frame, Adts.HEADER, info.size)
                    out.write(frame, 0, len) // a whole frame at once, so the file is always playable
                }
                codec.releaseOutputBuffer(i, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return true
            }
        }

        override fun close() {
            runCatching {
                val i = codec.dequeueInputBuffer(1_000_000)
                if (i >= 0) {
                    codec.queueInputBuffer(i, 0, 0, samples * 1_000_000 / Adts.SAMPLE_RATE, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    drain(1_000_000)
                }
            }
            runCatching { codec.stop() }
            codec.release()
            runCatching { out.fd.sync() }
            out.close()
        }
    }
}
