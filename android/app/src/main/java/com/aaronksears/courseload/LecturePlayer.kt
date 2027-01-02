@file:androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)

package com.aaronksears.courseload

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Intent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.*
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.session.CommandButton
import androidx.media3.session.MediaController
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import androidx.media3.session.SessionToken
import com.aaronksears.courseload.core.Recording
import com.google.common.util.concurrent.ListenableFuture
import kotlinx.coroutines.*

/** Plays a lecture's parts as one long recording. It keeps going with the screen off. Main thread only. */
object LecturePlayer : com.aaronksears.courseload.frost.Sound {
    override val rates = listOf(1f, 1.25f, 1.5f, 2f)
    override var rec by mutableStateOf<Recording?>(null); private set
    /** Seconds on the whole lecture's timeline. */
    override var time by mutableDoubleStateOf(0.0); private set
    override var playing by mutableStateOf(false); private set
    override var rate by mutableFloatStateOf(1f); private set
    private var klass: String? = null
    /** The parts that can be played, as the player has them, or null before the first play. */
    private var order: List<Int>? = null
    private val scope = MainScope(); private var ticking: Job? = null; private var link: ListenableFuture<MediaController>? = null

    val exo: ExoPlayer by lazy {
        val web = DefaultHttpDataSource.Factory().setUserAgent("CourseLoad-Android/${BuildConfig.VERSION_CODE}")
        val from = androidx.media3.datasource.DataSource.Factory { web.createDataSource().apply { Session.state.value?.let { setRequestProperty("Authorization", "Bearer ${it.token}") } } }
        ExoPlayer.Builder(App.instance, DefaultMediaSourceFactory(from, DefaultExtractorsFactory().setConstantBitrateSeekingEnabled(true)))
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_SPEECH).build(), true)
            .setHandleAudioBecomingNoisy(true).setWakeMode(C.WAKE_MODE_NETWORK).setSeekBackIncrementMs(15_000).setSeekForwardIncrementMs(15_000).build().apply { addListener(ears) }
    }
    private val ears = object : Player.Listener {
        override fun onEvents(player: Player, events: Player.Events) {
            if (player.playbackState == Player.STATE_ENDED && player.playWhenReady) player.pause()
            playing = player.playWhenReady && player.playbackState != Player.STATE_IDLE
            tick(); if (playing) watch() else ticking?.cancel()
        }
        override fun onPlayerError(error: PlaybackException) { Planner.store.say("Couldn't play this lecture. Check your connection.", true); order = null }
    }
    private fun tick() { val r = rec ?: return; val o = order ?: return; val i = o.getOrNull(exo.currentMediaItemIndex) ?: return; time = r.offsets[i] + exo.currentPosition / 1000.0 }
    private fun watch() { if (ticking?.isActive != true) ticking = scope.launch { while (true) { delay(200); tick() } } }

    /** The lecture whose page is open. The same one again only brings its news. */
    override fun show(r: Recording, className: String?) {
        val old = rec; val parts = { x: Recording -> x.parts.map { it.id to it.playable } }; klass = className; rec = r
        if (old?.id != r.id) { stop(); time = 0.0 } else if (parts(old) != parts(r)) stop()
    }
    override fun close() { stop(); rec = null; time = 0.0 }
    /** Ends the sound but not the page. Playing again starts from the same place. */
    private fun stop() { if (order != null) { order = null; exo.stop(); exo.clearMediaItems() }; ticking?.cancel(); playing = false; link?.let(MediaController::releaseFuture); link = null }

    override fun toggle() { if (playing) pause() else seek(if (rec?.let { time >= it.total - 1 } == true) 0.0 else time, true) }
    override fun pause() { if (order != null) exo.pause() }
    override fun skip(by: Double) = seek(time + by, playing)
    override fun speed(r: Float) { rate = r; if (order != null) exo.setPlaybackSpeed(r) }
    /** Jumps to `t` seconds on the whole timeline. */
    override fun seek(t: Double, play: Boolean) {
        val r = rec ?: return; val (part, into) = r.spot(t) ?: return
        if (play && Recorder.state.value.active) { Planner.store.say("Stop recording before playing a lecture back.", true); return }
        time = r.offsets[part] + into; if (!play && order == null) return
        val o = order ?: load(r) ?: return; exo.seekTo(o.indexOf(part), (into * 1000).toLong()); if (play) exo.play()
    }
    private fun load(r: Recording): List<Int>? {
        val server = Session.state.value?.server ?: return null; val o = r.parts.indices.filter { r.parts[it].playable }; val about = MediaMetadata.Builder().setTitle(r.name).setArtist(klass ?: "CourseLoad").build()
        exo.setMediaItems(o.map { MediaItem.Builder().setUri("$server/api/parts/${r.parts[it].id}/audio").setMediaId(r.parts[it].id).setMediaMetadata(about).build() }); exo.setPlaybackSpeed(rate); order = o; exo.prepare()
        // Connecting starts the service that keeps it playing in the background, with controls on the lock screen.
        if (link == null) link = MediaController.Builder(App.instance, SessionToken(App.instance, ComponentName(App.instance, PlayerService::class.java))).buildAsync()
        return o
    }
}

/** Android's side of playing in the background: the lock-screen controls and headphone buttons. */
class PlayerService : MediaSessionService() {
    private var session: MediaSession? = null
    override fun onCreate() {
        super.onCreate()
        fun button(icon: Int, command: Int, name: String) = CommandButton.Builder(icon).setPlayerCommand(command).setDisplayName(name).build()
        session = MediaSession.Builder(this, LecturePlayer.exo).setSessionActivity(PendingIntent.getActivity(this, 7, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            .setMediaButtonPreferences(listOf(button(CommandButton.ICON_SKIP_BACK_15, Player.COMMAND_SEEK_BACK, "Back 15 seconds"), button(CommandButton.ICON_SKIP_FORWARD_15, Player.COMMAND_SEEK_FORWARD, "Forward 15 seconds"))).build()
    }
    override fun onGetSession(info: MediaSession.ControllerInfo) = session
    override fun onTaskRemoved(rootIntent: Intent?) { LecturePlayer.pause(); stopSelf() }
    override fun onDestroy() { session?.release(); session = null; super.onDestroy() }
}
