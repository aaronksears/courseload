package com.aaronksears.courseload.frost

import android.content.Context
import android.graphics.*
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.view.TextureView
import androidx.annotation.OptIn
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.*
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.transformer.*
import androidx.media3.transformer.Composition
import com.aaronksears.courseload.Planner
import com.aaronksears.courseload.look.Own
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

/** Your own photo or video as the background. It stays on this phone. A video is kept without its sound, so it can never interrupt music or a recording. */
object OwnMedia {
    private fun folder(c: Context) = File(c.filesDir, "background")
    fun photo(c: Context, o: Own) = File(folder(c), o.id + ".jpg")
    fun movie(c: Context, o: Own) = File(folder(c), o.id + ".mp4")
    private fun erase(c: Context, o: Own) { photo(c, o).delete(); movie(c, o).delete() }
    class Unreadable : IOException("That file couldn't be opened as a photo or video.")

    /** Copies a photo or video in and puts it behind the app. The old one is kept until the new one is ready. */
    suspend fun use(c: Context, from: Uri) {
        val new = Own(UUID.randomUUID().toString(), c.contentResolver.getType(from)?.startsWith("video/") == true); val old = Planner.looks.own; folder(c).mkdirs()
        try { if (new.video) silent(c, from, movie(c, new)); withContext(Dispatchers.IO) { still(c, if (new.video) Uri.fromFile(movie(c, new)) else from, new.video, photo(c, new)) } }
        catch (e: Throwable) { erase(c, new); throw if (e is kotlinx.coroutines.CancellationException) e else Unreadable() }
        Planner.looks.own(new); if (old != null) erase(c, old)
    }
    fun remove(c: Context) { val old = Planner.looks.own ?: return; Planner.looks.own(null); erase(c, old) }

    /** Only the picture, at most 1080p. */
    @OptIn(UnstableApi::class) private suspend fun silent(c: Context, from: Uri, to: File) {
        val short = withContext(Dispatchers.IO) { MediaMetadataRetriever().use { m -> m.setDataSource(c, from); fun n(k: Int) = m.extractMetadata(k)?.toIntOrNull() ?: 0
            min(n(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH), n(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)) } }
        if (short <= 0) throw Unreadable()
        val item = EditedMediaItem.Builder(MediaItem.fromUri(from)).setRemoveAudio(true).apply { if (short > 1080) setEffects(Effects(emptyList(), listOf(Presentation.createForShortSide(1080)))) }.build()
        val all = Composition.Builder(EditedMediaItemSequence.Builder(item).build()).setHdrMode(Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL).build()
        withContext(Dispatchers.Main) { suspendCancellableCoroutine { k ->
            val t = Transformer.Builder(c).addListener(object : Transformer.Listener { override fun onCompleted(composition: Composition, r: ExportResult) { k.resume(Unit) }; override fun onError(composition: Composition, r: ExportResult, e: ExportException) { k.resumeWithException(e) } }).build()
            t.start(all, to.path); k.invokeOnCancellation { android.os.Handler(android.os.Looper.getMainLooper()).post { t.cancel() } }
        } }
    }
    /** A photo no bigger than a screen needs, turned the right way up and without its location. For a video, its first frame. */
    private fun still(c: Context, from: Uri, video: Boolean, to: File) {
        val b = if (video) MediaMetadataRetriever().use { it.setDataSource(c, from); it.getFrameAtTime(0) } ?: throw Unreadable()
        else ImageDecoder.decodeBitmap(ImageDecoder.createSource(c.contentResolver, from)) { d, i, _ -> d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE; val k = min(1f, 3200f / max(i.size.width, i.size.height)); d.setTargetSize(max(1, (i.size.width * k).roundToInt()), max(1, (i.size.height * k).roundToInt())) }
        to.outputStream().use { if (!b.compress(Bitmap.CompressFormat.JPEG, 90, it)) throw Unreadable() }
    }
    private var kept: Pair<String, ImageBitmap>? = null
    suspend fun picture(c: Context, o: Own): ImageBitmap? = kept?.takeIf { it.first == o.id }?.second ?: withContext(Dispatchers.IO) { BitmapFactory.decodeFile(photo(c, o).path)?.asImageBitmap() }?.also { kept = o.id to it }
}

/** It fills the space it's given. A video plays only while it can be seen. */
@Composable fun OwnPicture(modifier: Modifier, playing: Boolean) {
    val c = LocalContext.current; val o = Planner.looks.own ?: return; val shown by produceState<ImageBitmap?>(null, o) { value = OwnMedia.picture(c, o); if (value == null) Planner.looks.own(null) }
    Box(modifier) { shown?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }; if (o.video && playing) Movie(o) }
}
@Composable private fun Movie(o: Own) {
    val c = LocalContext.current; var size by remember { mutableStateOf(VideoSize.UNKNOWN) }; var started by remember { mutableStateOf(false) }
    val p = remember(o) { ExoPlayer.Builder(c).build().apply { volume = 0f; repeatMode = Player.REPEAT_MODE_ONE; setMediaItem(MediaItem.fromUri(Uri.fromFile(OwnMedia.movie(c, o)))); addListener(object : Player.Listener { override fun onVideoSizeChanged(v: VideoSize) { size = v }; override fun onRenderedFirstFrame() { started = true } }); prepare(); playWhenReady = true } }
    DisposableEffect(p) { onDispose { p.release() } }
    fun fit(v: TextureView) { if (v.width > 0 && size.width > 0) v.setTransform(Matrix().apply { val k = max(v.width / size.width.toFloat(), v.height / size.height.toFloat()); setScale(size.width * k / v.width, size.height * k / v.height, v.width / 2f, v.height / 2f) }) }
    AndroidView({ TextureView(it).apply { isOpaque = false; p.setVideoTextureView(this) } }, Modifier.fillMaxSize(), update = { v -> size; v.alpha = if (started) 1f else 0f; fit(v); v.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> fit(v) } })
}
