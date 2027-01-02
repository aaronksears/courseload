package com.aaronksears.courseload.core

import java.time.LocalDate

/** Quick add: turns "Bio lab report Thu 11:59" into an assignment. The same rules as frontend/src/lib/quickadd.js and ios/Core/QuickAddParser.swift. */
data class QuickAdd(
    val title: String, val classId: String?,
    /** "" when none was typed. */
    val dueDate: String,
    /** Nothing typed means 23:59. */
    val dueTime: String,
    val type: String, val points: String, val foundType: Boolean,
) {
    companion object {
        /** Nothing typed yet, for one class. */
        fun into(classId: String) = QuickAdd("", classId, "", "23:59", "homework", "", false)
        private val weekdays = mapOf("sun" to 0, "sunday" to 0, "mon" to 1, "monday" to 1, "tue" to 2, "tues" to 2, "tuesday" to 2, "wed" to 3, "weds" to 3, "wednesday" to 3,
            "thu" to 4, "thur" to 4, "thurs" to 4, "thursday" to 4, "fri" to 5, "friday" to 5, "sat" to 6, "saturday" to 6)
        private val months = listOf("january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december")
            .flatMapIndexed { i, m -> listOf(m to i + 1, m.take(3) to i + 1) }.toMap() + ("sept" to 9)
        /** Words that set the type. They stay in the title. */
        private val typeWords = mapOf("exam" to "exam", "midterm" to "exam", "final" to "exam", "finals" to "exam", "test" to "exam", "quiz" to "quiz", "quizzes" to "quiz",
            "reading" to "reading", "read" to "reading", "chapter" to "reading", "ch" to "reading", "chapters" to "reading",
            "project" to "project", "essay" to "project", "paper" to "project", "presentation" to "project", "study" to "study", "review" to "study")
        /** Little words that only connect a date or time ("due Thu", "by 5pm"). */
        private val filler = setOf("due", "on", "by", "at", "@", "before")
        private val dayCodes = mapOf("su" to 0, "m" to 1, "tu" to 2, "t" to 2, "w" to 3, "th" to 4, "r" to 4, "f" to 5, "sa" to 6, "s" to 6)

        private fun word(c: Char) = c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c == '_'
        /** Lowercase, without punctuation at either end. */
        private fun clean(w: String) = w.lowercase().dropWhile { !(word(it) || it in "@/:") }.dropLastWhile { !(word(it) || it in "/:") }
        private fun match(pattern: String, s: String) = Regex(pattern).find(s)?.groups?.map { it?.value }
        private fun LocalDate.dow() = dayOfWeek.value % 7

        private fun make(y: Int, m: Int, d: Int) = runCatching { LocalDate.of(y, m, d) }.getOrNull()
        /** "Thu" on a Thursday means next Thursday. */
        private fun nextWeekday(today: LocalDate, wd: Int, ahead: Int = 0) = today.plusDays(((wd - today.dow() + 7) % 7).let { if (it == 0) 7 else it } + 7L * ahead)
        /** A month and day with no year: this year, or next year if it already passed. */
        private fun upcoming(today: LocalDate, m: Int, d: Int): LocalDate? { val at = make(today.year, m, d) ?: return null; return if (at < today) make(today.year + 1, m, d) else at }

        private fun meetingDays(raw: String?): List<Int> {
            val s = raw.orEmpty().lowercase()
            val parts = if ("," in s) s.split(",") else Regex("su|sa|tu|th|m|t|w|r|f|s").findAll(s).map { it.value }.toList()
            return parts.mapNotNull { dayCodes[it.trim()] }.distinct()
        }

        /** Hour and minute with an optional am or pm; without one, 1 to 7 (and 11:59) are read as pm. */
        private fun toTime(hs: String?, ms: String?, mer: String?): String? {
            var h = hs?.toIntOrNull() ?: return null; val m = ms?.toIntOrNull() ?: 0
            if (h > 23 || m > 59) return null
            if (!mer.isNullOrEmpty()) {
                if (h > 12 || h == 0) return null
                if (mer.startsWith("p") && h < 12) h += 12
                if (mer.startsWith("a") && h == 12) h = 0
            } else if (h in 1..7) h += 12 else if (h == 11 && m == 59) h = 23
            return BlockTime.hhmm(h * 60 + m)
        }

        /** A day and how many words it took. No day means "next class". */
        private fun readDate(t: List<String>, i: Int, today: LocalDate): Pair<LocalDate?, Int>? {
            val w = t[i]; val next = t.getOrNull(i + 1)
            if (w in listOf("today", "tonight", "tn")) return today to 1
            if (w in listOf("tomorrow", "tmrw", "tmr", "tomorow")) return today.plusDays(1) to 1
            weekdays[w]?.let { return nextWeekday(today, it) to 1 }
            if (w == "next" && next != null) {
                weekdays[next]?.let { return nextWeekday(today, it, 1) to 2 }
                if (next == "class" || next == "lecture") return null to 2
                if (next == "week") return today.plusDays(7) to 2
            }
            if (w == "in" && next != null) {
                val n = if (next == "a" || next == "one") 1 else next.toIntOrNull() ?: 0; val unit = t.getOrNull(i + 2) ?: ""
                if (n in 1..399 && Regex("days?").matches(unit)) return today.plusDays(n.toLong()) to 3
                if (n in 1..59 && Regex("weeks?").matches(unit)) return today.plusDays(7L * n) to 3
            }
            // 12/18, 12-18, 12/18/26, 12/18/2026
            match("^(\\d{1,2})[/-](\\d{1,2})(?:[/-](\\d{4}|\\d{2}))?$", w)?.let { m ->
                val mo = m[1]!!.toInt(); val d = m[2]!!.toInt(); val y = m[3]
                return (if (y != null) make(if (y.length == 2) 2000 + y.toInt() else y.toInt(), mo, d) else upcoming(today, mo, d))?.let { it to 1 }
            }
            // Dec 18, December 18th
            val mon = months[w]; val after = next?.let { match("^(\\d{1,2})(st|nd|rd|th)?$", it) }
            if (mon != null && after != null) return upcoming(today, mon, after[1]!!.toInt())?.let { it to 2 }
            // 18 Dec, 18th of December
            match("^(\\d{1,2})(st|nd|rd|th)?$", w)?.let { m ->
                val off = if (next == "of") 1 else 0
                months[t.getOrNull(i + 1 + off)]?.let { mo -> return upcoming(today, mo, m[1]!!.toInt())?.let { it to 2 + off } }
            }
            return null
        }

        private fun readTime(t: List<String>, i: Int): Pair<String, Int>? {
            val w = t[i]; val next = t.getOrNull(i + 1) ?: ""; val prev = t.getOrNull(i - 1)
            if (w == "noon") return "12:00" to 1
            if (w == "midnight" || w == "eod") return "23:59" to 1
            match("^(\\d{1,2}):(\\d{2})(am|pm|a|p)?$", w)?.let { m ->
                if (m[3] == null && Regex("am|pm|a\\.?m\\.?|p\\.?m\\.?").matches(next)) return toTime(m[1], m[2], next.take(1))?.let { it to 2 }
                return toTime(m[1], m[2], m[3])?.let { it to 1 }
            }
            match("^(\\d{1,2})(am|pm|a|p)$", w)?.let { m -> return toTime(m[1], "0", m[2])?.let { it to 1 } }
            if (Regex("\\d{1,2}").matches(w)) {
                if (next == "am" || next == "pm") return toTime(w, "0", next)?.let { it to 2 }
                // "at 5", "by 9": a bare hour after one of those words
                if (prev == "at" || prev == "by" || prev == "@") return toTime(w, "0", null)?.let { it to 1 }
            }
            match("^@(\\d{1,2})(?::(\\d{2}))?(am|pm|a|p)?$", w)?.let { m -> return toTime(m[1], m[2], m[3])?.let { it to 1 } }
            return null
        }

        private fun nameWords(s: String) = s.lowercase().split(Regex("[^a-z0-9]+")).filter { it.isNotEmpty() }

        /** Names a class answers to, and how strongly. */
        private fun aliases(c: Klass): List<Pair<String, Int>> = buildList {
            fun put(a: String?, s: Int) { val t = a.orEmpty().lowercase().replace(Regex("[^a-z0-9_\\s]"), " ").trim().replace(Regex("\\s+"), " "); if (t.isNotEmpty()) add(t to s) }
            c.nicknames.orEmpty().split(",").forEach { put(it, 5) }
            put(c.name, 4)
            c.classNumber?.ifEmpty { null }?.let { put(it, 4); put(it.filterNot(Char::isWhitespace), 4) }
            val words = nameWords(c.name)
            if (words.size > 1) put(words.filter { it !in setOf("of", "and", "the", "to", "in", "for", "a") }.map { it.first() }.joinToString(""), 2)
            match("^([a-zA-Z]+)\\s*\\d", c.classNumber.orEmpty())?.let { put(it[1], 3) } // the department, "bio" from "BIO 100"
        }

        /** Words of the class name, whole or started: "chem" for "Organic Chemistry". */
        private fun prefixStrength(span: List<String>, name: String): Int {
            if (span.any { it.length < 3 || it in typeWords || it in weekdays }) return 0
            val words = nameWords(name)
            for (s in 0..words.size - span.size) if (span.indices.all { words[s + it].startsWith(span[it]) }) return if (span.size > 1) 3 else if (words[s] == span[0]) 2 else 1
            return 0
        }

        private fun matchClass(t: List<String>, used: BooleanArray, classes: List<Klass>): Triple<String, Int, Int>? {
            val names = classes.associateWith(::aliases)
            var best: Triple<String, Int, Int>? = null; var score = -1
            for (i in t.indices) for (len in minOf(4, t.size - i) downTo 1) {
                if ((i until i + len).any { used[it] }) continue
                val slice = t.subList(i, i + len); val span = slice.joinToString(" ")
                val hits = classes.map { c -> c.id to (names.getValue(c).filter { it.first == span }.maxOfOrNull { it.second } ?: prefixStrength(slice, c.name)) }.filter { it.second > 0 }
                val top = hits.maxOfOrNull { it.second } ?: continue
                val winner = hits.filter { it.second == top }.singleOrNull() ?: continue // more than one class fits: let the user pick
                if (top * 10 + len > score) { score = top * 10 + len; best = Triple(winner.first, i, len) }
            }
            return best
        }

        fun parse(text: String, classes: List<Klass>, today: LocalDate = LocalDate.now()): QuickAdd {
            val raw = text.split(Regex("\\s+")).filter { it.isNotEmpty() }; val t = raw.map(::clean)
            val used = BooleanArray(t.size)
            var date: LocalDate? = null; var nextClass = false; var time: String? = null; var points = ""
            fun take(i: Int, n: Int) { for (k in 0 until n) used[i + k] = true; if (i > 0 && t[i - 1] in filler) used[i - 1] = true }
            for (i in t.indices) {
                if (used[i]) continue
                if (date == null && !nextClass) { val d = readDate(t, i, today); if (d != null) { date = d.first; nextClass = d.first == null; take(i, d.second); continue } }
                if (time == null) { val at = readTime(t, i); if (at != null) { time = at.first; take(i, at.second); continue } }
                if (points.isEmpty()) {
                    val m = match("^(\\d+(?:\\.\\d+)?)(pts?|points?)$", t[i])
                    if (m != null) { points = m[1]!!; used[i] = true }
                    else if (Regex("\\d+(?:\\.\\d+)?").matches(t[i]) && Regex("pts?|points?").matches(t.getOrNull(i + 1) ?: "")) { points = t[i]; used[i] = true; used[i + 1] = true }
                }
            }
            val found = matchClass(t, used, classes)
            if (found != null) for (k in 0 until found.third) used[found.second + k] = true
            if (nextClass) {
                val days = meetingDays(classes.firstOrNull { it.id == found?.first }?.meetingDays)
                date = (1L..7L).map { today.plusDays(it) }.firstOrNull { it.dow() in days }
                // No schedule to go on: "next class" stays in the title so nothing is lost.
                if (date == null) for (k in t.indices) if (t[k] in listOf("next", "class", "lecture") && (found == null || k !in found.second until found.second + found.third)) used[k] = false
            }
            val type = t.firstNotNullOfOrNull { typeWords[it] }
            fun dangling(w: String) = clean(w).let { it in filler || it.ifEmpty { w } in listOf("for", "in", "-", "–") }
            val title = raw.filterIndexed { i, _ -> !used[i] }.dropLastWhile(::dangling).dropWhile(::dangling).filter { it != "-" }.joinToString(" ")
                .replace(Regex("\\s+([,.;:!?])"), "$1").trim().replaceFirstChar { it.uppercase() }
            return QuickAdd(title, found?.first, date?.toString() ?: "", time ?: "23:59", type ?: "homework", points, type != null)
        }
    }
}

/** How many a repeating assignment makes, before saving. Mirrors backend/app/recurrence.py. Weekdays are 0 for Monday to 6 for Sunday. */
enum class Repeat(val raw: String, val label: String) {
    NONE("none", "Once"), DAILY("daily", "Daily"), WEEKLY("weekly", "Weekly"), BIWEEKLY("biweekly", "Every 2 weeks"), MONTHLY("monthly", "Monthly");
    val isWeekly get() = this == WEEKLY || this == BIWEEKLY

    fun dates(start: LocalDate, until: LocalDate, weekdays: Collection<Int> = emptyList()): List<LocalDate> {
        if (until < start || this == NONE) return listOf(start)
        val days = weekdays.ifEmpty { listOf(start.dayOfWeek.value - 1) }; val week0 = start.minusDays(start.dayOfWeek.value - 1L)
        val all = if (this == MONTHLY) generateSequence(0L) { it + 1 }.map { start.plusMonths(it) } else generateSequence(start) { it.plusDays(1) }
        val out = all.takeWhile { it <= until }.filter { d ->
            !isWeekly || d.dayOfWeek.value - 1 in days && (this == WEEKLY || java.time.temporal.ChronoUnit.DAYS.between(week0, d) / 7 % 2 == 0L)
        }.take(MAX).toList()
        return out.ifEmpty { listOf(start) }
    }
    companion object { const val MAX = 150; val letters = listOf("M", "Tu", "W", "Th", "F", "Sa", "Su") }
}
