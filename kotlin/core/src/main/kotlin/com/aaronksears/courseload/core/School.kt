package com.aaronksears.courseload.core

import com.aaronksears.courseload.Schedule
import java.time.Duration
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneOffset
import kotlin.math.roundToInt
import kotlinx.serialization.Serializable

// Starting a semester, school feeds, calendars, family schedules and what Settings shows, without any screens.

/** A server time, with or without a zone. Without one it's UTC. */
fun instant(s: String?): Instant? = s?.ifEmpty { null }?.let { runCatching { Instant.parse(it) }.getOrNull() ?: runCatching { java.time.OffsetDateTime.parse(it).toInstant() }.getOrNull() ?: runCatching { LocalDateTime.parse(it).toInstant(ZoneOffset.UTC) }.getOrNull() }
fun ago(s: String?, now: Instant = Instant.now()): String { val m = Duration.between(instant(s) ?: return "never", now).toMinutes(); val h = (m / 60.0).roundToInt()
    return if (m < 1) "just now" else if (m < 60) "$m min ago" else if (h < 24) "$h hr ago" else plural((h / 24.0).roundToInt(), "day") + " ago" }
fun size(n: Long): String { var v = n.toDouble(); val units = listOf("bytes", "KB", "MB", "GB", "TB"); var i = 0; while (v >= 1000 && i < 4) { v /= 1000; i++ }; return (if (i < 2 || v >= 100) "${v.roundToInt()}" else "%.1f".format(v)) + " " + units[i] }
/** A web address as typed, made whole. Null when it isn't one. */
fun webAddress(s: String): String? { val t = s.trim(); if (t.isEmpty()) return null; val u = runCatching { java.net.URI(if ("://" in t) t else "https://$t") }.getOrNull() ?: return null; return u.toString().takeIf { u.scheme in listOf("http", "https") && u.host?.contains('.') == true } }
private fun some(n: Int, one: String, many: String) = "$n ${if (n == 1) one else many}"
fun classes(n: Int) = some(n, "class", "classes")

object ClassColors { val all = listOf("#B5603E", "#6B7F3A", "#C98E82", "#2D6E6A", "#C4952F", "#85608F", "#4F7088", "#8A9A5B", "#9C4A2F", "#B39B72") }
/** Days a class meets, in the order the server keeps them. */
object MeetDays { val all = listOf("Su", "M", "Tu", "W", "Th", "F", "Sa"); private val week = listOf(7, 1, 2, 3, 4, 5, 6)
    fun of(s: String?): Set<Int> = Schedule.weekdays(s).map { week.indexOf(it.value) }.toSet()
    fun text(on: Set<Int>) = on.sorted().joinToString(",") { all[it] }; val names = listOf("Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday") }

// Semesters

val Term.line: String get() = listOfNotNull(classes(classes ?: 0), if (startDate != null && endDate != null) "${Day.format(startDate, Day.SHORT)} to ${Day.format(endDate, Day.SHORT)}" else "no dates yet",
    finalsStart?.let { "finals ${Day.format(it, Day.SHORT)}" + if (finalsEnd != null && finalsEnd != it) " to ${Day.format(finalsEnd, Day.SHORT)}" else "" }, daysOff?.size?.takeIf { it > 0 }?.let { some(it, "day off", "breaks and days off") }).joinToString(", ")
/** The semester you're most likely setting up today. */
fun nextSemester(today: String = Day.today): Pair<String, Int> { val y = today.take(4).toInt(); val m = today.substring(5, 7).toInt(); return if (m >= 11) "Winter" to y + 1 else (if (m <= 2) "Winter" else if (m <= 4) "Spring" else if (m <= 6) "Summer" else "Fall") to y }

// Feeds

@Serializable data class SyncResult(val ok: Boolean = false, val error: String? = null, val added: Int = 0, val updated: Int = 0, val skipped: Int = 0, val classesCreated: List<String> = emptyList()) {
    val words get() = if (!ok) error ?: "That link didn't work." else "$added new, $updated updated." + (if (classesCreated.isEmpty()) "" else " New classes: ${classesCreated.joinToString(", ")}.") + if (skipped > 0) " $skipped skipped." else "" }
@Serializable data class SyncSource(val id: String, val kind: String = "", val label: String = "", val classId: String? = null, val lastSyncedAt: String? = null, val lastStatus: String? = null, val includeNew: Boolean = true, val courses: List<Course> = emptyList()) {
    @Serializable data class Course(val course: String, val classId: String? = null, val skip: Boolean = false, val count: Int = 0, val inFeed: Int = 0)
    val failed get() = lastStatus?.startsWith("Error") == true
    val name get() = label.ifEmpty { Feed.of(kind)?.label ?: kind }
    val line get() = "Synced ${ago(lastSyncedAt)}" + (lastStatus?.replace(Regex("^(OK|Error): "), "")?.ifEmpty { null }?.let { ", $it" } ?: "")
}
/** What the server answers after a change to a feed. */
@Serializable data class SyncAnswer(val source: SyncSource? = null, val result: SyncResult? = null, val moved: Int? = null, val removed: Int? = null, val kept: Int? = null)
enum class Feed(val id: String, val label: String, val where: String, val hint: String) {
    CANVAS("canvas_feed", "Canvas", "In Canvas: Calendar, then Calendar Feed at the bottom right.", "https://…/feeds/calendars/user_….ics"),
    SUITE("learning_suite_feed", "Learning Suite", "In a course's Schedule: Get iCalendar Feed.", "https://learningsuite.byu.edu/…"),
    TOKEN("canvas_api", "Canvas token", "For points and submitted work. In Canvas: Account, Settings, New Access Token.", "https://byu.instructure.com");
    companion object { fun of(s: String) = entries.firstOrNull { it.id == s } }
}

// Calendars

@Serializable data class Calendar(val id: String, val name: String = "", val color: String = "", val shared: Boolean = true, val events: Int = 0, val error: String = "", /** Repeating events left out. Null from a server that can't yet. */ val hidden: Int? = null)
@Serializable data class Repeating(val key: String, val title: String = "", @kotlinx.serialization.SerialName("when") val time: String = "", val sameAs: String = "", val hidden: Boolean = false)
val calendarColors = listOf("#2D6296", "#A84F2E", "#3F7D58", "#7A4E9E", "#B7791F", "#B23A6B")

// Family

@Serializable data class FamilyPerson(val id: String, val name: String = "", val me: Boolean = false, val classes: Boolean = false, val week: Boolean = false, val day: Boolean = false)
@Serializable data class Family(val canInvite: Boolean = false, val members: List<Member> = emptyList(), val membership: Membership? = null) {
    @Serializable data class Member(val id: String, val name: String = "", val username: String = "", val status: String = "", val spentUsd: Double = 0.0)
    @Serializable data class Membership(val id: String, val ownerName: String = "", val status: String = "")
}
@Serializable data class AccountRequest(val id: String, val name: String = "", val username: String = "", val createdAt: String = "", val taken: Boolean = false, val repeated: Boolean = false)

/** Two or more people's days side by side. */
object Shared {
    enum class Kind { MEETING, EVENT, BLOCK }
    data class Item(val id: String, val kind: Kind, val title: String, val sub: String, val color: String, val start: Int, val end: Int, val busy: Boolean)
    data class Gap(val start: Int, val end: Int)
    fun first(name: String) = name.trim().substringBefore(' ')
    fun range(a: String, b: String): String { val s = BlockTime.minutes(a) ?: return ""; val e = BlockTime.minutes(b) ?: return ""; return BlockTime.range(s, e - s) }

    fun items(d: DaySchedule): List<Item> = buildList {
        d.meetings.forEachIndexed { i, m -> val s = BlockTime.minutes(m.start); val e = BlockTime.minutes(m.end); if (s != null && e != null) add(Item("m$i", Kind.MEETING, m.title, m.place, m.color, s, e, true)) }
        for (x in d.events) if (!x.allDay) { val s = BlockTime.minutes(x.start); val e = BlockTime.minutes(x.end); if (s != null && e != null) add(Item(x.key, Kind.EVENT, x.title, x.place, x.color, s, e, x.busy)) }
        d.blocks.forEachIndexed { i, b -> BlockTime.minutes(b.start)?.let { add(Item("b$i", Kind.BLOCK, b.title, b.klass, b.color, it, it + b.minutes, true)) } }
    }.sortedWith(compareBy<Item> { it.start }.thenByDescending { it.end })

    /** The stretches between 8 AM and 10 PM when nobody has anything on, 30 minutes or longer. */
    fun free(days: List<DaySchedule>, from: Int = 8 * 60, to: Int = 22 * 60, shortest: Int = 30): List<Gap> { val out = mutableListOf<Gap>(); var at = from
        for ((s, e) in days.flatMap(::items).filter { it.busy }.sortedBy { it.start }.map { it.start to it.end } + (to to to)) { val end = minOf(s, to); if (end - at >= shortest) out += Gap(at, end); at = maxOf(at, e) }
        return out }

    /** Events on everyone's calendar show once across all columns, unless something else is on then. */
    fun split(days: List<DaySchedule>): Pair<List<Item>, List<List<Item>>> { val columns = days.map(::items); if (columns.size < 2) return emptyList<Item>() to columns
        val together = columns[0].filter { x -> x.kind == Kind.EVENT && columns.all { c -> c.any { it.id == x.id } && c.none { it.id != x.id && it.start < x.end && it.end > x.start } } }; val keys = together.map { it.id }.toSet()
        return together to columns.map { c -> c.filter { it.id !in keys } } }
    fun splitEvents(days: List<DaySchedule>): Pair<List<CalEvent>, List<DaySchedule>> { if (days.size < 2) return emptyList<CalEvent>() to days
        val together = days[0].events.filter { e -> days.all { d -> d.events.any { it.key == e.key } } }; val keys = together.map { it.key }.toSet()
        return together to days.map { d -> d.copy(events = d.events.filter { it.key !in keys }) } }
}

// What Settings shows

@Serializable data class Me(val name: String = "", val username: String = "", val isAdmin: Boolean = false, val accountRequests: Int = 0)
@Serializable data class DigestInfo(val enabled: Boolean = false, val time: String = "07:30", val timezone: String = "", val devices: List<Device> = emptyList(), val digests: List<One> = emptyList()) { @Serializable data class Device(val id: String, val label: String = ""); @Serializable data class One(val date: String = "", val title: String = "", val body: String = "") }
@Serializable data class TermExport(val term: String = "", val archived: Boolean = false, val classes: Int = 0, val assignments: Int = 0, val lectures: Int = 0, val photos: Int = 0, val photoBytes: Long = 0, val fileBytes: Long = 0, val audioBytes: Long = 0) {
    val name get() = term.ifEmpty { "No semester" }
    fun line(audio: Boolean) = listOfNotNull(classes(classes), plural(assignments, "assignment"), plural(lectures, "lecture"), if (photos > 0) plural(photos, "photo") else null, (fileBytes + photoBytes + if (audio) audioBytes else 0).takeIf { it > 0 }?.let { "about ${size(it)}" }).joinToString(", ")
}
@Serializable data class AudioStorage(val term: String = "", val bytes: Long = 0, val parts: Int = 0, val deletedParts: Int = 0) { val name get() = term.ifEmpty { "No semester" } }
@Serializable data class ClaudeAccount(val hasKey: Boolean = false, val sharedKeyFrom: String? = null, val keyHint: String = "", val summaryInstructions: String = "", val defaultInstructions: String = "", val creditWarnBelow: Double = 0.0) { val ownKey get() = hasKey && sharedKeyFrom.isNullOrEmpty(); val instructions get() = summaryInstructions.ifEmpty { defaultInstructions } }
@Serializable data class ClaudeUsage(val sharedKeyFrom: String? = null, val family: List<Person>? = null, val jobs: List<Job> = emptyList(), val topups: List<TopUp> = emptyList(), val spentUsd: Double = 0.0, val addedUsd: Double = 0.0, val remainingUsd: Double? = null, val warnBelow: Double = 0.0, val low: Boolean = false, val averageCostUsd: Double? = null, val inputTokens: Long = 0, val outputTokens: Long = 0, val byMonth: List<Month> = emptyList()) {
    @Serializable data class Person(val name: String = "", val spentUsd: Double = 0.0, val requests: Int = 0)
    @Serializable data class Job(val id: String, val recordingTitle: String? = null, val kind: String? = null, val status: String = "", val createdAt: String = "", val inputTokens: Int? = null, val outputTokens: Int? = null, val costUsd: Double? = null)
    @Serializable data class TopUp(val id: String, val amountUsd: Double = 0.0, val date: String = "")
    @Serializable data class Month(val month: String, val costUsd: Double = 0.0, val summaries: Int = 0)
    /** Tokens in and out of an average summary of yours, or of a 50-minute lecture. */
    val usual: Pair<Int, Int> get() { val l = jobs.filter { it.status == "done" && it.kind == "summary" && (it.inputTokens ?: 0) > 0 }; return if (l.isEmpty()) 28000 to 5000 else l.sumOf { it.inputTokens ?: 0 } / l.size to l.sumOf { it.outputTokens ?: 0 } / l.size }
}
@Serializable data class ServerHealth(val disk: Disk = Disk(), val backups: Backups = Backups(), val tunnel: Tunnel = Tunnel(), val app: App = App()) {
    @Serializable data class Disk(val total: Long = 0, val used: Long = 0, val free: Long = 0, val percent: Double = 0.0, val low: Boolean = false, val parts: List<Part> = emptyList()); @Serializable data class Part(val id: String, val label: String = "", val bytes: Long = 0)
    @Serializable data class Backup(val name: String = "", val kind: String = "", val size: Long = 0, val at: String = ""); @Serializable data class Backups(val last: Backup? = null, val ok: Boolean = false, val recent: List<Backup> = emptyList(), val nightlyHour: Int = -1)
    @Serializable data class Tunnel(val state: String = "", val connections: Int? = null); @Serializable data class App(val version: String? = null, val uptimeSec: Double = 0.0)
}

/** Starting points that aren't saved yet. */
class Starter(val name: String, val type: String, val lead: Int, val steps: List<String>) { companion object { val all = listOf(
    Starter("Lab report", "project", 1, listOf("Read the lab handout", "Collect and organize data", "Draft methods and results", "Write the discussion", "Proofread and submit")),
    Starter("Essay", "project", 2, listOf("Pick a topic and thesis", "Gather sources", "Outline", "Write a first draft", "Revise", "Check citations and submit")),
    Starter("Problem set", "homework", 0, listOf("Read through every problem", "Do the ones you know", "Get help on the hard ones", "Write up and double-check")),
    Starter("Presentation", "project", 1, listOf("Outline the talk", "Build the slides", "Write speaker notes", "Practice out loud twice")),
    Starter("Reading response", "reading", 0, listOf("Do the reading", "Note two quotes", "Write the response"))) } }
