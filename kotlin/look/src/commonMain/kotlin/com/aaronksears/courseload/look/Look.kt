package com.aaronksears.courseload.look

import androidx.compose.runtime.*
import androidx.compose.ui.graphics.Color
import com.aaronksears.courseload.core.Klass
import com.aaronksears.courseload.core.json
import kotlinx.serialization.builtins.ListSerializer

fun rgb(v: Int, alpha: Float = 1f) = Color(0xFF000000.toInt() or v).copy(alpha = alpha)

/** The colors on screen now. */
@Immutable class Hues(val dark: Boolean, val palette: GlassPalette, val scene: Backdrop = Backdrop.INK) {
    /** Over a seasonal background, dark sheets are a deep shade of its own color. */
    private fun dim(usual: Int, up: Double = .0) = scene.sky?.let { Shade.mix(it.deep, it.lift, up) } ?: usual
    val strong = scene.strong
    val accent = rgb(if (dark) palette.accents.second else palette.accents.first)
    val onAccent = if (dark) rgb(0x15183A) else Color.White
    val ink = rgb(if (dark) 0xECEDF6 else 0x20233A)
    /** A little stronger over the seasonal backgrounds, which aren't as pale. */
    val quiet = rgb(if (scene.sky != null) (if (dark) 0xCDD0E0 else 0x363A52) else if (dark) 0xB6BAD0 else 0x4A4E66)
    /** Quiet words right on the background. */
    val aside = if (strong) ink else quiet
    /** Overdue, and things that went wrong. */
    val late = rgb(if (dark) 0xFF9C92 else 0xA62F2B)
    val line = if (dark) Color.White.copy(.08f) else rgb(0x20233A, .08f)
    /** Behind one row, and behind groups of rows. */
    val row = if (dark) rgb(dim(0x262938, .24), .95f) else Color.White.copy(.95f)
    val sheet = if (strong) (if (dark) rgb(dim(0x16151C), .8f) else Color.White.copy(.8f)) else if (dark) rgb(0x191B28, .62f) else Color.White.copy(.62f)
    val solid = if (dark) rgb(dim(0x262938, .24)) else Color.White
    /** What sheets that come up from the bottom are made of. */
    val page = if (dark) rgb(dim(0x1B1D2A, .08)) else rgb(0xF3F4FA)
    // Frost: what this app has where the iPhone has glass.
    val frost = if (dark) listOf(rgb(dim(0x3A3F58, .38), .98f), rgb(dim(0x2A2D40, .24), .98f)) else listOf(Color.White.copy(.98f), rgb(0xF3F5FC, .98f))
    val edge = if (dark) listOf(Color.White.copy(.30f), Color.White.copy(.07f)) else listOf(Color.White, rgb(0x8D97C4, .30f))
    val track = if (dark) Color.White.copy(.09f) else rgb(0x20233A, .08f)
    /** What the strong backgrounds calm down to behind titles and tabs. */
    val calm = rgb(if (dark) dim(0x0D0C10) else 0xF6F1F0)
    val thumb = if (dark) rgb(dim(0x5A6080, .7)) else Color.White
    val onThumb = if (dark) Color.White else ink
    /** What's chosen, and the words on it: the accent, moved just until it reads there. */
    val chosen = accent.copy(alpha = if (dark) .20f else .11f)
    val onChosen = rgb(Shade.chosen(if (dark) palette.accents.second else palette.accents.first, dark))
    fun tint(hex: String?) = if (hex.isNullOrEmpty()) accent else rgb(Shade.tint(hex, dark))
    /** An icon's tile, and the icon on it. */
    fun tile(k: Klass): Pair<Color, Color> = (k.iconColor?.ifEmpty { null }?.let { Shade.tile(it) } ?: Shade.tile(k.color, dark)).let { rgb(it.first) to rgb(it.second) }
}
val LocalHues = staticCompositionLocalOf { Hues(false, GlassPalette.ink) }
val hue: Hues @Composable @ReadOnlyComposable get() = LocalHues.current
/** Animations are turned off on this device. */
val LocalStill = staticCompositionLocalOf { false }

/** Small settings kept on this device. */
interface Keep { fun get(key: String): String?; fun put(key: String, value: String?) }

enum class Mode(val label: String) { AUTO("Automatic"), LIGHT("Light"), DARK("Dark") }

/** Your own photo or video. */
@kotlinx.serialization.Serializable data class Own(val id: String, val video: Boolean)

/** Which palette, background and effect this device uses, and the palettes you've made, which every device shares. */
@Stable class LookStore(private val keep: Keep) {
    var mine by mutableStateOf(keep.get("b.palettes")?.let { runCatching { json.decodeFromString(ListSerializer(GlassPalette.serializer()), it) }.getOrNull() }.orEmpty()); private set
    var own by mutableStateOf(keep.get("b.own")?.let { runCatching { json.decodeFromString(Own.serializer(), it) }.getOrNull() }); private set
    var backdrop by mutableStateOf((Backdrop.of(keep.get("b.backdrop")) ?: Backdrop.INK).let { if (it.drawn && !canPaint || it == Backdrop.OWN && own == null) Backdrop.INK else it }); private set
    var palette by mutableStateOf(saved(backdrop)); private set
    var mode by mutableStateOf(Mode.entries.firstOrNull { it.name == keep.get("b.mode") } ?: Mode.AUTO); private set
    var effect by mutableStateOf(Effect.entries.firstOrNull { it.name == keep.get("b.effect") } ?: Effect.NONE); private set
    /** Whether the seasonal backgrounds are listed. The one in use always is. */
    var holidays by mutableStateOf(keep.get("b.holidays") != "false"); private set
    private val tunes = mutableStateListOf(tune("b.tune.light"), tune("b.tune.dark"), tune("b.tune.own.light", Tune.own), tune("b.tune.own.dark", Tune.own))
    val scenes get() = Backdrop.entries.filter { (!it.drawn || canPaint) && (holidays || it.sky == null || it == backdrop) }
    /** A seasonal background's own palette comes first while it's on. */
    val all get() = listOfNotNull(GlassPalette.matching(backdrop)) + GlassPalette.builtIn + mine

    private fun tune(key: String, start: Tune = Tune()) = keep.get(key)?.let { runCatching { json.decodeFromString(Tune.serializer(), it) }.getOrNull() } ?: start
    /** Film backgrounds are strong and the others are pale, so each kind remembers the palette you like with it. */
    private fun key(b: Backdrop) = if (b.sky != null) "b.palette." + b.id else if (b.film) "b.palette.film" else "b.palette"
    private fun saved(b: Backdrop): GlassPalette { val own = GlassPalette.matching(b); val id = keep.get(key(b)) ?: own?.id ?: if (b.film) "sunset" else "ink"; return own?.takeIf { it.id == id } ?: (GlassPalette.builtIn + mine).firstOrNull { it.id == id } ?: own ?: GlassPalette.ink }
    /** The palette a background would have if you picked it now. */
    fun palette(b: Backdrop) = if (key(b) == key(backdrop)) palette else saved(b)
    fun pick(p: GlassPalette) { palette = p; keep.put(key(backdrop), p.id) }
    fun pick(b: Backdrop) { backdrop = b; keep.put("b.backdrop", b.id); palette = saved(b) }
    fun pick(m: Mode) { mode = m; keep.put("b.mode", m.name) }
    fun pick(e: Effect) { effect = e; keep.put("b.effect", e.name) }
    fun holidays(on: Boolean) { holidays = on; keep.put("b.holidays", "$on") }
    fun own(o: Own?) { own = o; keep.put("b.own", o?.let { json.encodeToString(Own.serializer(), it) }); if (o != null) pick(Backdrop.OWN) else if (backdrop == Backdrop.OWN) pick(Backdrop.INK) }
    private fun slot(dark: Boolean, b: Backdrop) = (if (b == Backdrop.OWN) 2 else 0) + if (dark) 1 else 0
    fun tune(dark: Boolean, b: Backdrop = backdrop) = tunes[slot(dark, b)]
    fun tune(dark: Boolean, t: Tune) { val i = slot(dark, backdrop); tunes[i] = t; keep.put(listOf("b.tune.light", "b.tune.dark", "b.tune.own.light", "b.tune.own.dark")[i], json.encodeToString(Tune.serializer(), t)) }
    /** The palettes the server has. */
    fun made(list: List<GlassPalette>) { mine = list; keep.put("b.palettes", json.encodeToString(ListSerializer(GlassPalette.serializer()), list)); palette = saved(backdrop) }
}
