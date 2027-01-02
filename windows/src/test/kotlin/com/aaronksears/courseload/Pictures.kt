@file:OptIn(androidx.compose.ui.InternalComposeUiApi::class, androidx.compose.ui.ExperimentalComposeUiApi::class)

package com.aaronksears.courseload

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.key.*
import androidx.compose.ui.input.pointer.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.Density
import com.aaronksears.courseload.core.Day
import com.aaronksears.courseload.frost.*
import java.io.File
import kotlin.test.Test
import kotlinx.coroutines.*
import kotlinx.coroutines.swing.Swing

/** Uses the real app off screen and takes pictures of it, so its pages can be checked on any computer. Needs a test server: see docs/windows.md. */
class Pictures {
    @Test fun take() { val script = File(System.getenv("COURSELOAD_PICTURES") ?: return); val out = File(script.parentFile, "ui"); System.setProperty("apple.awt.UIElement", "true"); val lines = script.readLines().map { it.trim() }.filter { it.isNotEmpty() && !it.startsWith("#") }
        runBlocking(Dispatchers.Swing) { device = Desk; val n = Nav(true); var w = 1280; var h = 820; var k = 1.5f; var text = 1f
            for (l in lines) { val a = l.split(' '); if (a[0] == "size") { w = a[1].toInt(); h = a[2].toInt(); a.getOrNull(3)?.let { k = it.toFloat() }; a.getOrNull(4)?.let { text = it.toFloat() } }; if (a[0] == "set") Prefs.put(a[1].substringBefore('='), l.substringAfter('=').ifEmpty { null }); if (a[0] == "flag") Prefs.put(a[1].substringBefore('='), a[1].endsWith("=true")); if (a[0] == "login") withContext(Dispatchers.IO) { Session.signIn(a[1], a[2], a[3]) }; if (a[0] == "logout") Session.signOut() }
            val s = ImageComposeScene((w * k).toInt(), (h * k).toInt(), Density(k, text), Dispatchers.Swing) { Root(n, false, true, false, System.getenv("STILL") != null) }; suspend fun run(ms: Long) { val end = System.nanoTime() + ms * 1_000_000; while (System.nanoTime() < end) { s.render(System.nanoTime()); delay(12) } }
            fun all(): List<SemanticsNode> { val r = ArrayList<SemanticsNode>(); fun go(x: SemanticsNode) { r += x; x.children.forEach(::go) }; s.semanticsOwners.toList().asReversed().forEach { go(it.unmergedRootSemanticsNode) }; return r }
            fun words(x: SemanticsNode) = x.config.getOrNull(SemanticsProperties.Text)?.joinToString(" ") { it.text } ?: x.config.getOrNull(SemanticsProperties.ContentDescription)?.joinToString(" ") ?: x.config.getOrNull(SemanticsProperties.EditableText)?.text ?: ""
            fun find(t: String, nth: Int = 0): Offset? { val l = all().filter { it.boundsInRoot.width > 0 }; return (l.filter { words(it) == t }.ifEmpty { l.filter { words(it).contains(t) } }).getOrNull(nth)?.boundsInRoot?.center.also { if (it == null) println("NOT FOUND: $t") } }
            suspend fun click(p: Offset, right: Boolean = false, twice: Boolean = false) { s.sendPointerEvent(PointerEventType.Move, p); run(60); repeat(if (twice) 2 else 1) { val b = PointerButtons(isPrimaryPressed = !right, isSecondaryPressed = right); val one = if (right) PointerButton.Secondary else PointerButton.Primary; s.sendPointerEvent(PointerEventType.Press, p, buttons = b, button = one); run(40); s.sendPointerEvent(PointerEventType.Release, p, buttons = PointerButtons(), button = one); run(40) }; run(350) }
            suspend fun drag(a: Offset, b: Offset, mid: String?) { s.sendPointerEvent(PointerEventType.Move, a); s.sendPointerEvent(PointerEventType.Press, a, buttons = PointerButtons(isPrimaryPressed = true), button = PointerButton.Primary); for (i in 1..12) { s.sendPointerEvent(PointerEventType.Move, a + (b - a) * (i / 12f), buttons = PointerButtons(isPrimaryPressed = true)); run(25) }; run(200); if (mid != null) File(out, "$mid.png").writeBytes(s.render(System.nanoTime()).encodeToData()!!.bytes); s.sendPointerEvent(PointerEventType.Release, b, buttons = PointerButtons(), button = PointerButton.Primary); run(600) }
            fun at(x: String, y: String) = Offset(x.toFloat() * k, y.toFloat() * k)
            run(2500)
            for (l in lines) { val a = l.split(' '); val rest = l.substringAfter(' ', ""); println("> $l"); when (a[0]) { "page" -> { n.push(when (a[1]) { "home" -> Page.Home; "week" -> Page.Week; "day" -> Page.Day; "all" -> Page.All; "lectures" -> Page.Lectures; "notes" -> Page.Notes; "class" -> Page.Class(a[2], a.getOrElse(3) { "Overview" }); "lecture" -> Page.Lecture(a[2]); "settings" -> Page.Settings(a.getOrElse(2) { "" }); "setup" -> Page.Setup(); "guide" -> Page.Guide(a[2]); "work" -> Page.Work(a[2]); "missed" -> Page.Missed(a[2], a[3]); else -> error(l) }); run(1200) }
                "shot" -> { run(200); File(out, a[1] + ".png").writeBytes(s.render(System.nanoTime()).encodeToData()!!.bytes) }; "tap" -> find(rest)?.let { click(it) }; "nth" -> find(rest.substringAfter(' '), a[1].toInt())?.let { click(it) }; "right" -> find(rest)?.let { click(it, true) }; "xy" -> click(at(a[1], a[2]), a.getOrNull(3) == "right", a.getOrNull(3) == "twice"); "hover" -> { find(rest)?.let { s.sendPointerEvent(PointerEventType.Move, it) }; run(300) }
                "drag" -> drag(at(a[1], a[2]), at(a[3], a[4]), a.getOrNull(5)); "pull" -> { val (f, t) = rest.split(" -> "); val p = find(f); if (p != null) drag(p, t.split(' ').let { at(it[0], it[1]) }, t.split(' ').getOrNull(2)) }
                "scroll" -> { s.sendPointerEvent(PointerEventType.Scroll, at(a[1], a[2]), scrollDelta = Offset(0f, a[3].toFloat())); run(500) }; "day" -> { n.day = Day.add(a[1].toInt(), Day.today); run(600) }; "wait" -> run(a[1].toLong()); "count" -> println("   ${all().count { words(it).contains(rest) }} of $rest");  "ui" -> all().forEach { x -> words(x).takeIf { it.isNotEmpty() }?.let { println("   ${x.boundsInRoot.let { b -> "%.0f,%.0f %.0fx%.0f".format(b.left / k, b.top / k, b.width / k, b.height / k) }} $it") } }
                "type" -> { val f = all().firstOrNull { it.config.getOrNull(SemanticsProperties.Focused) == true && SemanticsActions.SetText in it.config }; if (f == null) println("NOTHING FOCUSED") else f.config[SemanticsActions.SetText].action?.invoke(androidx.compose.ui.text.AnnotatedString(rest)); run(700) }
                "key" -> { val m = a.drop(2); val key = when (a[1]) { "down" -> Key.DirectionDown; "up" -> Key.DirectionUp; "left" -> Key.DirectionLeft; "right" -> Key.DirectionRight; "enter" -> Key.Enter; "space" -> Key.Spacebar; "esc" -> Key.Escape; "k" -> Key.K; "a" -> Key.A; "b" -> Key.B; "z" -> Key.Z; "del" -> Key.Delete; else -> error(l) }; for (t in listOf(KeyEventType.KeyDown, KeyEventType.KeyUp)) { val e = KeyEvent(key, t, isCtrlPressed = "ctrl" in m, isShiftPressed = "shift" in m, isAltPressed = "alt" in m); if (!anywhere(e, n) && !s.sendKeyEvent(e)) here(e, n) }; run(400) } } }
            s.close() } }
}
