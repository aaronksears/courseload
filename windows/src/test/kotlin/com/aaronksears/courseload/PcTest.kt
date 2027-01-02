package com.aaronksears.courseload

import androidx.compose.ui.unit.Density
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.sun.net.httpserver.HttpServer
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.InetSocketAddress
import kotlin.math.*
import kotlin.test.*
import org.json.JSONObject

/** The parts that are only on a PC: its web client, sign-in, sound, note editor and updates. The same tests run on a Mac with stand-ins for Windows' own tools. */
class PcTest {
    private val asked = ArrayList<String>(); private var latest = """{"build":null}"""
    private val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0).apply {
        createContext("/") { x -> val body = x.requestBody.readBytes().decodeToString(); asked += "${x.requestMethod} ${x.requestURI} $body ${x.requestHeaders.getFirst("Authorization")}"; var type = "application/json"
            val (status, text) = when (x.requestURI.path) { "/api/auth/token" -> if ("right" in body) 200 to """{"token":"secret-token","user":{"username":"Demo"}}""" else 401 to """{"detail":"no"}"""; "/api/windows/latest" -> 200 to latest; "/api/page" -> { type = "text/html"; 200 to "<html>" }; "/api/moved" -> { x.responseHeaders.add("Location", "http://example.invalid/"); 302 to "" }; "/api/gone" -> 404 to """{"detail":"Not here"}"""; else -> 200 to """{"ok":true}""" }
            x.responseHeaders.add("Content-Type", type); val b = text.toByteArray(); x.sendResponseHeaders(status, if (b.isEmpty()) -1 else b.size.toLong()); x.responseBody.use { it.write(b) } }; start() }
    private val at = "http://127.0.0.1:${server.address.port}"
    @AfterTest fun end() { server.stop(0); Session.signOut() }

    @Test fun signsInAndKeepsItEncrypted() { assertEquals(401, assertFailsWith<HttpError> { Session.signIn(at, "demo", "wrong") }.status); Session.signIn(at, "demo", "right"); assertEquals("demo@$at", Session.account); val kept = File(Pc.files, "settings.json").readText(); assertFalse("secret-token" in kept)
        if (Pc.windows) assertFalse("secret-token" in java.util.Base64.getDecoder().decode(Prefs.text("sign-in")).toString(Charsets.ISO_8859_1)); assertEquals(Session.state.value, Session.load()) }

    @Test fun everyKindOfRequestArrives() { Session.signIn(at, "demo", "right"); val api = Session.api()!!; asked.clear()
        for (m in listOf("POST", "PUT", "PATCH", "DELETE")) assertTrue(api.send(m, "/x?a=b%20c", JSONObject().put("n", 1)).ok, m); assertTrue(api.send("GET", "/x").ok)
        assertEquals(listOf("POST", "PUT", "PATCH", "DELETE").map { """$it /api/x?a=b%20c {"n":1} Bearer secret-token""" } + "GET /api/x  Bearer secret-token", asked.toList())
        assertEquals("Not here", api.send("GET", "/gone").detail); assertFailsWith<HttpError> { api.send("GET", "/page") }; assertFailsWith<HttpError> { api.send("GET", "/moved") }; assertTrue(asked.none { "example" in it })
        val f = File.createTempFile("got", ".json"); assertTrue(api.download("/x", f).ok); assertEquals("""{"ok":true}""", f.readText()); assertTrue(api.upload("/x", listOf(Upload("a.txt", "text/plain", "hi".toByteArray())), mapOf("k" to "v")).ok); assertTrue("filename=\"a.txt\"" in asked.last()) }

    @Test fun offersOnlyNewerBuilds() { Session.signIn(at, "demo", "right"); latest = """{"build":${Pc.build},"size":5,"sha256":"x"}"""; Updates.check(); assertNull(Updates.available.value); latest = """{"build":${Pc.build + 1},"size":5,"sha256":"x"}"""; Updates.check(); assertEquals(Pc.build + 1, Updates.available.value?.build)
        // What arrives isn't what was promised, so it's thrown away.
        Updates.start(); assertEquals("The download was incomplete. Try again.", Updates.problem.value); assertFalse(File(Pc.cache, "CourseLoad-${Pc.build + 1}.msi").exists()) }

    /** How strong one pitch is, out of everything. */
    private fun pitch(s: ShortArray, rate: Int, hz: Double): Double { var a = 0.0; var b = 0.0; var all = 1e-9; for (i in s.indices) { val v = s[i] / 32768.0; a += v * cos(2 * PI * hz * i / rate); b += v * sin(2 * PI * hz * i / rate); all += v * v }; return 2 * (a * a + b * b) / s.size / all }
    private fun hum(seconds: Double, hz: Double = 440.0) = ShortArray((seconds * Adts.SAMPLE_RATE).toInt()) { (sin(2 * PI * hz * it / Adts.SAMPLE_RATE) * 12000).toInt().toShort() }
    private fun all(p: Pcm): ShortArray { val o = ArrayList<ShortArray>(); while (true) o += p.next() ?: break; val r = ShortArray(o.sumOf { it.size }); var n = 0; for (x in o) { x.copyInto(r, n); n += x.size }; return r }

    @Test fun recordsAndPlaysBack() { val f = File.createTempFile("hum", ".aac"); val sound = hum(6.0); val head = ByteArray(Adts.HEADER); var frames = 0
        f.outputStream().use { out -> squeeze { b, n -> out.write(Adts.header(n, head).copyOf(Adts.HEADER)); out.write(b, 0, n); frames++ }.use { e -> var i = 0; while (i < sound.size) { val n = min(Adts.SAMPLES_PER_FRAME, sound.size - i); e.write(sound.copyOfRange(i, i + n), n); i += n } } }
        val size = f.length() * 8 / 6.0; assertTrue(size in 32_000.0..140_000.0, "bits each second: $size"); assertTrue(abs(frames * 1024.0 / Adts.SAMPLE_RATE - 6.0) < .2, "$frames frames")
        listen(f).use { p -> val s = all(p); val mono = ShortArray(s.size / p.channels) { s[it * p.channels] }; assertTrue(abs(mono.size / p.rate.toDouble() - 6.0) < .25, "${mono.size} at ${p.rate}"); assertTrue(pitch(mono.copyOfRange(p.rate, p.rate * 2), p.rate, 440.0) > .9)
            p.seek(4.0); val rest = all(p).size / p.channels / p.rate.toDouble(); assertTrue(abs(rest - 2.0) < .3, "$rest seconds left") } }

    @Test fun fasterButNotHigher() { for (v in listOf(.75, 1.5, 2.0)) { val s = Stretch(48000, 1, v); val x = hum(4.0); val o = ArrayList<Short>(); for (i in x.indices step 4096) o += s.feed(x.copyOfRange(i, min(x.size, i + 4096))).toList(); val y = o.toShortArray(); assertTrue(abs(y.size / 48000.0 - 4 / v) < .15, "$v: ${y.size}"); assertTrue(pitch(y.copyOfRange(24000, 48000), 48000, 440.0) > .5, "$v: ${pitch(y.copyOfRange(24000, 48000), 48000, 440.0)}") } }

    @Test fun everyPlaceInANoteHasOneOnScreen() { val pen = faces(Pc.fonts).math; val h = Hues(false, LookStore(object : Keep { override fun get(key: String): String? = null; override fun put(key: String, value: String?) {} }).palette, Backdrop.entries.first())
        for (t in listOf("", "# Title\n\nSome **bold** and *slanted* words", "- one\n  - [ ] two\n- [x] three\n\n1. a\n2. b", "Take \$x^2\$ and\n\$\$\\frac{a}{b}\$\$\nend", "```\ncode\n```\n> [!tip] Hey\n> there", "==marked== [[Page]] `c` ~~no~~\n", "emoji 🎉 after")) for (c in listOf(null, Sel(0, 0), Sel(t.length, t.length), Sel(t.length / 2, t.length / 2), Sel(0, t.length))) { val d = dress(t, c, h, 16f, 600f, pen, Density(1f))
            for (i in 0..t.length) { val s = d.originalToTransformed(i); assertTrue(s in 0..d.text.length); if (i > 0) assertTrue(s >= d.originalToTransformed(i - 1)) }; for (i in 0..d.text.length) { val s = d.transformedToOriginal(i); assertTrue(s in 0..t.length, "$t $i"); if (i > 0) assertTrue(s >= d.transformedToOriginal(i - 1)) }; assertEquals(t.length, d.transformedToOriginal(d.text.length)) } }

    @Test fun `an update Windows refused is explained once`() { val f = File.createTempFile("update", "failed"); fun said(x: String): String? { f.writeText(x); return Updates.failed(f) }
        assertEquals("This PC doesn't allow installing the update. Ask whoever manages it.", said("1625")); assertEquals("Windows couldn't install the update (error 1603).", said("1603"))
        for (fine in listOf("0", "3010", "1602", "")) assertEquals(null, said(fine)); assertEquals(null, Updates.failed(f)) }
}
