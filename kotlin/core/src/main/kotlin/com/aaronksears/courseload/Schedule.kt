package com.aaronksears.courseload

import org.json.JSONArray
import org.json.JSONObject
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

data class ClassInfo(
    val id: String, val name: String, val meetingDays: String?, val startTime: String?, val endTime: String?,
    val term: String?, val color: String?, val archived: Boolean,
)

data class DayOff(val start: String, val end: String?)
data class TermInfo(val name: String, val start: String?, val end: String?, val daysOff: List<DayOff>)
data class RecordingInfo(val id: String, val classId: String?, val title: String, val date: String)

private fun JSONObject.str(k: String): String? = if (isNull(k)) null else optString(k).ifEmpty { null }
private fun <T> JSONArray.map(f: (JSONObject) -> T): List<T> = (0 until length()).map { f(getJSONObject(it)) }

fun parseClasses(json: String) = JSONArray(json).map {
    ClassInfo(it.getString("id"), it.getString("name"), it.str("meeting_days"), it.str("start_time"), it.str("end_time"),
        it.str("term"), it.str("color"), it.optBoolean("archived"))
}

fun parseTerms(json: String) = JSONArray(json).map { t ->
    TermInfo(t.getString("name"), t.str("start_date"), t.str("end_date"),
        t.optJSONArray("days_off")?.map { DayOff(it.getString("start"), it.str("end")) } ?: emptyList())
}

fun parseRecordings(json: String) = JSONArray(json).map {
    RecordingInfo(it.getString("id"), it.str("class_id"), it.optString("title"), it.optString("date"))
}

/**
 * The class timetable: which class meets now, and the lecture number for a date.
 * Mirrors frontend/src/lib/lectures.js and recordings.js, and ios/Shared/Schedule.swift.
 */
object Schedule {
    private val codes = mapOf(
        "su" to DayOfWeek.SUNDAY, "m" to DayOfWeek.MONDAY, "tu" to DayOfWeek.TUESDAY, "t" to DayOfWeek.TUESDAY,
        "w" to DayOfWeek.WEDNESDAY, "th" to DayOfWeek.THURSDAY, "r" to DayOfWeek.THURSDAY, "f" to DayOfWeek.FRIDAY,
        "sa" to DayOfWeek.SATURDAY, "s" to DayOfWeek.SATURDAY,
    )

    /** "M,W,F" or "MWF" / "TTh". */
    fun weekdays(meetingDays: String?): Set<DayOfWeek> {
        val raw = (meetingDays ?: "").lowercase()
        val parts = if ("," in raw) raw.split(",").map { it.trim() } else buildList {
            var rest = raw
            while (rest.isNotEmpty()) {
                val two = listOf("su", "sa", "tu", "th").firstOrNull { rest.startsWith(it) }
                val part = two ?: rest.take(1)
                add(part)
                rest = rest.drop(part.length)
            }
        }
        return parts.mapNotNull { codes[it] }.toSet()
    }

    fun minutes(hhmm: String?): Int? {
        val bits = (hhmm ?: "").split(":").mapNotNull { it.toIntOrNull() }
        return bits.firstOrNull()?.let { it * 60 + (bits.getOrNull(1) ?: 0) }
    }

    /** The class meeting now, allowing 15 minutes either side. */
    fun classMeeting(at: LocalDateTime, classes: List<ClassInfo>): ClassInfo? {
        val now = at.hour * 60 + at.minute
        return classes.firstOrNull { c ->
            val s = minutes(c.startTime)
            val e = minutes(c.endTime)
            !c.archived && s != null && e != null && at.dayOfWeek in weekdays(c.meetingDays) && now in (s - 15)..(e + 15)
        }
    }

    fun lectureNumber(c: ClassInfo, terms: List<TermInfo>, date: LocalDate): Int? {
        val term = terms.firstOrNull { it.name == c.term } ?: return null
        val start = term.start?.let(::day) ?: return null
        val end = term.end?.let(::day) ?: return null
        val days = weekdays(c.meetingDays)
        if (days.isEmpty() || date < start || date > end) return null
        var n = 0
        var d = start
        while (d <= date) {
            val iso = d.toString()
            val off = term.daysOff.any { iso >= it.start && iso <= (it.end ?: it.start) }
            if (d.dayOfWeek in days && !off) {
                n++
                if (d == date) return n
            }
            d = d.plusDays(1)
        }
        return null
    }

    /** "Lecture 15", "Review session" or "Recording", like the web app. */
    fun title(c: ClassInfo?, kind: String, terms: List<TermInfo>, date: LocalDate): String = when (kind) {
        "review" -> "Review session"
        "lecture" -> c?.let { lectureNumber(it, terms, date) }?.let { "Lecture $it" } ?: "Lecture"
        else -> "Recording"
    }

    fun timeRange(c: ClassInfo): String {
        val f = DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)
        fun fmt(m: Int?) = m?.let { LocalTime.of(it / 60 % 24, it % 60).format(f) } ?: ""
        return "${fmt(minutes(c.startTime))}–${fmt(minutes(c.endTime))}"
    }

    private fun day(s: String): LocalDate? = runCatching { LocalDate.parse(s.take(10)) }.getOrNull()
}

fun clock(seconds: Double): String {
    val s = maxOf(0, seconds.toInt())
    val h = s / 3600
    val rest = "%02d".format(s % 60)
    return if (h > 0) "$h:${"%02d".format(s % 3600 / 60)}:$rest" else "${s / 60}:$rest"
}
