package com.aaronksears.courseload.core

import kotlin.math.*
import kotlinx.serialization.Serializable

// Topics, the concept map, study guides and explanations, without any screens (ios/Core/TopicData.swift, StudyPlan.swift).

fun plural(n: Int, word: String) = "$n $word${if (n == 1) "" else "s"}"

@Serializable data class ClassTopics(val topics: List<Topic> = emptyList(), val links: List<Link> = emptyList(), val lectures: List<Node> = emptyList(), val transcribed: Int = 0, val untagged: Int = 0, val queued: Int = 0, val estimateNew: Estimate? = null, val estimateAll: Estimate? = null, val error: String? = null) {
    @Serializable data class Lecture(val recordingId: String, val title: String? = null, val date: String, val emphasis: Int? = null, val exam: Boolean? = null, val why: String? = null, val moments: List<Moment> = emptyList())
    @Serializable data class Topic(val id: String, val name: String, val description: String? = null, val score: Double = 0.0, val lectures: List<Lecture> = emptyList(), val minutes: Double = 0.0, val exam: Boolean = false, val level: Int = 0, val first: String = "") {
        /** The meter's words for a level from 0 to 100, where the most stressed is 100. */
        val label get() = if (level >= 75) "Study first" else if (level >= 45) "Important" else if (level >= 20) "Good to know" else "Minor"
        val length get() = "about ${max(1, minutes.roundToInt())} min"
    }
    @Serializable data class Link(val a: String, val b: String, val count: Int = 1, val how: String? = null)
    @Serializable data class Node(val id: String, val title: String? = null, val date: String = "", val topicIds: List<String> = emptyList())
    @Serializable data class Estimate(val inputTokens: Int = 0, val outputTokens: Int = 0, val count: Int? = null)

    /** What a topic is joined to, and how. */
    fun related(id: String): List<Pair<Topic, String>> { val by = topics.associateBy { it.id }; return links.mapNotNull { l -> if (l.a != id && l.b != id) null else by[if (l.a == id) l.b else l.a]?.let { it to l.how.orEmpty() } } }
    fun sorted(by: Sort, find: String = ""): List<Topic> { val q = find.trim(); val l = topics.filter { q.isEmpty() || it.name.contains(q, true) || it.description?.contains(q, true) == true }
        return when (by) { Sort.STRESS -> l.sortedWith(compareByDescending<Topic> { it.score }.thenBy { it.name.lowercase() }); Sort.TAUGHT -> l.sortedWith(compareBy<Topic> { it.first }.thenByDescending { it.score }); Sort.NAME -> l.sortedBy { it.name.lowercase() } } }
    enum class Sort(val label: String) { STRESS("Most stressed"), TAUGHT("Order taught"), NAME("A to Z") }
}

/** The concept map: bigger dots were stressed more, and lines are connections a lecture made. Laid out like Obsidian's graph view. */
class TopicGraph(val nodes: List<Node>, val edges: List<Edge>) {
    class Node(val id: String, val label: String, val r: Float, val level: Int = 0, val exam: Boolean = false, /** Set on a lecture's dot. */ val recording: String? = null, val x: Float = 0f, val y: Float = 0f) { val isTopic get() = recording == null }
    class Edge(val from: String, val to: String, val lecture: Boolean, val weight: Int)

    /** A dot and everything one line away. */
    fun near(id: String) = edges.mapNotNull { if (it.from == id) it.to else if (it.to == id) it.from else null }.toSet() + id

    companion object {
        fun of(o: ClassTopics, withLectures: Boolean): TopicGraph {
            val nodes = o.topics.map { Node(it.id, it.name, 5 + sqrt(max(it.level, 4).toFloat()) * 1.35f, it.level, it.exam) }.toMutableList(); val ids = nodes.map { it.id }.toSet()
            val edges = o.links.filter { it.a in ids && it.b in ids }.map { Edge(it.a, it.b, false, it.count) }.toMutableList()
            if (withLectures) for (l in o.lectures) { val t = l.topicIds.filter { it in ids }; if (t.isEmpty()) continue; nodes += Node("lec:${l.id}", l.title ?: "Lecture", 3.5f, recording = l.id); t.forEach { edges += Edge("lec:${l.id}", it, true, 1) } }
            return TopicGraph(nodes, edges)
        }
        /** Joined dots pull together, every pair pushes apart, and a weak pull keeps loose ones near the middle. Seeded, so a class's map is the same each time and on every device. */
        fun laid(g: TopicGraph, seed: String, steps: Int = 320): TopicGraph {
            var h = 2166136261L.toInt(); for (b in seed.toByteArray()) h = (h xor b.toUByte().toInt()) * 16777619
            fun rand(): Double { h += 0x6d2b79f5; var t = h; t = (t xor (t ushr 15)) * (t or 1); t = t xor (t + (t xor (t ushr 7)) * (t or 61)); return (t xor (t ushr 14)).toUInt().toDouble() / 4294967296.0 }
            val n = g.nodes.size; val x = DoubleArray(n); val y = DoubleArray(n); val vx = DoubleArray(n); val vy = DoubleArray(n)
            for (i in 0 until n) { val a = i.toDouble() / max(1, n) * PI * 2; val d = 60 + rand() * 160; x[i] = cos(a) * d; y[i] = sin(a) * d }
            val at = HashMap<String, Int>(); g.nodes.forEachIndexed { i, v -> at.putIfAbsent(v.id, i) }; val joined = g.edges.mapNotNull { e -> Triple(at[e.from] ?: return@mapNotNull null, at[e.to] ?: return@mapNotNull null, e) }
            for (step in 0 until steps) { val cool = 1 - step.toDouble() / steps
                for (i in 0 until n) for (j in i + 1 until n) { var dx = x[i] - x[j]; var dy = y[i] - y[j]; var d2 = dx * dx + dy * dy
                    if (d2 < .01) { dx = rand() - .5; dy = rand() - .5; d2 = dx * dx + dy * dy }
                    val push = (if (!g.nodes[i].isTopic || !g.nodes[j].isTopic) 900 else 2600) / d2; val d = sqrt(d2); vx[i] += dx / d * push; vy[i] += dy / d * push; vx[j] -= dx / d * push; vy[j] -= dy / d * push }
                for ((a, b, e) in joined) { val dx = x[b] - x[a]; val dy = y[b] - y[a]; val d = max(sqrt(dx * dx + dy * dy), 1.0); val f = (d - if (e.lecture) 55 else 85) * .04 * min(3, e.weight); vx[a] += dx / d * f; vy[a] += dy / d * f; vx[b] -= dx / d * f; vy[b] -= dy / d * f }
                for (i in 0 until n) { vx[i] -= x[i] * .012; vy[i] -= y[i] * .012 * (800.0 / 560); val m = 30 * cool + 1; x[i] += (vx[i] * .5).coerceIn(-m, m); y[i] += (vy[i] * .5).coerceIn(-m, m); vx[i] *= .55; vy[i] *= .55 } }
            return TopicGraph(g.nodes.mapIndexed { i, v -> Node(v.id, v.label, v.r, v.level, v.exam, v.recording, x[i].toFloat(), y[i].toFloat()) }, g.edges)
        }
    }
    /** The biggest scale, up to 2.2, at which every dot and name fits in `w` by `h`, and where the middle goes. */
    fun fit(w: Float, h: Float): Triple<Float, Float, Float> {
        if (nodes.isEmpty() || w <= 0 || h <= 0) return Triple(1f, 0f, 0f)
        val half = nodes.map { if (it.isTopic) max(it.r + 4, min(it.label.length, 33) * 3.15f) else it.r + 4 }
        fun box(s: Float): FloatArray { val b = floatArrayOf(Float.MAX_VALUE, -Float.MAX_VALUE, Float.MAX_VALUE, -Float.MAX_VALUE); nodes.forEachIndexed { i, n -> b[0] = min(b[0], n.x * s - half[i]); b[1] = max(b[1], n.x * s + half[i]); b[2] = min(b[2], n.y * s - n.r); b[3] = max(b[3], n.y * s + n.r + 18) }; return b }
        var lo = .05f; var hi = 2.2f; repeat(30) { val m = (lo + hi) / 2; val b = box(m); if (b[1] - b[0] <= w && b[3] - b[2] <= h) lo = m else hi = m }
        val b = box(lo); return Triple(lo, -(b[0] + b[1]) / 2, -(b[2] + b[3]) / 2)
    }
}

/** The lecture moments that go with an assignment. */
@Serializable data class LectureLinks(val topics: List<Topic> = emptyList(), val recent: List<Recent> = emptyList(), val allTopics: List<Named> = emptyList(), val estimate: ClassTopics.Estimate? = null, val matched: Int? = null) {
    @Serializable data class Topic(val id: String, val name: String, val description: String? = null, val source: String = "", val lectures: List<ClassTopics.Lecture> = emptyList()) { val from get() = when (source) { "manual" -> "Added by you"; "claude" -> "Picked by Claude"; "match" -> "Matches the assignment"; else -> "" } }
    @Serializable data class Recent(val recordingId: String, val title: String? = null, val date: String, val topics: List<String> = emptyList())
    @Serializable data class Named(val id: String, val name: String)
}

// Studying for tests

@Serializable data class PlanPreview(val sessions: List<Session> = emptyList()) { @Serializable data class Session(val date: String, val title: String = "") }
@Serializable data class WorkChanged(val assignments: List<Assignment> = emptyList(), val deleted: List<String> = emptyList())

@Serializable data class ClassStudy(val exams: List<Exam> = emptyList(), val materials: List<Material> = emptyList(), /** Null from an older server. */ val notes: List<Note>? = null, val lectures: List<Lecture> = emptyList()) {
    @Serializable data class Exam(val id: String, val title: String = "", val type: String = "exam", val date: String? = null, val dueDate: String = "", val defaultStart: String? = null, val defaultEnd: String? = null, val lecturesInRange: Int = 0, val guide: Guide? = null) { val day get() = date ?: dueDate }
    @Serializable data class Guide(val id: String = "", val status: String? = null)
    @Serializable data class Lecture(val id: String, val title: String = "", val date: String = "", val hasSummary: Boolean = false, val hasTranscript: Boolean = false, val summaryWords: Int = 0, val transcriptWords: Int = 0, val summaryChars: Int? = null, val transcriptChars: Int? = null) {
        /** What would be sent: its summary, unless you asked for transcripts or there's only the other. */
        fun summarized(source: String) = source != "transcripts" && hasSummary || !hasTranscript
        fun words(source: String) = if (summarized(source)) summaryWords else transcriptWords
        fun chars(source: String) = (if (summarized(source)) summaryChars else transcriptChars) ?: 0
    }
    /** One of your notes with writing in it. */
    @Serializable data class Note(val id: String, val title: String = "", val date: String = "", val kind: String = "", val number: Int? = null, val words: Int = 0, val chars: Int = 0) { val name get() = if (kind != "lecture" || !title.startsWith(date)) title else number?.let { "Lecture $it" } ?: "Lecture notes" }
    /** The newest, if there's more than one. */
    val syllabus get() = materials.firstOrNull { it.kind == "syllabus" }
    companion object { fun guide(status: String?) = when (status) { "queued" -> "Being written"; "failed" -> "Didn't work"; "done" -> "Ready"; else -> "No guide yet" } }
}

/** What goes into a study guide, and so what it costs. */
data class GuidePicks(val lectures: Set<String> = emptySet(), val materials: Set<String> = emptySet(), val notes: Set<String> = emptySet(), val source: String = "summaries") {
    fun tokens(s: ClassStudy?, c: ClaudeSettings?): Pair<Int, Int> {
        val l = s?.lectures.orEmpty().filter { it.id in lectures }; val m = s?.materials.orEmpty().filter { it.usable && it.id in materials }; val n = s?.notes.orEmpty().filter { it.id in notes }
        val e = c?.guideEstimate ?: return ((l.sumOf { it.words(source) } + m.sumOf { it.words } + n.sumOf { it.words }) * 2.2).toInt() + 1500 to 12000 // an older server
        return e.inputTokens + ((l.sumOf { it.chars(source) } + m.sumOf { it.chars ?: 0 } + n.sumOf { it.chars }) / e.charsPerToken).toInt() to e.outputTokens
    }
}
@Serializable data class GuideStatus(val status: String = "none", val lecturesInRange: Int? = null)
@Serializable data class StudyGuide(
    val id: String, val classId: String = "", val exam: Exam? = null, val title: String = "", val source: String = "summaries", val recordingIds: List<String> = emptyList(), val materialIds: List<String> = emptyList(), val noteIds: List<String>? = null,
    val instructions: String = "", val defaultInstructions: String = "", val status: String = "none", val contentMd: String = "", val edited: Boolean = false, val builtAt: String? = null, val lectures: Map<String, Source> = emptyMap(), val defaultStart: String? = null, val defaultEnd: String? = null, val shareCount: Int = 0,
) {
    @Serializable data class Exam(val id: String, val title: String = "", val type: String = "exam", val dueDate: String = "", val windowStart: String? = null, val date: String? = null)
    @Serializable data class Source(val recordingId: String, val title: String = "", val date: String = "")
    val ready get() = contentMd.isNotEmpty() && status != "queued"
    val name get() = "${exam?.title ?: title} study guide"
    fun since(date: String) = (defaultStart == null || date >= defaultStart) && (defaultEnd == null || date < defaultEnd)
    /** [L3 12:34] and [L3] become links that open that lecture there. */
    val linked get() = mark.replace(contentMd) { m -> val id = "L" + m.groupValues[1]; val t = m.groupValues[2].ifEmpty { null }; val label = (lectures[id]?.title ?: id) + (t?.let { ", $it" } ?: "")
        if (id !in lectures) "`$label`" else "[$label]($LECTURE$id${t?.let { "/" + it.split(':').fold(0) { a, b -> a * 60 + b.toInt() } } ?: ""})" }
    /** The lecture and the second one of those links goes to. */
    fun spot(link: String): Pair<String, Double?>? = link.takeIf { it.startsWith(LECTURE) }?.removePrefix(LECTURE)?.split('/')?.let { p -> lectures[p[0]]?.let { it.recordingId to p.getOrNull(1)?.toDoubleOrNull() } }
    companion object { const val LECTURE = "https://lecture.courseload.invalid/"; private val mark = Regex("\\[L(\\d+)(?:\\s+(\\d{1,2}:\\d{2}(?::\\d{2})?))?](?!\\()") }
}
@Serializable data class ShareLink(val id: String, val path: String = "", val url: String? = null, val label: String = "", val views: Int = 0, val expiresAt: String? = null, val expired: Boolean = false, val createdAt: String = "") {
    val line get() = "Made ${Day.format(createdAt.take(10), "MMM d")}, ${if (views == 0) "not opened yet" else if (views == 1) "opened once" else "opened $views times"}" + (expiresAt?.let { if (expired) ", expired" else ", works until ${Day.format(it.take(10), "MMM d")}" } ?: "")
}

// Explanations

@Serializable data class Explanation(val id: String, val passage: String = "", val style: String = "simpler", val source: String? = null, val answerMd: String = "", val model: String? = null, val costUsd: Double? = null) { val label get() = styles.firstOrNull { it.first == style }?.second ?: style.replaceFirstChar(Char::uppercase)
    companion object { val styles = listOf("simpler" to "Simpler", "analogy" to "Analogy", "example" to "Example") } }
@Serializable data class Explanations(val items: List<Explanation> = emptyList(), val estimate: ClassTopics.Estimate? = null, val estimateTranscript: ClassTopics.Estimate? = null, val model: String? = null)
/** A selection widened to whole words, with its spacing tidied. */
fun wholeWords(text: String, from: Int, to: Int): String { var a = minOf(from, to).coerceIn(0, text.length); var b = maxOf(from, to).coerceIn(0, text.length); if (a == b) return ""; fun word(i: Int) = i in text.indices && (text[i].isLetterOrDigit() || text[i] in "'’-")
    while (word(a - 1) && word(a)) a--; while (word(b) && word(b - 1)) b++; return text.substring(a, b).split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ") }
