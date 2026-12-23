package com.aaronksears.courseload

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.ZoneId
import java.time.ZonedDateTime

class DigestTest {
    private val denver = ZoneId.of("America/Denver")
    private fun next(now: String, shown: String? = null) = Digest.next("07:30", denver, ZonedDateTime.parse(now), shown).toString()

    @Test fun todayUntilItsTimeThenTomorrow() {
        assertEquals("2027-01-14T07:30-07:00[America/Denver]", next("2027-01-14T06:00:00-07:00"))
        assertEquals("2027-01-15T07:30-07:00[America/Denver]", next("2027-01-14T07:30:00-07:00"))
        assertEquals("2027-01-15T07:30-07:00[America/Denver]", next("2027-01-14T07:29:00-07:00", shown = "2027-01-14"))
    }

    @Test fun usesTheServersTimeZoneAndHandlesTheClockChange() {
        assertEquals("2027-01-14T07:30-07:00[America/Denver]", next("2027-01-14T08:00:00-05:00"))
        assertEquals("2027-03-14T07:30-06:00[America/Denver]", next("2027-03-13T20:00:00-07:00"))
    }
}
