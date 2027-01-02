package com.aaronksears.courseload.core

import com.aaronksears.courseload.Schedule
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlin.math.ceil
import kotlin.math.roundToInt

/** What goes in each day of a week. Work shows on the day it's planned for, which is the day it's due until you pick one. (ios/Core/WeekPlan.swift) */
class WeekPlan(all: List<Assignment>, start: String, today: String = Day.today, sunday: Boolean = true, held: Pair<String, String?>? = null) {
    val days = (if (sunday) 0..6 else 1..6).map { Day.add(it, start) }
    val byDay: Map<String, List<Assignment>>
    /** Not finished, with no day picked, and due in some other week; and anything left behind in the past. */
    val unplanned: List<Assignment>

    init {
        val put = days.associateWith { mutableListOf<Assignment>() }; val rest = mutableListOf<Assignment>()
        for (a in all) {
            val over = held?.first == a.id
            val day = if (over) held!!.second else a.plannedDate
            val list = put[day]
            if (list != null) list += a
            else if (over || !a.isDone && (a.scheduledDate == null && a.preferredDate == null || a.plannedDate < today)) rest += a
        }
        byDay = put.mapValues { it.value.sortedWith(order) }
        unplanned = rest.sortedWith(compareBy({ it.dueDate }, { it.title }))
    }

    val all get() = days.flatMap { byDay.getValue(it) }
    val left get() = all.count { !it.isDone }
    /** Average progress, a finished one counting as 100. */
    val progress get() = all.let { l -> if (l.isEmpty()) 0 else (l.sumOf { it.effectiveProgress }.toDouble() / l.size).roundToInt() }

    companion object {
        /** Open work first, then by time, then by name, so rows don't trade places by themselves. */
        val order: Comparator<Assignment> = compareBy({ it.isDone }, { it.dueTime?.ifEmpty { null } ?: "99:99" }, { it.title }, { it.id })

        /** What to save to plan it for a day; null takes the picked day away again. */
        fun move(a: Assignment, to: String?): Patch? =
            if (to == null) (if (a.scheduledDate == null) null else patch("scheduled_date" to null)) else if (a.plannedDate == to) null else patch("scheduled_date" to to)

        /** A new progress value keeps the status in step (frontend/src/lib/progress.js). */
        fun progress(a: Assignment, value: Int): Patch? {
            if (value == a.effectiveProgress) return null
            val s = when { value == 100 -> "done"; value > 0 && a.status != "in_progress" -> "in_progress"; value == 0 && a.isDone -> "not_started"; else -> null }
            return patch("progress" to value) + if (s != null) patch("status" to s) else emptyMap()
        }

        /** Marking it done keeps the amount you'd reached, so reopening brings it back. Not started is always 0%. */
        fun status(a: Assignment, s: WorkStatus): Patch? {
            if (s == a.work) return null
            val saved = a.progress ?: 0
            val zero = if (s == WorkStatus.NOT_STARTED) saved > 0 else s == WorkStatus.IN_PROGRESS && saved >= 100
            return patch("status" to s.raw) + if (zero) patch("progress" to 0) else emptyMap()
        }

        /** How it looks once `p` is saved, checklist included (backend/app/progress.py). */
        fun applied(p: Patch, a: Assignment): Assignment {
            val ticked = (p["done_items"] as? JsonArray)?.map { (it as JsonPrimitive).content }
            val new = a.with(p - "done_items")
            val steps = a.subtasks.orEmpty()
            if (steps.isEmpty()) return new
            if ("status" !in p) return new.copy(progress = a.progress) // set by the checklist, never directly
            var next = steps.map { s -> s.copy(done = when { ticked != null -> s.id in ticked; new.isDone -> true; new.work == WorkStatus.NOT_STARTED -> false; else -> s.done }) }
            // Reopened with every step ticked: the last one is left to do.
            if (ticked == null && new.work == WorkStatus.IN_PROGRESS && next.all { it.done }) next = next.dropLast(1) + next.last().copy(done = false)
            return new.copy(subtasks = next, progress = (100.0 * next.count { it.done } / next.size).roundToInt())
        }

        /** What to save to put a change back, the checklist's exact ticks included. */
        fun undo(p: Patch, before: Assignment): Patch {
            var out: Patch = if ("scheduled_date" in p) patch("scheduled_date" to before.scheduledDate) else emptyMap()
            if ("status" in p || "progress" in p) {
                out = out + patch("status" to before.status, "progress" to (before.progress ?: 0))
                val steps = before.subtasks.orEmpty()
                if (steps.isNotEmpty()) out = out + patch("done_items" to steps.filter { it.done }.map { it.id })
            }
            return out
        }
    }
}

/** One day's timeline: classes, calendar events and the work you've given a time. (ios/Core/DayPlan.swift) */
class DayPlan(day: String, today: String, classes: List<Klass>, terms: List<Term>, events: List<CalEvent>, blocks: List<WorkBlock>, work: List<Assignment>) {
    enum class Kind { MEETING, EVENT, BLOCK }
    data class Slot(val id: String, val kind: Kind, val title: String, val sub: String, val hex: String?, val start: Int, val end: Int, val busy: Boolean = true, val done: Boolean = false) {
        val minutes get() = end - start
    }
    val slots: List<Slot>
    val allDay: List<CalEvent>
    /** Unfinished work for this day, overdue or due within three days, with no time on it yet. */
    val needs: List<Assignment>
    val from: Int
    val to: Int

    init {
        val named = classes.associateBy { it.id }; val jobs = work.associateBy { it.id }
        val out = mutableListOf<Slot>(); val whole = mutableListOf<CalEvent>()
        val date = Day.date(day)
        for (c in classes) {
            val s = BlockTime.minutes(c.startTime) ?: continue; val e = BlockTime.minutes(c.endTime) ?: continue
            if (e <= s || date == null || date.dayOfWeek !in Schedule.weekdays(c.meetingDays)) continue
            val t = terms.firstOrNull { it.name == c.term }
            if (t?.startDate != null && t.endDate != null && (day < t.startDate || day > t.endDate || t.dayOff(day) != null)) continue
            out += Slot("class:" + c.id, Kind.MEETING, c.name, c.room ?: c.location ?: "", c.color, s, e)
        }
        for (e in events) {
            val s = BlockTime.minutes(e.start); val f = BlockTime.minutes(e.end)
            if (e.allDay || s == null || f == null) whole += e
            else out += Slot("event:" + e.key, Kind.EVENT, e.title, e.place, e.color, s, maxOf(f, s + 15), e.busy)
        }
        for (b in blocks) {
            val s = BlockTime.minutes(b.start) ?: continue
            val a = jobs[b.assignmentId]
            if (b.assignmentId != null && a == null) continue // its class is hidden or it was deleted
            val k = named[a?.classId]
            out += Slot(b.id, Kind.BLOCK, a?.title ?: b.title, k?.name ?: "", k?.color, s, s + b.minutes, done = a?.isDone ?: b.done)
        }
        slots = out.sortedWith(compareBy({ it.start }, { -it.end }, { it.id })); allDay = whole
        from = minOf(7 * 60, (slots.minOfOrNull { it.start } ?: 7 * 60) / 60 * 60)
        to = minOf(24 * 60, maxOf(23 * 60, ((slots.maxOfOrNull { it.end } ?: 0) + 59) / 60 * 60))
        val timed = blocks.mapNotNull { it.assignmentId }.toSet(); val until = Day.add(3, day)
        needs = work.filter { a -> !a.isDone && a.id !in timed && (a.plannedDate == day || a.dueDate <= until && (a.dueDate >= day || day == today)) }
            .sortedWith(compareBy({ it.dueDate }, { it.dueTime ?: "" }, { it.title }))
    }

    /** Minutes of work given a time, not counting classes or events. */
    val planned get() = slots.filter { it.kind == Kind.BLOCK }.sumOf { it.minutes }

    /** The longest open stretch until 10 PM, half an hour or more. */
    fun longestFree(start: Int, until: Int = 22 * 60): Pair<Int, Int>? {
        var at = start; var best: Pair<Int, Int>? = null
        for ((s, e) in slots.filter { it.busy }.map { it.start to it.end } + (until to until)) {
            val stop = minOf(s, until)
            if (stop - at >= 30 && stop - at > (best?.let { it.second - it.first } ?: 0)) best = at to stop
            at = maxOf(at, e)
        }
        return best
    }

    /** The first open spot that fits, looking from `start` in 15-minute steps. */
    fun firstFree(minutes: Int, start: Int): Int {
        fun up(m: Int) = ceil(m / 15.0).toInt() * 15
        var s = up(start)
        while (true) { val clash = slots.firstOrNull { it.busy && s < it.end && s + minutes > it.start } ?: break; s = up(clash.end) }
        return minOf(s, 24 * 60 - minutes)
    }

    companion object { fun length(a: Assignment) = maxOf(15, BlockTime.snap(a.estimatedMinutes ?: 60)) }
}

/** What's worth celebrating: a test, a project, 50 points or more, or the last thing left in a week of three or more. (ios/Core/Finish.swift) */
data class Finish(val note: String?, val week: Boolean, val classes: List<String>) {
    companion object {
        fun of(a: Assignment, all: List<Assignment>, today: String = Day.today): Finish? {
            val from = Day.weekStart(a.plannedDate); val to = Day.add(6, from)
            val mine = all.filter { it.plannedDate in from..to }
            if (mine.size >= 3 && mine.all { it.isDone || it.id == a.id })
                return Finish(if (from == Day.weekStart(today)) "This week is cleared" else "The week of ${Day.format(from, Day.SHORT)} is cleared", true, (listOf(a.classId) + mine.map { it.classId }).distinct())
            val big = a.kind == Kind.EXAM || a.kind == Kind.PROJECT || (a.points?.trim()?.toDoubleOrNull() ?: 0.0) >= 50
            return if (big) Finish(null, false, listOf(a.classId)) else null
        }
    }
}

object StudyPlan {
    /** The day you'll take a test: its planned day if that's no later than the day it's due. */
    fun takeDay(a: Assignment) = a.scheduledDate?.takeIf { it <= a.dueDate } ?: a.dueDate
    fun sessions(exam: Assignment, all: List<Assignment>) = all.filter { it.studyForId == exam.id }.sortedBy { it.dueDate }
    /** An unfinished session is in the past, or no longer before the test. */
    fun needsRespread(exam: Assignment, sessions: List<Assignment>, today: String = Day.today) = takeDay(exam).let { take -> sessions.any { !it.isDone && (it.dueDate < today || it.dueDate >= take) } }

    data class Form(val take: String, val opens: String?, val start: String, val sessions: Int, val minutes: Int, val topics: String = "") {
        fun body(sunday: Boolean, today: String = Day.today) = patch("take_date" to take, "start_date" to start, "sessions" to sessions, "minutes" to minutes, "topics" to topics.split('\n'), "window_start" to opens, "skip_weekdays" to skip(sunday), "today" to today)
    }
    /** Sunday is left out unless the week shows it. The server counts from Monday. */
    fun skip(sunday: Boolean) = if (sunday) emptyList() else listOf(6)
    /** Exams start a week out with 5 sessions; quizzes 3 days out with 2. */
    fun defaults(exam: Assignment, today: String = Day.today): Form { val quiz = exam.kind == Kind.QUIZ; var take = takeDay(exam); val opens = exam.windowStart
        if (take == exam.dueDate) Day.add(-1, exam.dueDate).let { if (it > today && (opens == null || it >= opens)) take = it }
        return Form(take, opens, maxOf(Day.add(if (quiz) -3 else -7, take), today), if (quiz) 2 else 5, if (quiz) 30 else 45) }
}

// Where a semester is right now (ios/Core/TermStatus.swift)

enum class TermPhase { NODATES, BEFORE, CLASSES, DAYOFF, BETWEEN, FINALS, AFTER }
data class TermMark(val finals: Boolean, val from: Double, val to: Double)
data class TermStatus(
    val phase: TermPhase, val week: Int = 0, val weeks: Int = 0, val startsIn: Int = 0, val classesEndIn: Int = 0, val finalsIn: Int? = null, val endsIn: Int = 0,
    val nextOff: DayOff? = null, val todayOff: DayOff? = null, val progress: Double = 0.0, val marks: List<TermMark> = emptyList(),
)

val Term.hasDates get() = startDate != null && endDate != null
/** The last day anything happens: finals if set, else the last day of class. */
val Term.lastDay: String? get() = finalsEnd?.takeIf { it > (endDate ?: "") } ?: endDate
fun Term.dayOff(day: String) = daysOff.orEmpty().firstOrNull { day >= it.start && day <= it.last }
/** Weeks run Sunday to Saturday, so a term starting on a Wednesday is in week 2 that Sunday. */
fun Term.week(day: String) = startDate?.let { Day.between(Day.weekStart(it), day) / 7 + 1 } ?: 0

fun Term.status(today: String = Day.today): TermStatus {
    val start = startDate; val end = endDate; val last = lastDay
    if (start == null || end == null || last == null) return TermStatus(TermPhase.NODATES)
    val span = maxOf(1, Day.between(start, last) + 1).toDouble()
    fun frac(d: String) = (Day.between(start, d) / span).coerceIn(0.0, 1.0)
    val off = dayOff(today)
    val phase = when {
        today < start -> TermPhase.BEFORE
        today > last -> TermPhase.AFTER
        finalsStart != null && finalsEnd != null && today in finalsStart..finalsEnd -> TermPhase.FINALS
        today > end -> TermPhase.BETWEEN
        off != null -> TermPhase.DAYOFF
        else -> TermPhase.CLASSES
    }
    return TermStatus(
        phase, week(today), week(end), Day.between(today, start), Day.between(today, end), finalsStart?.let { Day.between(today, it) }, Day.between(today, last),
        daysOff.orEmpty().filter { it.last >= today }.minByOrNull { it.start }, off,
        if (today < start) 0.0 else if (today > last) 1.0 else (Day.between(start, today) + 0.5) / span,
        daysOff.orEmpty().filter { it.start <= last && it.last >= start }.map { TermMark(false, frac(it.start), frac(Day.add(1, it.last))) } +
            listOfNotNull(finalsStart?.let { TermMark(true, frac(it), 1.0) }),
    )
}

/** Which term Today shows: the one you picked, else the term in session, the next to start, the newest undated one with classes, then the latest to end. */
fun pickTerm(terms: List<Term>, filter: String, today: String = Day.today): Term? {
    if (filter.startsWith("term:")) return terms.firstOrNull { it.name == filter.drop(5) }
    val live = terms.filter { it.archived != true }; val dated = live.filter { it.hasDates }
    return dated.filter { it.startDate!! <= today && today <= it.lastDay!! }.maxByOrNull { it.startDate!! }
        ?: dated.filter { it.startDate!! > today }.minByOrNull { it.startDate!! }
        ?: live.filter { !it.hasDates && (it.classes ?: 0) > 0 }.maxByOrNull { termKey(it.name) }
        ?: dated.maxByOrNull { it.lastDay!! } ?: live.firstOrNull()
}

/** "today", "tomorrow", "in 5 days", "in 3 weeks". */
fun inDays(n: Int) = when { n == 0 -> "today"; n == 1 -> "tomorrow"; n == -1 -> "yesterday"; n < 0 -> "${-n} days ago"; n < 21 -> "in $n days"; else -> "in ${(n / 7.0).roundToInt()} weeks" }

/** Newest semester first: "Fall 2027" > "Summer 2027"; anything else last. */
fun termKey(term: String?): Int {
    val m = Regex("""(?i)(winter|spring|summer|fall)\D*(\d{4})""").find(term ?: "") ?: return -1
    return m.groupValues[2].toInt() * 10 + listOf("winter", "spring", "summer", "fall").indexOf(m.groupValues[1].lowercase())
}
