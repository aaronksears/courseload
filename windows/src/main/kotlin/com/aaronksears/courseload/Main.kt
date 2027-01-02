package com.aaronksears.courseload

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.painter.BitmapPainter
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.toComposeImageBitmap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.*
import androidx.compose.ui.window.*
import com.aaronksears.courseload.frost.*
import com.sun.jna.Library
import com.sun.jna.Native
import com.sun.jna.Pointer
import com.sun.jna.platform.win32.Advapi32Util
import com.sun.jna.platform.win32.WinReg
import com.sun.jna.ptr.IntByReference
import java.awt.Desktop
import java.awt.Dimension
import java.awt.Window
import java.io.File
import java.io.RandomAccessFile
import javax.swing.JOptionPane
import javax.swing.UIManager
import kotlinx.coroutines.delay

@Suppress("FunctionName") private interface Dwm : Library { fun DwmSetWindowAttribute(window: Pointer, what: Int, value: IntByReference, size: Int): Int }
private val dwm by lazy { if (Pc.windows) runCatching { Native.load("dwmapi", Dwm::class.java) }.getOrNull() else null }
/** The window's own title bar takes the app's color, so Windows keeps its buttons, snapping and menus. Windows 10 only gets light or dark. */
private fun paint(w: Window, c: Color, dark: Boolean) { val d = dwm ?: return; runCatching { val p = Native.getComponentPointer(w); d.DwmSetWindowAttribute(p, 20, IntByReference(if (dark) 1 else 0), 4); val v = c.toArgb(); d.DwmSetWindowAttribute(p, 35, IntByReference((v and 0xFF shl 16) or (v and 0xFF00) or (v shr 16 and 0xFF)), 4) } }
/** Windows' own "make text bigger". */
private fun bigger(): Float = if (!Pc.windows) 1f else runCatching { Advapi32Util.registryGetIntValue(WinReg.HKEY_CURRENT_USER, "Software\\Microsoft\\Accessibility", "TextScaleFactor") / 100f }.getOrDefault(1f).coerceIn(1f, 1.6f)

fun main() {
    // One copy at a time: a second one brings the first to the front.
    val flag = File(Pc.home, "front"); val lock = RandomAccessFile(File(Pc.home, "lock"), "rw").channel.tryLock(); if (lock == null) { flag.writeText(""); return }; flag.delete()
    val log = File(Pc.home, "log.txt"); val before = Thread.getDefaultUncaughtExceptionHandler(); Thread.setDefaultUncaughtExceptionHandler { t, e -> runCatching { if (log.length() > 500_000) log.delete(); log.appendText("${java.time.LocalDateTime.now()} ${t.name}\n${e.stackTraceToString()}\n") }; before?.uncaughtException(t, e) }
    runCatching { UIManager.setLookAndFeel(UIManager.getSystemLookAndFeelClassName()) } // for the one question Windows asks
    device = Desk; Uploader.start()
    val n = Nav(true); val icon = File(Pc.parts, "icon.png").takeIf { it.exists() }?.let { BitmapPainter(org.jetbrains.skia.Image.makeFromEncoded(it.readBytes()).toComposeImageBitmap()) }
    application(exitProcessOnExit = true) {
        val state = rememberWindowState(size = DpSize((Prefs.text("window.w")?.toIntOrNull() ?: 1280).dp, (Prefs.text("window.h")?.toIntOrNull() ?: 820).dp), position = WindowPosition(Alignment.Center), placement = if (Prefs.flag("window.max", false)) WindowPlacement.Maximized else WindowPlacement.Floating)
        fun leave() { Prefs.put("window.max", state.placement == WindowPlacement.Maximized); if (state.placement == WindowPlacement.Floating) { Prefs.put("window.w", "${state.size.width.value.toInt()}"); Prefs.put("window.h", "${state.size.height.value.toInt()}") }; Player.close(); kotlinx.coroutines.runBlocking { kotlinx.coroutines.withTimeoutOrNull(3_000) { kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { Recorder.stop(); Planner.notes.settled() } } }; exitApplication() }
        Updates.quit = { leave() }
        Window({ if (!Recorder.state.value.active || JOptionPane.showConfirmDialog(Desk.frame, "Stop recording and close? What you've recorded is saved.", "CourseLoad", JOptionPane.OK_CANCEL_OPTION) == JOptionPane.OK_OPTION) leave() }, state, title = "CourseLoad", icon = icon, onPreviewKeyEvent = { anywhere(it, n) }, onKeyEvent = { here(it, n) }) {
            var front by remember { mutableStateOf(true) }; var resting by remember { mutableStateOf(Pc.saving) }; var still by remember { mutableStateOf(Pc.still) }; var text by remember { mutableStateOf(bigger()) }
            DisposableEffect(Unit) { window.minimumSize = Dimension(900, 560); Desk.frame = window; val l = object : java.awt.event.WindowAdapter() { override fun windowActivated(e: java.awt.event.WindowEvent?) { front = true }; override fun windowDeactivated(e: java.awt.event.WindowEvent?) { front = e?.oppositeWindow != null } }; window.addWindowListener(l); onDispose { window.removeWindowListener(l) } }
            LaunchedEffect(state.isMinimized) { Desk.hidden.value = state.isMinimized }
            LaunchedEffect(front) { Desk.front.value = front; resting = Pc.saving; still = Pc.still; text = bigger() }
            LaunchedEffect(Unit) { while (true) { delay(700); if (flag.exists()) { flag.delete(); state.isMinimized = false; window.toFront(); window.requestFocus() } } }
            val one = LocalDensity.current; CompositionLocalProvider(LocalDensity provides Density(one.density, text)) { Root(n, isSystemInDarkTheme(), front, resting, still) { c, dark -> paint(window, c, dark) } }
        }
    }
}
