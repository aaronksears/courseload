package com.aaronksears.courseload.core

import kotlinx.serialization.Serializable
import java.util.Locale
import kotlin.math.max
import kotlin.math.roundToInt

// A class's lectures and recordings, without any screens (ios/Core/Lectures.swift, TopicData.swift, Materials.swift).

/** A recording as lists show it. */
@Serializable data class ClassRecording(
    val id: String, val classId: String? = null, val title: String = "", val kind: String = "lecture", val date: String, val durationSec: Double = 0.0,
    val status: String = "", val partsCount: Int = 0, val progress: Int? = null, val summaryStatus: String? = null,
) {
    /** Said only while there's something to say. */
    val news get() = if (status == "transcribed") null else label(status, progress)
    val name get() = title.ifEmpty { "Untitled recording" }
    companion object {
        private val labels = mapOf("empty" to "No audio yet", "recording" to "Uploading", "waiting" to "Waiting for Mac", "transcribing" to "Transcribing", "transcribed" to "Ready", "failed" to "Failed")
        fun label(status: String, progress: Int?) = (labels[status] ?: status) + if (status == "transcribing" && (progress ?: 0) > 0) ", $progress%" else ""
        val busy = setOf("recording", "waiting", "transcribing")
        val kinds = listOf("lecture" to "Lecture", "review" to "Review", "other" to "Other")
    }
}

@Serializable data class SaidLine(val id: Int? = null, val start: Double, val end: Double = 0.0, val speaker: String? = null, val text: String, /** What the machine heard, on a line you've corrected. */ val original: String? = null)
@Serializable data class AudioPart(
    val id: String, val durationSec: Double = 0.0, val status: String = "", val progress: Int? = null, val error: String? = null, val originalName: String? = null,
    val ext: String? = null, val audioDeletedAt: String? = null, val lines: List<SaidLine>? = null,
) { val playable get() = audioDeletedAt == null && status != "recording" }
@Serializable data class LecturePhoto(val id: String, val atSec: Double = 0.0, val caption: String? = null, val deleted: Boolean? = null)

@Serializable data class Recording(
    val id: String, val classId: String? = null, val title: String = "", val kind: String = "lecture", val date: String, val durationSec: Double = 0.0, val status: String = "",
    val speakerNames: Map<String, String>? = null, val marks: List<Double> = emptyList(), val summaryMd: String? = null, val summaryStatus: String? = null,
    val summaryEdited: Boolean? = null, val topicsStatus: String? = null, val parts: List<AudioPart> = emptyList(), val photos: List<LecturePhoto>? = null,
) {
    val name get() = title.ifEmpty { "Untitled recording" }
    val hasLines get() = parts.any { !it.lines.isNullOrEmpty() }
    val livePhotos by lazy { photos.orEmpty().filter { it.deleted != true }.sortedBy { it.atSec } }
    /** Where each part starts on the whole lecture's timeline. */
    val offsets: List<Double> by lazy { var o = 0.0; parts.map { p -> o.also { o += p.durationSec } } }
    val total get() = (offsets.lastOrNull() ?: 0.0) + (parts.lastOrNull()?.durationSec ?: 0.0)

    /** One line on the whole lecture's timeline. `opens` starts a speaker's turn; `resumes` also starts a new part. */
    data class Flat(val start: Double, val speaker: String?, val text: String, val part: Int, val lineId: Int?, val original: String?, val opens: Boolean, val resumes: Boolean)
    val lines: List<Flat> by lazy { buildList { parts.forEachIndexed { i, p -> for (l in p.lines.orEmpty()) { val b = lastOrNull(); val cut = b != null && b.part != i; add(Flat(offsets[i] + l.start, l.speaker, l.text, i, l.id, l.original, b == null || cut || b.speaker != l.speaker, cut)) } } } }
    /** The line being said at `t`. */
    fun lineAt(t: Double) = lines.indexOfLast { it.start <= t + .05 }
    fun speaker(id: String?): String { if (id.isNullOrEmpty()) return "Unknown speaker"; speakerNames?.get(id)?.ifEmpty { null }?.let { return it }; return Regex("\\d+").find(id)?.let { "Speaker ${it.value.toInt() + 1}" } ?: id }
    /** Marked moments: pressed up to 30 seconds after it was said. */
    fun isMarked(l: Flat) = marks.any { l.start <= it && l.start >= it - 30 }
    /** The part to play at `t`, and how far into it. Parts with no audio are skipped. */
    fun spot(t: Double): Pair<Int, Double>? {
        if (parts.isEmpty()) return null
        val at = t.coerceIn(0.0, if (total > 0) total else max(t, 0.0)); val i = parts.indices.firstOrNull { at < offsets[it] + parts[it].durationSec } ?: parts.lastIndex
        return if (parts[i].playable) i to at - offsets[i] else (i + 1..parts.lastIndex).firstOrNull { parts[it].playable }?.let { it to 0.0 }
    }
}

/** "1 h 5 min", "45 min", "<1 min". */
fun lectureLength(sec: Double): String { val m = (sec / 60).roundToInt(); return if (m < 1) (if (sec > 0) "<1 min" else "") else if (m >= 60) "${m / 60} h ${m % 60} min" else "$m min" }

// Claude

@Serializable data class ClaudeModel(val id: String, val name: String, val blurb: String? = null, val input: Double = 0.0, val output: Double = 0.0, val longInput: Double? = null, val longOutput: Double? = null)
@Serializable data class ClaudeMode(val id: String, val name: String, val blurb: String? = null)
@Serializable data class ClaudeSettings(val hasKey: Boolean = false, val defaultInstructions: String? = null, val model: String = "", val mode: String = "", val models: List<ClaudeModel> = emptyList(), val modes: List<ClaudeMode> = emptyList(), val autoTopics: Boolean? = null, val guideEstimate: GuideEstimate? = null) {
    @Serializable data class GuideEstimate(val inputTokens: Int, val outputTokens: Int, val charsPerToken: Double)
    /** Dollars for this many tokens, which are totals: `count` is how many requests they are split over. Batch is half price. */
    fun cost(model: String?, mode: String?, tokensIn: Int, tokensOut: Int, count: Int = 1): Double? {
        val m = models.firstOrNull { it.id == model } ?: return null; if (mode == null) return null
        val long = tokensIn / maxOf(1, count) > 100_000 && m.longInput != null
        return (tokensIn / 1e6 * (if (long) m.longInput!! else m.input) + tokensOut / 1e6 * (if (long) m.longOutput ?: m.output else m.output)) * if (mode == "standard") 1.0 else .5
    }
    /** "Sonnet 5.6, batch · about 4¢" */
    fun price(model: String?, mode: String?, tokensIn: Int, tokensOut: Int, count: Int = 1): String {
        val c = cost(model, mode, tokensIn, tokensOut, count) ?: return ""
        return "${models.first { it.id == model }.name}, ${modes.firstOrNull { it.id == mode }?.name?.lowercase() ?: mode} · about ${money(c)}" + if (count > 1) " for $count lectures" else ""
    }
    companion object {
        fun money(usd: Double) = when { usd == 0.0 -> "$0"; usd < .01 -> String.format(Locale.US, "%.2f¢", usd * 100).replace("0¢", "¢"); usd < 1 -> "${(usd * 100).roundToInt()}¢"; else -> String.format(Locale.US, "$%.2f", usd) }
    }
}
@Serializable data class TopicsCost(val inputTokens: Int = 0, val outputTokens: Int = 0, val status: String = "", val auto: Boolean? = null)
@Serializable data class InstructionsFrom(val from: String? = null, val className: String? = null)
@Serializable data class SummaryEstimate(val inputTokens: Int = 0, val outputTokens: Int = 0, val model: String = "", val mode: String = "", val topics: TopicsCost? = null, val instructions: String? = null, val instructionsSource: InstructionsFrom? = null)
@Serializable data class SummaryJob(val status: String? = null, val mode: String? = null, val error: String? = null)
@Serializable data class Moment(val t: Double, val note: String? = null)
@Serializable data class TopicTag(val topicId: String, val name: String, val description: String? = null, val emphasis: Int? = null, val minutes: Double? = null, val exam: Boolean? = null, val why: String? = null, val moments: List<Moment> = emptyList()) {
    val about get() = (why?.trim()?.ifEmpty { null }?.let { it.replaceFirstChar(Char::uppercase).trimEnd('.') + ". " }.orEmpty() + description.orEmpty()).trim()
}
@Serializable data class LectureTopics(val status: String = "none", val tags: List<TopicTag> = emptyList(), val estimate: TopicsCost? = null, val error: String? = null)
@Serializable data class FixAgain(val find: String, val replace: String, val lines: Int)
@Serializable data class LineFixed(val recording: Recording, val again: FixAgain? = null)

// Files kept with a class or one of its lectures

@Serializable data class Material(val id: String, val title: String = "", val kind: String = "other", val kindLabel: String = "", val lectureDate: String? = null, val filename: String? = null, val contentType: String? = null, val hasFile: Boolean = true, val words: Int = 0, val chars: Int? = null, val note: String = "", val usable: Boolean = true) {
    companion object {
        val kinds = listOf("slides" to "Slides", "reading" to "Reading", "old_exam" to "Old exam", "notes" to "Notes", "syllabus" to "Syllabus", "other" to "Other")
        const val LIMIT = 50L shl 20
        /** What a file probably is, from its name. You can change it. */
        fun guess(name: String): String {
            val n = name.lowercase(); val ext = n.substringAfterLast('.', "")
            return when { "syllabus" in n -> "syllabus"; ext in listOf("ppt", "pptx", "key") || "slide" in n -> "slides"; listOf("exam", "midterm", "quiz", "final").any { it in n } -> "old_exam"; listOf("chapter", "reading", "textbook").any { it in n } -> "reading"; "notes" in n -> "notes"; else -> "other" }
        }
    }
}

// The small formatting summaries and descriptions have (frontend/src/lib/markdown.jsx)

sealed interface Block {
    data class Heading(val level: Int, val text: String) : Block
    data class Text(val text: String) : Block
    data class Items(val ordered: Boolean, val items: List<Pair<Int, String>>) : Block
    data class Code(val text: String) : Block
    data object Rule : Block

    companion object {
        private val heading = Regex("^(#{1,6})\\s+(.*)$"); private val dot = Regex("^[-*+]\\s+(.*)$"); private val number = Regex("^\\d+[.)]\\s+(.*)$"); private val time = Regex("\\[(\\d{1,2}(?::\\d{2}){1,2})](?!\\()")
        const val SEEK = "https://seek.courseload.invalid/"
        /** A link that plays or opens something in the app, not a web page. */
        fun inApp(link: String) = link.startsWith(SEEK) || link.startsWith(StudyGuide.LECTURE)
        /** Turns "[12:34]" and "[1:02:03]" into links that play from there. */
        fun seekLinks(md: String) = time.replace(md) { m -> "[${m.groupValues[1]}]($SEEK${m.groupValues[1].split(':').fold(0) { a, b -> a * 60 + b.toInt() }})" }

        fun parse(text: String): List<Block> {
            val out = mutableListOf<Block>(); val para = mutableListOf<String>(); var list: Items? = null; var code: MutableList<String>? = null
            fun flush() { if (para.isNotEmpty()) { out += Text(para.joinToString("\n")); para.clear() }; list?.let { out += it }; list = null }
            for (line in text.replace("\r\n", "\n").split('\n')) {
                val t = line.trim()
                if (t.startsWith("```")) { val c = code; if (c == null) { flush(); code = mutableListOf() } else { out += Code(c.joinToString("\n")); code = null }; continue }
                if (code != null) { code.add(line); continue }
                if (t.isEmpty()) { flush(); continue }
                val h = heading.find(t); if (h != null) { flush(); out += Heading(h.groupValues[1].length, h.groupValues[2]); continue }
                if (t.length >= 3 && (t.all { it == '-' } || t.all { it == '*' })) { flush(); out += Rule; continue }
                val d = dot.find(t); val n = if (d == null) number.find(t) else null
                if (d != null || n != null) {
                    val depth = (line.length - line.trimStart().length).let { if (it >= 6) 2 else if (it >= 2) 1 else 0 }; val now = list
                    if (para.isNotEmpty() || now != null && now.ordered != (n != null) && depth == 0) flush()
                    val l = list ?: Items(n != null, emptyList()); list = l.copy(items = l.items + (depth to (d ?: n)!!.groupValues[1])); continue
                }
                if (list != null) flush()
                para += t
            }
            code?.let { out += Code(it.joinToString("\n")) }; flush()
            return out
        }
    }
}
