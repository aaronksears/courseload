package com.aaronksears.courseload.look

import kotlin.math.*
import kotlin.random.Random

// The same as ios/Glass/Effect.swift, in the same order. EffectTest runs the cases in mac/tools/effect-tests.

/** What falls, flies or bursts on the home page, over any background. */
enum class Effect(val label: String) { NONE("None"), SNOW("Snow"), FIREWORKS("Fireworks"), HEARTS("Hearts"), CLOVERS("Clovers"), PETALS("Petals"), BATS("Bats"), LEAVES("Leaves") }

data class Spot(val x: Double, val y: Double)
data class Area(val x: Double, val y: Double, val w: Double, val h: Double) { val right get() = x + w; val bottom get() = y + h }

/** Everything an effect keeps track of and how it moves: nothing is drawn in here, so it can be tested on its own. Places are in dp, y running down. Cards tell it where they are; snow and leaves land on them. */
class Flurry {
    companion object {
        const val STEP = 3.0; const val BIG = 34.0; const val PULL = 2100.0; const val THIN = 2.0; const val SIT = .82; const val TURN = 2 * PI
        fun hold(v: Double, a: Double, b: Double) = min(b, max(a, v))
        fun any(a: Double, b: Double) = a + Random.nextDouble() * (b - a)
        private class Kind(val count: Double, val v: Pair<Double, Double>, val r: Pair<Double, Double>, val colors: List<Int>, val sway: Double)
        private val kinds = mapOf(
            Effect.LEAVES to Kind(26.0, 34.0 to 58.0, 7.0 to 12.0, listOf(0xC8502A, 0xE08A2E, 0xD9A63A, 0x9C3A24, 0xB8702C), 34.0),
            Effect.PETALS to Kind(34.0, 22.0 to 40.0, 4.5 to 7.5, listOf(0xF7B3C6, 0xFBCBD8, 0xF39AB4, 0xFFE0E6), 30.0),
            Effect.CLOVERS to Kind(22.0, 26.0 to 44.0, 6.0 to 9.5, listOf(0x3FA45C, 0x5CBF6E, 0x2C8A52, 0x7CCB76), 22.0),
            Effect.HEARTS to Kind(20.0, -38.0 to -20.0, 6.0 to 13.0, listOf(0xF2557E, 0xF88AA4, 0xE23A66, 0xFFB0BE), 16.0))
    }

    private class Melt(val from: DoubleArray, val to: DoubleArray, val now: DoubleArray, val area: Double, val middle: Double, val takes: Double) { var t = 0.0 }
    /** The top of one card, and the snow on it, measured every 3 points. */
    class Ledge(val id: String, private val look: Int) {
        var x = 0.0; var y = 0.0; var w = 0.0; var tall = 0.0; var on = true
        var snow = DoubleArray(0); var goal = DoubleArray(0); private val melts = ArrayList<Melt>()
        /** What would lie here in the open, and how deep it can get before it reaches the card above. */
        private var open = DoubleArray(0); private var roof = emptyList<Area>(); private var fresh = true; private var room = DoubleArray(0)
        fun over(p: Double) = p > x && p < x + w
        /** 0 at the very end of the card, 1 once it's past the round corner. */
        fun ends(p: Double) = hold(min(p - x, x + w - p) / 18, .0, 1.0)
        fun floor(p: Double): Double { val e = 1 - ends(p); return y + 1.5 + e * e * 8 }
        fun column(p: Double) = hold(round((p - x) / STEP), .0, (snow.size - 1).toDouble()).toInt()
        fun deep(p: Double) = if (snow.isEmpty()) .0 else snow[column(p)]
        fun top(p: Double) = floor(p) - deep(p)
        /** The columns from a to b, never the two at the ends. */
        fun columns(a: Double, b: Double, edge: Int = 1): IntRange? { val i = max(edge, ceil((a - x) / STEP).toInt()); val j = min(snow.size - 1 - edge, kotlin.math.floor((b - x) / STEP).toInt()); return if (i <= j) i..j else null }
        /** Where a ball comes to rest on the snow, and where it would with the snow pushed aside. */
        fun rest(p: Double, r: Double): Double? { val c = columns(p - r * .9, p + r * .9, 0) ?: return null; var low = Double.POSITIVE_INFINITY
            for (i in c) { val q = x + i * STEP; low = min(low, floor(q) - snow[i] - sqrt(max(.0, r * r - (q - p) * (q - p)))) }; return low + 2 }
        fun bare(p: Double, r: Double) = floor(hold(p, x, x + w)) - THIN - r

        internal fun resize() {
            val n = (w / STEP).roundToInt() + 1; if (n == snow.size) return
            open = DoubleArray(n) { i -> val v = i.toDouble() / max(1, n - 1); val u = if (look % 2 == 1) 1 - v else v; val end = hold(min(i, n - 1 - i) * STEP / 24, .0, 1.0)
                sqrt(end) * (7 + 9 * (1 - u).pow(1.4) + 3 * sin(u * 8 + 1 + look * 1.7) + 1.3 * sin(u * 19)) }
            goal = open.copyOf(); snow = open.copyOf(); room = DoubleArray(n) { Double.POSITIVE_INFINITY }; roof = emptyList(); fresh = true; melts.clear()
        }
        /** Snow comes from the sky: a card right under another only gets the little that blows in, most of it near the ends. */
        internal fun shelter(all: List<Ledge>) {
            val now = all.filter { it !== this && it.y < y - 1 && it.x < x + w && it.x + it.w > x }.map { Area(round(it.x - x), round(it.y + it.tall - y), round(it.w), .0) }
            if (!fresh && now == roof) return
            roof = now; val n = open.size
            room = DoubleArray(n) { i -> val p = i * STEP; now.filter { p > it.x - 4 && p < it.right + 4 }.minOfOrNull { max(.0, -it.y) } ?: Double.POSITIVE_INFINITY }
            val away = DoubleArray(n); var d = .0
            for (i in 0 until n) { d = if (room[i].isInfinite()) .0 else d + STEP; away[i] = d }; d = .0
            for (i in n - 1 downTo 0) { d = if (room[i].isInfinite()) .0 else d + STEP; away[i] = min(away[i], d) }
            goal = DoubleArray(n) { i -> if (room[i].isInfinite()) open[i] else {
                val k = max(hold((room[i] - 20) / 160, .0, 1.0), .2 + .45 * exp(-away[i] / 26)); min(max(open[i] * k, min(open[i], 3.4)), most(i)) } } // always enough to pick up
            if (fresh) { snow = goal.copyOf(); fresh = false }
        }
        /** Snow never reaches the card above. */
        internal fun most(i: Int) = max(.0, room[i] * .6)
        internal fun sheltered(p: Double) = room.isNotEmpty() && room[column(p)] < 60
        internal val melted get() = melts.isNotEmpty()

        /** Loose snow slides down steep sides and smooths over, and a little more falls. */
        internal fun settle(dt: Double, dug: Boolean, t: Double) {
            val n = snow.size; if (n <= 24) return
            fun soften(h: DoubleArray, a: Int, b: Int, s: Double, times: Int) { repeat(times) { for (i in a..b) { val q = (h[i] - h[i - 1]) * s; h[i] -= q; h[i - 1] += q } } }
            for (m in melts) {
                m.t += dt
                val u = hold(m.t / m.takes, .0, 1.0); val e = 1 - (1 - u).pow(2.1); val w = 1 + .55 * e; val mix = e.pow(1.5); val c = (m.middle - x) / STEP; val next = DoubleArray(n)
                for (i in 1 until n - 1) { val p = c + (i - c) / w; val j = kotlin.math.floor(p).toInt(); val f = p - j; val v = if (j > 0 && j < n - 2) m.from[j] * (1 - f) + m.from[j + 1] * f else .0; next[i] = v / w * (1 - mix) + m.to[i] * mix }
                soften(next, 1, n - 2, .3, ceil(2 + 70 * e * (1 - e) + 8 * e).toInt())
                val sum = next.sum() * STEP; val scale = if (sum > 0) m.area / sum else .0
                for (i in 1 until n - 1) { val v = next[i] * scale; snow[i] = max(.0, snow[i] + v - m.now[i]); m.now[i] = v }
            }
            melts.removeAll { it.t >= it.takes }
            if (melts.isEmpty()) {
                val most = 1.3 * STEP
                for (k in 0 until 8) for (j in 1 until n) { val i = if (k % 2 == 1) n - j else j; val d = snow[i] - snow[i - 1]; if (abs(d) > most) { val q = (abs(d) - most) * if (d < 0) -.45 else .45; snow[i] -= q; snow[i - 1] += q } }
                if (dug) soften(snow, 2, n - 2, .02, 1) else {
                    var steep = .0; for (i in 10 until n - 10) steep = max(steep, abs(snow[i] - snow[i - 1]) / STEP)
                    if (steep > .2) soften(snow, 4, n - 5, .24, (2 + 5 * hold((steep - .2) * 2, .0, 1.0)).roundToInt())
                }
            }
            val more = 1 + min(.5, t / 400)
            for (i in 0 until n) { val g = min(goal[i] * more, most(i)); if (snow[i] < g) snow[i] += min(g - snow[i], .28 * dt) else snow[i] -= (snow[i] - g) * .012 * dt }
            // What a fallen snowman leaves in a narrow gap packs down quickly.
            if (melts.isEmpty()) for (i in 0 until n) if (snow[i] > most(i)) snow[i] -= (snow[i] - most(i)) * min(1.0, 4 * dt)
            snow[0] = .0; snow[n - 1] = .0
        }
        /** A shape made of balls turns into the snow it's made of, then sinks into a low round mound with the same amount of it. */
        internal fun slump(list: List<Triple<Double, Double, Double>>, vx: Double) {
            var lo = Double.POSITIVE_INFINITY; var hi = Double.NEGATIVE_INFINITY; val was = snow.copyOf(); val n = was.size; if (n <= 24) return
            for ((ox, oy, r) in list) { lo = min(lo, ox - r); hi = max(hi, ox + r); for (i in columns(ox - r, ox + r) ?: continue) { val p = x + i * STEP; snow[i] = max(snow[i], floor(p) - oy + sqrt(max(.0, r * r - (p - ox) * (p - ox)))) } }
            val from = DoubleArray(n) { snow[it] - was[it] }; val area = from.sum() * STEP; if (area <= 0) return
            val middle = (lo + hi) / 2 + any(-.12, .12) * (hi - lo) + hold(vx * .03, -30.0, 30.0); val w = sqrt(area / .36); val skew = any(-.18, .18); val to = DoubleArray(n)
            for (i in 1 until n - 1) { val p = x + i * STEP; val u = (p - middle) / (w * if (p < middle) 1 + skew else 1 - skew); if (abs(u) < 1) to[i] = cos(u * PI / 2).pow(2) * sqrt(ends(p)) }
            val sum = to.sum() * STEP; val k = if (sum > 0) area / sum else .0
            melts.add(Melt(from, DoubleArray(n) { to[it] * k }, from.copyOf(), area, (lo + hi) / 2, if (list.size > 1) .46 else .26))
        }
    }
    class Ball(var x: Double, var y: Double, var r: Double) {
        var a = any(.0, TURN); val seed = any(.0, 9.0); var vx = .0; var vy = .0
        /** The card it's rolling along. */
        var along: Ledge? = null
        /** How far it has dug into the snow, and how far off center it was set on a stack. */
        var dig = .0; var off = .0
        /** The card it's being rolled on. */
        var over: Ledge? = null
        /** Where the hand is, and where in the hand the ball sits. */
        var hand = Spot(.0, .0); var grip = Spot(.0, .0)
    }
    class At(val x: Double, val y: Double, val r: Double, val ball: Ball)
    /** One to three balls. Two or more get arms and a face; three get a scarf. */
    class Man(val on: Ledge, var x: Double, parts: List<Ball>, var age: Double = .0) {
        val parts = ArrayList(parts); var y = on.rest(x, parts[0].r) ?: on.y; var lookX = .7; var lookY = .0; var blink = any(2.0, 6.0)
        fun spots(): List<At> { var y = y; var last = .0; return parts.mapIndexed { i, p -> if (i > 0) y -= (last + p.r) * SIT; last = p.r; At(x + p.off, y, p.r, p) } }
    }
    class Flake(var x: Double, var y: Double, val r: Double, val v: Double, val p: Double, val a: Double) { var vx = .0; var vy = .0 }
    class Clump(var x: Double, var y: Double, var vx: Double, var vy: Double, var r: Double)
    enum class Bit { SCARF, ARM, HAT }
    class Scrap(val kind: Bit, val on: Ledge, val x: Double, var y: Double, val r: Double, val side: Double = 1.0, val spin: Double) { var a = .0; var t = .0 }

    var t = .0; private set
    var effect = Effect.NONE; private set
    var area = Area(.0, .0, .0, .0); private set
    val ledges = ArrayList<Ledge>(); val flakes = ArrayList<Flake>(); val clumps = ArrayList<Clump>(); val balls = ArrayList<Ball>(); val men = ArrayList<Man>(); val scraps = ArrayList<Scrap>()
    var held: Ball? = null; private set
    /** How much of the snow shows: it comes and goes in half a second. */
    var snowing = .0; private set
    private var built = false
    val cards get() = ledges.filter { it.on }
    /** Where the finger is, how it's moving, and what a snowman looks at. */
    private var windX = .0; private var windY = .0; private var windVx = .0; private var windVy = .0; var eye: Spot? = null; private set
    /** Colors for the fireworks follow the background. */
    var sparkColors = listOf(0xFF6B6B to 0xFFC07A)

    // What the page tells it

    fun set(e: Effect) { if (e == effect) return; effect = e; nextShell = .6; if (e != Effect.SNOW) drop() }
    fun set(r: Area) {
        if (r == area || r.w <= 0 || r.h <= 0) return
        area = r; val n = hold(round(r.w * r.h / 13000), 26.0, 90.0).toInt(); if (flakes.size != n) { flakes.clear(); repeat(n) { flakes += flake(true) } }
    }
    fun place(id: String, r: Area) {
        if (r.w <= 60) return
        val l = ledges.firstOrNull { it.id == id } ?: Ledge(id, ledges.size).also { it.x = r.x; it.y = r.y; ledges += it }
        val dx = r.x - l.x; val dy = r.y - l.y
        l.x = r.x; l.y = r.y; l.w = r.w; l.tall = r.h; l.on = true; l.resize()
        // Snow, and everything standing on it, goes where its card goes.
        for (m in men) if (m.on === l) { m.x = hold(m.x + dx, l.x + 24, l.x + l.w - 24); m.y += dy }
        for (b in balls) if (b.along === l) { b.x += dx; b.y += dy }
    }
    fun remove(id: String) { ledges.firstOrNull { it.id == id }?.let { l -> l.on = false; for (b in balls) if (b.along === l) b.along = null } }

    fun move(p: Spot, dx: Double, dy: Double) { eye = p; windX = p.x; windY = p.y; windVx = hold(windVx + dx * 6, -500.0, 500.0); windVy = hold(windVy + dy * 6, -500.0, 500.0); held?.hand = p }
    fun look(p: Spot?) { eye = p }
    fun onCard(p: Spot) = ledges.any { it.on && it.over(p.x) && p.y > it.y && p.y < it.y + it.tall }

    /** Nothing is left on screen, so the clock can stop. */
    val empty get() = effect == Effect.NONE && snowing == .0 && litter.isEmpty() && shells.isEmpty() && sparks.isEmpty() && bats.isEmpty()
    /** Snow is being moved on the cards. */
    val stirred get() = held != null || balls.isNotEmpty() || clumps.isNotEmpty() || scraps.isNotEmpty() || men.any { it.age < 1 } || ledges.any { it.on && it.melted } || snowing > 0 && snowing < 1
    val windy get() = hypot(windVx, windVy) > 20
    /** A snowball or loose snow is in the air. */
    val tossed get() = held != null || balls.isNotEmpty() || clumps.isNotEmpty()
    /** How many things sit on the cards. */
    val settled get() = litter.count { it.on != null } + bats.count { it.hanging }
    /** Something quick is going on, which needs every frame. */
    val lively get() = stirred || windy || shells.isNotEmpty() || sparks.isNotEmpty() || bats.any { !it.hanging }

    fun advance(dt: Double) { val n = max(1, ceil(min(dt, .1) / .017).toInt()); repeat(n) { tick(min(dt, .1) / n) } }
    private fun tick(dt: Double) {
        if (area.w <= 0) return
        t += dt; drift(dt); windVx *= 1 - 6 * dt; windVy *= 1 - 6 * dt
        snowing = hold(snowing + (if (effect == Effect.SNOW) dt else -dt) / .5, .0, 1.0); if (snowing <= 0) return
        val cards = cards; for (l in cards) l.shelter(cards)
        if (!built && effect == Effect.SNOW) cards.filter { it.w > 200 }.minWithOrNull(compareBy({ it.y }, { it.x }))?.let { l -> built = true; men += Man(l, l.x + l.w * .8, listOf(Ball(.0, .0, 17.0), Ball(.0, .0, 12.5)), 9.0) }
        for ((i, q) in flakes.withIndex()) {
            val dx = q.x - windX; val dy = q.y - windY; val k = exp(-(dx * dx + dy * dy) / 5200) * dt * 2
            q.vx = (q.vx + windVx * k) * (1 - 1.6 * dt); q.vy = (q.vy + windVy * k) * (1 - 1.6 * dt); q.y += (q.v + q.vy) * dt; q.x += (sin(t * .5 + q.p) * 7 + q.vx) * dt
            val landed = effect == Effect.SNOW && cards.any { it.over(q.x) && !it.sheltered(q.x) && q.y > it.top(q.x) && q.y < it.y + 6 }
            if (landed || q.y > area.bottom + 6 || q.y < area.y - 40) flakes[i] = flake(false)
        }
        held?.let { carry(it, dt) }
        for (o in balls.toList()) fly(o, dt)
        for (m in men) if (m.on.on) tend(m, dt)
        val dug = held?.let { if (it.dig > .2) it.over else null }; for (l in cards) l.settle(dt, l === dug, t)
        for (c in clumps) {
            c.vy += 1150 * dt; c.x += c.vx * dt; c.y += c.vy * dt
            val l = if (c.vy > 0) under(c.x, c.y, past = 16.0) else null
            if (l != null && c.y > l.top(c.x) + c.r) { val i0 = l.column(c.x); val more = c.r * c.r * PI / STEP * .6; for (j in -5..5) if (i0 + j > 0 && i0 + j < l.snow.size - 1) l.snow[i0 + j] += more * (6 - abs(j)) / 36; c.r = .0 } else if (c.y > area.bottom + 5) c.r = .0
        }
        clumps.removeAll { it.r == .0 }
        for (s in scraps) { s.t += dt; s.a += s.spin * dt; s.y += (if (s.kind == Bit.ARM) 170.0 else 60 + 330 * (1 - s.t)) * dt }; scraps.removeAll { it.t >= .5 }
    }
    private fun flake(anywhere: Boolean): Flake { val s = any(.0, 1.0); return Flake(any(area.x, area.right), if (anywhere) any(area.y, area.bottom) else area.y - 6, .8 + 1.5 * s * s, any(16.0, 34.0), any(.0, TURN), any(.45, .95)) }
    /** The card something is over: of those it hasn't fallen past, the one whose top is nearest the bottom of it. */
    private fun under(x: Double, y: Double, r: Double = .0, past: Double = 30.0, side: Double = .0) = ledges.filter { it.on && x > it.x - side && x < it.x + it.w + side && y < it.y + past }.minByOrNull { abs(y + r - it.y) }

    // Snow

    private fun scatter(x: Double, y: Double, r: Double, n: Int, vx: Double = .0) { for (i in 0 until n) { val k = if (i % 2 == 1) 1.0 else -1.0; val q = any(.0, 1.0); clumps += Clump(x + k * r * any(.5, 1.0), y + any(-.5, .5) * r, k * any(50.0, 270.0) + vx * .25, -any(30.0, 230.0), 1.5 + 4.2 * q * q) } }
    private fun collapse(m: Man, extra: Ball? = null, vx: Double = .0) {
        val q = m.spots(); val n = q.size; men.remove(m)
        if (n > 1) { val head = q[n - 1]; val body = q[n - 2]
            if (n > 2) scraps += Scrap(Bit.SCARF, m.on, head.x, (head.y + body.y) / 2, head.r, spin = -3.2)
            for (s in listOf(-1.0, 1.0)) scraps += Scrap(Bit.ARM, m.on, body.x + s * body.r * .8, body.y, body.r, s, s * 2.2)
            scraps += Scrap(Bit.HAT, m.on, head.x, head.y, head.r, spin = 2.0) }
        m.on.slump(q.map { Triple(it.x, it.y, it.r) } + listOfNotNull(extra?.let { Triple(m.x, q[n - 1].y - (q[n - 1].r + it.r) * SIT, it.r) }), vx); scatter(m.x, q[0].y, q[0].r, 12 + n * 7, vx)
    }
    private fun splat(o: Ball, l: Ledge, vx: Double) { if (!l.over(o.x)) return; l.slump(listOf(Triple(o.x, max(o.y, (l.rest(o.x, o.r) ?: o.y) - 4), o.r)), .0); scatter(o.x, o.y + o.r * .4, o.r * .8, 10, vx) }
    private fun put(o: Ball, l: Ledge) { if (o.r < 6) { splat(o, l, o.vx); return }; o.off = .0; o.along = null; men += Man(l, o.x, listOf(o)) }
    /** Sets a ball on a stack. A fourth is one too many. */
    private fun stack(m: Man, o: Ball) { if (m.parts.size > 2) { collapse(m, o); return }; o.off = hold(o.x - m.x, -o.r, o.r); o.along = null; m.parts += o; m.age = .0 }
    private fun target(o: Ball) = men.firstOrNull { m -> val e = m.spots().last(); m.on.on && abs(o.x - e.x) < max(e.r, o.r) * .95 && o.y < e.y - e.r * .35 && hypot(o.x - e.x, o.y - e.y) < (e.r + o.r) * SIT + 2 }
    /** Everything under the ball goes into it. */
    private fun plow(o: Ball, l: Ledge) {
        var got = .0
        for (i in l.columns(o.x - o.r, o.x + o.r) ?: return) { val x = l.x + i * STEP; val left = max(THIN, l.floor(x) - o.y - sqrt(max(.0, o.r * o.r - (x - o.x) * (x - o.x)))); if (l.snow[i] > left) { got += (l.snow[i] - left) * STEP; l.snow[i] = left } }
        o.r = min(BIG, sqrt(o.r * o.r + got / PI))
    }
    private fun carry(o: Ball, dt: Double) {
        val k = 1 - exp(-26 * dt); val x0 = o.x; val y0 = o.y; val gx = (o.hand.x + o.grip.x - o.x) * k; val gy = (o.hand.y + o.grip.y - o.y) * k; val n = hold(ceil(abs(gx) / 3), 1.0, 400.0).toInt(); val sx = gx / n; val sy = gy / n
        repeat(n) {
            o.x += sx; o.y += sy
            // Where your hand is decides the card, so a ball can go past a short one to the one below it. Near the top of a snowman it's that snowman's card, however close the card above is.
            val at = o.hand.y + o.grip.y
            o.over = men.firstOrNull { m -> m.on.on && m.spots().last().let { abs(o.x - it.x) < max(it.r, o.r) * 1.3 && abs(at + o.r - it.y + it.r) < o.r + 30 } }?.on ?: under(o.x, at, o.r, 70.0, o.r * .5)
            val l = o.over; val a = l?.rest(o.x, o.r)
            if (l != null && a != null) {
                val b = max(a, l.bare(o.x, o.r)); val full = o.r >= BIG; val low = if (full) a else a + (b - a) * o.dig
                if (o.y >= low - 3) {
                    o.y = min(o.y, low)
                    if (!full) { o.dig = min(1.0, o.dig + abs(sx) / 46); plow(o, l); o.y = min(o.y, max(l.rest(o.x, o.r) ?: o.y, l.bare(o.x, o.r))) }
                    o.a += sx / o.r
                } else if (o.y < a - o.r * .6) o.dig = .0
            }
        }
        val f = 1 - exp(-dt * 30); o.vx += ((o.x - x0) / dt - o.vx) * f; o.vy += ((o.y - y0) / dt - o.vy) * f
    }
    private fun fly(o: Ball, dt: Double) {
        val along = o.along
        if (along != null) {
            val s = if (o.vx < 0) -1.0 else 1.0; o.vx = s * max(.0, abs(o.vx) - 620 * dt); o.x += o.vx * dt; o.a += o.vx * dt / o.r
            for (m in men) if (m.on === along && abs(m.x - o.x) < m.parts[0].r + o.r && (m.x - o.x) * s > 0) { o.x = m.x - s * (m.parts[0].r + o.r); o.vx = .0 }
            val y = if (along.over(o.x)) along.rest(o.x, o.r) else null; if (y == null) { o.along = null; o.vy = .0; return }
            o.y = y; if (o.vx == .0) { balls.remove(o); put(o, along) }
            return
        }
        o.vy += PULL * dt; o.x += o.vx * dt; o.y += o.vy * dt; o.a += o.vx * dt / o.r * .6; val speed = hypot(o.vx, o.vy)
        if (abs(o.vx) > 330) men.firstOrNull { m -> m.on.on && m.spots().any { hypot(it.x - o.x, it.y - o.y) < (it.r + o.r) * .9 } }?.let { m -> balls.remove(o); if (speed > 620) collapse(m, null, o.vx); splat(o, m.on, -o.vx * .3); return }
        if (o.vy > 0) target(o)?.let { balls.remove(o); stack(it, o); return }
        // It lands on a card only by coming down onto it, so one let go below a card's top falls to the next.
        val l = ledges.firstOrNull { l -> l.on && l.over(o.x) && l.rest(o.x, o.r)?.let { o.y >= it && o.y - max(.0, o.vy) * dt <= it + 14 } == true }
        if (l != null) { if (o.vy > 1000 || abs(o.vx) > 760 || o.r < 6) { balls.remove(o); splat(o, l, o.vx) } else if (abs(o.vx) > 50) { o.along = l; o.vy = .0 } else { balls.remove(o); put(o, l) }; return }
        if (o.y > area.bottom + 60 || o.x < area.x - 90 || o.x > area.right + 90) balls.remove(o)
    }
    private fun tend(m: Man, dt: Double) {
        val l = m.on; m.age += dt
        l.rest(m.x, m.parts[0].r)?.let { r -> if (r > m.y + .5) m.y += min(r - m.y, 260 * dt) else if (r < m.y - 3) m.y -= min(m.y - 3 - r, 90 * dt) }
        for (p in m.parts) p.off *= exp(-16 * dt)
        // Two that touch make room for each other; the shorter one moves.
        for (o in men) if (o !== m && o.on === l && o.x <= m.x) { val g = o.parts[0].r + m.parts[0].r - (m.x - o.x); if (g <= .5) continue; val k = g * min(1.0, 12 * dt) * .5; val f = if (o.parts.size > m.parts.size) .0 else if (o.parts.size < m.parts.size) 2.0 else 1.0; o.x -= k * f; m.x += k * (2 - f) }
        m.x = hold(m.x, l.x + 12, l.x + l.w - 12)
        val e = m.spots().last(); val see = held?.let { Spot(it.x, it.y) } ?: eye; val k = 1 - exp(-9 * dt)
        m.lookX += ((see?.let { hold((it.x - e.x) / 90, -1.0, 1.0) } ?: (.7 * sin(t * .35 + m.x))) - m.lookX) * k; m.lookY += ((see?.let { hold((it.y - e.y) / 120, -1.0, 1.0) } ?: .0) - m.lookY) * k
        m.blink -= dt; if (m.blink < -.13) m.blink = any(2.5, 7.0)
    }

    // Picking snow up

    private class Hit(val ledge: Ledge? = null, val ball: Ball? = null, val man: Man? = null, val part: Int = 0)
    /** `near` is how far off a ball can be touched: more for a finger than for a pointer. */
    private fun find(p: Spot, near: Double): Hit? {
        if (effect != Effect.SNOW) return null
        var best: Hit? = null; var d = near
        for (o in balls) { val e = hypot(p.x - o.x, p.y - o.y) - o.r; if (e < d) { d = e; best = Hit(ball = o) } }
        for (m in men) if (m.on.on) m.spots().forEachIndexed { i, q -> val e = hypot(p.x - q.x, p.y - q.y) - q.r; if (e < d) { d = e; best = Hit(man = m, part = i) } }
        return best ?: ledges.firstOrNull { it.on && it.over(p.x) && p.y > it.top(p.x) - near - 2 && p.y < it.y + 9 && it.deep(p.x) > 1 }?.let { Hit(it) }
    }
    enum class Touch { SNOW, BALL }
    fun touch(p: Spot, near: Double = 7.0) = find(p, near)?.let { if (it.ledge != null) Touch.SNOW else Touch.BALL }
    fun grab(p: Spot, near: Double = 7.0): Boolean {
        val hit = find(p, near) ?: return false; val o: Ball
        if (hit.ledge != null) { o = Ball(p.x, hit.ledge.bare(p.x, 7.0), 7.0); o.dig = 1.0; plow(o, hit.ledge) } else {
            if (hit.ball != null) { o = hit.ball; balls.remove(o) } else { val m = hit.man!!; val q = m.spots(); o = m.parts[hit.part]
                for (e in q) { e.ball.x = e.x; e.ball.y = e.y; e.ball.dig = .0; e.ball.vx = .0; e.ball.vy = .0 }
                balls += m.parts.drop(hit.part + 1); while (m.parts.size > hit.part) m.parts.removeAt(m.parts.size - 1); m.age = .0; if (hit.part == 0) men.remove(m) }
            o.grip = Spot(o.x - p.x, o.y - p.y)
        }
        o.along = null; o.vx = .0; o.vy = .0; o.hand = p; held = o; return true
    }
    fun drop() {
        val o = held ?: return; held = null
        val v = hypot(o.vx, o.vy); if (v < 170) { o.vx = .0; o.vy = .0 } else if (v > 1700) { o.vx *= 1700 / v; o.vy *= 1700 / v }
        if (v < 500) target(o)?.let { stack(it, o); return }
        val l = o.over; if (l != null && l.on && l.over(o.x)) { val r = l.rest(o.x, o.r); if (r != null && o.y >= r - 3 && abs(o.vx) < 170 && o.vy > -170) { put(o, l); return } }
        balls += o
    }

    // Everything else

    /** A leaf, petal, clover or heart. */
    class Litter(val kind: Effect, var x: Double, var y: Double, val v: Double, var r: Double, var color: Int, var a: Double, var spin: Double, var p: Double, var pace: Double, var shape: Double, var lucky: Boolean) {
        var vx = .0; var vy = .0; var shown = .0; var gone = false
        /** The card it's lying on, where along it, how high in the pile, for how long, and the one it was just swept off. */
        var on: Ledge? = null; var dx = .0; var up = .0; var age = .0; var stay = .0; var flat = 1.0; var skip: Ledge? = null
    }
    class Shell(val x0: Double, val y0: Double, val tx: Double, val ty: Double, val takes: Double) { var x = x0; var y = y0; var px = x0; var py = y0; var t = .0 }
    class Spark(var x: Double, var y: Double, var vx: Double, var vy: Double, val color: Int, val life: Double, val width: Double, val fall: Double, val drag: Double, val keep: Int, var t: Double = .0, val tail: ArrayDeque<Spot> = ArrayDeque())
    class Flash(val x: Double, val y: Double, val color: Int) { var t = .0 }
    class Bat(var on: Ledge) { var r = any(13.0, 17.0); var p = any(.0, TURN); var shown = .0; var x = .0; var y = .0; var vx = .0; var vy = .0; var hanging = true; var wake = any(6.0, 40.0); var t = .0; var takes = .0; var tx = .0; var ty = .0; var dx = .0 }
    val litter = ArrayList<Litter>(); val shells = ArrayList<Shell>(); val sparks = ArrayList<Spark>(); val flashes = ArrayList<Flash>(); val bats = ArrayList<Bat>()
    private var nextShell = .6; private var nextDrop = .0

    private fun toss(e: Effect, k: Kind, anywhere: Boolean = false) = Litter(e, any(area.x - 20, area.right + 20), if (anywhere) any(area.y, area.bottom) else if (e == Effect.HEARTS) area.bottom + 20 else area.y - 20, any(k.v.first, k.v.second), any(k.r.first, k.r.second), k.colors.random(),
        any(.0, TURN), any(-.7, .7), any(.0, TURN), any(.7, 1.3), any(.0, 1.0), e == Effect.CLOVERS && any(.0, 1.0) < .05)
    private fun drift(dt: Double) {
        val gust = hypot(windVx, windVy); val cards = cards
        kinds[effect]?.let { k ->
            val want = round(k.count * hold(area.w * area.h / 1e6, .55, 1.6)).toInt()
            if (litter.none { it.kind == effect }) repeat(want) { litter += toss(effect, k, true) } else if (litter.count { it.kind == effect && it.on == null } < want) { nextDrop -= dt; if (nextDrop < 0) { litter += toss(effect, k); nextDrop = .12 } }
        }
        for (i in litter.indices) {
            val q = litter[i]; val kind = kinds[q.kind] ?: continue
            q.shown = hold(q.shown + (if (q.kind == effect && !q.gone) dt else -dt) / .7, .0, 1.0); val away = (q.x - windX).pow(2) + (q.y - windY).pow(2); val l = q.on
            if (l != null) {
                q.age += dt; if (q.age > q.stay || !l.on || q.dx > l.w) q.gone = true
                q.x = l.x + q.dx; q.y = l.floor(q.x) - q.up; val k = exp(-away / 1500)
                if (gust > 70 && k > .25) { q.on = null; q.skip = l; q.vx = windVx * any(.35, .8) * k; q.vy = -any(70.0, 190.0) * k - abs(windVy) * .15; q.spin = any(-5.0, 5.0) }
                continue
            }
            val k = exp(-away / 5200) * dt * 2.4; val was = q.y; val s = sin(t * q.pace * 1.5 + q.p)
            q.vx = (q.vx + windVx * k) * (1 - 1.5 * dt); q.vy = (q.vy + windVy * k) * (1 - 1.5 * dt); q.spin *= 1 - .5 * dt
            q.x += (s * kind.sway + q.vx) * dt; q.y += (q.v * (1 - .45 * abs(s)) + q.vy) * dt; q.a += (q.spin + s * .9) * dt
            if (q.kind != Effect.HEARTS && q.y > was) for (c in cards) {
                if (!(c.over(q.x) && c.ends(q.x) >= .3 && was <= c.y + 12 && q.y > c.y - 9)) continue
                val near = litter.count { it.on === c && abs(it.dx - (q.x - c.x)) < q.r * 1.3 }; val high = min(9.0, near * 2.4); val y = c.floor(q.x) - high; if (was > y || q.y <= y) continue
                if (q.skip !== c && near < 5 && any(.0, 1.0) < .72) { q.on = c; q.dx = q.x - c.x; q.up = high + q.r * .22; q.age = .0; q.stay = any(25.0, 60.0); q.vx = .0; q.vy = .0; q.flat = any(.45, .7) }
                break
            }
            if (q.y > area.bottom + 30 || q.y < area.y - 40 || q.x < area.x - 60 || q.x > area.right + 60) { if (q.kind != effect) q.gone = true else if (!(if (q.v < 0) q.y > area.bottom else q.y < area.y)) litter[i] = toss(q.kind, kind) }
        }
        litter.removeAll { it.shown <= 0 && (it.kind != effect || it.gone) }

        if (effect == Effect.FIREWORKS) { nextShell -= dt; if (nextShell < 0) { launch(area.x + any(.08, .92) * area.w, area.y + any(.08, .34) * area.h); nextShell = any(1.8, 4.2) } }
        for (s in shells) {
            s.t += dt; val u = hold(s.t / s.takes, .0, 1.0); val e = 1 - (1 - u) * (1 - u); s.px = s.x; s.py = s.y; s.x = s.x0 + (s.tx - s.x0) * u; s.y = s.y0 + (s.ty - s.y0) * e
            if (any(.0, 1.0) < dt * 50) sparks += Spark(s.x, s.y, any(-8.0, 8.0), any(10.0, 40.0), 0xFFD9A0, any(.25, .5), 1.1, 30.0, 1.0, 3)
            if (u >= 1) burst(s)
        }
        shells.removeAll { it.t >= it.takes }
        for (s in sparks) { s.t += dt; val k = exp(-s.drag * dt); s.vx *= k; s.vy = s.vy * k + s.fall * dt; s.tail.addLast(Spot(s.x, s.y)); if (s.tail.size > s.keep) s.tail.removeFirst(); s.x += s.vx * dt; s.y += s.vy * dt }
        sparks.removeAll { it.t >= it.life }; for (f in flashes) f.t += dt; flashes.removeAll { it.t >= .5 }

        if (effect == Effect.BATS && bats.isEmpty() && cards.isNotEmpty()) repeat(hold(round(area.w / 190), 4.0, 8.0).toInt()) { val q = Bat(cards[0]); roost(q); perch(q); q.wake = any(6.0, 40.0); bats += q }
        for (q in bats) {
            q.shown = hold(q.shown + (if (effect == Effect.BATS) dt else -dt) / .5, .0, 1.0)
            if (!q.on.on || q.dx > q.on.w - 20) { if (q.hanging) scare(q) else roost(q) }
            val hx = q.on.x + q.dx; val hy = q.on.y + q.on.tall
            if (q.hanging) { q.x = hx; q.y = hy; q.wake -= dt; if (q.wake < 0 || gust > 20 && hypot(windX - q.x, windY - q.y - q.r) < 46) scare(q); continue }
            q.t += dt; val home = q.t > q.takes; val dx = (if (home) hx else q.tx) - q.x; val dy = (if (home) hy + 6 else q.ty) - q.y; val d = max(.01, hypot(dx, dy)); val speed = if (home) min(230.0, 40 + d * 2.2) else 230.0
            if (!home && d < 50) { q.tx = area.x + any(.05, .95) * area.w; q.ty = area.y + any(.05, .6) * area.h }
            val k = 1 - exp(-(if (home) 4.5 else 2.6) * dt); q.vx += (dx / d * speed - q.vx) * k; q.vy += (dy / d * speed - q.vy) * k
            q.x += q.vx * dt; q.y += (q.vy + sin(t * 9 + q.p) * 26 * if (home && d < 60) .2 else 1.0) * dt; if (home && d < 9) perch(q)
        }
        bats.removeAll { it.shown <= 0 && effect != Effect.BATS }
    }
    private fun roost(q: Bat) {
        val cards = cards.filter { it.w > 100 }; if (cards.isEmpty()) return
        for (i in 0 until 30) { val l = cards.random(); val dx = any(34.0, l.w - 34); if (i == 29 || l.y + l.tall < area.bottom - 30 && l.y + l.tall > area.y + 60 && bats.none { it !== q && it.on === l && abs(it.dx - dx) < 44 }) { q.on = l; q.dx = dx; return } }
    }
    private fun perch(q: Bat) { q.hanging = true; q.x = q.on.x + q.dx; q.y = q.on.y + q.on.tall; q.vx = .0; q.vy = .0; q.wake = any(14.0, 50.0) }
    private fun scare(q: Bat) { q.hanging = false; q.t = .0; q.takes = any(2.2, 4.5); q.vx = any(-120.0, 120.0); q.vy = 120.0; q.tx = area.x + any(.05, .95) * area.w; q.ty = area.y + any(.05, .5) * area.h; roost(q) }
    private fun launch(x: Double, y: Double) { shells += Shell(x + any(-60.0, 60.0), area.bottom + 10, x, y, hold((area.bottom - y) / 900, .45, .95)) }
    private fun burst(s: Shell) {
        val c = sparkColors.random(); val willow = any(.0, 1.0) < .3; val n = if (willow) 60 else 78; val v0 = any(210.0, 290.0) * hold(min(area.w, area.h) / 800, .7, 1.1); flashes += Flash(s.tx, s.ty, c.first)
        for (i in 0 until n) { val a = i.toDouble() / n * TURN + any(-.05, .05); val z = if (willow) any(.25, 1.0) else if (i % 3 > 0) any(.9, 1.02) else any(.45, .55)
            sparks += Spark(s.tx, s.ty, cos(a) * v0 * z, sin(a) * v0 * z, if (i % 3 > 0) c.first else c.second, if (willow) any(2.0, 2.9) else any(1.3, 1.9), if (willow) 1.7 else 2.4, if (willow) 62.0 else 44.0, if (willow) 1.5 else 1.75, if (willow) 26 else 13) }
    }
    /** A tap sets off a firework there, bursts a heart, or wakes a bat. */
    fun tap(p: Spot) { when (effect) {
        Effect.FIREWORKS -> if (!onCard(p) && shells.size < 6) launch(p.x, hold(p.y, area.y + 30, area.y + area.h * .8))
        Effect.BATS -> for (q in bats) if (q.hanging && hypot(p.x - q.x, p.y - q.y - q.r) < 40) scare(q)
        Effect.HEARTS -> { val q = (if (onCard(p)) null else litter.firstOrNull { it.kind == Effect.HEARTS && !it.gone && hypot(p.x - it.x, p.y - it.y) < it.r + 14 }) ?: return
            for (j in 0 until 9) { val a = j / 9.0 * TURN + any(.0, 1.0); litter += toss(Effect.HEARTS, kinds.getValue(Effect.HEARTS)).apply { x = q.x; y = q.y; r = q.r * any(.25, .45); color = q.color; vx = cos(a) * any(60.0, 150.0); vy = sin(a) * any(60.0, 150.0); shown = 1.0; gone = true } }
            q.shown = .0; q.gone = true }
        else -> {}
    } }

    /** One moment of an effect, for its picture in Settings: about 78 points wide around 0, 0. */
    fun pose(e: Effect) {
        effect = e; area = Area(-60.0, -60.0, 120.0, 120.0); t = 1.0
        fun put(x: Double, y: Double, r: Double, a: Double, color: Int, shape: Double = .2) { val k = kinds[e] ?: return; litter += toss(e, k).also { it.x = x; it.y = y; it.r = r; it.a = a; it.color = k.colors[color]; it.shown = 1.0; it.shape = shape; it.lucky = false; it.pace = 1.0; it.p = -1.1 } }
        when (e) {
            Effect.SNOW -> { val l = Ledge("", 0); l.x = -90.0; l.y = 31.0; l.w = 180.0; l.tall = 60.0; l.resize(); ledges += l; snowing = 1.0; men += Man(l, -6.0, listOf(Ball(.0, .0, 13.0), Ball(.0, .0, 9.5), Ball(.0, .0, 7.0)), 9.0)
                for ((x, y, r) in listOf(Triple(-29, -22, 1.6), Triple(22, -27, 2.0), Triple(30, -4, 1.5), Triple(-24, 4, 1.9), Triple(12, -12, 1.3), Triple(-10, -30, 1.4), Triple(27, 13, 1.8))) flakes += Flake(x.toDouble(), y.toDouble(), r, .0, .0, .9) }
            Effect.FIREWORKS -> { val c = sparkColors.first(); for (i in 0 until 30) { val a = i / 30.0 * TURN; val z = if (i % 3 > 0) 1.0 else .55
                sparks += Spark(cos(a) * 25 * z, sin(a) * 25 * z, .0, .0, if (i % 3 > 0) c.first else c.second, 1.0, 1.9, .0, .0, 9, .2, ArrayDeque((3..9).map { val d = it / 9.6 * 25 * z; Spot(cos(a) * d, sin(a) * d) })) } }
            Effect.BATS -> for (v in listOf(doubleArrayOf(-9.0, 6.0, 15.0, .3), doubleArrayOf(18.0, -16.0, 9.0, 1.2))) bats += Bat(Ledge("", 0)).apply { hanging = false; x = v[0]; y = v[1]; r = v[2]; p = v[3]; shown = 1.0; vx = x * 9 }
            Effect.NONE -> {}
            else -> { put(-15.0, 9.0, 13.0, -.5, 0); put(15.0, -12.0, 10.0, .7, 1, .8); put(17.0, 19.0, 7.5, 2.2, 2); put(-16.0, -21.0, 7.0, 1.4, 3, .8) }
        }
    }
}
