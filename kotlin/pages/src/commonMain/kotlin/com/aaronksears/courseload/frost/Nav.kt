package com.aaronksears.courseload.frost

import androidx.compose.runtime.*
import com.aaronksears.courseload.RecordHint
import com.aaronksears.courseload.core.Assignment
import com.aaronksears.courseload.core.Day
import com.aaronksears.courseload.core.QuickAdd

enum class Place(val label: String, val icon: String) { TODAY("Today", "sunny"), WEEK("Week", "calendar_month"), LECTURES("Lectures", "graphic_eq"), NOTES("Notes", "sticky_note_2") }

sealed interface Page {
    data object Home : Page
    /** Pages of their own on a PC, where a phone has tabs. */
    data object Week : Page
    data object Day : Page
    data object Lectures : Page
    data object Notes : Page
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
@Stable class Nav(/** A PC: one page at a time, with where you've been before and after it. */ val desk: Boolean = false) {
    private var tab by mutableStateOf(Place.TODAY)
    val place get() = if (!desk) tab else when (page) { Page.Week, Page.Day -> Place.WEEK; Page.Lectures -> Place.LECTURES; Page.Notes -> Place.NOTES; else -> Place.TODAY }
    private fun home(p: Place) = when (p) { Place.TODAY -> Page.Home; Place.WEEK -> Page.Week; Place.LECTURES -> Page.Lectures; Place.NOTES -> Page.Notes }
    val past = mutableStateListOf<Page>(); val future = mutableStateListOf<Page>()
    /** An assignment open beside the page. */
    var side by mutableStateOf<String?>(null)
    /** Which way the week or day last moved. */
    var turn by mutableIntStateOf(0)
    private fun show(p: Page) { stack[0] = p; turn = 0; if (p is Page.Lecture || p is Page.Note || p is Page.Guide || p is Page.Settings || p is Page.Setup || p == Page.Notes || p == Page.Lectures) side = null }
    fun forward() { if (future.isNotEmpty()) { past += stack[0]; show(future.removeAt(future.lastIndex)) } }
    private val stacks = Place.entries.associateWith { mutableStateListOf<Page>(Page.Home) }
    val stack get() = stacks.getValue(if (desk) Place.TODAY else tab)
    val page get() = stack.last()
    private var sheet by mutableStateOf<Over?>(null)
    var over: Over? get() = sheet; set(v) { if (v is Over.Work && side != null) side = v.id else sheet = v }
    var recording by mutableStateOf(false); var hint by mutableStateOf<RecordHint?>(null)
    /** Week's day, and whether it shows as hours. */
    var day by mutableStateOf(Day.today); var hours by mutableStateOf(false)
    /** The class whose color a page takes on, for pages that find out after they open. */
    var tone by mutableStateOf<String?>(null)
    /** A note is being written in, so the tabs give it their room. */
    var writing by mutableStateOf(false)
    /** Goes up to send a page back to its top. */
    var top by mutableIntStateOf(0)

    fun pick(p: Place) { if (desk) push(home(p)) else if (p != tab) tab = p else if (stack.size > 1) stack.removeRange(1, stack.size) else top++ }
    fun push(p: Page) { over = null; if (stack.last() == p) return; if (desk) { past += stack[0]; future.clear(); show(p) } else stack += p }
    fun pop() { if (desk) { if (past.isNotEmpty()) { future += stack[0]; show(past.removeAt(past.lastIndex)) } } else if (stack.size > 1) stack.removeAt(stack.lastIndex) }
    fun week(d: String, asHours: Boolean = false) { over = null; day = d; hours = asHours; if (desk) return push(if (asHours) Page.Day else Page.Week); tab = Place.WEEK; if (stack.size > 1) stack.removeRange(1, stack.size) }
    fun settings(part: String = "") = push(Page.Settings(part))
    fun classic(path: String, title: String) = push(Page.Classic(path, title))
    /** A class's lecture on a day: its recording, or the page for a day without one. */
    fun lecture(klass: String, date: String) { val r = device.today(klass, date); if (r != null) push(Page.Lecture(r)) else push(Page.Missed(klass, date)) }
    /** Puts another page where this one is. */
    fun swap(p: Page) { if (desk) show(p) else if (stack.size > 1) stack[stack.lastIndex] = p else push(p) }
    fun record(h: RecordHint? = null) { hint = h; recording = true }

    /** The website's address for a page, from a link or a notification. */
    fun open(path: String) {
        recording = false; over = null
        when {
            path == "/" -> if (desk) push(Page.Home) else { tab = Place.TODAY; if (stack.size > 1) stack.removeRange(1, stack.size) }
            path == "/week" -> week(Day.today); path == "/day" -> week(Day.today, true)
            path.startsWith("/assignments/") -> push(Page.Work(path.removePrefix("/assignments/").substringBefore('?')))
            path.startsWith("/recordings/") -> push(Page.Lecture(Companion.bare(path).removePrefix("/recordings/"), Regex("[?&]t=(\\d+)").find(path)?.groupValues?.get(1)?.toDouble()))
            path.startsWith("/notes/") -> push(Page.Note(Companion.bare(path).removePrefix("/notes/")))
            path.startsWith("/handwriting/") -> push(Page.Hand(Companion.bare(path).removePrefix("/handwriting/")))
            path.startsWith("/lectures/") && path.count { it == '/' } == 3 -> Companion.bare(path).split("/").let { lecture(it[2], it[3]) }
            path.startsWith("/classes/") -> push(Page.Class(Companion.bare(path).removePrefix("/classes/")))
            path.startsWith("/exams/") -> push(Page.Guide(path.split("/")[2]))
            path.startsWith("/settings") -> settings(path.substringAfter('#', "")); path.startsWith("/setup") -> push(Page.Setup())
            path == "/recordings" -> if (place != Place.LECTURES) pick(Place.LECTURES); path == "/notes" -> if (place != Place.NOTES) pick(Place.NOTES)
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
