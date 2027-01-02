package com.aaronksears.courseload.frost

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationManagerCompat
import com.aaronksears.courseload.BuildConfig
import com.aaronksears.courseload.Digest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.graphics.pdf.PdfRenderer
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import android.view.ViewGroup
import android.webkit.MimeTypeMap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.unit.*
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.FileProvider
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The phone's side of the shared pages. */
object Droid : Device {
    private val app get() = App.instance
    override val store get() = Planner.store
    override val notes get() = Planner.notes
    override val looks get() = Planner.looks
    override val sound get() = LecturePlayer
    override val name = "phone"
    override val account get() = Session.account
    override val server get() = Session.state.value?.server
    override val clock24 get() = android.text.format.DateFormat.is24HourFormat(app)
    override fun text(key: String) = Prefs.text(key)
    override fun put(key: String, value: String?) = Prefs.put(key, value)
    override fun flag(key: String, default: Boolean) = Prefs.flag(key, default)
    override fun put(key: String, value: Boolean) = Prefs.put(key, value)
    override val cache: File get() = app.cacheDir
    override val files: File get() = app.filesDir
    @Composable override fun awake(): Boolean { val s by LocalLifecycleOwner.current.lifecycle.currentStateAsState(); return s.isAtLeast(Lifecycle.State.RESUMED) }

    @Composable override fun picker(want: Want, got: (List<Picked>) -> Unit): () -> Unit {
        val scope = rememberCoroutineScope(); val now by rememberUpdatedState(got)
        fun send(l: List<Uri>) { if (l.isNotEmpty()) scope.launch { now(withContext(Dispatchers.IO) { l.map(::Chosen) }) } }
        return when (want) {
            Want.PHOTOS -> { val a = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia()) { send(it) }; { a.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) } }
            Want.BACKGROUND -> { val a = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { send(listOfNotNull(it)) }; { a.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo)) } }
            Want.FILES -> { val a = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { send(it) }; { a.launch(arrayOf("*/*")) } }
            else -> { val a = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { send(listOfNotNull(it)) }; { a.launch(when (want) { Want.SOUND -> arrayOf("audio/*", "video/*"); Want.TABLE -> arrayOf("text/*", "application/xml", "application/csv", "application/vnd.ms-excel"); else -> arrayOf("*/*") }) } }
        }
    }
    private class Chosen(val uri: Uri) : Picked {
        private val c get() = app.contentResolver
        override val type = c.getType(uri) ?: "application/octet-stream"
        private val about = runCatching { c.query(uri, null, null, null, null)?.use { q -> if (q.moveToFirst()) q.getString(q.getColumnIndexOrThrow(OpenableColumns.DISPLAY_NAME)) to q.getLong(q.getColumnIndexOrThrow(OpenableColumns.SIZE)) else null } }.getOrNull()
        override val name = about?.first ?: ("File." + (MimeTypeMap.getSingleton().getExtensionFromMimeType(type) ?: "bin")); override val size = about?.second ?: 0L
        override fun open() = c.openInputStream(uri) ?: throw java.io.IOException()
        override fun read() = read(app, uri)
        override fun length() = MediaMetadataRetriever().run { try { setDataSource(app, uri); extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toDouble()?.div(1000) } finally { release() } } ?: 0.0
    }

    override fun open(f: File, type: String, send: Boolean) { val u = FileProvider.getUriForFile(app, app.packageName + ".files", f)
        go(if (send) Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM, u).apply { clipData = ClipData.newRawUri(f.name, u) }.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).let { Intent.createChooser(it, null) } else Intent(Intent.ACTION_VIEW).setDataAndType(u, type.substringBefore(';').ifEmpty { "application/octet-stream" }).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)) }
    override fun share(text: String) = go(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))
    private fun go(i: Intent) = app.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    override fun copy(text: String) = app.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("CourseLoad", text))
    override fun picture(f: File, wide: Int) = ImageDecoder.decodeBitmap(ImageDecoder.createSource(f)) { d, i, _ -> val k = i.size.width.toFloat() / wide; if (k > 1) d.setTargetSize(wide, (i.size.height / k).toInt().coerceAtLeast(1)) }.asImageBitmap()
    override fun pages(f: File, wide: Int, most: Int, tall: Float): List<ImageBitmap> = ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY).use { fd -> PdfRenderer(fd).use { r -> (0 until minOf(r.pageCount, most)).map { i -> r.openPage(i).use { p -> val k = wide.toFloat() / p.width
        val b = Bitmap.createBitmap(wide, minOf((p.height * k).toInt(), (wide * tall).toInt()).coerceAtLeast(1), Bitmap.Config.ARGB_8888); b.eraseColor(-1); p.render(b, null, android.graphics.Matrix().apply { setScale(k, k) }, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY); b.asImageBitmap() } } } }

    override suspend fun own(p: Picked) = OwnMedia.use(app, (p as Chosen).uri)
    override fun noOwn() = OwnMedia.remove(app)
    override fun tools(): NoteTools = DroidTools()
    @Composable override fun Editor(id: String, text: String, tools: NoteTools) = DroidEditor(id, text, tools as DroidTools)
    override val uploads get() = Uploader.state
    override fun upload() = Uploader.kick()
    override fun today(klass: String, date: String) = Session.data.value.recordings.firstOrNull { it.classId == klass && it.date == date }?.id
    override val version get() = "CourseLoad for Android ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})"
    override val digest get() = Digest.on
    @Composable override fun notices(got: (Boolean) -> Unit): () -> Unit { val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { got(it && NotificationManagerCompat.from(app).areNotificationsEnabled()) }
        return { if (Build.VERSION.SDK_INT >= 33 && app.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) ask.launch(Manifest.permission.POST_NOTIFICATIONS) else got(NotificationManagerCompat.from(app).areNotificationsEnabled()) } }
    override suspend fun digest(on: Boolean) = withContext(Dispatchers.IO) { Prefs.put("digest", on); if (on) Digest.refresh() else Digest.schedule() }
    override suspend fun digestTest() = withContext(Dispatchers.IO) { Digest.show(test = true) }
    override val recording = listOf(Option("startDark", "Start with the screen dark", false), Option("uploadDuringClass", "Upload while recording", true), Option("allowMobileData", "Use mobile data for uploads", true))
    override fun signOut() = Session.signOut()
    override val hasUpdate get() = Updates.available.value != null
    override suspend fun checkUpdates() { withContext(Dispatchers.IO) { Updates.check() } }

    @Composable override fun Update() { val b by Updates.available.collectAsState(); val problem by Updates.problem.collectAsState(); val c = LocalContext.current; val scope = rememberCoroutineScope(); var busy by remember { mutableStateOf(false) }
        if (b == null) return
        Sheet(pad = 14.dp) { Row(Modifier, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Symbol("download", 24.dp, hue.accent); T(problem ?: "An update is ready.", 15, 500, if (problem != null) hue.late else hue.ink, Modifier.weight(1f)); Push(if (busy) "Downloading…" else "Update", small = true, enabled = !busy) { busy = true; scope.launch(Dispatchers.IO) { Updates.start(c); busy = false } } } }
    }
}

@Composable internal fun DroidEditor(id: String, text: String, tools: DroidTools) { val h = hue; val pen = LocalFaces.current.math as DroidPen; val one = LocalDensity.current.density
    // One editor for the whole page: after a clash the cursor and keyboard stay, and typing goes on in your copy.
    run { AndroidView({ c -> val symbols = listOf("sym0.ttf", "sym1.ttf").map { android.graphics.Typeface.createFromAsset(c.assets, it) }
        android.widget.ScrollView(c).apply { isFillViewport = true; isVerticalScrollBarEnabled = false; clipToPadding = false
            addView(NoteEdit(c, tools, pen, symbols).apply { val e = (16 * one).toInt(); setPadding(e, e, e, (76 * one).toInt()); covered = (66 * one).toInt(); tools.view = this }, android.view.ViewGroup.LayoutParams(-1, -2)) } },
        Modifier.fillMaxSize().graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent { drawContent(); drawRect(Brush.verticalGradient(listOf(Color.Transparent, Color.Black), 0f, 14.dp.toPx()), size = Size(size.width, 14.dp.toPx()), blendMode = BlendMode.DstIn) }, // lines fade out under the top edge
        onRelease = { if (tools.view === it.getChildAt(0)) tools.view = null }) { v -> val e = v.getChildAt(0) as NoteEdit; e.changed = { device.notes.type(id, it) }; e.colors(h); e.show(text) } }
}

private fun read(c: android.content.Context, u: Uri): Upload {
    val type = c.contentResolver.getType(u) ?: "application/octet-stream"; var name = c.contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null } ?: ("File." + (MimeTypeMap.getSingleton().getExtensionFromMimeType(type) ?: "bin"))
    // HEIC doesn't open everywhere, so it goes as a JPEG.
    if (type in listOf("image/heic", "image/heif")) { val b = ImageDecoder.decodeBitmap(ImageDecoder.createSource(c.contentResolver, u)) { d, _, _ -> d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE }; val out = ByteArrayOutputStream(); b.compress(Bitmap.CompressFormat.JPEG, 85, out); name = name.substringBeforeLast('.') + ".jpg"; return Upload(name, "image/jpeg", out.toByteArray()) }
    return Upload(name, type, c.contentResolver.openInputStream(u)!!.use { it.readBytes() })
}
