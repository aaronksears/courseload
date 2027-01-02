package com.aaronksears.courseload.look

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import kotlin.math.*

// The same drawings as ios/Glass/EffectDraw.swift. Whoever calls these has already scaled the canvas to dp.

private fun at(x: Double, y: Double) = Offset(x.toFloat(), y.toFloat())
private fun Path.to(x: Double, y: Double) = moveTo(x.toFloat(), y.toFloat())
private fun Path.line(x: Double, y: Double) = lineTo(x.toFloat(), y.toFloat())
private fun Path.quad(x: Double, y: Double, cx: Double, cy: Double) = quadraticTo(cx.toFloat(), cy.toFloat(), x.toFloat(), y.toFloat())
private fun Path.curve(x: Double, y: Double, ax: Double, ay: Double, bx: Double, by: Double) = cubicTo(ax.toFloat(), ay.toFloat(), bx.toFloat(), by.toFloat(), x.toFloat(), y.toFloat())
private fun Path.dot(x: Double, y: Double, r: Double) = addOval(Rect(at(x, y), r.toFloat()))
private fun path(f: Path.() -> Unit) = Path().apply(f)
private fun line(w: Double) = Stroke(w.toFloat(), cap = StrokeCap.Round)
private fun turned(a: Double) = Math.toDegrees(a).toFloat()
private val sides = listOf(-1.0, 1.0)

/** Draws what Flurry keeps track of. `o` is how much of it shows. */
class FlurryBrush(private val f: Flurry, private val dark: Boolean, private val christmas: Boolean) {
    private fun DrawScope.disc(x: Double, y: Double, r: Double, c: Color, o: Double = 1.0) = drawCircle(c, r.toFloat(), at(x, y), o.toFloat().coerceIn(0f, 1f))
    private fun DrawScope.moved(x: Double, y: Double, a: Double = .0, sx: Double = 1.0, sy: Double = 1.0, draw: DrawScope.() -> Unit) = withTransform({ translate(x.toFloat(), y.toFloat()); if (a != .0) rotate(turned(a), Offset.Zero); if (sx != 1.0 || sy != 1.0) scale(sx.toFloat(), sy.toFloat(), Offset.Zero) }, draw)

    // Behind the cards

    fun air(g: DrawScope, o: Double) = with(g) {
        if (f.snowing > 0) for (q in f.flakes) disc(q.x, q.y, q.r, Color.White, q.a * f.snowing * o)
        for (q in f.litter) if (q.on == null) bit(this, q, o)
        for (q in f.bats) if (!q.hanging) bat(this, q, o)
        fireworks(o)
    }
    private data class Ink(val color: Int, val strength: Int, val width: Int)
    private fun DrawScope.fireworks(o0: Double) {
        if (f.sparks.isEmpty() && f.shells.isEmpty() && f.flashes.isEmpty()) return
        val blend = if (dark) BlendMode.Plus else BlendMode.SrcOver
        for (q in f.flashes) { val r = min(f.area.w, f.area.h) * .42; val o = (1 - q.t / .5).pow(2) * (if (dark) .23 else .33) * o0; drawCircle(Brush.radialGradient(listOf(rgb(q.color, o.toFloat()), rgb(q.color, 0f)), at(q.x, q.y), r.toFloat()), r.toFloat(), at(q.x, q.y), blendMode = blend) }
        // Tails with the same color, strength and width are drawn together: a few strokes instead of thousands.
        val tails = HashMap<Ink, Path>(); val heads = HashMap<Ink, Path>(); val halos = HashMap<Ink, Path>(); val cores = HashMap<Ink, Path>()
        for (q in f.sparks) {
            val u = q.t / q.life; val o = min(1.0, (1 - u) * 1.7) * if (u > .65) .6 + .4 * sin(q.t * 46 + q.vx) else 1.0; val n = q.tail.size
            for (j in 0 until n - 1) { val s = (o * .5 * ((j + 1.0) / n).pow(1.5) * 16).roundToInt(); if (s <= 0) continue; tails.getOrPut(Ink(q.color, s, ceil(q.width * (.4 + .6 * j / n) * 4).toInt())) { Path() }.apply { to(q.tail[j].x, q.tail[j].y); line(q.tail[j + 1].x, q.tail[j + 1].y) } }
            val k = Ink(q.color, (o * 16).roundToInt(), 0); if (k.strength <= 0) continue
            heads.getOrPut(k) { Path() }.dot(q.x, q.y, q.width * .72)
            if (dark && q.width > 1.3) { halos.getOrPut(k) { Path() }.dot(q.x, q.y, q.width * 2.6); val w = (o * (1 - u) * .8 * 16).roundToInt(); if (w > 0) cores.getOrPut(Ink(0xFFFFFF, w, 0)) { Path() }.dot(q.x, q.y, q.width * .4) }
        }
        fun ink(k: Ink, by: Double = 1.0) = rgb(k.color, (k.strength / 16.0 * by * o0).toFloat().coerceIn(0f, 1f))
        for ((k, p) in tails) drawPath(p, ink(k), style = line(k.width / 4.0), blendMode = blend)
        for ((k, p) in halos) drawPath(p, ink(k, .16), blendMode = blend); for ((k, p) in heads) drawPath(p, ink(k), blendMode = blend); for ((k, p) in cores) drawPath(p, ink(k), blendMode = blend)
        for (s in f.shells) if (s.t > .02) drawLine(rgb(if (dark) 0xFFE2B0 else 0xC98A3A, o0.toFloat()), at(s.x, s.y), at(s.px, s.py + 5), 2f, StrokeCap.Round, blendMode = blend)
    }

    // On a card

    /** The snow along a card's top edge, the snowmen on it, and what has settled there. */
    fun ledge(g: DrawScope, l: Flurry.Ledge, o0: Double) = with(g) {
        for (q in f.litter) if (q.on === l) bit(this, q, o0)
        if (f.snowing <= 0 || l.snow.size < 2) return@with
        val o = f.snowing * o0; val men = f.men.filter { it.on === l }; val round = men.flatMap { it.spots() }; val n = l.snow.size
        val bank = path { for (i in 0 until n) { val x = l.x + min(l.w, i * Flurry.STEP); val y = l.floor(x) - l.snow[i]; if (i == 0) to(x, y) else line(x, y) }
            for (i in n - 1 downTo 0) { val x = l.x + min(l.w, i * Flurry.STEP); line(x, l.floor(x) + min(5.0, l.goal[i] * .3) * l.ends(x)) }; close() }
        shade(round.map { ball(it.x, it.y, it.r, it.ball.a, it.ball.seed) } + bank, o)
        for (q in round) snowball(q.x, q.y, q.r, q.ball.a, q.ball.seed, o)
        drawPath(bank, rgb(0xFAFCFF), o.toFloat())
        for (m in men) dress(m, o)
        for (s in f.scraps) { if (s.on !== l || s.kind == Flurry.Bit.HAT && !christmas) continue; val k = o * Flurry.hold((.5 - s.t) / .22, .0, 1.0)
            clipRect((l.x - 300).toFloat(), (l.y - 600).toFloat(), (l.x + l.w + 300).toFloat(), (l.y + 2).toFloat()) { moved(s.x, s.y, s.a) { when (s.kind) { Flurry.Bit.SCARF -> scarf(s.r, s.r * .84, k); Flurry.Bit.HAT -> hat(s.r, k); Flurry.Bit.ARM -> arm(s.r, s.side, k) } } } }
    }
    /** Bats asleep under a card. */
    fun eaves(g: DrawScope, l: Flurry.Ledge, o: Double) { for (q in f.bats) if (q.hanging && q.on === l) bat(g, q, o) }

    /** In front of everything: the ball in your hand, and snow in the air. */
    fun hands(g: DrawScope, o0: Double) = with(g) {
        if (f.snowing <= 0) return@with
        val o = f.snowing * o0; val all = f.balls + listOfNotNull(f.held)
        shade(all.map { ball(it.x, it.y, it.r, it.a, it.seed) }, o); for (q in f.clumps) disc(q.x, q.y, q.r, Color.White, o); for (q in all) snowball(q.x, q.y, q.r, q.a, q.seed, o)
    }
    /** In light mode snow needs a little shadow to show up on a white card. */
    private fun DrawScope.shade(all: List<Path>, o: Double) { if (!dark) translate(0f, 1f) { for (p in all) for ((w, a) in listOf(6f to .035f, 4f to .05f, 2f to .07f)) drawPath(p, rgb(0x324878, a * o.toFloat()), style = Stroke(w, join = StrokeJoin.Round)) } }

    private fun ball(x: Double, y: Double, r: Double, a: Double, seed: Double) = path { for (i in 0 until 44) { val u = i / 44.0 * Flurry.TURN; val k = r * (1 + .022 * sin(2 * u + seed) + .016 * sin(3 * u - seed * 1.3)); val px = x + cos(u + a) * k; val py = y + sin(u + a) * k; if (i == 0) to(px, py) else line(px, py) }; close() }
    private fun DrawScope.snowball(x: Double, y: Double, r: Double, a: Double, seed: Double, o: Double) = drawPath(ball(x, y, r, a, seed), Brush.radialGradient(0f to Color.White, .25f to Color.White, .79f to rgb(0xFAFCFF), 1f to rgb(if (dark) 0xE3EAF6 else 0xD3DDED), center = at(x - r * .12, y - r * .15), radius = (r * 1.2).toFloat()), o.toFloat())
    private fun DrawScope.arm(r: Double, s: Double, o: Double) { val l = r * .62; drawPath(path { to(.0, .0); line(s * l, -l * .5); to(s * l * .62, -l * .31); line(s * l * .74, -l * .82) }, rgb(if (dark) 0x8A7A70 else 0x5D4A42), o.toFloat(), line(max(1.6, r * .09))) }
    private fun DrawScope.scarf(r: Double, w: Double, o: Double) { val h = r * .32
        drawPath(path { to(w * .18, h * .2); line(w * .62, h * .2); line(w * .74, r * .98); line(w * .3, r * 1.02); close() }, rgb(if (christmas) 0xB22F33 else 0x47699A), o.toFloat())
        drawPath(path { to(-w, -h * .55); quad(w, -h * .55, .0, h * .2); line(w * 1.02, h * .4); quad(-w * 1.02, h * .4, .0, h * 1.15); close() }, rgb(if (christmas) 0xDB3F3F else 0x5B82B8), o.toFloat()) }
    private fun DrawScope.hat(r: Double, o: Double) { val y = -r * .66; val fur = rgb(0xF3F6FC)
        drawPath(path { to(-r * .66, y); quad(r * .35, y - r * 1.05, -r * .3, y - r * 1.15); quad(r * 1.02, y - r * .35, r * .95, y - r * .95); quad(r * .5, y - r * .5, r * .7, y - r * .62); line(r * .66, y); close() }, rgb(0xDB3F3F), o.toFloat())
        drawPath(path { to(-r * .66, y); quad(r * .66, y, .0, y - r * .14) }, fur, o.toFloat(), line(r * .28)); disc(r * 1.02, y - r * .3, r * .17, fur, o) }
    /** Arms, a face and a scarf arrive one after another once there are enough balls. */
    private fun DrawScope.dress(m: Flurry.Man, o: Double) {
        val q = m.spots(); val n = q.size; if (n < 2) return
        val head = q[n - 1]; val body = q[n - 2]; val r = head.r
        fun after(s: Double, d: Double) = Flurry.hold((m.age - s) / d, .0, 1.0)
        val face = after(.3, .14); val arms = after(.26, .16); val wear = after(.42, .16)
        if (arms > 0) for (s in sides) moved(body.x + s * body.r * .9, body.y - body.r * .08, sx = arms, sy = arms) { arm(body.r, s, arms * o) }
        if (face > 0) moved(head.x, head.y) {
            val ex = m.lookX * r * .2; val ey = m.lookY * r * .13; val e = max(1.2, r * .088); val lid = if (m.blink < 0) .15 else 1.0; val k = (face * o).toFloat()
            for (s in sides) drawOval(rgb(0x2A2D3A), at(ex + s * r * .29 - e, ey - r * .14 - e * lid), Size((e * 2).toFloat(), (e * 2 * lid).toFloat()), k)
            // The nose points wherever the snowman is looking.
            val bx = m.lookX * r * .26; val by = ey + r * .12; val tx = m.lookX * r * .86; val ty = by + r * (.34 * (1 - abs(m.lookX)) + .05 + m.lookY * .12); val d = max(.01, hypot(tx - bx, ty - by)); val nx = -(ty - by) / d * r * .1; val ny = (tx - bx) / d * r * .1
            drawPath(path { to(bx + nx, by + ny); line(tx, ty); line(bx - nx, by - ny); close() }, rgb(0xE8824A), k)
        }
        if (christmas && wear > 0) moved(head.x + m.lookX * r * .05, head.y) { hat(r, wear * o) }
        if (n > 2 && wear > 0) moved((head.x + body.x) / 2, (head.y + r * .9 + body.y - body.r * .9) / 2) { scarf(r, min(r, body.r) * .84, wear * o) }
    }

    // Leaves, petals, clovers, hearts and bats

    private fun heart(r: Double) = path { to(.0, r * .95); curve(.0, -r * .42, -r * 1.5, -r * .05, -r * .95, -r * 1.1); curve(.0, r * .95, r * .95, -r * 1.1, r * 1.5, -r * .05) }
    private fun leaf(q: Flurry.Litter) = path { val r = q.r
        if (q.kind == Effect.PETALS) { to(.0, r); curve(-r * .14, -r * .95, -r * 1.1, r * .2, -r * .8, -r); line(.0, -r * .76); line(r * .14, -r * .95); curve(.0, r, r * .8, -r, r * 1.1, r * .2) }
        else if (q.shape < .45) { for (i in maple.indices step 2) if (i == 0) to(maple[0] * r, maple[1] * r) else line(maple[i] * r, maple[i + 1] * r); close() }
        else { to(.0, -r * 1.2); curve(.0, r * .95, r * .85, -r * .5, r * .7, r * .55); curve(.0, -r * 1.2, -r * .7, r * .55, -r * .85, -r * .5) } }
    private fun bit(g: DrawScope, q: Flurry.Litter, o0: Double) = with(g) {
        val o = (q.shown * o0).toFloat(); val r = q.r; val ink = rgb(if (q.lucky) 0xE3B23C else q.color)
        // Lying ones are seen nearly edge on. Falling ones turn over as they go.
        withTransform({ translate(q.x.toFloat(), q.y.toFloat()); if (q.on != null) scale(1f, q.flat.toFloat(), Offset.Zero); rotate(turned(if (q.kind == Effect.HEARTS) .25 * sin(f.t * q.pace + q.p) else q.a), Offset.Zero)
            if (q.on == null && q.kind != Effect.HEARTS) scale((.45 + .55 * abs(cos(f.t * q.pace * 1.1 + q.p))).toFloat(), 1f, Offset.Zero) }) {
            when (q.kind) {
                Effect.HEARTS -> drawPath(heart(r), ink, o)
                Effect.CLOVERS -> { val n = if (q.lucky) 4 else 3; drawPath(path { to(.0, .0); quad(r * .42, r * 1.25, r * .1, r * .7) }, ink, o, line(r * .16)); val one = heart(r * .56)
                    for (i in 0 until n) withTransform({ rotate(turned((i - (n - 1) / 2.0) * Flurry.TURN / n + if (n == 4) Flurry.TURN / 8 else .0), Offset.Zero); translate(0f, (-r * .62).toFloat()) }) { drawPath(one, ink, o) } }
                else -> { drawPath(leaf(q), ink, o); if (q.kind == Effect.LEAVES) drawLine(rgb(0x3C1405, .28f * o), at(.0, -r * .8), at(.0, r * 1.3), max(.7, r * .09).toFloat()) }
            }
        }
    }
    private fun bat(g: DrawScope, q: Flurry.Bat, o0: Double) = with(g) {
        val r = q.r; val body = rgb(if (dark) 0x8B74BC else 0x43305E); val t = f.t; val o = (q.shown * o0).toFloat()
        if (!q.hanging) { moved(q.x, q.y, Flurry.hold(q.vx / 600, -.35, .35)) {
            val w = sin(t * 17 + q.p) * .75; drawOval(body, at(-r * .32, -r * .52), Size((r * .64).toFloat(), (r * 1.04).toFloat()), o)
            for (k in sides) { drawPath(path { to(k * r * .05, -r * .3); line(k * r * .14, -r * .78); line(k * r * .3, -r * .35); close() }, body, o)
                drawPath(path { to(k * r * .15, -r * .2); quad(k * r * 2, -r * (.1 + w), k * r * .9, -r * (.55 + w)); quad(k * r * 1.45, r * (.45 - w * .45), k * r * 1.55, r * (.1 - w * .5)); quad(k * r * .8, r * (.5 - w * .2), k * r * 1.05, r * (.05 - w * .25)); quad(k * r * .15, r * .35, k * r * .5, r * .15); close() }, body, o) }
        }; return@with }
        // Feet, then the head upside down, then the wings folded round.
        val br = 1 + .03 * sin(t * 1.6 + q.p); val hy = r * 1.5
        moved(q.x, q.y, sin(t * .8 + q.p) * .07) {
            for (k in sides) { drawLine(body, at(k * r * .13, -1.0), at(k * r * .13, r * .3), (r * .1).toFloat(), StrokeCap.Round, alpha = o); drawPath(path { to(k * r * .08, hy + r * .2); line(k * r * .34, hy + r * .74); line(k * r * .44, hy); close() }, body, o) }
            drawOval(body, at(-r * .42, hy - r * .38), Size((r * .84).toFloat(), (r * .76).toFloat()), o)
            if ((t + q.p) % 5 > .16) for (k in sides) disc(k * r * .16, hy + r * .12, r * .065, rgb(if (dark) 0xFFE3A8 else 0xFFD27A), o.toDouble())
            for (k in sides) drawPath(path { to(-k * r * .1, r * .12); curve(k * r * .62 * br, r * 1.3, k * r * .6, r * .1, k * r * .86 * br, r * .55); quad(k * r * .22, r * 1.3, k * r * .4, r * 1.08); quad(-k * r * .14, r * 1.16, k * r * .02, r * 1.05); close() }, if (k < 0) body else rgb(if (dark) 0x7A63AC else 0x382650), o)
        }
    }

    companion object {
        private val maple = doubleArrayOf(.0, -1.15, .2, -.62, .52, -.78, .46, -.38, 1.05, -.34, .8, -.02, .95, .22, .38, .4, .42, .62, .0, .52, -.42, .62, -.38, .4, -.95, .22, -.8, -.02, -1.05, -.34, -.46, -.38, -.52, -.78, -.2, -.62)
        /** The colors fireworks burst in, to go with the background. */
        fun sparks(b: Backdrop, dark: Boolean): List<Pair<Int, Int>> = when (b) {
            Backdrop.MIDNIGHT -> if (dark) listOf(0xFFD98A to 0xFFF1CF, 0xFFB84F to 0xFFE2A0, 0xC9B4FF to 0xF1ECFF) else listOf(0xD39A2A to 0xF0B94A, 0xB98420 to 0x8E74D0, 0x8E74D0 to 0xC9A0E8)
            Backdrop.SUMMER -> if (dark) listOf(0xFF4F4F to 0xFFC0B0, 0xFFFFFF to 0xCFE0FF, 0x4F8BFF to 0xC5DAFF) else listOf(0xD93A3F to 0xF28C86, 0xFFFFFF to 0xE0565A, 0x2F62D0 to 0x86A9F2)
            else -> listOf(0xFF6B6B to 0xFFC07A, 0x6FA8FF to 0xC9E0FF, 0xFFD27A to 0xFFF0C8, 0xB08CFF to 0xF0C0FF, 0x5FD6A0 to 0xD6FFC8)
        }
    }
}
