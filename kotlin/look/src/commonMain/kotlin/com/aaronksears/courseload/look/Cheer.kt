package com.aaronksears.courseload.look

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.aaronksears.courseload.core.Finish
import kotlinx.coroutines.delay
import kotlin.math.*
import kotlin.random.Random

/** A celebration in ink (ios/Glass/Celebrate.swift). A finished test or project splashes from its circle; a cleared week washes up from the bottom in its classes' colors. Only the week has a note. */
class Party(val finish: Finish, val colors: List<Color>, val from: Offset?) {
    internal class Bit(val angle: Double, val speed: Double, val size: Double, val late: Double)
    internal val bits = List(if (finish.week) 26 else 34) { Bit(-PI / 2 + Random.nextDouble(-1.0, 1.0) * PI * if (finish.week) .22 else .62, if (finish.week) Random.nextDouble(420.0, 820.0) else Random.nextDouble(190.0, 560.0), Random.nextDouble(3.0, 10.0), if (finish.week) Random.nextDouble(.25, .7) else 0.0) }
}

@Composable fun Cheer(party: Party?, foot: Dp, over: () -> Unit) {
    val still = LocalStill.current; var last by remember { mutableStateOf<Party?>(null) }; if (party != null) last = party
    LaunchedEffect(party) { if (party != null) { delay(if (party.finish.week) 4600 else 1700); over() } }
    Box(Modifier.fillMaxSize(), Alignment.BottomCenter) {
        AnimatedVisibility(party != null && !still, enter = EnterTransition.None, exit = fadeOut(tween(300))) { last?.let { key(it) { Ink(it) } } }
        AnimatedVisibility(party?.finish?.note != null, Modifier.padding(start = 24.dp, end = 24.dp, bottom = foot), enter = if (still) fadeIn() else slideInVertically(spring(.62f, 220f)) { it / 3 } + scaleIn(spring(.62f, 220f), .8f) + fadeIn(), exit = fadeOut(tween(300))) { last?.let { p ->
            Column(Modifier.raised(RoundedCornerShape(32.dp), 12.dp).padding(start = 34.dp, end = 34.dp, top = 26.dp, bottom = 24.dp).semantics(true) { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) { Badge(p.colors, still); T(p.finish.note ?: "", 21, 700, align = TextAlign.Center) } } }
    }
}

/** The progress circle, large: it fills with a layer for each class, then its checkmark lands. */
@Composable private fun Badge(colors: List<Color>, still: Boolean) {
    val level = remember { Animatable(if (still) 1f else 0f) }; val slosh = remember { Animatable(if (still) 0f else 1f) }; val done = remember { Animatable(if (still) 1f else 0f) }
    if (!still) { LaunchedEffect(Unit) { level.animateTo(1f, spring(1f, 40f)) }; LaunchedEffect(Unit) { slosh.animateTo(.35f, tween(2200, easing = EaseOut)) }; LaunchedEffect(Unit) { delay(800); done.animateTo(1f, spring(.45f, 260f)) } }
    Box(Modifier.size(84.dp), Alignment.Center) {
        val path = remember { Path() }
        Canvas(Modifier.fillMaxSize()) { drawCircle(colors[0].copy(.16f)); clipPath(Path().apply { addOval(size.toRect()) }) { colors.forEachIndexed { i, c -> drawPath(path.pour(size.toRect(), level.value * (1 - i / colors.size.toFloat()), slosh.value * if (i % 2 == 0) 1 else -1), c) } } }
        Symbol("check", 56.dp, Color.White, true, modifier = Modifier.graphicsLayer { scaleX = .2f + .8f * done.value; scaleY = scaleX; alpha = done.value.coerceIn(0f, 1f) })
    }
}

@Composable private fun Ink(party: Party) {
    var time by remember { mutableDoubleStateOf(0.0) }; val dark = hue.dark
    LaunchedEffect(party) { val start = withFrameNanos { it }; while (true) withFrameNanos { time = (it - start) / 1e9 } }
    Canvas(Modifier.fillMaxSize().graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }) {
        val t = time; val from = party.from ?: Offset(size.width / 2, size.height * .6f); fun color(i: Int) = party.colors[i % party.colors.size]
        if (party.finish.week) for (i in 0 until max(3, party.colors.size)) {
            // Ink rising from the bottom, a wave for each color, then sinking. Each covers the one behind it, so the colors stay clean.
            val u = t - i * .12; val up = 1 - (1 - u.coerceIn(0.0, 1.0)).pow(3); val down = ((u - 1.9) / 1.2).coerceIn(0.0, 1.0).pow(2); val level = (.40 - i * .075) * (up + .05 * sin(((u - .7) / .8).coerceIn(0.0, 1.0) * PI)) * (1 - down)
            if (level <= .002) continue
            val top = (size.height * (1 - level)).toFloat(); val swell = (16.dp.toPx() * (1 - down) * (.5 + .5 * exp(-u))).toFloat(); val shift = u * (if (i % 2 == 0) 2.6 else -2.1) + i * 1.7
            val p = Path().apply { moveTo(0f, size.height); for (k in 0..50) { val x = k / 50.0; lineTo((size.width * x).toFloat(), top + swell * sin(x * PI * 2.8 + shift).toFloat() + swell * .4f * sin(x * PI * 6.2 - shift).toFloat()) }; lineTo(size.width, size.height); close() }
            val ink = lerp(color(i), if (dark) Color.Black else Color.White, if (dark) .25f else .42f)
            drawPath(p, Color.Black, blendMode = BlendMode.DstOut); drawPath(p, Brush.verticalGradient(listOf(ink.copy(.82f), ink.copy(.6f)), top, size.height))
        } else for (i in 0..1) { val u = (t - i * .13) / .8; if (u > 0 && u < 1) drawCircle(color(i).copy(((1 - u) * .6).toFloat()), ((14 + 104 * (1 - (1 - u).pow(3))).dp.toPx()), from, style = Stroke((5 * (1 - u) + 1).dp.toPx())) }
        val life = if (party.finish.week) 1.7 else 1.5; val wide = min(size.width, 900.dp.toPx())
        party.bits.forEachIndexed { i, b ->
            val u = t - b.late; val f = u / life; if (f <= 0 || f >= 1) return@forEachIndexed
            // Slowed by the air a little, and pulled down. Faster drops are longer, along the way they're going.
            val drag = (1 - exp(-1.1 * u)) / 1.1; val vx = cos(b.angle) * b.speed; val vy = sin(b.angle) * b.speed; val fall = vy * exp(-1.1 * u) + 660 * u; val side = vx * exp(-1.1 * u)
            val s = if (party.finish.week) Offset(size.width / 2 + (i / (party.bits.size - 1f) - .5f) * wide * .9f, size.height * .8f) else from; val at = s + Offset((vx * drag).dp.toPx(), (vy * drag + 330 * u * u).dp.toPx())
            val fast = min(1.9, 1 + hypot(side, fall) / 620); val r = b.size * (1 - f * .25)
            rotateRad(atan2(fall, side).toFloat(), at) { val w = (r * fast).dp.toPx(); val h = (r / sqrt(fast)).dp.toPx(); drawOval(color(i).copy((.9 * (1 - f * f * f)).toFloat()), at - Offset(w, h), Size(w * 2, h * 2)) }
        }
    }
}
