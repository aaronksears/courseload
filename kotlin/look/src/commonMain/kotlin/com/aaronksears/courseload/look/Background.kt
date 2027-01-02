package com.aaronksears.courseload.look

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.*
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlin.math.*
import kotlin.random.Random

private class Piece(val path: Path, val color: Int, val blur: Float, val swayX: Float = 0f, val swayY: Float = 0f, val period: Double = 60.0)
private const val W = 1440f; private const val H = 900f

// The same shapes as ios/Glass/Backdrop.swift, drawn for a 1440 by 900 window and scaled to fill the real one.
private val pieces: Map<Backdrop, List<Piece>> = run {
    fun draw(f: Path.() -> Unit) = Path().apply { f(); close() }
    val soft = listOf(
        draw { moveTo(-160f, -160f); lineTo(620f, -160f); cubicTo(700f, 240f, 540f, 540f, 210f, 580f); cubicTo(-100f, 620f, -160f, 480f, -160f, 300f) },
        draw { addOval(Rect(840f, -480f, 1700f, 400f)) },
        draw { moveTo(280f, 1060f); cubicTo(310f, 640f, 560f, 440f, 860f, 500f); cubicTo(1160f, 560f, 1260f, 700f, 1230f, 1060f) },
        draw { moveTo(960f, 1060f); cubicTo(990f, 680f, 1180f, 480f, 1620f, 510f); lineTo(1620f, 1060f) },
        draw { moveTo(-160f, 620f); cubicTo(120f, 570f, 350f, 670f, 410f, 1060f); lineTo(-160f, 1060f) })
    fun oval(x: Float, y: Float) = draw { addOval(Rect(x - 650, y - 450, x + 650, y + 450)) }
    mapOf(Backdrop.INK to soft.mapIndexed { i, p -> Piece(p, i, 60f, listOf(60f, 75f, 70f, 60f, 55f)[i], listOf(40f, 50f, 45f, 50f, 35f)[i], 80.0 + i * 13) }, Backdrop.PLAIN to listOf(Piece(oval(180f, 80f), 0, 130f), Piece(oval(1340f, 860f), 1, 130f)))
}

/** A path as a soft white picture, `scale` of its real size, covering `frame`. */
internal expect fun softened(path: Path, frame: Rect, scale: Float, sigma: Float): ImageBitmap

private const val FINE = .3f
/** Each shape is blurred once, in white. Colors and movement cost almost nothing after that. */
private class Soft(val frame: Rect, val image: ImageBitmap)
private val made = HashMap<Triple<Backdrop, Int, Int>, Soft>()
private fun soft(b: Backdrop, i: Int, p: Piece, softness: Double): Soft = made.getOrPut(Triple(b, i, (softness * 20).roundToInt())) {
    if (made.size > 60) made.clear()
    val blur = p.blur * (.55f + softness.toFloat()); val f = p.path.getBounds().inflate(blur * 3)
    Soft(f, softened(p.path, f, FINE, blur * FINE))
}

/** A drop of a class's ink that spreads out and fades, when something is finished. */
class Drop(val at: Offset, val color: Color)
val drops = MutableSharedFlow<Drop>(extraBufferCapacity = 4)

/** How far each shape has wandered. One for the whole app, so going between pages looks like one background. */
private object Drift { var elapsed by mutableDoubleStateOf(40.0); val start = List(5) { DoubleArray(4) { Random.nextDouble(2 * PI) } } }

/** The moving background. It rests when `awake` is false: animations off, battery saver, or the app out of sight. */
@Composable fun Background(inks: Inks, scene: Backdrop, tune: Tune, awake: Boolean, modifier: Modifier = Modifier) {
    LaunchedEffect(awake, scene, tune.speed) { if (awake && scene.moves && tune.speed > 0) while (true) { delay(100); Drift.elapsed += .1 * tune.speed / .4 * if (scene.film) 1.7 else 1.0 } } // the film ones have less to them, so they drift a little faster
    val ring = remember { Animatable(1f) }; var drop by remember { mutableStateOf<Drop?>(null) }
    if (awake) LaunchedEffect(Unit) { drops.collect { drop = it; ring.snapTo(0f); ring.animateTo(1f, tween(1900, easing = CubicBezierEasing(.16f, .8f, .3f, 1f))) } }
    val h = hue
    Crossfade(inks to scene, modifier.fillMaxSize().clipToBounds(), if (LocalStill.current) snap() else tween(700)) { (ink, back) -> Scene(ink, back, tune, back.moves, awake) }
    // Titles and tabs sit right on the background, so the strong ones are calmer there. The seasonal ones are calm already, and their lights are at the top.
    if (scene.strong) { val k = if (scene.sky == null) 1f else .3f
        Canvas(Modifier.fillMaxSize()) { val a = 300.dp(this); drawRect(Brush.verticalGradient(listOf(h.calm.copy(.72f * k), h.calm.copy(.5f * k), h.calm.copy(0f)), endY = a), size = Size(size.width, a)); val z = 260.dp(this)
            drawRect(Brush.verticalGradient(0f to h.calm.copy(0f), .5f to h.calm.copy(.62f), 1f to h.calm.copy(.8f), startY = size.height - z, endY = size.height), Offset(0f, size.height - z), Size(size.width, z)) } }
    Canvas(Modifier.fillMaxSize()) { drop?.takeIf { ring.value < 1f }?.let { d -> val r = 450.dp(this) * (.08f + 1.07f * ring.value); val a = if (ring.value < .15f) ring.value / .15f else (1 - ring.value) / .85f
        drawCircle(Brush.radialGradient(0f to d.color.copy(.15f * a), .55f to d.color.copy(.6f * a), 1f to d.color.copy(0f), center = d.at, radius = max(1f, r)), r, d.at) } }
}
private fun Int.dp(d: DrawScope) = this * d.density

/** Your own photo or video, filling the space it's given. `playing` is false for the small ones. */
val LocalOwn = staticCompositionLocalOf<@Composable (Modifier, playing: Boolean) -> Unit> { { _, _ -> } }

/** One still or drifting picture of a background, also used for the small ones you choose from: `zoom` fits more of it in those. */
@Composable fun Scene(inks: Inks, scene: Backdrop, tune: Tune, moving: Boolean, awake: Boolean = false, modifier: Modifier = Modifier, small: Boolean = false) = when {
    // A layer of its own, so it's only worked out again when it has moved, however often what's over it changes.
    scene.drawn -> Canvas(modifier.fillMaxSize().graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen; clip = true }) { paint(scene, inks, tune, if (moving) Drift.elapsed else 40.0, if (small && scene.sky != null) max(1f, 560 * density / size.minDimension) else 1f) }
    scene == Backdrop.OWN -> Box(modifier.fillMaxSize().background(rgb(inks.paper)).clipToBounds()) { LocalOwn.current(Modifier.fillMaxSize().graphicsLayer {
        alpha = tune.opacity.toFloat(); val sigma = tune.softness.pow(2) * size.maxDimension * .05; if (sigma > .6) { val r = ((sigma - .5) / .57735).toFloat(); renderEffect = BlurEffect(r, r, TileMode.Clamp) }
        if (abs(tune.color - .5) > .01) colorFilter = ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation((if (tune.color < .5) tune.color * 2 else 1 + (tune.color - .5) * 1.4).toFloat()) })
    }, awake && !small) }
    scene == Backdrop.BLANK -> Box(modifier.fillMaxSize().background(rgb(inks.paper)))
    else -> Shapes(inks, scene, tune, moving, modifier)
}

@Composable private fun Shapes(inks: Inks, scene: Backdrop, tune: Tune, moving: Boolean, modifier: Modifier = Modifier) {
    val all = pieces[scene].orEmpty(); val soft = remember(scene, (tune.softness * 20).roundToInt()) { all.mapIndexed { i, p -> soft(scene, i, p, tune.softness) } }
    val colors = remember(inks, tune.color, scene) { all.map { ColorFilter.tint(rgb(inks.shown(it.color, tune))) } }; val paper = rgb(inks.paper)
    Canvas(modifier.fillMaxSize().clipToBounds()) {
        drawRect(paper); val k = max(size.width / W, size.height / H); val now = if (moving) Drift.elapsed else 40.0
        all.forEachIndexed { i, p ->
            // Two slow waves that never line up again, so it wanders instead of going back and forth.
            val t = now * 2 * PI / p.period; val s = Drift.start[i]; val f = soft[i].frame
            val x = (sin(t + s[0]) * .65 + sin(t * .618 + s[1]) * .35).toFloat() * p.swayX; val y = (sin(t * .83 + s[2]) * .65 + sin(t * .531 + s[3]) * .35).toFloat() * p.swayY
            withTransform({ translate(size.width / 2 + (f.left + x - W / 2) * k, size.height / 2 + (f.top + y - H / 2) * k); scale(k / FINE, k / FINE, Offset.Zero) }) { drawImage(soft[i].image, alpha = .9f * tune.opacity.toFloat(), colorFilter = colors[i], filterQuality = FilterQuality.Medium) }
        }
    }
}
