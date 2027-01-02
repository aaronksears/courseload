import androidx.compose.foundation.layout.*
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.aaronksears.courseload.look.*
import org.jetbrains.skia.Bitmap
import org.jetbrains.skia.EncodedImageFormat
import kotlin.test.*

/** Every background is drawn, in light and dark. Set LOOK_PICTURES to a folder to keep the pictures. */
class SceneTest {
    @Test fun `every background draws something in light and dark`() {
        val out = System.getenv("LOOK_PICTURES")
        for (dark in listOf(false, true)) for (b in Backdrop.entries.filter { it != Backdrop.OWN }) {
            val p = GlassPalette.matching(b) ?: GlassPalette.builtIn.first { it.id == if (b.film) "sunset" else "ink" }
            val s = ImageComposeScene(390, 844, Density(1f)) { Box(Modifier.size(390.dp, 844.dp)) { Scene(Inks.make(dark, if (dark) TimeOfDay.NIGHT else TimeOfDay.AFTERNOON, p), b, Tune(), false) } }
            val image = s.render(); val bits = Bitmap.makeFromImage(image); val seen = HashSet<Int>()
            for (y in 0 until 844 step 12) for (x in 0 until 390 step 12) { val c = bits.getColor(x, y); assertEquals(255, c ushr 24, "${b.id} has a hole at $x,$y"); seen += c }
            if (b != Backdrop.BLANK) assertTrue(seen.size > 12, "${b.id} ${if (dark) "dark" else "light"} is flat: ${seen.size}")
            out?.let { java.io.File(it, "${b.id}-${if (dark) "dark" else "light"}.png").writeBytes(image.encodeToData(EncodedImageFormat.PNG)!!.bytes) }; s.close()
        }
    }
}
