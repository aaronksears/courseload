package com.aaronksears.courseload.look

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import kotlin.math.*

/** Whether this device can run the drawn backgrounds. */
expect val canPaint: Boolean
/** A small program that works out the color of every pixel, and the numbers it goes by. */
internal expect class Program(source: String) { fun brush(u: FloatArray): Brush }
/** A picture from its pixels, 0xAARRGGBB with the color already dimmed by the alpha. */
internal expect fun pixels(w: Int, h: Int, argb: IntArray): ImageBitmap

private val programs = HashMap<Backdrop, Program>()
private val hung = HashMap<List<Any>, List<Sky.Lamp>>()

/** One moment of a drawn background, filling the canvas. `zoom` shows more of it, for small pictures. */
internal fun DrawScope.paint(b: Backdrop, inks: Inks, n: Tune, t: Double, zoom: Float = 1f) {
    val u = FloatArray(68); val w = size.width; val h = size.height; if (w < 2 || h < 2) return
    fun at(i: Int, a: Number, b: Number = 0, c: Number = 0, d: Number = 0) { u[i * 4] = a.toFloat(); u[i * 4 + 1] = b.toFloat(); u[i * 4 + 2] = c.toFloat(); u[i * 4 + 3] = d.toFloat() }
    fun ink(i: Int, c: Int, a: Double = 0.0) = at(i, (c shr 16 and 255) / 255f, (c shr 8 and 255) / 255f, (c and 255) / 255f, a)
    val tall = h > w; at(0, w, h, t); at(1, n.color, n.softness, if (inks.dark) 1 else 0, n.grain); at(2, n.opacity, 1.5f / density, if (tall) 1 else 0, (if (tall) h / w * .72f else 1f) / h); ink(3, inks.paper)
    val sky = b.sky; val program = programs.getOrPut(b) { Program(source(b)) }
    if (sky == null) {
        val c = inks.shapes.toMutableList(); val g = inks.film.toMutableList()
        if (inks.dark) c[1] = Shade.mix(c[1], c[4], .28) else {
            // Black that's only half there is gray, so as the picture gets paler its darkest colors turn to a soft tint instead.
            val pale = min(1.0, (1 - n.opacity) / .55); g[3] = Shade.mix(g[3], Shade.mix(g[2], g[7], .55), pale * .9); g[4] = Shade.mix(g[4], Shade.mix(g[5], g[6], .5), pale * .8)
        }
        for (i in 0..4) ink(4 + i, c[i]); for (i in 0..7) ink(9 + i, g[i])
        drawRect(program.brush(u)); return
    }
    val half = sky.half(inks.dark); val k = density / zoom; val pw = (w / k).toDouble(); val ph = (h / k).toDouble(); val far = max(pw, ph); val up = .4 + n.color * 1.2
    fun strong(c: Int): Int { val gray = (c shr 16 and 255) * .3 + (c shr 8 and 255) * .59 + (c and 255) * .11; fun p(s: Int) = (gray + ((c shr s and 255) - gray) * up).coerceIn(0.0, 255.0).roundToInt() shl s
        return p(16) or p(8) or p(0) }
    ink(4, strong(half.top)); ink(5, strong(half.bottom))
    half.glows.forEachIndexed { i, g -> ink(6 + i * 2, strong(g.color), g.strength); at(7 + i * 2, pw * g.x * k, ph * g.y * k, far * g.size * k) }
    // On a phone it rises from behind the first card, clear of the date.
    if (b == Backdrop.MOONLIGHT) { val small = pw < 600; at(10, pw * .84 * k, ph * (if (small) .227 else .125) * k, min(pw, ph) * (if (small) .1 else .085) * k) }
    at(11, k, w, h); drawRect(program.brush(u))
    val lamps = hung.getOrPut(listOf(b, pw.toInt(), ph.toInt(), inks.dark)) { if (hung.size > 40) hung.clear(); Sky.lamps(b, pw, ph, inks.dark) }; val soft = (n.softness - .45) * .7; val tints = half.lights.map { ColorFilter.tint(rgb(strong(it))) }
    for (q in lamps) {
        val s = lamp((q.blur + soft).coerceIn(.05, .9), b == Backdrop.ROSE, q.r * k < 14); val o = (q.strength * (.8 + .2 * sin(t * q.pace + q.start)) * n.opacity).toFloat().coerceIn(0f, 1f); val r = (q.r * k * 2).roundToInt()
        // In the dark a light only adds to what's behind it.
        drawImage(s, IntOffset.Zero, IntSize(s.width, s.height), IntOffset((q.x * k).roundToInt() - r, (q.y * k).roundToInt() - r), IntSize(r * 2, r * 2), o, colorFilter = tints[q.color], blendMode = if (inks.dark) BlendMode.Plus else BlendMode.SrcOver)
    }
}

private val lights = HashMap<Triple<Int, Boolean, Boolean>, ImageBitmap>()
/** One light far out of focus, in white: an even disc, a slightly brighter rim, and light spilling past it. It's twice as wide as the disc. */
private fun lamp(blur: Double, heart: Boolean, small: Boolean): ImageBitmap = lights.getOrPut(Triple((blur * 50).roundToInt(), heart, small)) {
    val n = if (small) 32 else 160; val soft = (blur * 50).roundToInt() / 50.0
    pixels(n, n, IntArray(n * n) { i ->
        val x = ((i % n + .5) / n * 2 - 1) * 2; val y = ((i / n + .5) / n * 2 - 1) * 2; val u = hypot(x, y)
        val v = if (heart) { val e = ((heart(x, y) + soft * .9) / (soft * 1.8)).coerceIn(0.0, 1.0); .95 * (1 - e * e * (3 - 2 * e)) }
        else { val e = ((1 + soft - u) / (2 * soft)).coerceIn(0.0, 1.0); e * e * (3 - 2 * e) * (.68 + .2 * exp(-((u - .9) / .12).pow(2)) * (1 - soft)) + (if (soft < .25) .14 else .2) * exp(-u * u * 1.6) * max(0.0, 1 - u / 2) }
        (v.coerceIn(0.0, 1.0) * 255).roundToInt() * 0x01010101
    })
}
/** How far a point is outside a heart about as big as a circle of radius 1. y runs down. */
private fun heart(x0: Double, y0: Double): Double {
    val x = abs(x0) * .6; val y = .56 - y0 * .6
    if (x + y > 1) return (hypot(x - .25, y - .75) - .35355) / .6
    val c = .5 * max(x + y, 0.0); return sqrt(min(x * x + (y - 1).pow(2), (x - c).pow(2) + (y - c).pow(2))) * sign(x - y) / .6
}
