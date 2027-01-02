package com.aaronksears.courseload.core

import org.junit.Assert.*
import org.junit.Test

class LecturesTest {
    private fun part(id: String, sec: Double, gone: Boolean = false, vararg l: SaidLine) = AudioPart(id, sec, "transcribed", audioDeletedAt = if (gone) "2027-01-01" else null, lines = l.toList())
    private val rec = Recording("r", date = "2027-01-01", speakerNames = mapOf("S1" to "Prof. Chen"), marks = listOf(40.0), parts = listOf(
        part("a", 60.0, false, SaidLine(1, 0.0, speaker = "S1", text = "One"), SaidLine(2, 20.0, speaker = "S1", text = "Two"), SaidLine(3, 41.0, speaker = "S2", text = "Three")), part("b", 30.0, true), part("c", 50.0, false, SaidLine(4, 5.0, speaker = "S2", text = "Four"))))

    @Test fun partsMakeOneTimeline() {
        assertEquals(listOf(0.0, 60.0, 90.0), rec.offsets); assertEquals(140.0, rec.total, 0.0); assertEquals(listOf(0.0, 20.0, 41.0, 95.0), rec.lines.map { it.start })
        assertEquals(listOf(true, false, true, true), rec.lines.map { it.opens }); assertEquals(listOf(false, false, false, true), rec.lines.map { it.resumes })
        assertEquals(1, rec.lineAt(25.0)); assertEquals(-1, Recording("x", date = "2027-01-01").lineAt(5.0))
    }
    @Test fun deletedAudioIsSkipped() { assertEquals(0 to 10.0, rec.spot(10.0)); assertEquals(2 to 0.0, rec.spot(70.0)); assertEquals(2 to 50.0, rec.spot(900.0)); assertNull(rec.copy(parts = listOf(part("b", 30.0, true))).spot(3.0)) }
    @Test fun marksReachBack30Seconds() = assertEquals(listOf(false, true, false, false), rec.lines.map(rec::isMarked))
    @Test fun speakersHaveNames() { assertEquals("Prof. Chen", rec.speaker("S1")); assertEquals("Speaker 3", rec.speaker("S2")); assertEquals("Unknown speaker", rec.speaker(null)) }
    @Test fun lengths() = assertEquals(listOf("", "<1 min", "45 min", "1 h 15 min"), listOf(0.0, 9.0, 2700.0, 4470.0).map(::lectureLength))

    @Test fun priceMatchesTheWebsite() {
        val s = ClaudeSettings(model = "s", mode = "batch", models = listOf(ClaudeModel("s", "Sonnet", input = 2.0, output = 10.0), ClaudeModel("h", "Haiku", input = .1, output = .5, longInput = .5, longOutput = 2.5)), modes = listOf(ClaudeMode("batch", "Batch"), ClaudeMode("standard", "Standard")))
        assertEquals("Sonnet, batch · about 2¢", s.price("s", "batch", 15_000, 1_500)); assertEquals(.3, s.cost("s", "standard", 100_000, 10_000)!!, 1e-9)
        assertEquals(.1 + .0025, s.cost("h", "standard", 200_000, 1_000)!!, 1e-9); assertNull(s.cost("gone", "batch", 1, 1)); assertEquals("", s.price(null, "batch", 1, 1))
        assertEquals(listOf("$0", "0.42¢", "35¢", "$1.20"), listOf(0.0, .0042, .35, 1.2).map(ClaudeSettings::money))
    }
    @Test fun filesAreGuessed() = assertEquals(listOf("syllabus", "slides", "slides", "old_exam", "reading", "notes", "other"), listOf("Syllabus.pdf", "week 1.pptx", "Slides.pdf", "Midterm 2024.pdf", "Chapter 3.pdf", "My notes.txt", "a.png").map(Material::guess))

    @Test fun markdown() {
        assertEquals(listOf(Block.Text("Intro\nmore"), Block.Heading(2, "Key"), Block.Items(false, listOf(0 to "a", 1 to "b", 0 to "c")), Block.Items(true, listOf(0 to "x")), Block.Code("- not a list\n\n x"), Block.Rule, Block.Text("end")),
            Block.parse("Intro\nmore\n\n## Key\n- a\n  - b\n- c\n1. x\n```\n- not a list\n\n x\n```\n---\nend"))
        assertTrue(Block.inApp("${Block.SEEK}3723")); assertTrue(Block.inApp("${StudyGuide.LECTURE}L1/754")); assertFalse(Block.inApp("https://example.com"))
        assertEquals("See [1:02:03](${Block.SEEK}3723) and [04:10](${Block.SEEK}250), not [1:00](http://a)", Block.seekLinks("See [1:02:03] and [04:10], not [1:00](http://a)"))
    }
    @Test fun readsTheServer() { val r = json.decodeFromString<Recording>("""{"id":"a","class_id":null,"date":"2027-01-01","duration_sec":4.5,"marks":[1],"parts":[{"id":"p","duration_sec":4.5,"status":"recording","audio_deleted_at":null}],"photos":[{"id":"x","at_sec":2,"deleted":true}],"new":1}"""); assertFalse(r.parts[0].playable); assertTrue(r.livePhotos.isEmpty()); assertEquals(4.5, r.total, 0.0) }
}
