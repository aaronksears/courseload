package com.aaronksears.courseload

import com.aaronksears.courseload.core.json
import com.aaronksears.courseload.frost.Found
import com.aaronksears.courseload.frost.Made
import com.aaronksears.courseload.look.GlassPalette
import org.junit.Assert.assertEquals
import org.junit.Test

/** The app's own kinds of reply can be read and written, which needs the serialization plugin on this module too. */
class RepliesTest {
    @Test fun palettes() { val m = Made(listOf(GlassPalette("a", "Honey", "#8A6412", List(5) { "#A9C6F7" }))); assertEquals(m, json.decodeFromString<Made>(json.encodeToString(m))) }
    @Test fun search() { assertEquals("x", json.decodeFromString<Found>("""{"assignments":[{"id":"x","title":"Lab"}],"lectures":[],"notes":[]}""").assignments.single().id) }
}
