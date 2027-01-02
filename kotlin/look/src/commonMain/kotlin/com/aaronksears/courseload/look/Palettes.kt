package com.aaronksears.courseload.look

import kotlinx.serialization.Serializable
import kotlin.math.*

// The same palettes and rules as ios/Glass/Look.swift and Ink.swift. Colors are 0xRRGGBB numbers here.

/** The color of buttons and links, and the five shapes behind everything. Light, dark and each time of day are worked out from these. */
@Serializable data class GlassPalette(val id: String, val name: String, val accent: String, val shapes: List<String>) {
    /** For light and for dark. */
    val accents: Pair<Int, Int> get() = when { id == "ink" -> 0x4353C4 to 0x9FACFF; id == "winter" || Backdrop.of(id)?.sky == null -> Shade.accent(accent); else -> Shade.accent(accent).first to 0xFBE3C6 } // the seasonal ones are warm white in the dark, like their lights
    companion object {
        /** The palette each seasonal background comes with. It's offered only while that background is on. */
        fun matching(b: Backdrop): GlassPalette? { val lights = (b.sky ?: return null).light.lights
            val accent = when (b) { Backdrop.WINTER -> "#3D62A8"; Backdrop.MIDNIGHT -> "#8A6412"; Backdrop.ROSE -> "#B62A58"; Backdrop.CLOVER -> "#1F7A45"; Backdrop.BLOSSOM -> "#7A4FA8"; Backdrop.MOONLIGHT -> "#B4500F"; Backdrop.HARVEST -> "#A3481A"; else -> "#B3263A" }
            return GlassPalette(b.id, b.label, accent, lights.map(Shade::hex).ifEmpty { listOf("#A9C6F7", "#C9D8F2", "#CFC8E8", "#BFD0EE", "#B3C3DC") }) }
        private fun p(id: String, accent: String, vararg s: String) = GlassPalette(id, id.replaceFirstChar { it.uppercase() }, accent, s.toList())
        /** Drawn from its own hand-picked colors (Inks.pick); these are for its picture. */
        val ink = GlassPalette("ink", "Soft ink", "#4353C4", listOf("#A9C6F7", "#F9B9AE", "#FBDD80", "#A0DCC0", "#C9B2F2"))
        val builtIn = listOf(
            ink, p("tide", "#1F6F8B", "#8CC7E8", "#8FDCCF", "#B9D3F5", "#7FC4D6", "#C3E6D8"), p("meadow", "#3E7347", "#A9D8A0", "#F3E08E", "#8FD0B8", "#CFE39A", "#A8D5DE"),
            p("ember", "#A8483A", "#F7B39B", "#F6CF8B", "#EFA5AE", "#F9C3A4", "#D9B3DC"), p("orchid", "#8A4594", "#D8B0EC", "#F3AFCF", "#B7B8F4", "#EBBBE0", "#A9CBF3"),
            p("slate", "#4B5D75", "#C3CDD9", "#D5D3DC", "#B8C8D3", "#D9D8D3", "#C6CADB"), p("sunset", "#B8401C", "#F890C0", "#F7A25C", "#F0A0E4", "#FBC9BC", "#A9AAF0"),
            p("dusk", "#5A3FAE", "#A58BE6", "#F79A8E", "#FBBB8C", "#E3B4DC", "#9CA6EC"), p("lagoon", "#12666C", "#8CC4F2", "#8FE0B8", "#7ADCCB", "#BCE6D2", "#93B4EE"),
            p("orchard", "#A13A26", "#F9B23C", "#F58E74", "#F6D98A", "#F2B79A", "#DB9CC4"), p("smoke", "#4B5170", "#C2C4CE", "#D4CFD8", "#B6BACA", "#DEDDDF", "#C9C6D2"),
        )
    }
}

/** The palettes made for the film backgrounds, light and then dark: paper, halo, line, deep, ember, hot, core, far. */
private val film = mapOf(
    "sunset" to (listOf(0xF6EBE6, 0xFBD5D6, 0x4A4DB8, 0x35302F, 0x8A4632, 0xF7842C, 0xF890C0, 0xF08BE0) to listOf(0x0D0C10, 0x241425, 0x3A3FAE, 0x0B0A0D, 0x6E2F22, 0xF47A22, 0xEE6F96, 0xA878E0)),
    "dusk" to (listOf(0xF1EDF6, 0xE6D3EE, 0x2F3F9E, 0x241D33, 0x6B2C5C, 0xF26F6A, 0xFBA36B, 0xA58BE6) to listOf(0x0B0A12, 0x1A1430, 0x2B3C96, 0x09080E, 0x4E1E4E, 0xEE6A62, 0xF99A55, 0x8F86E8)),
    "lagoon" to (listOf(0xEEF2EE, 0xD2ECE6, 0x1F4FA8, 0x15242E, 0x14606A, 0x1FAE9E, 0x8FE0B8, 0x8CC4F2) to listOf(0x080D10, 0x0C2226, 0x20509E, 0x070B0D, 0x0F4A52, 0x1C9F92, 0x74CFA8, 0x6AA6E0)),
    "orchard" to (listOf(0xF5EFE2, 0xF6DDC4, 0x8A2F6A, 0x33232C, 0x8C3A2C, 0xEE5A3C, 0xF9B23C, 0xF6D98A) to listOf(0x0F0B0A, 0x2A1418, 0x7C2A62, 0x0C0909, 0x682A20, 0xE4502F, 0xF0A432, 0xD98A5A)),
    "smoke" to (listOf(0xF1F0EE, 0xDFE0E6, 0x5A6688, 0x2B2C31, 0x54525A, 0x8E8B94, 0xC2BCC6, 0xD9D6E0) to listOf(0x0C0C0E, 0x1A1B20, 0x46506C, 0x0A0A0B, 0x38373D, 0x77747D, 0xA59FAB, 0x8D90A4)),
)

/** Changing a color without changing how it feels. */
object Shade {
    fun number(hex: String?): Int = hex.orEmpty().trim('#', ' ').toIntOrNull(16) ?: 0x7A7F9A
    fun hex(c: Int) = "#" + c.toString(16).uppercase().padStart(6, '0')
    private fun part(c: Int, s: Int) = (c shr s and 255) / 255.0
    private fun byte(v: Double) = (v.coerceIn(0.0, 1.0) * 255).roundToInt()
    private fun join(r: Double, g: Double, b: Double) = byte(r) shl 16 or (byte(g) shl 8) or byte(b)
    private fun linear(x: Double) = if (x <= 0.04045) x / 12.92 else ((x + 0.055) / 1.055).pow(2.4)
    fun light(c: Int) = 0.2126 * linear(part(c, 16)) + 0.7152 * linear(part(c, 8)) + 0.0722 * linear(part(c, 0))
    fun ratio(a: Int, b: Int): Double { val x = light(a); val y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
    fun mix(a: Int, b: Int, t: Double): Int { fun m(s: Int): Double { return part(a, s) * (1 - t) + part(b, s) * t }; return join(m(16), m(8), m(0)) }
    /** Moves a color toward black or white just until it reads on everything in `on`. */
    fun until(c: Int, end: Int, on: List<Int>, least: Double) = (0..50).map { mix(c, end, it * 0.02) }.firstOrNull { n -> on.all { ratio(n, it) >= least } } ?: end

    fun hsb(c: Int): Triple<Double, Double, Double> {
        val r = part(c, 16); val g = part(c, 8); val b = part(c, 0); val hi = maxOf(r, g, b); val d = hi - minOf(r, g, b)
        val h = when { d == 0.0 -> 0.0; hi == r -> (g - b) / d; hi == g -> 2 + (b - r) / d; else -> 4 + (r - g) / d } / 6
        return Triple(if (h < 0) h + 1 else h, if (hi == 0.0) 0.0 else d / hi, hi)
    }
    fun from(h: Double, s: Double, b: Double): Int {
        val x = (h + 2) % 1 * 6; fun f(n: Double): Double { val k = (n + x) % 6; return b - b * s * max(0.0, minOf(k, 4 - k, 1.0)) }
        return join(f(5.0), f(3.0), f(1.0))
    }

    /** Spaced the way eyes see colors (OKLCH). `l` is how light, `c` how strong, `h` the hue as a turn. Too strong for a screen, it's weakened until it fits. */
    fun even(l: Double, c: Double, h: Double): Int {
        fun rgb(c: Double): List<Double> {
            val a = c * cos(h * 2 * PI); val b = c * sin(h * 2 * PI)
            val x = (l + 0.3963377774 * a + 0.2158037573 * b).pow(3); val y = (l - 0.1055613458 * a - 0.0638541728 * b).pow(3); val z = (l - 0.0894841775 * a - 1.2914855480 * b).pow(3)
            return listOf(4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z, -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z, -0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z)
        }
        fun fits(v: List<Double>) = v.all { it in -0.0005..1.0005 }
        var v = rgb(c)
        if (!fits(v)) { var lo = 0.0; var hi = c; repeat(12) { val m = (lo + hi) / 2; if (fits(rgb(m))) lo = m else hi = m }; v = rgb(lo) }
        val (r, g, b) = v.map { val x = it.coerceIn(0.0, 1.0); if (x <= 0.0031308) 12.92 * x else 1.055 * x.pow(1 / 2.4) - 0.055 }
        return join(r, g, b)
    }
    fun evenly(c: Int): Triple<Double, Double, Double> {
        val r = linear(part(c, 16)); val g = linear(part(c, 8)); val b = linear(part(c, 0))
        val x = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b); val y = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b); val z = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        val a = 1.9779984951 * x - 2.4285922050 * y + 0.4505937099 * z; val k = 0.0259040371 * x + 0.7827717662 * y - 0.8086757660 * z; val h = atan2(k, a) / (2 * PI)
        return Triple(0.2104542553 * x + 0.7936177850 * y - 0.0040720468 * z, hypot(a, k), if (h < 0) h + 1 else h)
    }

    /** A class's icon: a pale tile with its icon in a deep shade of the same color, or the other way around in the dark. Lighter and darker colors stay a little apart. */
    fun tile(hex: String?, dark: Boolean): Pair<Int, Int> {
        val (l, c, h) = evenly(number(hex)); val apart = ((l - 0.58) * 0.3).coerceIn(-0.03, 0.03)
        return if (dark) even(0.40 + apart, min(0.05, c * 0.5), h) to even(0.88, min(0.055, c * 0.55), h) else even(0.845 + apart, min(0.055, c * 0.55), h) to even(0.40, min(0.075, c * 0.75), h)
    }
    /** A color picked for the icon alone is shown just as it was picked, with the icon in whatever shade of it reads. */
    fun tile(own: String): Pair<Int, Int> { val c = number(own); return c to until(c, if (light(c) > 0.18) 0 else 0xFFFFFF, listOf(c), 4.6) }
    /** Buttons and links: dark enough on white, light enough on the dark sheets, whatever was picked. */
    fun accent(hex: String): Pair<Int, Int> { val c = number(hex); return until(c, 0, listOf(0xFFFFFF, 0xF4F5F9), 5.4) to until(c, 0xFFFFFF, listOf(0x1F2130, 0x262938), 7.0) }
    fun pill(accent: Int, dark: Boolean) = (if (dark) listOf(0x3A3F58, 0x262938) else listOf(0xF3F5FC, 0xFFFFFF)).map { mix(it, accent, if (dark) .20 else .11) }
    fun chosen(accent: Int, dark: Boolean) = until(accent, if (dark) 0xFFFFFF else 0, pill(accent, dark), 4.6)
    /** The film backgrounds' eight colors. Five palettes have hand-picked ones; the rest get theirs from their own shapes, much stronger, with a deep version of the button color for the line. A class lends its color to the two brightest. */
    fun film(p: GlassPalette, dark: Boolean, classColor: String? = null): List<Int> {
        fun strong(c: Int, l: Double): Int { val (_, s, h) = evenly(c); return even(l, min(.18, s * 2.4), h) }
        val out = (film[p.id]?.let { if (dark) it.second else it.first } ?: run {
            val s = (p.shapes + List(5) { "#C6CADB" }).take(5).map(::number); val (_, c, h) = evenly(number(p.accent)); val line = even(if (dark) .44 else .47, min(.17, c * 1.2), h); val hot = strong(s[1], if (dark) .69 else .73)
            val paper = if (dark) mix(0x0B0B0F, line, .04) else mix(0xF6F5F6, s[0], .10); val deep = if (dark) 0x09090D else mix(0x26262C, line, .10)
            listOf(paper, if (dark) mix(paper, line, .18) else mix(paper, s[1], .55), line, deep, mix(deep, hot, if (dark) .38 else .45), hot, strong(s[4], if (dark) .73 else .80), strong(s[0], if (dark) .68 else .78))
        }).toMutableList()
        if (classColor != null) { val c = strong(number(classColor), if (dark) .70 else .78); out[6] = c; out[7] = mix(out[7], c, .6) }
        return out
    }
    /** A class's color for rings, dots and bars. In the dark, deep colors are lightened until they show on a row. */
    fun tint(hex: String?, dark: Boolean): Int { val c = number(hex); return if (dark) until(c, 0xFFFFFF, listOf(0x262938), 3.1) else c }
}

enum class TimeOfDay { MORNING, AFTERNOON, EVENING, NIGHT; companion object { fun at(hour: Int) = when (hour) { in 5..11 -> MORNING; in 12..16 -> AFTERNOON; in 17..20 -> EVENING; else -> NIGHT } } }

/** The background's paper and its five shapes, and the eight stronger colors of the film backgrounds. */
data class Inks(val paper: Int, val shapes: List<Int>, val dark: Boolean, val film: List<Int>) {
    /** One shape's color with the Color slider applied, still readable. */
    fun shown(i: Int, t: Tune): Int {
        val c = shapes[i]; val up = (t.color - 0.5) * 2
        if (abs(up) < 0.01) return c
        if (up < 0) return readable(Shade.mix(c, paper, -up * 0.75), dark)
        val (l, s, h) = Shade.evenly(c); return readable(Shade.even(l, s * (1 + up * 0.7), h), dark)
    }

    companion object {
        fun make(dark: Boolean, time: TimeOfDay, palette: GlassPalette, classColor: String? = null): Inks {
            val (paper, shapes) = pick(dark, time, palette)
            val all = shapes.toMutableList()
            // A class tints two of the five shapes. All five at once made opening one feel like another app.
            if (classColor != null) { val (a, b) = family(classColor, dark); all[1] = a; all[4] = b }
            return Inks(paper, all.map { readable(it, dark) }, dark, Shade.film(palette, dark, classColor))
        }
        /** Moves a shape toward white, or black in dark mode, just until the quietest text reads on it at 4.5 to 1. */
        private fun readable(c: Int, dark: Boolean) = Shade.until(c, if (dark) 0 else 0xFFFFFF, listOf(if (dark) 0xB6BAD0 else 0x4A4E66), 4.55)

        private fun pick(dark: Boolean, time: TimeOfDay, p: GlassPalette): Pair<Int, List<Int>> = if (p.id != "ink") shades(p, dark, time) else when (time) {
            TimeOfDay.MORNING -> if (dark) 0x15161F to listOf(0x2C4F8C, 0x84473F, 0x5E4660, 0x2A6454, 0x4E3F86) else 0xF7F6F6 to listOf(0xBAD3F8, 0xFBC8B0, 0xFCE497, 0xB6E3CC, 0xD9C6F3)
            TimeOfDay.AFTERNOON -> if (dark) 0x14151F to listOf(0x29488A, 0x7F3E44, 0x563A66, 0x235C4C, 0x483882) else 0xF4F5F9 to listOf(0xA9C6F7, 0xF9B9AE, 0xFBDD80, 0xA0DCC0, 0xC9B2F2)
            TimeOfDay.EVENING -> if (dark) 0x15131E to listOf(0x38397F, 0x823D42, 0x70394E, 0x69365A, 0x4B3580) else 0xF7F3F6 to listOf(0xB9B8F3, 0xF7AE9F, 0xF9CB86, 0xE6B2CF, 0xC5ABEE)
            TimeOfDay.NIGHT -> if (dark) 0x10121B to listOf(0x22376E, 0x40306A, 0x24405F, 0x1C4A52, 0x352F70) else 0xEEF0F7 to listOf(0xA3B4EC, 0xCDB6E6, 0xBFD0EE, 0xA9D2DA, 0xB6AEEB)
        }
        /** A palette's shapes at one time of day: paler in the morning, rosier in the evening, bluer and quieter at night. */
        private fun shades(p: GlassPalette, dark: Boolean, time: TimeOfDay): Pair<Int, List<Int>> {
            val shapes = (p.shapes + List(5) { "#C6CADB" }).take(5).mapIndexed { i, hex ->
                var (h, s, b) = Shade.hsb(Shade.number(hex))
                if (s < 0.03) s = 0.0
                if (dark) {
                    // Dark yellow and orange turn to brown, so warm shapes glow wine and rose instead.
                    if (s > 0 && h >= 0.03 && h < 0.19) h = 0.97 - (h - 0.03) * 0.6
                    s = min(0.56, s * 1.7); b = listOf(0.52, 0.46, 0.42, 0.40, 0.48)[i] * when (time) { TimeOfDay.NIGHT -> 0.8; TimeOfDay.EVENING -> 0.93; else -> 1.0 }
                } else { s = min(0.44, s) * when (time) { TimeOfDay.MORNING -> 0.8; TimeOfDay.NIGHT -> 0.72; else -> 1.0 }; b = max(0.9, b) }
                val c = Shade.from(h, s, b)
                when { s == 0.0 -> c; time == TimeOfDay.EVENING -> Shade.mix(c, if (dark) 0x7A3850 else 0xF2AFC0, 0.16); time == TimeOfDay.NIGHT -> Shade.mix(c, if (dark) 0x22376E else 0xAEBBEA, 0.2); else -> c }
            }
            val night = time == TimeOfDay.NIGHT
            return Shade.mix(if (dark) (if (night) 0x10121B else 0x15161F) else if (night) 0xEEF0F7 else 0xF6F6F8, shapes[0], if (dark) 0.06 else 0.08) to shapes
        }
        /** A class color and its neighbor on the color wheel, at a strength that suits the background whatever was picked. A gray class stays gray. */
        private fun family(hex: String, dark: Boolean): Pair<Int, Int> {
            val (own, strong, _) = Shade.hsb(Shade.tint(hex, dark))
            val (a, b) = if (dark && (own < 0.07 || own > 0.95)) 0.95 to 0.75 else if (dark && own < 0.2) 0.11 to 0.83 else own to own + 0.05
            val s = if (strong < 0.12) 0.05 else if (dark) 0.54 else 0.25
            return Shade.from(a, s, if (dark) 0.42 else 0.97) to Shade.from(b, s, if (dark) 0.37 else 0.96)
        }
    }
}

/** What moves behind everything. Most take their colors from the palette, so any of them goes with any palette. */
enum class Backdrop(val label: String) {
    INK("Soft Shapes"), EDGE("Edge"), BEND("Bend"), COVE("Cove"), RISE("Rise"), SWELL("Swell"), DUNES("Dunes"), DRIFT("Drift"), FLARE("Flare"), VEIL("Veil"), GLOW("Glow"), PRISM("Prism"), MAP("Map"),
    WINTER("Winter"), STRINGS("String Lights"), VILLAGE("Village Lights"), MIDNIGHT("Midnight"), ROSE("Rose"), CLOVER("Clover"), BLOSSOM("Blossom"), SUMMER("Summer Night"), MOONLIGHT("Moonlight"), HARVEST("Harvest"), PLAIN("Still"), BLANK("Blank"), OWN("Your Own");
    /** What the iPhone and Mac call it. */
    val id = name.lowercase()
    /** Film gradients: strong color, real black and grain. */
    val film get() = this in EDGE..VEIL
    /** The seasonal ones, with colors of their own. */
    val sky get() = skies[this]
    /** Worked out pixel by pixel, which older phones can't do. */
    val drawn get() = this in EDGE..HARVEST
    val moves get() = this != PLAIN && this != BLANK && this != OWN
    val christmas get() = this == STRINGS || this == VILLAGE
    /** Strong enough that titles and controls need a calmer patch behind them. */
    val strong get() = film || sky != null || this == OWN
    companion object { fun of(id: String?) = entries.firstOrNull { it.id == id } }
}
/** The sliders, from 0 to 1. Light and dark each keep their own. */
@Serializable data class Tune(val opacity: Double = 1.0, val color: Double = 0.5, val softness: Double = 0.45, val grain: Double = 0.5, val speed: Double = 0.4) {
    /** Your own picture starts sharp, and a little pale so words read over it. */
    companion object { val own = Tune(opacity = .8, softness = .0); fun start(b: Backdrop) = if (b == Backdrop.OWN) own else Tune() }
}
