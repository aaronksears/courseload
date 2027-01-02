import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.*
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.core.MathText
import com.aaronksears.courseload.look.*
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.Test
import java.io.File

class NoteTest {
    private val fonts = faces(File("fonts").takeIf { it.exists() } ?: File("../kotlin/look/fonts"))
    private val note = """
        # Eigenvalues
        For a matrix ${'$'}A${'$'} we look for ${'$'}A\vec{v} = \lambda \vec{v}${'$'}, with **bold**, *slanted*, ~~gone~~, `code` and [a link](https://example.com).
        ${'$'}${'$'}x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}${'$'}${'$'}
        - [x] Read ==chapter 5==
        - [ ] Do <mark style="background: #BBFABBA6;">problem set 4</mark>
          - with ${'$'}\begin{bmatrix} 2 & 1 \\ 0 & 3 \end{bmatrix}${'$'}
        1. First ${'$'}\sum_{i=1}^{n} x_i^2${'$'}
        2. Then ${'$'}\int_0^1 \left(\frac{x}{2}\right)^3 dx${'$'}

        > [!tip] On the exam
        > Know *this*.

        | Word | Meaning |
        |--|--|
        | det | ${'$'}ad - bc${'$'} |

        ```
        let x = 1
        ```
    """.trimIndent()
    /** Draws a note, for looking at: build/note-light.png and note-dark.png. */
    @OptIn(ExperimentalComposeUiApi::class)
    @Test fun `a note with everything in it is drawn`() { for (dark in listOf(false, true)) { val h = Hues(dark, GlassPalette.builtIn.first())
        val s = ImageComposeScene(800, 1900, Density(2f)) { CompositionLocalProvider(LocalHues provides h, LocalFaces provides fonts, LocalStill provides true) { Box(Modifier.fillMaxSize().background(h.solid).padding(18.dp)) { NoteView(note) {} } } }
        try { val b = s.render().encodeToData()!!.bytes; assertTrue(b.size > 20_000); File("build").mkdirs(); File("build/note-${if (dark) "dark" else "light"}.png").writeBytes(b) } finally { s.close() } } }
    @Test fun `every formula character is in the font`() { val blank = fonts.math.measure("\uE123", 100f, false); val missing = "𝛼𝜔ΓΩ∞∂∇ℏ∅∀∃¬∠∘′…⋯⋮⋱⊤⊥△□✓†×⋅÷±∓∗⋆∩∪∖∧∨⊕⊗≤≥≠≈≡∼≃≅∝≪≫∈∉∋⊂⊃⊆⊇∥∣→←↔⇒⇐⇔↦⟶⇌∴∵⊢⊨⟨⟩⌊⌋⌈⌉∑∏∐⋃⋂∫∬∭∮ℂℍℕℙℚℝℤ𝐴𝑧ℎ−‖".let { s -> s.codePoints().toArray().map { String(Character.toChars(it)) } }.filter { val m = fonts.math.measure(it, 100f, false); m.w == blank.w && m.up == blank.up && m.down == blank.down }; assertEquals(emptyList<String>(), missing) }
}
