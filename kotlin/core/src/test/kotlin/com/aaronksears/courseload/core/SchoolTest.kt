package com.aaronksears.courseload.core

import java.time.Instant
import org.junit.Assert.*
import org.junit.Test

class SchoolTest {
    private fun event(key: String, a: String, b: String, busy: Boolean = true) = CalEvent(key = key, title = key, start = a, end = b, busy = busy)
    private fun day(vararg m: Pair<String, String>, events: List<CalEvent> = emptyList()) = DaySchedule("2027-01-04", events, m.map { DaySchedule.Meets("Class", start = it.first, end = it.second) })

    @Test fun `days are kept in the server's order`() { assertEquals("M,W,F", MeetDays.text(MeetDays.of("F,M,W"))); assertEquals("Su,Th", MeetDays.text(setOf(4, 0))); assertEquals(setOf(2, 4), MeetDays.of("TTh")); assertEquals("", MeetDays.text(MeetDays.of(null))) }
    @Test fun `web addresses are made whole`() { assertEquals("https://canvas.byu.edu/x", webAddress(" canvas.byu.edu/x ")); assertEquals("http://a.b", webAddress("http://a.b")); for (bad in listOf("", "hello", "my site.com", "javascript:alert(1)", "ftp://a.b")) assertNull(bad, webAddress(bad)) }
    @Test fun `the semester you're likely setting up`() { assertEquals("Winter" to 2027, nextSemester("2026-12-03")); assertEquals("Winter" to 2027, nextSemester("2027-01-02")); assertEquals("Spring" to 2027, nextSemester("2027-04-02")); assertEquals("Summer" to 2027, nextSemester("2027-06-02")); assertEquals("Fall" to 2027, nextSemester("2027-08-02")) }
    @Test fun `time free for both`() {
        val a = day("09:00" to "10:00", "13:00" to "14:00"); val b = day("09:30" to "11:00", "20:00" to "21:45")
        assertEquals(listOf(480 to 540, 660 to 780, 840 to 1200), Shared.free(listOf(a, b)).map { it.start to it.end }) // the last 15 minutes are too short
        assertEquals(listOf(480 to 1320), Shared.free(listOf(day(events = listOf(event("x", "09:00", "10:00", busy = false))))).map { it.start to it.end })
        assertEquals(listOf(600 to 1320), Shared.free(listOf(day("07:00" to "10:00"))).map { it.start to it.end })
    }
    @Test fun `an event on both calendars is drawn once`() {
        val e = event("dinner", "18:00", "19:00"); val (both, each) = Shared.split(listOf(day("09:00" to "10:00", events = listOf(e)), day(events = listOf(e)))); assertEquals(listOf("dinner"), both.map { it.id }); assertEquals(listOf(1, 0), each.map { it.size })
        // Something else on then, so each keeps its own.
        assertEquals(0, Shared.split(listOf(day("18:30" to "19:30", events = listOf(e)), day(events = listOf(e)))).first.size); assertEquals(0, Shared.split(listOf(day(events = listOf(e)))).first.size)
        assertEquals(listOf(0, 1), Shared.splitEvents(listOf(day(events = listOf(e)), day(events = listOf(e, event("own", "08:00", "09:00"))))).second.map { it.events.size })
    }
    @Test fun `how long ago and how big`() { val now = Instant.parse("2027-01-02T12:00:00Z"); assertEquals("never", ago(null, now)); assertEquals("just now", ago("2027-01-02T11:59:40Z", now)); assertEquals("5 min ago", ago("2027-01-02T11:55:00", now)); assertEquals("2 hr ago", ago("2027-01-02T10:00:00+00:00", now)); assertEquals("3 days ago", ago("2026-12-30T12:00:00Z", now))
        assertEquals("512 bytes", size(512)); assertEquals("2 KB", size(1500)); assertEquals("1.5 GB", size(1_500_000_000)); assertEquals("250 MB", size(250_000_000)) }
    @Test fun `a feed says what it did`() { assertEquals("3 new, 1 updated. New classes: A, B. 2 skipped.", SyncResult(true, null, 3, 1, 2, listOf("A", "B")).words); assertEquals("Nope", SyncResult(false, "Nope").words); assertEquals(true, SyncSource("1", lastStatus = "Error: gone").failed) }
}
