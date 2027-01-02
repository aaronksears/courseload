package com.aaronksears.courseload

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class AdtsTest {
    @get:Rule val tmp = TemporaryFolder()

    @Test fun headerMatchesTheIphoneApps() {
        // ios/App/AACWriter.swift adtsHeader(payload: 300)
        val len = 307
        val want = listOf(0xFF, 0xF1, (1 shl 6) or (3 shl 2), (1 shl 6) or (len shr 11), (len and 0x7FF) shr 3, ((len and 7) shl 5) or 0x1F, 0xFC)
        assertEquals(want, Adts.header(300).map { it.toInt() and 0xFF })
    }

    @Test fun scanCountsWholeFramesAcrossBuffers() {
        val f = tmp.newFile()
        val sizes = (0 until 3000).map { 150 + it % 400 }
        f.outputStream().use { o -> sizes.forEach { o.write(Adts.header(it)); o.write(ByteArray(it)) }; o.write(Adts.header(500)); o.write(ByteArray(20)) }
        val s = Adts.scan(f)
        assertEquals(3000 * 1024 / 48000.0, s.seconds, 1e-9)
        assertEquals(sizes.sumOf { it + 7L }, s.bytes)
        assertEquals(0.0, Adts.scan(tmp.newFile()).seconds, 0.0)
    }
}
