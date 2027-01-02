import com.aaronksears.courseload.look.*
import kotlin.math.*
import kotlin.random.Random
import kotlin.test.*

/** The cases from mac/tools/effect-tests. */
class EffectTest {
    private val frame = 1.0 / 60
    private fun fresh(e: Effect, w: Double = 1180.0, h: Double = 800.0) = Flurry().apply { set(Area(220.0, .0, w, h)); set(e)
        if (w > 600) { place("semester", Area(246.0, 20.0, w - 52, 54.0)); place("today", Area(246.0, 300.0, w - 386, 162.0)); place("late", Area(246.0, 476.0, w - 386, 180.0)); place("schedule", Area(246 + w - 372, 300.0, 320.0, 300.0)) }
        else { place("today", Area(236.0, 180.0, w - 32, 200.0)); place("late", Area(236.0, 400.0, w - 32, 160.0)) } }
    private fun run(f: Flurry, s: Double) = repeat((s / frame).toInt()) { f.advance(frame) }
    private fun drag(f: Flurry, a: Spot, b: Spot, s: Double) { val k = max(1, (s / frame).toInt()); var was = a; for (i in 1..k) { val u = i.toDouble() / k; val p = Spot(a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u); f.move(p, p.x - was.x, p.y - was.y); was = p; f.advance(frame) } }
    private fun fine(f: Flurry) = f.ledges.all { l -> l.snow.all { it.isFinite() && it >= 0 && it < 400 } } && f.balls.all { (it.x + it.y + it.r + it.vx + it.vy).isFinite() } && f.men.all { (it.x + it.y).isFinite() && it.parts.size in 1..3 } && f.litter.all { (it.x + it.y + it.a).isFinite() } && f.sparks.all { (it.x + it.y).isFinite() } && f.bats.all { (it.x + it.y).isFinite() } && f.held?.let { (it.x + it.y + it.r).isFinite() && it.r <= Flurry.BIG } != false
    /** How far the lowest ball of a snowman is from the snow under it. */
    private fun gap(f: Flurry) = f.men.filter { it.on.on }.maxOfOrNull { abs((it.on.rest(it.x, it.parts[0].r) ?: 1e9) - it.y) } ?: .0
    private fun build(f: Flurry, x: Double, l: Flurry.Ledge, lift: Double = 190.0) { for (i in 0 until 3) {
        f.grab(Spot(x + 130, l.top(x + 130) + 3)); drag(f, Spot(x + 130, l.y - 6), Spot(x + 250 - i * 30, l.y - 6), .8)
        val p = f.held!!.let { Spot(it.x, it.y) }; val high = Spot(x, (f.men.firstOrNull { abs(it.x - x) < 12 }?.spots()?.last()?.let { it.y - it.r } ?: l.y) - if (i == 0) 16 else 9)
        drag(f, p, Spot(p.x, l.y - lift), .35); drag(f, Spot(p.x, l.y - lift), Spot(x, l.y - lift), .35); drag(f, Spot(x, l.y - lift), high, .4); run(f, .5); f.drop(); run(f, 1.0) } }

    @Test fun `a rolled ball picks up the snow it rolls over`() { val f = fresh(Effect.SNOW); run(f, 1.0); assertEquals(1, f.men.size); val l = f.ledges[1]; val before = l.snow.sum() * 3
        assertTrue(f.grab(Spot(300.0, l.top(300.0) + 4))); drag(f, Spot(300.0, l.y - 6), Spot(620.0, l.y - 6), 1.4); val r = f.held!!.r; val gone = before - l.snow.sum() * 3
        assertTrue(r > 14, "$r"); assertTrue(abs(PI * (r * r - 49) - gone) < 260); f.drop(); run(f, 1.0); assertTrue(f.men.size == 2 && f.balls.isEmpty()); assertTrue(gap(f) < 4) }
    @Test fun `a ball rolls on its own card under a short one`() { val f = fresh(Effect.SNOW); f.place("semester", Area(246.0, 228.0, 1128.0, 54.0)); run(f, 1.0); val l = f.ledges[1]; f.grab(Spot(400.0, l.top(400.0) + 3)); drag(f, Spot(400.0, l.y - 6), Spot(800.0, l.y - 6), 1.0); assertTrue(f.held!!.r > 8 && f.held!!.over === l) }
    @Test fun `snow is deep in the open and a dusting under a card`() { val f = fresh(Effect.SNOW); f.place("semester", Area(246.0, 172.0, 1128.0, 92.0)); f.place("today", Area(246.0, 278.0, 794.0, 112.0)); f.place("late", Area(246.0, 404.0, 794.0, 180.0)); f.place("schedule", Area(1054.0, 278.0, 320.0, 300.0))
        fun mid(id: String) = f.ledges.first { it.id == id }.snow.let { it.slice(20 until it.size - 20).average() }
        for (s in listOf(1.0, 60.0)) { run(f, s); assertTrue(mid("semester") > 7); for (id in listOf("today", "late", "schedule")) { assertTrue(mid(id) > .8 && mid(id) < mid("semester") * .45, "$id ${mid(id)}"); assertTrue(f.ledges.first { it.id == id }.snow.max() < 14 * .65) } }
        f.remove("semester"); run(f, 1.0); val was = mid("today"); run(f, 20.0); assertTrue(mid("today") > was) }
    @Test fun `a snowman can be built under another card`() { val f = fresh(Effect.SNOW); f.place("semester", Area(246.0, 172.0, 1128.0, 92.0)); f.place("today", Area(246.0, 282.0, 794.0, 112.0)); run(f, 1.0); build(f, 560.0, f.ledges[1], 130.0); assertTrue(f.men.any { it.on === f.ledges[1] && it.parts.size == 3 }, "${f.men.map { it.on.id to it.parts.size }}") }
    @Test fun `a soft throw leaves a snowman standing and a hard one doesn't`() { for (speed in listOf(250.0, 500.0, 800.0, 1400.0)) {
        val f = fresh(Effect.SNOW); run(f, 1.0); val l = f.ledges[1]; build(f, 560.0, l); val m = f.men.first { it.on === l && it.parts.size == 3 }; val low = m.y; repeat(60) { f.advance(frame); assertTrue(abs(m.y - low) < 1.5) }
        f.grab(Spot(900.0, l.top(900.0) + 3)); drag(f, Spot(900.0, l.y - 6), Spot(960.0, l.y - 6), .5); val y = m.spots()[1].y; val from = Spot(m.x + 190, y - 2)
        drag(f, Spot(960.0, l.y - 6), Spot(960.0, y - 90), .4); drag(f, Spot(960.0, y - 90), from, .4); run(f, .3); drag(f, from, Spot(from.x - 110, y - 2), 110 / speed); f.drop(); run(f, 1.5)
        assertEquals(speed < 620, m in f.men, "thrown at $speed"); assertTrue(gap(f) < 4); assertTrue((12 until l.snow.size - 12).maxOf { abs(l.snow[it] - l.snow[it - 1]) / 3 } < 1) } }
    @Test fun `leaves, petals and clovers settle and a sweep clears them`() { for (e in listOf(Effect.LEAVES, Effect.PETALS, Effect.CLOVERS)) { val f = fresh(e); run(f, 50.0); val l = f.ledges[1]; val lying = f.litter.count { it.on === l }; assertTrue(f.litter.count { it.on != null } > 5)
        repeat(2) { drag(f, Spot(l.x - 20, l.y - 3), Spot(l.x + l.w + 20, l.y - 3), .7) }; assertTrue(f.litter.count { it.on === l } <= max(1, lying / 4)) } }
    @Test fun `each effect shows, and is gone once it's off`() { for (e in Effect.entries.drop(1)) { val f = fresh(e); run(f, 8.0); assertFalse(f.empty); f.tap(Spot(700.0, 180.0)); run(f, .5); f.set(Effect.NONE); run(f, 4.0); assertTrue(f.empty && f.snowing == .0, e.label) } }
    @Test fun `taps and touches`() {
        val f = fresh(Effect.HEARTS); run(f, 3.0); val q = f.litter.first { !f.onCard(Spot(it.x, it.y)) && it.y > 0 && it.y < 790 }; val was = f.litter.size; f.tap(Spot(q.x, q.y)); assertEquals(was + 9, f.litter.size)
        val b = fresh(Effect.BATS); run(b, 2.0); assertTrue(b.bats.size >= 4 && b.bats.all { it.hanging }); val one = b.bats[0]; b.tap(Spot(one.x, one.y + one.r)); assertFalse(one.hanging); b.bats.forEach { it.wake = 99.0 }; run(b, 16.0); assertTrue(one.hanging)
        val s = fresh(Effect.SNOW); run(s, 1.0); val p = Spot(500.0, s.ledges[1].top(500.0) + 3); assertEquals(Flurry.Touch.SNOW, s.touch(p)); assertNull(s.touch(Spot(500.0, 390.0)))
        val m = s.men[0]; val off = m.y - m.on.y; s.place("semester", Area(246.0, 50.0, 1128.0, 54.0)); assertTrue(abs(m.y - m.on.y - off) < .01); s.set(Effect.LEAVES); assertNull(s.touch(p)) }
    @Test fun `anything at all, on a wide window and a phone`() { val end = System.nanoTime() + 8_000_000_000; var n = 0
        while (System.nanoTime() < end) { n++; val phone = n % 2 == 0; val f = fresh(if (n % 4 == 3) Effect.entries.random() else Effect.SNOW, if (phone) 402.0 else 1180.0, if (phone) 874.0 else 800.0); val r = f.area; fun spot() = Spot(Random.nextDouble(r.x - 20, r.right + 20), Random.nextDouble(r.bottom))
            run(f, .3)
            repeat(14) { when (Random.nextInt(10)) {
                0 -> f.set(Effect.entries.random()); 1 -> f.set(Effect.SNOW); 2 -> { val d = Random.nextDouble(-200.0, 200.0); for (l in f.cards) f.place(l.id, Area(l.x, l.y + d, l.w, l.tall)) }
                3 -> if (f.cards.size > 1) f.remove(f.cards.random().id); 4 -> f.ledges.random().let { f.place(it.id, Area(it.x, it.y, Random.nextDouble(61.0, 1100.0), 200.0)) }; 5 -> f.tap(spot())
                else -> f.cards.randomOrNull()?.let { l -> val m = f.men.filter { it.on.on }.randomOrNull()?.spots()?.random(); val a = if (Random.nextBoolean()) Spot(Random.nextDouble(l.x, l.x + l.w), l.y) else m?.let { Spot(it.x, it.y) } ?: Spot(l.x + 60, l.y); f.grab(a, 16.0); var at = a
                    repeat(Random.nextInt(1, 5)) { val b = if (Random.nextBoolean()) spot() else Spot(Random.nextDouble(l.x, l.x + l.w), l.y - Random.nextDouble(120.0)); drag(f, at, b, Random.nextDouble(.03, .8)); at = b }; f.drop() } }
                run(f, Random.nextDouble(.6)); assertTrue(fine(f), "game $n") }
            f.drop(); f.set(Effect.SNOW); run(f, 4.0); assertTrue(gap(f) < 6, "floats ${gap(f)} in game $n"); assertTrue(f.balls.isEmpty()) } }
}
