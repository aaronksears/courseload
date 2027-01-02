import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toComposeImageBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.unit.dp
import com.aaronksears.courseload.core.ClassIcon
import com.aaronksears.courseload.look.*
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class LookTest {
    /** The plus once sat a tenth of its size too low. */
    @Test fun iconsSitInTheMiddle() {
        val f = faces(java.io.File("fonts"))
        for (name in listOf("add", "close", "pause")) for (fill in listOf(false, true)) {
            val scene = ImageComposeScene(100, 100) { CompositionLocalProvider(LocalFaces provides f) { Symbol(name, 100.dp, Color.Black, fill) } }
            val px = try { scene.render().toComposeImageBitmap().toPixelMap() } finally { scene.close() }
            val rows = (0 until 100).filter { y -> (0 until 100).any { x -> px[x, y].alpha > .5f } }; val cols = (0 until 100).filter { x -> (0 until 100).any { y -> px[x, y].alpha > .5f } }
            assertEquals(49.5, (rows.first() + rows.last()) / 2.0, 1.5, "$name up and down, filled $fill"); assertEquals(49.5, (cols.first() + cols.last()) / 2.0, 1.5, "$name sideways, filled $fill")
        }
    }

    @Test fun everyClassIconIsInTheFont() = ClassIcon.all.forEach { assertTrue(hasSymbol(it.symbol), it.symbol) }

    /** The same answers as ios/Glass/Look.swift. */
    @Test fun colorsRoundTrip() { for (c in listOf(0x4353C4, 0xF9B9AE, 0x20233A, 0xFFFFFF, 0x000000, 0x808080, 0xC4952F)) { val (h, s, b) = Shade.hsb(c); assertEquals(c, Shade.from(h, s, b)) } }

    @Test fun wordsReadInEveryPalette() {
        for (p in GlassPalette.builtIn) for (dark in listOf(false, true)) {
            val accent = if (dark) p.accents.second else p.accents.first
            assertTrue(Shade.ratio(accent, if (dark) 0x262938 else 0xFFFFFF) >= 4.5, "${p.name} links"); assertTrue(Shade.ratio(accent, if (dark) 0x15183A else 0xFFFFFF) >= 4.5, "${p.name} button")
            val word = Shade.chosen(accent, dark); Shade.pill(accent, dark).forEach { assertTrue(Shade.ratio(word, it) >= 4.5, "${p.name} tab, dark $dark") }
            // Words on the Frost bars, at the lighter end of the bar in the dark.
            val bar = if (dark) 0x3A3F58 else 0xF3F5FC
            for (c in if (dark) listOf(accent, 0xECEDF6, 0xB6BAD0, 0xFF9C92) else listOf(accent, 0x20233A, 0x4A4E66, 0xA62F2B)) assertTrue(Shade.ratio(c, bar) >= 4.5, "${p.name} on Frost, dark $dark: ${Shade.hex(c)} ${Shade.ratio(c, bar)}")
            for (t in TimeOfDay.entries) for (k in listOf(null, "#C4952F", "#85608F", "#111111", "#FFFFFF")) for (s in listOf(0.0, .5, 1.0)) { val i = Inks.make(dark, t, p, k); i.shapes.indices.forEach { n -> assertTrue(Shade.ratio(i.shown(n, Tune(color = s)), if (dark) 0xB6BAD0 else 0x4A4E66) >= 4.5, "${p.name} $t shape $n") } }
        }
    }
    @Test fun classTilesRead() { for (c in listOf("#4F7088", "#C4952F", "#2D6E6A", "#B5603E", "#85608F", "#FFEE00", "#000000", "#FFFFFF")) { for (d in listOf(false, true)) Shade.tile(c, d).let { assertTrue(Shade.ratio(it.first, it.second) >= 4.5, "$c $d") }; Shade.tile(c).let { assertTrue(Shade.ratio(it.first, it.second) >= 4.5, c) } } }
}
