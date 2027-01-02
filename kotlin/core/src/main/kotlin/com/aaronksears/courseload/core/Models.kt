@file:OptIn(ExperimentalSerializationApi::class)

package com.aaronksears.courseload.core

import com.aaronksears.courseload.ClassInfo
import com.aaronksears.courseload.TermInfo
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*

// The server's data as the native screens use it (backend/app/schemas.py, ios/Core/SchoolData.swift).
// Days stay as the server's "2027-01-14" text, which sorts correctly and has no time-zone surprises.

val json = Json { ignoreUnknownKeys = true; coerceInputValues = true; encodeDefaults = true; namingStrategy = JsonNamingStrategy.SnakeCase }

@Serializable data class Klass(
    val id: String, val name: String, val meetingDays: String? = null, val startTime: String? = null, val endTime: String? = null,
    val term: String? = null, val color: String? = null, val archived: Boolean? = null, val room: String? = null, val location: String? = null,
    val classNumber: String? = null, val section: String? = null, val professor: String? = null, val credits: String? = null, val notes: String? = null,
    val siteUrl: String? = null, val nicknames: String? = null, val summaryInstructions: String? = null,
    /** A name from ClassIcon's list. Empty picks one from the class's name. */
    val icon: String? = null,
    /** A color for the icon alone. Empty uses the class's color. */
    val iconColor: String? = null,
) {
    /** What the recorder and the timetable need. */
    val info get() = ClassInfo(id, name, meetingDays, startTime, endTime, term, color, archived == true)
    val code get() = classNumber?.ifEmpty { null } ?: name
}

@Serializable data class DayOff(val start: String, val end: String? = null, val label: String? = null) { val last get() = end ?: start }
@Serializable data class Term(
    val name: String, val startDate: String? = null, val endDate: String? = null, val daysOff: List<DayOff>? = null,
    val finalsStart: String? = null, val finalsEnd: String? = null, val classes: Int? = null, val archived: Boolean? = null,
) {
    val info get() = TermInfo(name, startDate, endDate, daysOff.orEmpty().map { com.aaronksears.courseload.DayOff(it.start, it.end) })
}

@Serializable data class Subtask(val id: String, val title: String, val done: Boolean = false, val position: Int? = null)

@Serializable data class Assignment(
    val id: String, val classId: String, val title: String, val type: String = "other", val description: String? = null,
    val dueDate: String, val dueTime: String? = null, val preferredDate: String? = null, val scheduledDate: String? = null,
    val points: String? = null, val status: String = "not_started", val progress: Int? = null,
    val externalSource: String? = null, val externalUrl: String? = null, val seriesId: String? = null, val fileCount: Int? = null,
    val subtasks: List<Subtask>? = null, val studyForId: String? = null, val estimatedMinutes: Int? = null, val windowStart: String? = null,
) {
    val kind get() = Kind.of(type)
    val work get() = WorkStatus.of(status)
    val isDone get() = status == "done"
    /** The day you picked, else your preferred day, else the day it's due. */
    val plannedDate get() = scheduledDate ?: preferredDate ?: dueDate
    /** Done is always 100. */
    val effectiveProgress get() = if (isDone) 100 else (progress ?: 0).coerceIn(0, 100)
    val isTest get() = kind == Kind.EXAM || kind == Kind.QUIZ
}

@Serializable data class WorkBlock(val id: String, val assignmentId: String? = null, val title: String = "", val date: String, val start: String, val minutes: Int, val done: Boolean = false)
@Serializable data class TemplateSubtask(val title: String)
@Serializable data class Template(
    val id: String, val name: String, val title: String? = null, val type: String? = null, val description: String? = null,
    val points: String? = null, val dueTime: String? = null, val leadDays: Int? = null, val subtasks: List<TemplateSubtask>? = null,
)
@Serializable data class AssignmentFile(val id: String, val assignmentId: String, val filename: String, val contentType: String = "", val size: Long = 0, val createdAt: String = "")

@Serializable data class CalEvent(
    val key: String, val title: String, val place: String = "", val calendar: String = "", val color: String = "", val allDay: Boolean = false,
    val busy: Boolean = true, val start: String = "", val end: String = "",
) {
    val time: String get() {
        val s = BlockTime.minutes(start); val e = BlockTime.minutes(end)
        return if (allDay || s == null || e == null) "All day" else if (s == e) BlockTime.clock(s) else BlockTime.range(s, e - s)
    }
}
@Serializable data class DaySchedule(val date: String, val events: List<CalEvent> = emptyList(), val meetings: List<Meets> = emptyList(), val blocks: List<Planned> = emptyList(), val work: List<Job> = emptyList()) {
    @Serializable data class Meets(val title: String, val color: String = "", val place: String = "", val start: String = "", val end: String = "")
    @Serializable data class Planned(val title: String, @kotlinx.serialization.SerialName("class") val klass: String = "", val color: String = "", val start: String = "", val minutes: Int = 0)
    @Serializable data class Job(val title: String, @kotlinx.serialization.SerialName("class") val klass: String = "", val color: String = "", val type: String = "", val due: Boolean = true, val dueDate: String = "", val dueTime: String? = null) {
        val line get() = if (due) "$klass, due" + (Day.time(dueTime)?.let { " $it" } ?: "") else "$klass, planned, due ${Day.format(dueDate, Day.SHORT)}"
    }
}
@Serializable data class PersonSchedule(val days: List<DaySchedule> = emptyList(), val person: Person = Person(), val shares: Shares = Shares(), val classes: List<Course> = emptyList()) {
    @Serializable data class Person(val id: String = "", val name: String = "")
    @Serializable data class Shares(val classes: Boolean = true, val week: Boolean = true, val day: Boolean = true)
    @Serializable data class Course(val name: String, val color: String = "", val days: String = "", val start: String = "", val end: String = "", val place: String = "") { val line get() = listOf(days.split(',').filter { it.isNotEmpty() }.joinToString(" "), Shared.range(start, end), place).filter { it.isNotEmpty() }.joinToString(", ").ifEmpty { "No meeting time" } }
    val first get() = Shared.first(person.name)
}

enum class Kind(val label: String, val color: Int) {
    HOMEWORK("Homework", 0x6B7F3A), READING("Reading", 0x4F7088), EXAM("Exam", 0xB04A3C), QUIZ("Quiz", 0xB47F1C),
    PROJECT("Project", 0x85608F), STUDY("Study", 0x2D6E6A), OTHER("Other", 0x7A746A);
    val raw = name.lowercase()
    companion object { fun of(s: String?) = entries.firstOrNull { it.raw == s } ?: OTHER }
}

enum class WorkStatus(val raw: String, val label: String) {
    NOT_STARTED("not_started", "Not started"), IN_PROGRESS("in_progress", "In progress"), DONE("done", "Done");
    /** Tapping the circle steps through the three. */
    val next get() = entries[(ordinal + 1) % 3]
    companion object { fun of(s: String?) = entries.firstOrNull { it.raw == s } ?: NOT_STARTED }
}

@Serializable data class Todo(
    val id: String, val title: String,
    /** The day it shows on in Week; null is any time. */
    val date: String? = null, val status: String = "not_started",
) {
    val isDone get() = status == "done"
    val isLate get() = !isDone && date != null && date < Day.today
    /** Assignments and to-dos drag side by side in Week, so a to-do's drag id is marked. */
    val dragId get() = "todo:$id"

    companion object {
        /** By day, undated last, and otherwise as they were added (frontend/src/lib/todos.js). */
        fun open(l: List<Todo>) = l.filter { !it.isDone }.sortedBy { it.date ?: "9999" }
        fun done(l: List<Todo>) = l.filter { it.isDone }.sortedByDescending { it.date ?: "" }
        fun on(day: String, l: List<Todo>) = l.filter { it.date == day }.let { m -> m.filter { !it.isDone } + m.filter { it.isDone } }

        /** The list with one to-do moved in front of another, or last. It takes the day it's dropped on, or the day of the one it's dropped on. */
        fun moving(id: String, before: String?, list: List<Todo>, day: String? = null): List<Todo> {
            val t = list.firstOrNull { it.id == id }
            if (t == null || id == before) return list
            val out = list.filter { it.id != id }.toMutableList()
            val at = out.indexOfFirst { it.id == before }
            if (at >= 0) out.add(at, t.copy(date = day ?: out[at].date)) else out.add(t.copy(date = day ?: t.date))
            return out
        }
    }
}

// Changes

/** Some fields to change, by the server's names. JsonNull clears one. */
typealias Patch = Map<String, JsonElement>

fun element(v: Any?): JsonElement = when (v) {
    null -> JsonNull
    is JsonElement -> v
    is Boolean -> JsonPrimitive(v)
    is Number -> JsonPrimitive(v)
    is List<*> -> JsonArray(v.map(::element))
    is Map<*, *> -> JsonObject(v.entries.associate { it.key.toString() to element(it.value) })
    else -> JsonPrimitive(v.toString())
}
fun patch(vararg p: Pair<String, Any?>): Patch = p.associate { it.first to element(it.second) }

inline fun <reified T> T.with(p: Patch): T = json.decodeFromJsonElement(JsonObject(json.encodeToJsonElement(this).jsonObject + p))
