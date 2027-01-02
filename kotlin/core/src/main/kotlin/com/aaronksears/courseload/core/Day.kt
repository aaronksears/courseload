package com.aaronksears.courseload.core

import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.roundToInt

/** Calendar helpers on the server's "yyyy-MM-dd" days. Weeks run Sunday to Saturday. */
object Day {
    val today: String get() = LocalDate.now().toString()
    fun date(s: String): LocalDate? = runCatching { LocalDate.parse(s.take(10)) }.getOrNull()
    fun add(n: Int, to: String): String = date(to)?.plusDays(n.toLong())?.toString() ?: to
    /** Whole days from a to b, negative when b is earlier. */
    fun between(a: String, b: String): Int { val x = date(a); val y = date(b); return if (x == null || y == null) 0 else ChronoUnit.DAYS.between(x, y).toInt() }
    /** 0 for Sunday to 6 for Saturday. */
    fun weekday(s: String): Int? = date(s)?.let { it.dayOfWeek.value % 7 }
    fun weekStart(s: String): String = weekday(s)?.let { add(-it, s) } ?: s

    const val SHORT = "MMM d"; const val LONG = "MMMM d"; const val NAMED = "EEE, MMM d"; const val FULL = "EEEE, MMMM d"
    fun format(s: String, pattern: String): String = date(s)?.format(DateTimeFormatter.ofPattern(pattern, Locale.getDefault())) ?: s

    /** "Today", "Tomorrow", "Yesterday", or "Thu, Jan 14". */
    fun pretty(s: String) = when (between(today, s)) { 0 -> "Today"; 1 -> "Tomorrow"; -1 -> "Yesterday"; else -> format(s, NAMED) }
    /** A day inside a sentence: "due yesterday", "due Sat, Jan 9". */
    fun inline(s: String) = pretty(s).let { if (it in listOf("Today", "Tomorrow", "Yesterday")) it.lowercase() else it }

    /** "14:30" or "2:30 PM", as the device writes times. */
    fun time(hhmm: String?): String? {
        val m = BlockTime.minutes(hhmm) ?: return null
        return LocalTime.of(m / 60 % 24, m % 60).format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)).replace('\u202F', ' ')
    }
    fun weekName(start: String, today: String = Day.today) = away(between(weekStart(today), start) / 7, "Week", "This Week", "Next Week", "Last Week")
    fun dayName(day: String, today: String = Day.today) = away(between(today, day), "Day", "Today", "Tomorrow", "Yesterday")
    private fun away(n: Int, unit: String, now: String, next: String, last: String) =
        when { n == 0 -> now; n == 1 -> next; n == -1 -> last; n > 1 -> "In $n ${unit}s"; else -> "${-n} ${unit}s Ago" }
}

/** Times on the day's timeline, as minutes from midnight. */
object BlockTime {
    fun minutes(hhmm: String?): Int? {
        val p = hhmm.orEmpty().split(":").mapNotNull { it.toIntOrNull() }
        return p.firstOrNull()?.let { it * 60 + (p.getOrNull(1) ?: 0) }
    }
    fun hhmm(m: Int): String { val v = m.coerceIn(0, 24 * 60 - 1); return two(v / 60) + ":" + two(v % 60) }
    fun snap(m: Int, step: Int = 15) = (m.toDouble() / step).roundToInt() * step
    private fun two(n: Int) = n.toString().padStart(2, '0')

    /** "9 AM", "9:30", "12 PM". */
    fun clock(m: Int, period: Boolean = true): String {
        val h = m / 60 % 24
        val time = (if (h % 12 == 0) 12 else h % 12).toString() + if (m % 60 == 0) "" else ":" + two(m % 60)
        return if (period) "$time ${if (h < 12) "AM" else "PM"}" else time
    }
    /** "9 to 10:30 AM", "11 AM to 1 PM". */
    fun range(start: Int, minutes: Int) = "${clock(start, period = start / 720 != (start + minutes) / 720)} to ${clock(start + minutes)}"
    /** "1h 30m", "45m", "2h". */
    fun duration(m: Int) = if (m >= 60 && m % 60 > 0) "${m / 60}h ${m % 60}m" else if (m >= 60) "${m / 60}h" else "${m}m"

    /** Side-by-side columns for things that overlap: (column, columns) for each, in order. */
    fun lanes(items: List<Pair<Int, Int>>): List<Pair<Int, Int>> {
        val lane = IntArray(items.size); val lanes = IntArray(items.size) { 1 }
        var cluster = mutableListOf<Int>(); var end = -1
        fun flush() {
            val ends = mutableListOf<Int>()
            for (i in cluster) {
                var l = ends.indexOfFirst { it <= items[i].first }
                if (l < 0) { l = ends.size; ends.add(0) }
                ends[l] = items[i].second; lane[i] = l
            }
            for (i in cluster) lanes[i] = ends.size
            cluster = mutableListOf()
        }
        for (i in items.indices.sortedWith(compareBy({ items[it].first }, { -items[it].second }))) {
            if (items[i].first >= end && cluster.isNotEmpty()) flush()
            cluster.add(i); end = maxOf(end, items[i].second)
        }
        flush()
        return items.indices.map { lane[it] to lanes[it] }
    }
}
