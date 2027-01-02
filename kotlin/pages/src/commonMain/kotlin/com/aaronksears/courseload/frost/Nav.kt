package com.aaronksears.courseload.frost

import androidx.compose.runtime.*
import com.aaronksears.courseload.RecordHint
import com.aaronksears.courseload.core.Assignment
import com.aaronksears.courseload.core.Day
import com.aaronksears.courseload.core.QuickAdd

enum class Place(val label: String, val icon: String) { TODAY("Today", "sunny"), WEEK("Week", "calendar_month"), LECTURES("Lectures", "graphic_eq"), NOTES("Notes", "sticky_note_2") }

sealed interface Page {
    data object Home : Page
    data object All : Page
    data object Search : Page
    data class Work(val id: String) : Page
    /** One note. `fresh` was just made here, and asks for its name. `beside`: opened from your copy of it. */
    data class Note(val id: String, val fresh: Boolean = false, val beside: Boolean = false) : Page
    /** One class, opened at a part of it or a topic. */
    data class Class(val id: String, val part: String = "Overview", val topic: String = "") : Page
    /** A test's study guide. */
    data class Guide(val exam: String) : Page
    /** Settings, or one part of them. */
    data class Settings(val part: String = "") : Page
    /** Classes and times for a whole semester. */
    data class Setup(val term: String = "") : Page
    /** A lecture day without a recording. */
    data class Missed(val klass: String, val date: String) : Page
    /** A handwritten page. */
    data class Hand(val id: String) : Page
    /** One lecture, opened `at` a moment in it. */
    data class Lecture(val id: String, val at: Double? = null) : Page
    /** Tells two pages of one kind apart. */
    val key: String get() = when (this) { is Work -> id; is Lecture -> id; is Note -> id; is Hand -> id; is Class -> id; is Guide -> exam; is Settings -> "settings$part"; is Missed -> klass + date; else -> "" }
    /** A page this style doesn't have yet. It's the website's, and says so. */
    class Classic(val path: String, val title: String) : Page { /** Where its links have taken you. */ var at = path }
}
sealed interface Over {
    data object Add : Over
    data object Looks : Over
    data class Work(val id: String) : Over
    data class Form(val edit: Assignment? = null, val start: QuickAdd? = null) : Over
}

/** Where you are: a tab, the pages opened on top of it, and a sheet over those. */
@Stable class Nav {
    var place by mutableStateOf(Place.TODAY); private set
    private val stacks = Place.entries.associateWith { mutableStateListOf<Page>(Page.Home) }
    val stack get() = stacks.getValue(place)
    val page get() = stack.last()
    var over by mutableStateOf<Over?>(null)
    var recording by mutableStateOf(false); var hint by mutableStateOf<RecordHint?>(null)
    /** Week's day, and whether it shows as hours. */
    var day by mutableStateOf(Day.today); var hours by mutableStateOf(false)
    /** The class whose color a page takes on, for pages that find out after they open. */
    var tone by mutableStateOf<String?>(null)
    /** A note is being written in, so the tabs give it their room. */
    var writing by mutableStateOf(false)
    /** Goes up to send a page back to its top. */
    var top by mutableIntStateOf(0)

    fun pick(p: Place) { if (p != place) place = p else if (stack.size > 1) stack.removeRange(1, stack.size) else top++ }
    fun push(p: Page) { over = null; if (stack.last() != p) stack += p }
    fun pop() { if (stack.size > 1) stack.removeAt(stack.lastIndex) }
    fun week(d: String, asHours: Boolean = false) { over = null; day = d; hours = asHours; place = Place.WEEK; if (stack.size > 1) stack.removeRange(1, stack.size) }
    fun settings(part: String = "") = push(Page.Settings(part))
    fun classic(path: String, title: String) = push(Page.Classic(path, title))
    /** A class's lecture on a day: its recording, or the page for a day without one. */
    fun lecture(klass: String, date: String) { val r = device.today(klass, date); if (r != null) push(Page.Lecture(r)) else push(Page.Missed(klass, date)) }
    /** Puts another page where this one is. */
    fun swap(p: Page) { if (stack.size > 1) stack[stack.lastIndex] = p else push(p) }
    fun record(h: RecordHint? = null) { hint = h; recording = true }

    /** The website's address for a page, from a link or a notification. */
    fun open(path: String) {
        recording = false; over = null
        when {
            path == "/" -> { place = Place.TODAY; if (stack.size > 1) stack.removeRange(1, stack.size) }
            path == "/week" -> week(Day.today); path == "/day" -> week(Day.today, true)
            path.startsWith("/assignments/") -> push(Page.Work(path.removePrefix("/assignments/").substringBefore('?')))
            path.startsWith("/recordings/") -> push(Page.Lecture(Companion.bare(path).removePrefix("/recordings/"), Regex("[?&]t=(\\d+)").find(path)?.groupValues?.get(1)?.toDouble()))
            path.startsWith("/notes/") -> push(Page.Note(Companion.bare(path).removePrefix("/notes/")))
            path.startsWith("/handwriting/") -> push(Page.Hand(Companion.bare(path).removePrefix("/handwriting/")))
            path.startsWith("/lectures/") && path.count { it == '/' } == 3 -> Companion.bare(path).split("/").let { lecture(it[2], it[3]) }
            path.startsWith("/classes/") -> push(Page.Class(Companion.bare(path).removePrefix("/classes/")))
            path.startsWith("/exams/") -> push(Page.Guide(path.split("/")[2]))
            path.startsWith("/settings") -> settings(path.substringAfter('#', "")); path.startsWith("/setup") -> push(Page.Setup())
            path == "/recordings" -> place = Place.LECTURES; path == "/notes" -> place = Place.NOTES
            else -> classic(path, named(path))
        }
    }
    companion object {
        fun bare(s: String) = s.substringBefore('?').substringBefore('#')
        fun named(path: String) = when { path.startsWith("/classes") -> "Class"; path.startsWith("/settings") -> "Settings"; path.startsWith("/setup") -> "Semester"; path.startsWith("/recordings") || path.startsWith("/lectures") -> "Lecture"; path.startsWith("/notes") -> "Note"; path.startsWith("/exams") -> "Study guide"; path.startsWith("/assignments") -> "Assignment"; else -> "CourseLoad" }
    }
}
val LocalNav = staticCompositionLocalOf<Nav> { error("No nav") }
val nav: Nav @Composable @ReadOnlyComposable get() = LocalNav.current
