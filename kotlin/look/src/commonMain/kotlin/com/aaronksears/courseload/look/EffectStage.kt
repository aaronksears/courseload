package com.aaronksears.courseload.look

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.zIndex
import kotlin.math.*

/** The effect on one home page: its clock, and where its cards are. Only the home page makes one, so nothing falls anywhere else. */
@Stable class EffectStage {
    val flurry = Flurry()
    /** Goes up with every picture. What's in the air is drawn every time; what lies on the cards only when it changes. */
    var air by mutableIntStateOf(0); private set
    var rest by mutableIntStateOf(0); private set
    /** Goes up when a snowman may have blinked or looked around. */
    var face by mutableIntStateOf(0); private set
    /** A snowball or loose snow is in the air. */
    var tossed by mutableStateOf(false); private set
    /** Something is on, or still fading out. */
    var busy by mutableStateOf(false); private set
    /** How much shows of what's in the air. It fades away before the clock stops, so nothing hangs still in mid-air. */
    var show = .0; private set
    private var beat = 0; private var settled = 0
    /** Somebody can see it move: the app is in front, and neither battery saver is on nor animations off. */
    var awake = false; set(v) { if (v != field && !v) { flurry.drop(); flurry.look(null) }; field = v }
    internal var page: LayoutCoordinates? = null

    fun use(e: Effect, b: Backdrop, dark: Boolean) { flurry.sparkColors = FlurryBrush.sparks(b, dark); flurry.set(e); if (e != Effect.NONE) busy = true; air++; rest++ }
    /** One picture. Returns how many a second it needs next: 0 once there's nothing to move. */
    fun tick(dt: Double): Int {
        if (!busy) return 0
        show = Flurry.hold(show + (if (awake) dt else -dt) / .5, .0, 1.0); flurry.advance(dt); air++; beat++
        val quick = flurry.lively; tossed = flurry.tossed
        // Snow builds up too slowly to see, so the cards are redrawn only now and then while nobody touches it.
        val n = flurry.settled; val moved = n != settled; settled = n
        if (flurry.stirred || moved || n > 0 && (flurry.windy || beat % 3 == 0) || beat % 30 == 0) rest++
        if (flurry.windy || beat % 3 == 0) face++
        if (flurry.empty) { busy = false; rest++; return 0 }
        return if (!awake && show == .0) 0 else if (quick) 60 else 30
    }
    fun place(id: String, r: Area) { flurry.place(id, r); if (busy && !awake) rest++ }
}

/** Set on the home page only, and only while an effect is on. */
val LocalStage = staticCompositionLocalOf<EffectStage?> { null }

private fun DrawScope.dp(x: Double = .0, y: Double = .0, draw: DrawScope.() -> Unit) = density.let { k -> withTransform({ scale(k, k, Offset.Zero); translate(x.toFloat(), y.toFloat()) }, draw) }

/** A page with the effect you picked: what falls goes behind it, and the snowball in your hand in front. A finger that lands anywhere but on snow scrolls the page as always. */
@Composable fun Effects(effect: Effect, scene: Backdrop, awake: Boolean, stage: EffectStage = remember { EffectStage() }, content: @Composable () -> Unit) {
    val dark = hue.dark; val brush = remember(dark, scene) { FlurryBrush(stage.flurry, dark, scene.christmas) }
    LaunchedEffect(stage, effect, scene, dark, awake) {
        stage.awake = awake; stage.use(effect, scene, dark); var last = 0L; var pace = 60
        while (true) { var next = 0; withFrameNanos { now ->
            val gone = if (last == 0L) 1.0 / 60 else (now - last) / 1e9
            if (pace == 30 && gone < .028 && last != 0L) next = 1 else { last = now; next = stage.tick(min(.1, gone)); pace = next } }; if (next == 0) break }
    }
    Box(Modifier.fillMaxSize().onGloballyPositioned { stage.page = it }.then(if (effect == Effect.NONE) Modifier else Modifier.touched(stage))) {
        if (stage.busy) Canvas(Modifier.fillMaxSize()) { stage.air; stage.flurry.set(Area(.0, .0, size.width / density.toDouble(), size.height / density.toDouble())); dp { brush.air(this, stage.show) } }
        CompositionLocalProvider(LocalStage provides if (effect != Effect.NONE || stage.busy) stage else null, content = content)
        if (stage.busy && stage.tossed) Canvas(Modifier.fillMaxSize()) { stage.air; dp { brush.hands(this, stage.show) } }
    }
}

/** Picks up snow, stirs the air, and passes taps on. Only a finger that picks up snow is kept from the page. */
private fun Modifier.touched(stage: EffectStage) = pointerInput(stage) { val k = density.toDouble(); awaitEachGesture {
    val down = awaitFirstDown(false, PointerEventPass.Initial); if (!stage.awake) return@awaitEachGesture
    fun at(o: Offset) = Spot(o.x / k, o.y / k)
    val f = stage.flurry; val start = at(down.position); var last = start; val kind = f.touch(start, 14.0); var tries = kind != null; var held = false; var far = false
    while (true) {
        val e = awaitPointerEvent(PointerEventPass.Initial); val c = e.changes.firstOrNull { it.id == down.id } ?: break; val p = at(c.position); val dx = p.x - start.x; val dy = p.y - start.y
        if (!c.pressed) { if (held) c.consume() else if (!far && !c.isConsumed && c.uptimeMillis - down.uptimeMillis < 400) f.tap(p); break }
        if (e.changes.size > 1) tries = false
        if (hypot(dx, dy) > 10) far = true
        if (tries && !held && hypot(dx, dy) > if (kind == Flurry.Touch.BALL) 4 else 8) { tries = false; held = (kind == Flurry.Touch.BALL || abs(dx) > abs(dy)) && f.grab(start, 14.0) }
        f.move(p, p.x - last.x, p.y - last.y); last = p; if (held) e.changes.forEach { it.consume() }
    }
    if (held) f.drop(); f.look(null)
} }

/** A card on the home page that snow and leaves can land on. Elsewhere it does nothing. */
@Composable fun Perch(id: String, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val stage = LocalStage.current; if (stage == null) { Box(modifier) { content() }; return }
    val dark = hue.dark; val scene = hue.scene; val k = LocalDensity.current.density.toDouble(); val brush = remember(stage, dark, scene) { FlurryBrush(stage.flurry, dark, scene.christmas) }; var order by remember { mutableFloatStateOf(0f) }; val bats = stage.flurry.effect == Effect.BATS
    DisposableEffect(stage, id) { onDispose { stage.flurry.remove(id) } }
    fun ledge() = stage.flurry.ledges.firstOrNull { it.id == id }
    // Snow lies over the card above it, and bats hang over the one below.
    Box(modifier.zIndex(if (bats) order else 0f).onGloballyPositioned { c -> val page = stage.page?.takeIf { it.isAttached } ?: return@onGloballyPositioned; val o = page.localPositionOf(c, Offset.Zero); stage.place(id, Area(o.x / k, o.y / k, c.size.width / k, c.size.height / k)); if (order == 0f) order = 100_000 - o.y }) {
        // Pop-ups and sheets opened from inside the card aren't part of the page.
        CompositionLocalProvider(LocalStage provides null, content = content)
        if (stage.busy) Spacer(Modifier.matchParentSize().graphicsLayer().drawBehind { stage.rest; val l = ledge() ?: return@drawBehind; if (stage.flurry.men.any { it.on === l }) stage.face; dp(-l.x, -l.y) { brush.ledge(this, l, 1.0); brush.eaves(this, l, 1.0) } })
    }
}

/** A small picture of an effect, to choose from. */
@Composable fun EffectPicture(effect: Effect, scene: Backdrop, modifier: Modifier = Modifier) {
    val h = hue; val half = scene.sky?.half(h.dark); val top = half?.top ?: if (h.dark) 0x232640 else 0xB9CBE8; val low = half?.bottom ?: if (h.dark) 0x14151F else 0xE9EEF7
    val f = remember(effect, scene, h.dark) { Flurry().apply { sparkColors = FlurryBrush.sparks(scene, h.dark); pose(effect) } }; val brush = FlurryBrush(f, h.dark, scene.christmas)
    Canvas(modifier) {
        drawRect(Brush.verticalGradient(listOf(rgb(top), rgb(low)))); val k = min(size.width / 78, size.height / 72)
        withTransform({ translate(size.width / 2, size.height / 2); scale(k, k, Offset.Zero) }) {
            if (effect == Effect.NONE) { drawCircle(h.ink.copy(.55f), 11f, Offset.Zero, style = Stroke(2f)); drawLine(h.ink.copy(.55f), Offset(-7.5f, 7.5f), Offset(7.5f, -7.5f), 2f) } else { for (l in f.ledges) brush.ledge(this, l, 1.0); brush.air(this, 1.0) }
        }
    }
}
