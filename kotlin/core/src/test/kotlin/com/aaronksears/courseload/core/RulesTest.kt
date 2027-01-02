package com.aaronksears.courseload.core

import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

/** The same cases as mac/tools/week-tests, ios/tools/quickadd-tests and frontend/tests/quickadd.test.mjs. */
class RulesTest {
    private val start = "2027-01-10"; private val today = "2027-01-13"
    private fun work(id: String, due: String, planned: String? = null, preferred: String? = null, status: String = "not_started", progress: Int = 0, time: String = "", steps: List<Boolean> = emptyList(), type: String = "homework", points: String? = null) =
        Assignment(id, "c", id, type, dueDate = due, dueTime = time, scheduledDate = planned, preferredDate = preferred, status = status, progress = progress, points = points, subtasks = steps.mapIndexed { i, d -> Subtask("s$i", "s", d) })
    private fun plan(vararg a: Assignment, held: Pair<String, String?>? = null, sunday: Boolean = true) = WeekPlan(a.toList(), start, today, sunday, held)
    private fun ids(l: List<Assignment>?) = l!!.joinToString("") { it.id }
    private fun on(p: WeekPlan, d: String) = ids(p.byDay["2027-01-$d"])

    @Test fun whereWorkShows() {
        assertEquals((10..16).map { "2027-01-$it" }, plan().days)
        assertEquals("a", on(plan(work("a", "2027-01-14")), "14"))
        assertEquals("a", on(plan(work("a", "2027-01-16", planned = "2027-01-12")), "12"))
        assertEquals("a", on(plan(work("a", "2027-01-16", preferred = "2027-01-11")), "11"))
        assertEquals("a", ids(plan(work("a", "2027-02-01")).unplanned))
        assertEquals("", ids(plan(work("a", "2027-02-01", planned = "2027-01-20")).unplanned))
        assertEquals("a", ids(plan(work("a", "2027-02-01", planned = "2027-01-05")).unplanned))
        assertEquals("", ids(plan(work("a", "2027-02-01", status = "done"), work("b", "2027-01-02", status = "done")).unplanned))
        plan(work("a", "2027-01-14"), held = "a" to "2027-01-11").let { assertEquals("a", on(it, "11")); assertEquals("", on(it, "14")) }
        assertEquals("a", ids(plan(work("a", "2027-01-14"), held = "a" to null).unplanned))
        assertEquals("elnd", on(plan(work("d", today, status = "done", time = "08:00"), work("n", today), work("l", today, time = "23:59"), work("e", today, time = "09:00")), "13"))
        assertEquals((11..16).map { "2027-01-$it" }, plan(sunday = false).days)
        assertEquals("a", ids(plan(work("a", start), sunday = false).unplanned))
        assertEquals("", ids(plan(work("a", start, status = "done"), sunday = false).unplanned))
    }
    @Test fun averages() {
        val p = plan(work("a", today, status = "done", progress = 40), work("b", today, status = "in_progress", progress = 45), work("c", today))
        assertEquals(48, p.progress); assertEquals(2, p.left); assertEquals(0, plan().progress)
    }
    @Test fun celebrations() {
        fun cheer(type: String, points: String? = null, vararg rest: Assignment): String? { val a = work("a", today, status = "done", type = type, points = points); return Finish.of(a, listOf(a) + rest, today)?.let { if (it.week) "week" else "work" } }
        val rest = arrayOf(work("b", start, status = "done"), work("c", "2027-01-16", status = "done"))
        assertEquals("work", cheer("exam")); assertEquals("work", cheer("project")); assertEquals("work", cheer("homework", "50"))
        assertNull(cheer("homework", "49")); assertNull(cheer("homework", null, work("b", today, status = "done")))
        assertEquals("week", cheer("homework", null, *rest)); assertEquals("week", cheer("exam", null, *rest))
        assertNull(cheer("homework", null, *rest, work("d", today))); assertEquals("week", cheer("homework", null, *rest, work("d", "2027-01-17")))
        assertNull(cheer("homework", null, *rest, work("d", "2027-02-01", planned = today)))
        val a = work("a", today, status = "done")
        assertEquals("This week is cleared", Finish.of(a, listOf(a) + rest, today)?.note); assertEquals("The week of Jan 10 is cleared", Finish.of(a, listOf(a) + rest, "2027-01-20")?.note)
    }
    @Test fun whatIsSaved() {
        val fresh = work("a", "2027-01-14"); val some = work("a", "2027-01-14", planned = "2027-01-12", status = "in_progress", progress = 45); val done = work("a", "2027-01-14", status = "done", progress = 100)
        assertEquals(patch("progress" to 5, "status" to "in_progress"), WeekPlan.progress(fresh, 5))
        assertEquals(patch("progress" to 70), WeekPlan.progress(some, 70)); assertEquals(patch("progress" to 100, "status" to "done"), WeekPlan.progress(some, 100))
        assertEquals(patch("progress" to 60, "status" to "in_progress"), WeekPlan.progress(done, 60)); assertEquals(patch("progress" to 0, "status" to "not_started"), WeekPlan.progress(done, 0))
        assertNull(WeekPlan.progress(some, 45)); assertNull(WeekPlan.move(some, "2027-01-12")); assertNull(WeekPlan.move(fresh, null))
        assertEquals(patch("scheduled_date" to "2027-01-11"), WeekPlan.move(fresh, "2027-01-11")); assertEquals(patch("scheduled_date" to null), WeekPlan.move(some, null))
        assertEquals(patch("scheduled_date" to null), WeekPlan.undo(patch("scheduled_date" to "2027-01-11"), fresh)); assertEquals(patch("scheduled_date" to "2027-01-12"), WeekPlan.undo(patch("scheduled_date" to null), some))
        assertEquals(patch("progress" to 45, "status" to "in_progress"), WeekPlan.undo(patch("progress" to 100, "status" to "done"), some))
        val paused = work("a", today, status = "done", progress = 45)
        assertEquals(patch("status" to "done"), WeekPlan.status(some, WorkStatus.DONE)); assertEquals(patch("status" to "in_progress"), WeekPlan.status(paused, WorkStatus.IN_PROGRESS))
        assertEquals(patch("status" to "in_progress", "progress" to 0), WeekPlan.status(done, WorkStatus.IN_PROGRESS)); assertEquals(patch("status" to "not_started", "progress" to 0), WeekPlan.status(paused, WorkStatus.NOT_STARTED))
        assertNull(WeekPlan.status(fresh, WorkStatus.NOT_STARTED))
        var round = done; for (s in listOf(WorkStatus.NOT_STARTED, WorkStatus.IN_PROGRESS, WorkStatus.DONE, WorkStatus.NOT_STARTED)) { round = WeekPlan.applied(WeekPlan.status(round, s)!!, round); assertEquals(s, round.work); assertEquals(if (s == WorkStatus.DONE) 100 else 0, round.effectiveProgress) }
    }
    @Test fun checklists() {
        val list = work("a", today, status = "in_progress", progress = 33, steps = listOf(false, true, false))
        val ticked = WeekPlan.applied(patch("status" to "done"), list); val again = WeekPlan.applied(patch("status" to "in_progress"), ticked); val none = WeekPlan.applied(patch("status" to "not_started"), ticked)
        assertTrue(ticked.subtasks!!.all { it.done } && ticked.progress == 100)
        assertEquals(listOf(true, true, false), again.subtasks!!.map { it.done }); assertEquals(67, again.effectiveProgress)
        assertTrue(none.subtasks!!.none { it.done } && none.effectiveProgress == 0)
        assertEquals(patch("done_items" to listOf("s1"))["done_items"], WeekPlan.undo(patch("status" to "done"), list)["done_items"])
        assertEquals(list, WeekPlan.applied(WeekPlan.undo(patch("status" to "done"), list), ticked))
    }
    @Test fun names() {
        assertEquals(listOf("This Week", "Next Week", "Last Week", "In 3 Weeks", "3 Weeks Ago"), listOf("2027-01-10", "2027-01-17", "2027-01-03", "2027-01-31", "2026-12-20").map { Day.weekName(it, today) })
        assertEquals(listOf("Today", "Tomorrow", "Yesterday", "In 4 Days", "4 Days Ago"), listOf("2027-01-13", "2027-01-14", "2027-01-12", "2027-01-17", "2027-01-09").map { Day.dayName(it, today) })
        assertEquals("today", Day.inline(Day.today)); assertTrue("Jan" in Day.inline("2027-01-09"))
        assertEquals("2026-02-30", Day.add(1, "2026-02-30")); assertEquals(0, Day.weekday("2027-01-10"))
        assertEquals("9 to 10:30 AM", BlockTime.range(540, 90)); assertEquals("11 AM to 1 PM", BlockTime.range(660, 120)); assertEquals("1h 30m", BlockTime.duration(90))
        assertEquals(listOf(0 to 2, 1 to 2, 0 to 1), BlockTime.lanes(listOf(540 to 600, 570 to 630, 630 to 660)))
    }
    @Test fun theDay() {
        fun klass(id: String, days: String, a: String, b: String) = Klass(id, id, days, a, b, "T", room = "R1")
        fun day(d: String = today, off: String = "2027-02-02", blocks: List<WorkBlock> = emptyList(), work: List<Assignment> = emptyList()) =
            DayPlan(d, today, listOf(klass("c", "M,W,F", "09:00", "09:50"), klass("m", "TTh", "10:00", "11:00")), listOf(Term("T", "2027-01-04", "2027-04-20", listOf(DayOff(off)))), emptyList(), blocks, work)
        fun block(id: String, s: String, n: Int, a: String? = null) = WorkBlock(id, a, "free", today, s, n)
        assertEquals("c", day().slots.single().title); assertEquals("m", day("2027-01-14").slots.single().title)
        assertTrue(day(off = today).slots.isEmpty() && day("2027-01-01").slots.isEmpty() && day("2027-04-21").slots.isEmpty())
        val hw = work("a", "2027-01-14"); val b = block("x", "15:30", 60, "a")
        assertEquals(90, day(blocks = listOf(b, block("y", "12:00", 30)), work = listOf(hw)).planned); assertEquals("a", day(blocks = listOf(b), work = listOf(hw)).slots.last().title)
        assertEquals(0, day(blocks = listOf(block("x", "15:30", 60, "gone"))).planned)
        assertEquals("", ids(day(blocks = listOf(b), work = listOf(hw)).needs)); assertEquals("a", ids(day(work = listOf(hw)).needs))
        assertEquals("o", ids(day(work = listOf(work("o", "2027-01-02"))).needs)); assertEquals("", ids(day("2027-01-15", work = listOf(work("o", "2027-01-02"))).needs))
        assertEquals(13 * 60 to 22 * 60, day(blocks = listOf(block("x", "12:00", 60))).longestFree(8 * 60)); assertNull(day().longestFree(21 * 60 + 45))
        assertEquals(600, day().firstFree(60, 500)); assertEquals(510, day().firstFree(30, 500))
        day(blocks = listOf(block("x", "05:30", 30), block("y", "23:00", 45))).let { assertEquals(300, it.from); assertEquals(1440, it.to) }
    }
    @Test fun todos() {
        val l = listOf("a" to null, "b" to "2027-01-14", "c" to "2027-01-14", "d" to null).map { Todo(it.first, it.first, it.second) }
        fun o(x: List<Todo>) = x.joinToString("") { it.id }
        Todo.moving("d", "b", l).let { assertEquals("adbc", o(it)); assertEquals("2027-01-14", it[1].date) }
        assertNull(Todo.moving("c", "a", l)[0].date); assertEquals("acdb", o(Todo.moving("b", null, l)))
        assertEquals("bca", o(Todo.on("2027-01-14", Todo.moving("a", null, l, "2027-01-14")))); assertEquals("bac", o(Todo.on("2027-01-14", Todo.moving("a", "c", l, "2027-01-14"))))
        assertEquals(l, Todo.moving("a", "a", l)); assertEquals("cbad", o(Todo.open(Todo.moving("c", "b", l))))
    }
    @Test fun semesters() {
        val t = Term("Winter 2027", "2027-01-04", "2027-04-14", listOf(DayOff("2027-01-18", null, "MLK Day")), "2027-04-16", "2027-04-21")
        t.status("2027-01-13").let { assertEquals(TermPhase.CLASSES, it.phase); assertEquals(2, it.week); assertEquals(15, it.weeks); assertEquals("MLK Day", it.nextOff?.label) }
        assertEquals(listOf(TermPhase.BEFORE, TermPhase.DAYOFF, TermPhase.BETWEEN, TermPhase.FINALS, TermPhase.AFTER), listOf("2027-01-01", "2027-01-18", "2027-04-15", "2027-04-16", "2027-05-01").map { t.status(it).phase })
        assertEquals(TermPhase.NODATES, Term("x").status(today).phase); assertTrue(termKey("Fall 2027") > termKey("Summer 2027") && termKey("Winter 2028") > termKey("Fall 2027") && termKey("x") == -1)
        assertEquals(t, pickTerm(listOf(Term("Old", "2026-01-01", "2026-04-01"), t), "current", today))
    }
    @Test fun icons() {
        fun g(n: String, c: String? = null) = ClassIcon.guess(n, c).id
        assertEquals("microbe", g("Microbiology")); assertEquals("flask", g("Organic Chemistry")); assertEquals("trend", g("Microeconomics")); assertEquals("flask", g("Lab", "CHEM 101")); assertEquals("closed", g("Zzz"))
    }

    private val classes = listOf(Klass("bio", "Biology", "M,W,F", classNumber = "BIO 100"), Klass("chem", "Organic Chemistry", "Tu,Th", classNumber = "CHEM 351", nicknames = "orgo, ochem"),
        Klass("calc", "Calculus II", classNumber = "MATH 113"), Klass("eng", "English Composition", classNumber = "WRTG 150"))
    private fun said(text: String, title: String? = null, klass: String? = null, due: String? = null, time: String? = null, type: String? = null, points: String? = null) {
        val r = QuickAdd.parse(text, classes, LocalDate.of(2026, 12, 15))
        for ((want, got) in listOf(title to r.title, klass to r.classId, due to r.dueDate, time to r.dueTime, type to r.type, points to r.points)) if (want != null) assertEquals(text, want, got)
    }
    @Test fun quickAdd() {
        said("Bio lab report Thu 11:59", "Lab report", "bio", "2026-12-17", "23:59", "homework"); said("orgo quiz tomorrow", "Quiz", "chem", "2026-12-16", "23:59", "quiz")
        said("read ch 4 for calc by fri 5pm", "Read ch 4", "calc", "2026-12-18", "17:00", "reading"); said("WRTG 150 essay draft 12/18 20pts", "Essay draft", "eng", "2026-12-18", null, "project", "20")
        said("midterm 2 bio next thu", "Midterm 2", "bio", "2026-12-24", null, "exam"); said("chem problem set next class", "Problem set", "chem", "2026-12-17")
        said("calc hw in 3 days noon", null, "calc", "2026-12-18", "12:00"); said("BIO100 exam Dec 22 9am", null, "bio", "2026-12-22", "09:00", "exam")
        said("english comp paper on 1/5 at 3", "Paper", "eng", "2027-01-05", "15:00"); said("ochem final exam tonight midnight", "Final exam", "chem", "2026-12-15", "23:59")
        said("bio reading 18th of december 11:59 pm", "Reading", null, "2026-12-18", "23:59"); said("Tue worksheet bio", due = "2026-12-22"); said("bio worksheet in 2 weeks", due = "2026-12-29")
        said("bio worksheet 12/18/2026 8:30am", due = "2026-12-18", time = "08:30"); said("bio worksheet 10 points 5p", points = "10", time = "17:00"); said("calc 12/31 hw", "Hw", due = "2026-12-31")
        said("calc hw 1/2", due = "2027-01-02"); said("bio worksheet", due = ""); said("calc worksheet next class", "Worksheet next class", due = "")
        assertNull(QuickAdd.parse("worksheet fri", classes).classId)
    }
    @Test fun repeats() {
        fun r(f: Repeat, a: String, b: String, d: List<Int> = emptyList()) = f.dates(LocalDate.parse(a), LocalDate.parse(b), d).joinToString(",") { it.toString().drop(5) }
        assertEquals("12-15,12-22,12-29,01-05", r(Repeat.WEEKLY, "2026-12-15", "2027-01-05")); assertEquals("12-15,12-17,12-22,12-24", r(Repeat.WEEKLY, "2026-12-15", "2026-12-25", listOf(1, 3)))
        assertEquals("12-16,12-28,12-30,01-11,01-13", r(Repeat.BIWEEKLY, "2026-12-16", "2027-01-15", listOf(0, 2)))
        assertEquals("01-31,02-28,03-31,04-30", r(Repeat.MONTHLY, "2027-01-31", "2027-04-30")); assertEquals("12-30,12-31,01-01", r(Repeat.DAILY, "2026-12-30", "2027-01-01"))
    }
}
