package com.aaronksears.courseload.core

import com.aaronksears.courseload.Schedule
import kotlinx.serialization.Serializable

// What a class's page is made of, without any screens (ios/Core/Lectures.swift, ClassData.swift, TopicData.swift).

/** One of a class's meetings, joined with its recordings and notes. */
class Meeting(val date: String, /** Null on a day that isn't on the schedule. */ val number: Int?, val recordings: List<ClassRecording>, val state: State, val note: NoteItem? = null, /** It has handwriting. */ val drawn: Boolean = false) {
    enum class State { RECORDED, MISSED, TODAY, UPCOMING, EXTRA }
    val name get() = number?.let { "Lecture $it" } ?: "Lecture"
    val ahead get() = state == State.TODAY || state == State.UPCOMING

    companion object {
        /** Every day the class meets, between its semester's first and last day of class and without the days off. */
        fun days(k: Klass, term: Term?): List<String> { val start = term?.startDate ?: return emptyList(); val end = term.endDate ?: return emptyList(); val on = Schedule.weekdays(k.meetingDays).map { it.value % 7 }.toSet(); if (on.isEmpty()) return emptyList()
            return generateSequence(start) { Day.add(1, it) }.take(800).takeWhile { it <= end }.filter { d -> Day.weekday(d) in on && term.daysOff.orEmpty().none { d >= it.start && d <= (it.end ?: it.start) } }.toList() }
        /** Oldest first. Recordings and notes from days that aren't on the schedule are listed too. */
        fun all(k: Klass, term: Term?, recordings: List<ClassRecording>, today: String, notes: List<NoteItem> = emptyList(), drawn: Set<String> = emptySet()): List<Meeting> {
            val recs = recordings.groupBy { it.date }; val note = notes.filter { it.isLecture }.reversed().associateBy { it.date }; val numbers = days(k, term).withIndex().associate { (i, d) -> d to i + 1 }
            return (numbers.keys + recs.keys + note.filterValues { it.written }.keys + drawn).sorted().map { d -> val r = recs[d].orEmpty(); val n = numbers[d]
                Meeting(d, n, r, when { n == null -> State.EXTRA; r.isNotEmpty() -> State.RECORDED; d == today -> State.TODAY; d < today -> State.MISSED; else -> State.UPCOMING }, note[d], d in drawn) }
        }
    }
}

@Serializable data class Imported(val created: Int = 0, val duplicatesSkipped: Int = 0, val errors: List<String> = emptyList(), val classesCreated: List<String> = emptyList()) {
    val words get() = "Imported $created assignment${if (created == 1) "" else "s"}." + (if (classesCreated.isEmpty()) "" else " New classes: ${classesCreated.joinToString(", ")}.") + (if (duplicatesSkipped > 0) " $duplicatesSkipped already existed." else "") + if (errors.isEmpty()) "" else " Skipped ${errors.size}: ${errors.take(2).joinToString(" ")}"
}

val Klass.place get() = listOfNotNull(location, room).filter { it.isNotBlank() }.joinToString(" ")
/** The course site, if it's a web address. */
val Klass.site: String? get() { val s = siteUrl?.trim().orEmpty(); return if (s.isEmpty() || ' ' in s) null else if (s.startsWith("http://", true) || s.startsWith("https://", true)) s else if (':' in s.substringBefore('/') || '.' !in s) null else "https://$s" }
/** "Monday, Wednesday and Friday". */
val Klass.dayNames: String get() { val d = Schedule.weekdays(meetingDays).sortedBy { it.value % 7 }.map { it.getDisplayName(java.time.format.TextStyle.FULL, java.util.Locale.getDefault()) }; return if (d.size < 2) d.firstOrNull().orEmpty() else d.dropLast(1).joinToString(", ") + " and " + d.last() }
