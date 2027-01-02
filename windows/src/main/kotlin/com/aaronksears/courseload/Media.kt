package com.aaronksears.courseload

import com.sun.jna.Function
import com.sun.jna.Memory
import com.sun.jna.NativeLibrary
import com.sun.jna.Pointer
import com.sun.jna.WString
import com.sun.jna.ptr.IntByReference
import com.sun.jna.ptr.LongByReference
import com.sun.jna.ptr.PointerByReference
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlin.math.min

/** Windows' own sound and video tools (Media Foundation), called directly so nothing extra has to be installed. */
internal object Media {
    private val plat by lazy { NativeLibrary.getInstance("mfplat") }
    private val readers by lazy { NativeLibrary.getInstance("mfreadwrite") }
    private val ole by lazy { NativeLibrary.getInstance("ole32") }
    private val ready by lazy { ok(plat.getFunction("MFStartup").invokeInt(arrayOf(0x20070, 0)), "start") }

    class Failed(val code: Int, what: String) : IOException("Windows' sound tools couldn't $what (0x%08X)".format(code))
    fun ok(code: Int, what: String) { if (code < 0) throw Failed(code, what) }
    /** Every thread that uses them says so first. */
    fun enter() { ole.getFunction("CoInitializeEx").invokeInt(arrayOf(Pointer.NULL, 0)); ready }

    fun guid(s: String): Memory { val u = UUID.fromString(s); return Memory(16).apply { setInt(0, (u.mostSignificantBits ushr 32).toInt()); setShort(4, (u.mostSignificantBits ushr 16).toShort()); setShort(6, u.mostSignificantBits.toShort()); for (i in 0..7) setByte(8L + i, (u.leastSignificantBits ushr (56 - 8 * i)).toByte()) } }

    /** One of Windows' objects. Its functions are numbered in the order Microsoft's headers list them. */
    class Com(val p: Pointer) : AutoCloseable {
        private val table = p.getPointer(0)
        fun call(n: Int, vararg a: Any?): Int = Function.getFunction(table.getPointer(n * 8L)).invokeInt(arrayOf(p, *a))
        fun must(what: String, n: Int, vararg a: Any?) = ok(call(n, *a), what)
        override fun close() { call(2) }
    }
    fun make(what: String, call: (PointerByReference) -> Int): Com { val out = PointerByReference(); ok(call(out), what); return Com(out.value ?: throw Failed(-1, what)) }

    val major = guid("48eba18e-f8c9-4687-bf11-0a74c9f96a8f"); val sub = guid("f7e34c9a-42e8-4714-b74b-cb29d72c35e5")
    val audio = guid("73647561-0000-0010-8000-00aa00389b71"); val video = guid("73646976-0000-0010-8000-00aa00389b71"); val pcm = guid("00000001-0000-0010-8000-00aa00389b71"); val aac = guid("00001610-0000-0010-8000-00aa00389b71"); val rgb = guid("00000016-0000-0010-8000-00aa00389b71")
    val channels = guid("37e48bf5-645e-4c5b-89de-ada9e29b696a"); val rate = guid("5faeeae7-0290-4c31-9e8a-c534f68d9dba"); val perSecond = guid("1aab75c8-cfef-451c-ab95-ac034b8e1731"); val align = guid("322de230-9eeb-43bd-ab7a-ff412251541d"); val bits = guid("f2deb57f-40fa-4764-aa33-ed4f2d1ff669"); val payload = guid("bfbabe79-7434-4d1c-94f0-72a3b9e17188")
    val frame = guid("1652c33d-d6b2-4012-b834-72030849a37d"); val stride = guid("644b4e48-1e02-4516-b0eb-c01ca9d49ac6"); val processing = guid("fb394f3d-ccf1-42ee-bbb3-f9b845d5681d"); val duration = guid("6c990d33-bb8e-477a-8598-0d5d96fcd88a"); private val none = guid("00000000-0000-0000-0000-000000000000")
    fun Com.set(key: Memory, v: Int) = must("describe the sound", 21, key, v)
    fun Com.set(key: Memory, v: Memory) = must("describe the sound", 24, key, v)
    fun Com.int(key: Memory): Int? = IntByReference().let { if (call(7, key, it) < 0) null else it.value }
    fun type(): Com = make("describe the sound") { plat.getFunction("MFCreateMediaType").invokeInt(arrayOf(it)) }
    fun sample(): Com = make("hold sound") { plat.getFunction("MFCreateSample").invokeInt(arrayOf(it)) }
    fun buffer(size: Int): Com = make("hold sound") { plat.getFunction("MFCreateMemoryBuffer").invokeInt(arrayOf(size, it)) }
    fun traits(): Com = make("open the file") { plat.getFunction("MFCreateAttributes").invokeInt(arrayOf(it, 1)) }
    fun create(clsid: Memory, iid: Memory): Com = make("start the encoder") { ole.getFunction("CoCreateInstance").invokeInt(arrayOf(clsid, Pointer.NULL, 1, iid, it)) }
    fun reader(f: File, traits: Com?): Com = make("open this file") { readers.getFunction("MFCreateSourceReaderFromURL").invokeInt(arrayOf(WString(f.absolutePath), traits?.p, it)) }
    fun <T> Com.bytes(work: (Pointer, Int) -> T): T { val at = PointerByReference(); val n = IntByReference(); must("read sound", 3, at, null, n); try { return work(at.value, n.value) } finally { call(4) } }

    const val AUDIO = 0xFFFFFFFD.toInt(); const val VIDEO = 0xFFFFFFFC.toInt(); private const val ALL = 0xFFFFFFFE.toInt(); private const val WHOLE = 0xFFFFFFFF.toInt()
    /** A file, read one piece at a time. */
    class Reader(f: File, private val stream: Int) : AutoCloseable {
        private val com: Com; /** What it turned out to hold: sound's rate and channels, or a picture's width and height. */ val a: Int; val b: Int; val step: Int
        /** In seconds. */
        val length: Double
        init { enter(); val t = traits(); if (stream == VIDEO) t.set(processing, 1); com = t.use { reader(f, it) }
            try {
                com.must("open this file", 4, ALL, 0); com.must("find anything to play", 4, stream, 1)
                type().use { w -> w.set(major, if (stream == AUDIO) audio else video); w.set(sub, if (stream == AUDIO) pcm else rgb); if (stream == AUDIO) w.set(bits, 16); com.must("play this kind of file", 7, stream, null, w.p) }
                make("open this file") { com.call(6, stream, it) }.use { t2 -> if (stream == AUDIO) { a = t2.int(rate) ?: 48000; b = t2.int(channels) ?: 1; step = 0 } else { val s = LongByReference(); t2.must("open this video", 8, frame, s); a = (s.value ushr 32).toInt(); b = s.value.toInt(); step = t2.int(stride) ?: (a * 4) } }
                val v = Memory(24).apply { clear() }; length = if (com.call(12, WHOLE, duration, v) >= 0) v.getLong(8) / 1e7 else 0.0
            } catch (e: Throwable) { com.close(); throw e } }
        fun seek(t: Double) { val v = Memory(24).apply { clear(); setShort(0, 20); setLong(8, (t * 1e7).toLong().coerceAtLeast(0)) }; com.must("move in this file", 8, none, v) }
        /** Hands the next piece over with its time, or returns false at the end. */
        fun next(take: (Pointer, Int, Double) -> Unit): Boolean { while (true) { val flags = IntByReference(); val time = LongByReference(); val out = PointerByReference(); com.must("read this file", 9, stream, 0, null, flags, time, out)
            val s = out.value?.let(::Com)
            if (s != null) s.use { x -> make("read sound") { x.call(41, it) }.use { it.bytes { p, n -> take(p, n, time.value / 1e7) } }; return true }
            if (flags.value and 3 != 0) return false } }
        override fun close() = com.close()
    }

    /** Microphone samples in, AAC frames out. */
    class Aac(private val out: (ByteArray, Int) -> Unit) : Squeeze {
        private val com: Com; private var count = 0L; private val room: Int
        init { enter(); com = create(guid("93af0c51-2275-45d2-a35b-f2ba21caed00"), guid("bf94c121-5b05-4e6f-8000-ba598961414d"))
            type().use { i -> i.set(major, audio); i.set(sub, pcm); i.set(bits, 16); i.set(rate, Adts.SAMPLE_RATE); i.set(channels, 1); i.set(align, 2); i.set(perSecond, Adts.SAMPLE_RATE * 2); com.must("take this sound", 15, 0, i.p, 0) }
            type().use { o -> o.set(major, audio); o.set(sub, aac); o.set(bits, 16); o.set(rate, Adts.SAMPLE_RATE); o.set(channels, 1); o.set(perSecond, Adts.BIT_RATE / 8); o.set(payload, 0); com.must("make this kind of recording", 16, 0, o.p, 0) }
            val info = Memory(12).apply { clear() }; com.must("start", 7, 0, info); room = maxOf(info.getInt(4), 8192); com.must("start", 23, 0x10000000, Pointer.NULL); com.must("start", 23, 0x10000003, Pointer.NULL) }
        override fun write(pcm: ShortArray, n: Int) { if (n == 0) return
            buffer(n * 2).use { b -> val at = PointerByReference(); b.must("hold sound", 3, at, null, null); at.value.write(0, pcm, 0, n); b.call(4); b.must("hold sound", 6, n * 2)
                sample().use { s -> s.must("hold sound", 42, b.p); s.must("time sound", 36, count * 10_000_000 / Adts.SAMPLE_RATE); s.must("time sound", 38, n * 10_000_000L / Adts.SAMPLE_RATE); count += n; com.must("take this sound", 24, 0, s.p, 0) } }
            drain() }
        private fun drain() { while (true) sample().use { s -> buffer(room).use { b -> s.must("hold sound", 42, b.p); val d = Memory(32).apply { clear(); setPointer(8, s.p) }; val r = com.call(25, 0, 1, d, IntByReference()); d.getPointer(24)?.let { Com(it).close() }
            if (r == 0xC00D6D72.toInt()) return; ok(r, "make this recording"); b.bytes { p, n -> if (n > 0) out(p.getByteArray(0, n), n) } } } }
        override fun close() { try { com.must("finish", 23, 0x10000002, Pointer.NULL); com.must("finish", 23, 1, Pointer.NULL); drain() } finally { com.close() } }
    }
}

/** Turns sound into AAC. */
interface Squeeze : AutoCloseable { fun write(pcm: ShortArray, n: Int) }
/** Sound from a file, as 16-bit samples. */
interface Pcm : AutoCloseable { val rate: Int; val channels: Int; val length: Double; fun seek(t: Double)
    /** The next samples, or null at the end. */
    fun next(): ShortArray? }

fun squeeze(out: (ByteArray, Int) -> Unit): Squeeze = if (Pc.windows) Media.Aac(out) else MacAac(out)
fun listen(f: File): Pcm = if (Pc.windows) WinPcm(f) else MacPcm(f)

private class WinPcm(f: File) : Pcm {
    private val r = Media.Reader(f, Media.AUDIO); override val rate get() = r.a; override val channels get() = r.b; override val length get() = r.length; private var skip = -1.0
    override fun seek(t: Double) { r.seek(t); skip = t }
    override fun next(): ShortArray? { while (true) { var got: ShortArray? = null; var from = 0
        if (!r.next { p, n, time -> val s = p.getShortArray(0, n / 2); got = s; if (skip >= 0) { from = ((skip - time) * rate).toInt().coerceIn(0, s.size / channels) * channels; if (from < s.size) skip = -1.0 } }) return null // it starts a little early, so the rest is dropped
        val s = got!!; if (from < s.size) return if (from == 0) s else s.copyOfRange(from, s.size) } }
    override fun close() = r.close()
}

// Only for trying the app out on a Mac.
private fun afconvert(a: File, b: File, vararg how: String) { val p = ProcessBuilder("/usr/bin/afconvert", *how, a.path, b.path).redirectErrorStream(true).start(); val said = p.inputStream.readBytes().decodeToString(); if (p.waitFor() != 0) throw IOException("This file couldn't be played. $said") }
private class MacPcm(f: File) : Pcm {
    private val wav = File.createTempFile("play", ".wav").apply { deleteOnExit() }; private val all: java.io.RandomAccessFile; private val head: Long; override val rate = 48000; override val channels = 1; override val length: Double
    init { afconvert(f, wav, "-f", "WAVE", "-d", "LEI16@48000", "-c", "1"); all = java.io.RandomAccessFile(wav, "r"); val b = ByteArray(8192).also { all.read(it) }; head = String(b, Charsets.ISO_8859_1).indexOf("data") + 8L; length = (wav.length() - head) / 96000.0; all.seek(head) }
    override fun seek(t: Double) = all.seek(head + (t * 48000).toLong().coerceIn(0, (wav.length() - head) / 2) * 2)
    override fun next(): ShortArray? { val b = ByteArray(4096); val n = all.read(b); if (n <= 1) return null; return ShortArray(n / 2) { ((b[it * 2].toInt() and 255) or (b[it * 2 + 1].toInt() shl 8)).toShort() } }
    override fun close() { all.close(); wav.delete() }
}
private class MacAac(private val out: (ByteArray, Int) -> Unit) : Squeeze {
    private val held = java.io.ByteArrayOutputStream()
    override fun write(pcm: ShortArray, n: Int) { for (i in 0 until n) { held.write(pcm[i].toInt() and 255); held.write(pcm[i].toInt() shr 8) }; if (held.size() >= 192000) flush() }
    private fun flush() { if (held.size() == 0) return; val raw = held.toByteArray(); held.reset(); val a = File.createTempFile("rec", ".wav"); val b = File.createTempFile("rec", ".aac")
        try { javax.sound.sampled.AudioSystem.write(javax.sound.sampled.AudioInputStream(raw.inputStream(), javax.sound.sampled.AudioFormat(48000f, 16, 1, true, false), raw.size / 2L), javax.sound.sampled.AudioFileFormat.Type.WAVE, a); afconvert(a, b, "-f", "adts", "-d", "aac", "-b", "96000")
            val all = b.readBytes(); var at = 0; while (at + 7 <= all.size) { val len = ((all[at + 3].toInt() and 3) shl 11) or ((all[at + 4].toInt() and 255) shl 3) or ((all[at + 5].toInt() and 255) shr 5); if (len < 7 || at + len > all.size) break; val x = all.copyOfRange(at + 7, at + len); out(x, x.size); at += len } } finally { a.delete(); b.delete() } }
    override fun close() = flush()
}

/** Plays faster without raising the voice: overlapping slices, each lined up with the one before it. */
class Stretch(rate: Int, private val channels: Int, private val speed: Double) {
    private val slice = rate / 40; private val fade = rate / 100; private val reach = rate / 120
    private var held = ShortArray(0); private var tail: FloatArray? = null; private var at = 0.0
    private fun mono(i: Int): Float { var s = 0f; for (c in 0 until channels) s += held[i * channels + c]; return s }
    fun feed(x: ShortArray): ShortArray { if (speed == 1.0) return x; held = if (held.isEmpty()) x else held + x; val out = ArrayList<ShortArray>(); val have = held.size / channels
        while (at.toInt() + reach * 2 + slice + fade < have) { val base = at.toInt(); var best = base; val t = tail
            if (t != null) { var top = Float.NEGATIVE_INFINITY; for (o in 0..reach * 2 step 4) { var s = 0f; var e = 1f; var i = 0; while (i < fade) { val v = mono(base + o + i); s += t[i * (channels + 1) + channels] * v; e += v * v; i += 3 }; val score = s / kotlin.math.sqrt(e); if (score > top) { top = score; best = base + o } } }
            val piece = ShortArray(slice * channels); for (i in 0 until slice) for (c in 0 until channels) { val v = held[(best + i) * channels + c].toFloat(); piece[i * channels + c] = (if (t != null && i < fade) { val k = i / fade.toFloat(); t[i * (channels + 1) + c] * (1 - k) + v * k } else v).toInt().coerceIn(-32768, 32767).toShort() }
            tail = FloatArray(fade * (channels + 1)).also { f -> for (i in 0 until fade) { for (c in 0 until channels) f[i * (channels + 1) + c] = held[(best + slice + i) * channels + c].toFloat(); f[i * (channels + 1) + channels] = mono(best + slice + i) } }
            out += piece; at += slice * speed }
        val drop = min(at.toInt(), have); if (drop > 0) { held = held.copyOfRange(drop * channels, held.size); at -= drop }
        val all = ShortArray(out.sumOf { it.size }); var p = 0; for (o in out) { o.copyInto(all, p); p += o.size }; return all }
}
