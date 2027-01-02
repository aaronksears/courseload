package com.aaronksears.courseload

import org.junit.Assert.*
import org.junit.Test
import java.time.DayOfWeek.*
import java.time.LocalDate
import java.time.LocalDateTime

class ScheduleTest {
    private val bio = ClassInfo("b", "Biology", "M,W,F", "09:00", "09:50", "Winter 2027", "#56633A", false)
    private val term = TermInfo("Winter 2027", "2027-01-06", "2027-04-14", listOf(DayOff("2027-01-18", null), DayOff("2027-02-15", "2027-02-16")))

    @Test fun readsMeetingDaysInEveryForm() {
        assertEquals(setOf(MONDAY, WEDNESDAY, FRIDAY), Schedule.weekdays("M,W,F"))
        assertEquals(setOf(MONDAY, WEDNESDAY, FRIDAY), Schedule.weekdays("MWF"))
        assertEquals(setOf(TUESDAY, THURSDAY), Schedule.weekdays("TTh"))
        assertEquals(setOf(TUESDAY, THURSDAY), Schedule.weekdays("TuTh"))
        assertEquals(setOf(TUESDAY, THURSDAY), Schedule.weekdays("T, Th"))
        assertEquals(emptySet<java.time.DayOfWeek>(), Schedule.weekdays(null))
    }

    @Test fun findsTheClassMeetingNowWithFifteenMinutesEitherSide() {
        fun at(h: Int, m: Int, d: Int = 8) = Schedule.classMeeting(LocalDateTime.of(2027, 1, d, h, m), listOf(bio))
        assertEquals(bio, at(8, 45))
        assertEquals(bio, at(10, 5))
        assertNull(at(8, 44))
        assertNull(at(10, 6))
        assertNull(at(9, 0, d = 7)) // a Thursday
        assertNull(Schedule.classMeeting(LocalDateTime.of(2027, 1, 8, 9, 0), listOf(bio.copy(archived = true))))
    }

    @Test fun numbersLecturesAndSkipsDaysOff() {
        fun n(s: String) = Schedule.lectureNumber(bio, listOf(term), LocalDate.parse(s))
        assertEquals(1, n("2027-01-06"))
        assertEquals(5, n("2027-01-15"))
        assertNull(n("2027-01-18"))
        assertEquals(6, n("2027-01-20"))
        assertNull(n("2027-01-07"))
        assertNull(n("2027-04-16"))
        assertEquals("Lecture 6", Schedule.title(bio, "lecture", listOf(term), LocalDate.parse("2027-01-20")))
        assertEquals("Lecture", Schedule.title(null, "lecture", emptyList(), LocalDate.parse("2027-01-20")))
        assertEquals("Review session", Schedule.title(bio, "review", listOf(term), LocalDate.parse("2027-01-20")))
    }

    @Test fun readsTheServersAnswers() {
        val c = parseClasses("""[{"id":"1","name":"Bio","meeting_days":null,"start_time":"","color":"#fff","archived":false}]""").single()
        assertNull(c.meetingDays); assertNull(c.startTime); assertEquals("#fff", c.color)
        val t = parseTerms("""[{"name":"W","start_date":"2027-01-06","end_date":null,"days_off":[{"start":"2027-01-18","end":null,"label":"MLK"}]}]""").single()
        assertEquals(listOf(DayOff("2027-01-18", null)), t.daysOff); assertNull(t.end)
    }

    @Test fun formatsTheTimer() {
        assertEquals("0:05", clock(5.9)); assertEquals("12:00", clock(720.0)); assertEquals("1:02:03", clock(3723.0))
    }
}
