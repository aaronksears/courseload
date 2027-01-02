package com.aaronksears.courseload.look

import androidx.compose.runtime.*
import androidx.compose.ui.graphics.Color
import com.aaronksears.courseload.core.Klass
import com.aaronksears.courseload.core.json
import kotlinx.serialization.builtins.ListSerializer

fun rgb(v: Int, alpha: Float = 1f) = Color(0xFF000000.toInt() or v).copy(alpha = alpha)

/** The colors on screen now. */
@Immutable class Hues(val dark: Boolean, val palette: GlassPalette) {
    val accent = rgb(if (dark) palette.accents.second else palette.accents.first)
    val onAccent = if (dark) rgb(0x15183A) else Color.White
    val ink = rgb(if (dark) 0xECEDF6 else 0x20233A)
    val quiet = rgb(if (dark) 0xB6BAD0 else 0x4A4E66)
    /** Overdue, and things that went wrong. */
    val late = rgb(if (dark) 0xFF9C92 else 0xA62F2B)
    val line = if (dark) Color.White.copy(.08f) else rgb(0x20233A, .08f)
    /** Behind one row, and behind groups of rows. */
    val row = if (dark) rgb(0x262938, .95f) else Color.White.copy(.95f)
    val sheet = if (dark) rgb(0x191B28, .62f) else Color.White.copy(.62f)
    val solid = if (dark) rgb(0x262938) else Color.White
    /** What sheets that come up from the bottom are made of. */
    val page = if (dark) rgb(0x1B1D2A) else rgb(0xF3F4FA)
    // Frost: what this app has where the iPhone has glass.
    val frost = if (dark) listOf(rgb(0x3A3F58, .98f), rgb(0x2A2D40, .98f)) else listOf(Color.White.copy(.98f), rgb(0xF3F5FC, .98f))
    val edge = if (dark) listOf(Color.White.copy(.30f), Color.White.copy(.07f)) else listOf(Color.White, rgb(0x8D97C4, .30f))
    val track = if (dark) Color.White.copy(.09f) else rgb(0x20233A, .08f)
    val thumb = if (dark) rgb(0x5A6080) else Color.White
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

/** Which palette and background this device uses, and the palettes you've made, which every device shares. */
@Stable class LookStore(private val keep: Keep) {
    var mine by mutableStateOf(keep.get("b.palettes")?.let { runCatching { json.decodeFromString(ListSerializer(GlassPalette.serializer()), it) }.getOrNull() }.orEmpty()); private set
    var palette by mutableStateOf(find(keep.get("b.palette"))); private set
    var backdrop by mutableStateOf(Backdrop.entries.firstOrNull { it.id == keep.get("b.backdrop") } ?: Backdrop.INK); private set
    var mode by mutableStateOf(Mode.entries.firstOrNull { it.name == keep.get("b.mode") } ?: Mode.AUTO); private set
    private val tunes = mutableStateListOf(tune("b.tune.light"), tune("b.tune.dark"))
    val all get() = GlassPalette.builtIn + mine

    private fun tune(key: String) = keep.get(key)?.let { runCatching { json.decodeFromString(Tune.serializer(), it) }.getOrNull() } ?: Tune()
    private fun find(id: String?) = (GlassPalette.builtIn + mine).firstOrNull { it.id == id } ?: GlassPalette.ink
    fun pick(p: GlassPalette) { palette = p; keep.put("b.palette", p.id) }
    fun pick(b: Backdrop) { backdrop = b; keep.put("b.backdrop", b.id) }
    fun pick(m: Mode) { mode = m; keep.put("b.mode", m.name) }
    fun tune(dark: Boolean) = tunes[if (dark) 1 else 0]
    fun tune(dark: Boolean, t: Tune) { tunes[if (dark) 1 else 0] = t; keep.put(if (dark) "b.tune.dark" else "b.tune.light", json.encodeToString(Tune.serializer(), t)) }
    /** The palettes the server has. */
    fun made(list: List<GlassPalette>) { mine = list; keep.put("b.palettes", json.encodeToString(ListSerializer(GlassPalette.serializer()), list)); palette = find(keep.get("b.palette")) }
}
