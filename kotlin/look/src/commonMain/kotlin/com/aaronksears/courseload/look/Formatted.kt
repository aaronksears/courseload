package com.aaronksears.courseload.look

import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.aaronksears.courseload.core.NoteText

/** A summary, a study guide or an explanation: laid out like a note, tables and formulas too. `tap` gets a link first, and says if it dealt with it. */
@Composable fun Formatted(text: String, modifier: Modifier = Modifier, tap: ((String) -> Boolean)? = null) { val blocks = remember(text) { NoteText.blocks(text) }; val say by rememberUpdatedState(tap); val on: ((String) -> Boolean)? = remember(tap != null) { if (tap == null) null else { u -> say?.invoke(u) ?: false } }
    CompositionLocalProvider(LocalTap provides on) { Column(modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) { blocks.forEachIndexed { i, b -> if (b is NoteText.Block.Heading) NoteWords(b.text, Modifier.padding(top = 6.dp).semantics { heading() }, if (b.level == 1) 21.0 else if (b.level == 2) 18.0 else 16.0, 700, title = true) else Piece(b, i == 0, null) } } }
}
