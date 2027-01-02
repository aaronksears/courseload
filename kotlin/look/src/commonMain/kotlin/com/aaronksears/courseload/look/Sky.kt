package com.aaronksears.courseload.look

import kotlin.math.*

// The same as ios/Glass/Sky.swift.

/** The seasonal backgrounds: an evening sky (or a pale one, in light mode), two soft glows, and lights far out of focus that slowly brighten and dim. They have colors of their own, so each comes with a palette to match. */
class Sky(val dark: Half, val light: Half, /** The sheets over it in the dark, and the lighter color their rows lean toward. */ val deep: Int, val lift: Int) {
    /** Color, strength, where its middle is, and its size next to the window's longer side. */
    class Glow(val color: Int, val strength: Double, val x: Double, val y: Double, val size: Double = .6)
    class Half(val top: Int, val bottom: Int, val glows: List<Glow>, val lights: List<Int>)
    fun half(d: Boolean) = if (d) dark else light
    /** One light: where it is, its size, how strong, which color, how far out of focus, and how it brightens and dims. */
    class Lamp(val x: Double, val y: Double, val r: Double, val strength: Double, val color: Int, val blur: Double, val pace: Double, val start: Double)

    companion object {
        /** Hangs the lights for a window this size. The same size always gets the same ones. */
        fun lamps(b: Backdrop, w: Double, h: Double, dark: Boolean): List<Lamp> {
            var seed = 7L
            fun any(): Double { seed = seed * 16807 % 2147483647; return seed / 2147483647.0 }
            val q = min(w, h) / 800 * if (w < 600) 1.35 else 1.0; val out = ArrayList<Lamp>()
            fun add(x: Double, y: Double, r: Double, o: Double, soft: Boolean) {
                val v = any(); val c = if (v < .4) 0 else if (v < .7) 1 else if (v < .8) 2 else if (v < .92) 3 else 4; val pace = .25 + any() * .5
                out += Lamp(x, y, r * q, o * if (dark) 1.0 else 1.15, c, if (soft) .42 else .1, pace, any() * 2 * PI)
            }
            // Lights along the bottom, more of them at the sides.
            fun low(n: Int, k: Double) = repeat(n) {
                val v = any().pow(2.1); val x = any() * w * 1.04 - w * .02; val edge = abs(x / w - .5) * 2; val y = h * (1.03 - v * (.28 + .5 * edge * edge)); val big = any()
                val r = if (big < .6) 6 + any() * 10 else 20 + any() * 26; val o = ((if (big < .6) .55 else .2) * (1 - v * .6) + any() * .08) * k
                add(x, y, r, o, big > .6 && any() < .5)
            }
            // Light coming from the top right, thinning out across the page.
            fun corner(n: Int, k: Double, size: Double) = repeat(n) {
                val d = any().pow(1.3); val a = PI * (.5 + .5 * any()); val x = w * 1.02 + cos(a) * d * w * .62; val y = -h * .02 + sin(a) * d * h * .95; val big = any()
                add(x, y, (if (big < .5) 8 + any() * 10 else 22 + any() * 30) * size, (if (big < .5) .5 else .2) * (1 - d * .75) * k, big > .5 && any() < .6)
            }
            when (b) {
                Backdrop.STRINGS -> for (s in strings) { val n = max(5, ((s[2] - s[0]) * w / (s[7] * q)).roundToInt())
                    for (i in 0..n) { val u = i.toDouble() / n; add(w * (s[0] + (s[2] - s[0]) * u), h * (s[1] + (s[3] - s[1]) * u + s[4] * 4 * u * (1 - u)), s[5] * (.85 + any() * .3), s[6], s[5] > 20) } }
                Backdrop.VILLAGE -> low(90, 1.0); Backdrop.MOONLIGHT -> low(46, .75); Backdrop.SUMMER -> low(44, .6)
                Backdrop.MIDNIGHT -> { corner(46, .9, .8); repeat(70) { val x = any() * w; val y = any().pow(1.6) * h * .8; add(x, y, 1.2 + any() * 2.2, .25 + any() * .5, false) } }
                Backdrop.ROSE -> corner(30, .85, 1.25); Backdrop.CLOVER -> corner(44, .7, 1.15); Backdrop.BLOSSOM -> corner(40, if (dark) .6 else .9, 1.2); Backdrop.HARVEST -> corner(60, .9, 1.1)
                else -> {}
            }
            return out
        }
        // From, to, how far it sags, size, strength and the gap between lights.
        private val strings = listOf(doubleArrayOf(-.04, .02, .56, -.03, .15, 26.0, .2, 92.0), doubleArrayOf(.5, -.05, 1.05, .1, .2, 30.0, .22, 104.0), doubleArrayOf(-.03, -.02, .44, -.02, .085, 9.0, .72, 46.0), doubleArrayOf(.4, -.03, 1.03, .03, .14, 10.0, .75, 50.0))
    }
}

private typealias Half = Sky.Half
private typealias Glow = Sky.Glow
private val warm = listOf(0xFFB454, 0xFFCB7D, 0xFF8F3C, 0xF2544E, 0x3FC58F)
private val paleWarm = listOf(0xFFC26A, 0xFFD796, 0xFFAE66, 0xF47F76, 0x72C9A3)
internal val skies: Map<Backdrop, Sky> = mapOf(
    Backdrop.WINTER to Sky(dark = Half(top = 0x151827, bottom = 0x0E121B, glows = listOf(Glow(0x4A3470, 0.33, 0.1, 0.05), Glow(0x1C5270, 0.4, 0.95, 1.0)), lights = emptyList()),
        light = Half(top = 0xB3C3DC, bottom = 0xDAE3EF, glows = listOf(Glow(0xCFC8E8, 0.4, 0.1, 0.0), Glow(0xF2F7FF, 0.53, 1.0, 1.0)), lights = emptyList()), deep = 0x121726, lift = 0x6C7FA8),
    Backdrop.STRINGS to Sky(dark = Half(top = 0x15233F, bottom = 0x0A1322, glows = listOf(Glow(0x4A3A5E, 0.5, 0.6, -0.05), Glow(0x173F4A, 0.6, 1.0, 1.0)), lights = warm),
        light = Half(top = 0xAFC6DA, bottom = 0xEDF1F3, glows = listOf(Glow(0xFFEFD3, 0.9, 0.6, -0.05), Glow(0xC7DDDA, 0.7, 1.0, 1.0)), lights = paleWarm), deep = 0x101C33, lift = 0x6C86C0),
    Backdrop.VILLAGE to Sky(dark = Half(top = 0x0A1B30, bottom = 0x0B1826, glows = listOf(Glow(0x6B3D4A, 0.5, 0.5, 1.15), Glow(0x1B3F57, 0.6, 0.9, -0.05)), lights = warm),
        light = Half(top = 0xA8C3D8, bottom = 0xF3EEE4, glows = listOf(Glow(0xFFE2B0, 0.9, 0.5, 1.1), Glow(0xDCEAF0, 0.8, 0.9, -0.05)), lights = paleWarm), deep = 0x0B1C2D, lift = 0x6489A8),
    Backdrop.MIDNIGHT to Sky(dark = Half(top = 0x16183A, bottom = 0x080915, glows = listOf(Glow(0x4B3A7A, 0.55, 0.15, 0.0, 0.65), Glow(0x7A5A2A, 0.4, 0.9, 0.05, 0.55)), lights = listOf(0xFFD98A, 0xFFE9BE, 0xF5B95A, 0xE9E4FF, 0xC9B4FF)),
        light = Half(top = 0xC9CBE2, bottom = 0xF6F0E4, glows = listOf(Glow(0xFFEBC0, 0.9, 0.85, 0.0), Glow(0xD9D2EE, 0.8, 0.1, 0.1)), lights = listOf(0xF3C667, 0xF8DC9B, 0xE9B04C, 0xFFFFFF, 0xC3B2EA)), deep = 0x12142B, lift = 0x7A78B8),
    Backdrop.ROSE to Sky(dark = Half(top = 0x54163A, bottom = 0x220A1C, glows = listOf(Glow(0xC03A62, 0.55, 0.85, 0.0, 0.65), Glow(0x6A2A78, 0.5, 0.0, 1.0)), lights = listOf(0xFF6F91, 0xFF9DB0, 0xF2476F, 0xFFC2B5, 0xD96BC0)),
        light = Half(top = 0xF6C3CC, bottom = 0xFDEFEA, glows = listOf(Glow(0xFFE3D8, 0.9, 0.85, 0.0), Glow(0xE9B6DC, 0.6, 0.0, 1.0)), lights = listOf(0xF58CA4, 0xFBB3C0, 0xEE6C8C, 0xFFD3C4, 0xDE9AD2)), deep = 0x3A1027, lift = 0xC4587E),
    Backdrop.CLOVER to Sky(dark = Half(top = 0x0D4230, bottom = 0x051A16, glows = listOf(Glow(0x3E8F4A, 0.55, 0.85, -0.05, 0.65), Glow(0x0E5A5C, 0.5, 0.0, 1.0)), lights = listOf(0x5FCF7E, 0xA6E07A, 0x2FAE7A, 0xF2D36B, 0xCDEB9A)),
        light = Half(top = 0xA9DBB4, bottom = 0xF1F7E2, glows = listOf(Glow(0xF7F3BE, 0.9, 0.85, -0.05), Glow(0x8FD0B4, 0.6, 0.0, 1.0)), lights = listOf(0x79CF8D, 0xB5E08D, 0x52BD92, 0xF2D67A, 0xD8EDA8)), deep = 0x08291F, lift = 0x4FA36B),
    Backdrop.BLOSSOM to Sky(dark = Half(top = 0x2C2550, bottom = 0x16142A, glows = listOf(Glow(0x8A4A7A, 0.5, 0.85, 0.0, 0.65), Glow(0x2A6A6E, 0.45, 0.0, 1.0)), lights = listOf(0xFFB3CB, 0xFFD0DA, 0xC9B2F2, 0xFFE2A6, 0x9ADCC0)),
        light = Half(top = 0xCFC6F0, bottom = 0xFFF3E6, glows = listOf(Glow(0xFFD3DE, 0.9, 0.85, 0.0), Glow(0xBFE9D6, 0.8, 0.0, 1.0)), lights = listOf(0xFFB9CE, 0xFFFFFF, 0xCDB9F2, 0xFFE3A3, 0xA5E0C6)), deep = 0x231B3A, lift = 0x9A86C8),
    Backdrop.SUMMER to Sky(dark = Half(top = 0x0C1536, bottom = 0x131A3A, glows = listOf(Glow(0xB8434A, 0.5, 0.5, 1.2), Glow(0x27489A, 0.5, 0.1, -0.05, 0.65)), lights = listOf(0xFF6B66, 0xFFFFFF, 0x6FA0FF, 0xFFD9A0, 0xFF8F7A)),
        light = Half(top = 0x9DBBE6, bottom = 0xFBEFE8, glows = listOf(Glow(0xFFC9BE, 0.85, 0.5, 1.15), Glow(0xDCE8FA, 0.8, 0.9, -0.05)), lights = listOf(0xF4837E, 0xFFFFFF, 0x7FA6F0, 0xFFD9A0, 0xF7A293)), deep = 0x0D1938, lift = 0x5F7EC4),
    Backdrop.MOONLIGHT to Sky(dark = Half(top = 0x2A1745, bottom = 0x120A1C, glows = listOf(Glow(0xC4571A, 0.5, 0.5, 1.2), Glow(0x5A3A92, 0.55, 0.84, 0.1, 0.55)), lights = listOf(0xFF8A2A, 0xFFAA4A, 0xFF6A1F, 0xB07AF0, 0xFFC57A)),
        light = Half(top = 0xB9A6D8, bottom = 0xFBE3CC, glows = listOf(Glow(0xFFB879, 0.8, 0.5, 1.15), Glow(0xE4D8F4, 0.9, 0.84, 0.1, 0.5)), lights = listOf(0xF79A4A, 0xFFBE7A, 0xF28038, 0xB592E6, 0xFFD79E)), deep = 0x1E1230, lift = 0x7D5AA8),
    Backdrop.HARVEST to Sky(dark = Half(top = 0x4A2110, bottom = 0x1C0D09, glows = listOf(Glow(0xD9822B, 0.6, 0.88, 0.0, 0.7), Glow(0x7A2A22, 0.55, 0.0, 1.0)), lights = listOf(0xFFB347, 0xFFD07A, 0xF0812E, 0xE2583A, 0xE8C25A)),
        light = Half(top = 0xF3C88B, bottom = 0xFDF3E0, glows = listOf(Glow(0xFFEBB8, 0.95, 0.88, 0.0, 0.65), Glow(0xE9A07A, 0.55, 0.0, 1.0)), lights = listOf(0xFFBE5C, 0xFFDB94, 0xF3974C, 0xE97F5C, 0xEBCB6C)), deep = 0x33180D, lift = 0xB0693A),
    )
