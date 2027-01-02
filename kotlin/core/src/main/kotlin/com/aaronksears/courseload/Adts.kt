package com.aaronksears.courseload

import java.io.File
import java.io.RandomAccessFile

/**
 * AAC in ADTS frames, like the iPhone and Mac apps write. It's a plain stream of
 * self-contained frames, so the file is valid at every moment: it uploads while it
 * grows, and nothing is lost if the phone dies.
 */
object Adts {
    const val SAMPLE_RATE = 48_000
    const val BIT_RATE = 96_000 // mono; about 43 MB an hour
    const val SAMPLES_PER_FRAME = 1024
    const val HEADER = 7

    /** AAC-LC, 48 kHz (index 3), mono. */
    fun header(payload: Int, out: ByteArray = ByteArray(HEADER)): ByteArray {
        val len = payload + HEADER
        out[0] = 0xFF.toByte()
        out[1] = 0xF1.toByte()
        out[2] = ((1 shl 6) or (3 shl 2)).toByte()
        out[3] = ((1 shl 6) or (len shr 11)).toByte()
        out[4] = ((len and 0x7FF) shr 3).toByte()
        out[5] = (((len and 7) shl 5) or 0x1F).toByte()
        out[6] = 0xFC.toByte()
        return out
    }

    /** What a file cut off by a crash or a dead battery still holds: its length in seconds and its whole frames' bytes. */
    data class Scan(val seconds: Double, val bytes: Long)

    fun scan(file: File): Scan {
        if (!file.exists()) return Scan(0.0, 0)
        val size = file.length()
        var at = 0L
        var frames = 0L
        RandomAccessFile(file, "r").use { f ->
            val buf = ByteArray(256 * 1024)
            var start = 0L
            var have = 0
            while (at + HEADER <= size) {
                if (at < start || at + HEADER > start + have) {
                    f.seek(at)
                    start = at
                    have = 0
                    while (have < buf.size) {
                        val n = f.read(buf, have, buf.size - have)
                        if (n <= 0) break
                        have += n
                    }
                    if (have < HEADER) break
                }
                val i = (at - start).toInt()
                fun b(k: Int) = buf[i + k].toInt() and 0xFF
                if (b(0) != 0xFF || b(1) and 0xF0 != 0xF0) break
                val len = ((b(3) and 3) shl 11) or (b(4) shl 3) or (b(5) shr 5)
                if (len < HEADER || at + len > size) break
                frames++
                at += len
            }
        }
        return Scan(frames * SAMPLES_PER_FRAME / SAMPLE_RATE.toDouble(), at)
    }
}
