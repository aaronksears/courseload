package com.aaronksears.courseload

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draganddrop.*
import androidx.compose.foundation.draganddrop.dragAndDropTarget
import androidx.compose.foundation.border
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.*
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.dp
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.frost.*
import com.aaronksears.courseload.look.*
import java.awt.*
import java.awt.datatransfer.StringSelection
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.nio.file.Files
import java.security.MessageDigest
import kotlin.math.*
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.SamplingMode

/** The PC's side of the shared pages. */
object Desk : Device {
    /** The window in front, so Windows' own windows open over it. */
    var frame: Frame? = null
    /** The app is in front. */
    val front = mutableStateOf(true)
    /** The window is minimized, so nothing in it needs drawing. */
    val hidden = mutableStateOf(false)
    override val store get() = Planner.store; override val notes get() = Planner.notes; override val looks get() = Planner.looks; override val sound get() = Player
    override val name = "PC"; override val account get() = Session.account; override val server get() = Session.state.value?.server
    override val clock24 = !java.time.LocalTime.of(13, 0).format(java.time.format.DateTimeFormatter.ofLocalizedTime(java.time.format.FormatStyle.SHORT)).startsWith("1:")
    override fun text(key: String) = Prefs.text(key); override fun put(key: String, value: String?) = Prefs.put(key, value); override fun flag(key: String, default: Boolean) = Prefs.flag(key, default); override fun put(key: String, value: Boolean) = Prefs.put(key, value)
    override val cache get() = Pc.cache; override val files get() = Pc.files
    @Composable override fun awake() = front.value

    private val photos = listOf("jpg", "jpeg", "png", "webp", "heic", "gif", "bmp"); private val films = listOf("mp4", "mov", "m4v", "wmv")
    @Composable override fun picker(want: Want, got: (List<Picked>) -> Unit): () -> Unit { val now by rememberUpdatedState(got)
        return { val d = FileDialog(frame, "CourseLoad", FileDialog.LOAD); d.isMultipleMode = want == Want.FILES || want == Want.PHOTOS
            val kinds = when (want) { Want.PHOTOS -> photos; Want.BACKGROUND -> photos + films; Want.SOUND -> listOf("m4a", "mp3", "wav", "aac", "flac", "wma", "ogg", "opus", "webm", "mp4", "mov"); Want.TABLE -> listOf("csv", "tsv", "txt", "xml"); else -> emptyList() }
            if (kinds.isNotEmpty()) { if (Pc.windows) d.file = kinds.joinToString(";") { "*.$it" } else d.setFilenameFilter { _, n -> n.substringAfterLast('.').lowercase() in kinds } }
            d.isVisible = true; val l = d.files.orEmpty().filter { it.isFile }.map(::Chosen); if (l.isNotEmpty()) now(l) } }
    class Chosen(val f: File) : Picked { override val name: String = f.name; override val type = kind(f); override val size = f.length(); override fun open() = f.inputStream(); override fun read() = Upload(name, type, f.readBytes()); override fun length() = if (Pc.windows) Media.Reader(f, Media.AUDIO).use { it.length } else listen(f).use { it.length } }
    private val types = mapOf("pdf" to "application/pdf", "m4a" to "audio/mp4", "mp3" to "audio/mpeg", "wav" to "audio/wav", "aac" to "audio/aac", "flac" to "audio/flac", "wma" to "audio/x-ms-wma", "ogg" to "audio/ogg", "opus" to "audio/ogg", "webm" to "audio/webm", "mp4" to "video/mp4", "mov" to "video/quicktime", "jpg" to "image/jpeg", "jpeg" to "image/jpeg", "png" to "image/png", "webp" to "image/webp", "heic" to "image/heic", "gif" to "image/gif", "csv" to "text/csv", "txt" to "text/plain", "md" to "text/markdown", "xml" to "text/xml",
        "docx" to "application/vnd.openxmlformats-officedocument.wordprocessingml.document", "pptx" to "application/vnd.openxmlformats-officedocument.presentationml.presentation", "xlsx" to "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "doc" to "application/msword", "ppt" to "application/vnd.ms-powerpoint", "xls" to "application/vnd.ms-excel")
    fun kind(f: File) = types[f.extension.lowercase()] ?: runCatching { Files.probeContentType(f.toPath()) }.getOrNull() ?: "application/octet-stream"
    /** Files dropped on something from a folder. */
    @OptIn(ExperimentalComposeUiApi::class, androidx.compose.foundation.ExperimentalFoundationApi::class)
    @Composable fun Modifier.drop(got: (List<Picked>) -> Unit): Modifier { val now by rememberUpdatedState(got); var over by remember { mutableStateOf(false) }
        val target = remember { object : DragAndDropTarget { override fun onEntered(event: DragAndDropEvent) { over = true }; override fun onExited(event: DragAndDropEvent) { over = false }; override fun onEnded(event: DragAndDropEvent) { over = false }
            override fun onDrop(event: DragAndDropEvent): Boolean { over = false; val l = (event.dragData() as? DragData.FilesList)?.readFiles().orEmpty().mapNotNull { runCatching { File(URI(it)) }.getOrNull() }.filter { it.isFile }.map(::Chosen); if (l.isNotEmpty()) now(l); return l.isNotEmpty() } } }
        return dragAndDropTarget({ it.dragData() is DragData.FilesList }, target).then(if (over) Modifier.border(2.dp, hue.accent, RoundedCornerShape(20.dp)) else Modifier) }

    /** Programs and scripts are only ever saved, never run from here. */
    private val risky = setOf("exe", "msi", "bat", "cmd", "com", "scr", "ps1", "vbs", "js", "jse", "wsf", "hta", "lnk", "reg", "jar", "pif", "cpl", "msc", "app", "command", "sh", "url", "chm")
    override fun open(f: File, type: String, send: Boolean) { if (!send && f.extension.lowercase() !in risky) return Desktop.getDesktop().open(f)
        val d = FileDialog(frame, "Save a Copy", FileDialog.SAVE); d.file = f.name; d.isVisible = true; val to = d.files.orEmpty().firstOrNull() ?: return
        runCatching { f.copyTo(to, true) }.onSuccess { store.say("Saved ${to.name}", "Show") { runCatching { if (Pc.windows) ProcessBuilder("explorer.exe", "/select,", to.path).start() else Desktop.getDesktop().browseFileDirectory(to) } } }.onFailure { store.say("Couldn't save it there.", true) } }
    override fun share(text: String) { copy(text); store.say("Copied") }
    override fun copy(text: String) = Toolkit.getDefaultToolkit().systemClipboard.setContents(StringSelection(text), null)
    private fun skia(f: File) = org.jetbrains.skia.Image.makeFromEncoded(f.readBytes())
    private fun fit(i: org.jetbrains.skia.Image, k: Float): org.jetbrains.skia.Image { if (k >= 1) return i; val w = max(1, (i.width * k).roundToInt()); val h = max(1, (i.height * k).roundToInt()); val s = org.jetbrains.skia.Surface.makeRasterN32Premul(w, h); s.canvas.drawImageRect(i, org.jetbrains.skia.Rect.makeWH(i.width.toFloat(), i.height.toFloat()), org.jetbrains.skia.Rect.makeWH(w.toFloat(), h.toFloat()), SamplingMode.MITCHELL, null, true); return s.makeImageSnapshot() }
    override fun picture(f: File, wide: Int) = skia(f).let { fit(it, wide.toFloat() / it.width).toComposeImageBitmap() }
    override fun pages(f: File, wide: Int, most: Int, tall: Float): List<ImageBitmap> = org.apache.pdfbox.Loader.loadPDF(f).use { doc -> val r = org.apache.pdfbox.rendering.PDFRenderer(doc); r.isSubsamplingAllowed = true
        (0 until min(doc.numberOfPages, most)).map { i -> val box = doc.getPage(i).let { p -> if (p.rotation % 180 == 0) p.cropBox.width else p.cropBox.height }; val b = r.renderImage(i, wide / box, org.apache.pdfbox.rendering.ImageType.RGB); val h = min(b.height, (wide * tall).toInt()); (if (h < b.height) b.getSubimage(0, 0, b.width, h) else b).toComposeImageBitmap() } }

    // Your own photo or video behind the app. A video's sound is never read.
    private val behind get() = File(Pc.files, "background").apply { mkdirs() }
    private fun photo(o: Own) = File(behind, o.id + ".jpg"); private fun film(o: Own) = File(behind, o.id + ".film")
    private fun erase(o: Own) { photo(o).delete(); film(o).delete() }
    override suspend fun own(p: Picked) { val f = (p as Chosen).f; val new = Own(java.util.UUID.randomUUID().toString(), f.extension.lowercase() in films); val old = looks.own
        try { withContext(Dispatchers.IO) { val still = if (new.video) { f.copyTo(film(new)); Film(film(new)).use { it.next()?.first ?: throw IOException() } } else skia(f); photo(new).writeBytes(fit(still, 3200f / max(still.width, still.height)).encodeToData(EncodedImageFormat.JPEG, 90)!!.bytes) } } catch (e: Throwable) { erase(new); if (e is CancellationException) throw e; throw IOException("That file couldn't be opened as a photo or video.") }
        looks.own(new); old?.let(::erase) }
    override fun noOwn() { val o = looks.own ?: return; looks.own(null); erase(o) }
    /** A video's pictures, one after another. */
    private class Film(f: File) : AutoCloseable { private val r = if (Pc.windows) Media.Reader(f, Media.VIDEO) else throw IOException("Videos play only on Windows")
        fun next(): Pair<org.jetbrains.skia.Image, Double>? { var out: Pair<org.jetbrains.skia.Image, Double>? = null; val w = r.a; val h = r.b; val row = abs(r.step)
            if (!r.next { p, n, t -> val raw = p.getByteArray(0, min(n, row * h)); val b = if (r.step < 0) ByteArray(raw.size).also { for (y in 0 until h) System.arraycopy(raw, (h - 1 - y) * row, it, y * row, row) } else raw; out = org.jetbrains.skia.Image.makeRaster(org.jetbrains.skia.ImageInfo(w, h, org.jetbrains.skia.ColorType.BGRA_8888, org.jetbrains.skia.ColorAlphaType.OPAQUE), b, row) to t }) return null; return out }
        fun rewind() = r.seek(0.0); override fun close() = r.close() }
    @Composable fun Own(modifier: Modifier, playing: Boolean) { val o = looks.own ?: return; val still by produceState<ImageBitmap?>(null, o) { value = withContext(Dispatchers.IO) { runCatching { skia(photo(o)).toComposeImageBitmap() }.getOrNull() }; if (value == null) looks.own(null) }
        var frame by remember(o) { mutableStateOf<ImageBitmap?>(null) }
        if (o.video && playing) LaunchedEffect(o) { withContext(Dispatchers.IO) { runCatching { Film(film(o)).use { f -> var start = System.nanoTime(); while (isActive) { val x = f.next(); if (x == null) { f.rewind(); start = System.nanoTime(); continue }; val late = (System.nanoTime() - start) / 1e9 - x.second; if (late > .05) continue; if (late < 0) delay((-late * 1000).toLong()); frame = x.first.toComposeImageBitmap() } } } } }
        Box(modifier.clipToBounds()) { (frame ?: still)?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } } }

    override fun tools(): NoteTools = PadTools()
    @Composable override fun Editor(id: String, text: String, tools: NoteTools) = NotePad(text, tools as PadTools) { notes.type(id, it) }
    override val uploads get() = Uploader.state; override fun upload() = Uploader.kick()
    override fun today(klass: String, date: String) = Session.heard[klass to date]
    override val version = "CourseLoad for Windows 1.0 (${Pc.build})"
    override val digest: Boolean? = null
    @Composable override fun notices(got: (Boolean) -> Unit): () -> Unit = {}
    override suspend fun digest(on: Boolean) {}
    override suspend fun digestTest() {}
    override val recording = listOf(Option("uploadDuringClass", "Upload while recording", true))
    override fun signOut() = Session.signOut()
    override val hasUpdate get() = Updates.available.value != null
    override suspend fun checkUpdates() { withContext(Dispatchers.IO) { Updates.check() } }
    @Composable override fun Update() { val b by Updates.available.collectAsState(); val problem by Updates.problem.collectAsState(); val scope = rememberCoroutineScope(); var busy by remember { mutableStateOf(false) }; if (b == null) return
        Sheet(pad = 14.dp) { Row(Modifier, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Symbol("download", 24.dp, hue.accent); T(problem ?: "An update is ready.", 15, 500, if (problem != null) hue.late else hue.ink, Modifier.weight(1f)); Push(if (busy) "Downloading…" else "Update", small = true, enabled = !busy) { busy = true; scope.launch { withContext(Dispatchers.IO) { Updates.start() }; busy = false } } } } }
}

/** Newer builds of this app, from your own server. */
object Updates {
    data class Build(val build: Int, val size: Long, val sha256: String)
    val available = MutableStateFlow<Build?>(null); val problem = MutableStateFlow(failed(File(Pc.cache, "update.failed")))
    /** What to say after Windows wouldn't install the last update. The script leaves the installer's number, and it's said once. */
    internal fun failed(f: File): String? { val n = runCatching { f.readText().trim().toInt() }.getOrNull(); f.delete(); return when (n) { null, 0, 1602, 1641, 3010 -> null; 1625 -> "This PC doesn't allow installing the update. Ask whoever manages it."; else -> "Windows couldn't install the update (error $n)." } }
    /** Blocking. */
    fun check() { val r = Session.api()?.send("GET", "/windows/latest") ?: return; if (!r.ok) { available.value = null; return } // a server from before this app
        val b = r.json.optInt("build", 0); available.value = if (b > Pc.build) Build(b, r.json.optLong("size"), r.json.optString("sha256")) else null }
    /** Blocking. Downloads it, checks it arrived whole, then closes the app so Windows can install it and open it again. */
    fun start() { try { install() } catch (e: Exception) { problem.value = if (e is IOException) "The update couldn't be downloaded." else e.message } }
    private fun install() { val b = available.value ?: return; check(!Recorder.state.value.active) { "Stop the recording first. Updating restarts the app." }; problem.value = null; val s = Session.state.value ?: return
        val f = File(Pc.cache, "CourseLoad-${b.build}.msi"); val c = URI("${s.server}/windows/CourseLoad.msi?build=${b.build}").toURL().openConnection() as HttpURLConnection; c.connectTimeout = 15_000; c.readTimeout = 60_000; c.setRequestProperty("User-Agent", Session.agent)
        check(c.responseCode == 200) { "The update couldn't be downloaded." }; val hash = MessageDigest.getInstance("SHA-256"); c.inputStream.use { i -> f.outputStream().use { o -> val buf = ByteArray(65536); while (true) { val n = i.read(buf); if (n < 0) break; hash.update(buf, 0, n); o.write(buf, 0, n) } } }
        check(hash.digest().joinToString("") { "%02x".format(it) } == b.sha256) { f.delete(); "The download was incomplete. Try again." }; check(Pc.windows) { "Updates install only on Windows." }
        val app = ProcessHandle.current().info().command().orElse(null)?.takeIf { it.endsWith("CourseLoad.exe", true) }; val log = File(Pc.cache, "update.log")
        // A small script outlives the app: it waits for the app to close, installs, and opens it again.
        val script = File(Pc.cache, "update.ps1"); fun q(x: String) = "'" + x.replace("'", "''") + "'"
        script.writeText("Wait-Process -Id ${ProcessHandle.current().pid()} -Timeout 30 -ErrorAction SilentlyContinue\r\n\$p = Start-Process msiexec.exe -ArgumentList '/i', ('\"' + ${q(f.path)} + '\"'), '/passive', '/norestart', '/l*v', ('\"' + ${q(log.path)} + '\"') -Wait -PassThru\r\n[IO.File]::WriteAllText(${q(File(Pc.cache, "update.failed").path)}, [string]\$p.ExitCode)\r\n" + (if (app != null) "Start-Process ${q(app)}\r\n" else ""), Charsets.UTF_16)
        ProcessBuilder("powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden", "-File", script.path).start(); quit() }
    var quit: () -> Unit = {}
}
