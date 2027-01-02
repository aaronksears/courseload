package com.aaronksears.courseload.frost

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import com.aaronksears.courseload.Planner
import com.aaronksears.courseload.core.Day
import com.aaronksears.courseload.look.*
import java.time.LocalTime

/** Colors and background, changed while you watch. */
@Composable fun LooksSheet(close: () -> Unit) = Up(close, scrim = false) { hide ->
    val l = Planner.looks; val h = hue; val host = LocalHost.current; val time = remember { TimeOfDay.at(LocalTime.now().hour) }; val t = l.tune(h.dark)
    SheetBar("Colors and Background", { Spacer(Modifier) }) { Round("close", "Close") { hide {} } }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(bottom = 28.dp).navigationBarsPadding(), Arrangement.spacedBy(22.dp)) {
        Segmented(Mode.entries.map { it to it.label }, l.mode, Modifier.fillMaxWidth().padding(horizontal = 16.dp)) { l.pick(it) }
        @Composable fun Row_(title: String, content: @Composable RowScope.() -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(9.dp)) { T(title, 19, 700, title = true, modifier = Modifier.padding(horizontal = 20.dp)); Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp), Arrangement.spacedBy(10.dp), content = content) }
        @Composable fun Card(name: String, on: Boolean, inks: Inks, b: Backdrop, pick: () -> Unit) { val s = RoundedCornerShape(18.dp)
            Column(Modifier.press(role = Role.RadioButton, onClick = pick).width(82.dp).semantics(true) { selected = on }, Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) { Box(Modifier.size(78.dp, 102.dp).border(if (on) 3.dp else 1.dp, if (on) h.accent else h.line, s).padding(if (on) 5.dp else 1.dp).clip(RoundedCornerShape(14.dp))) { Shapes(if (b == Backdrop.BLANK) inks.copy(shapes = emptyList()) else inks, b, if (b == Backdrop.BLANK) Tune() else t, false) }; Capped { T(name, 13, if (on) 600 else 500, if (on) h.onChosen else h.ink, lines = 1) } } }
        Row_("Background") { for (b in Backdrop.entries) Card(b.label, b == l.backdrop, Inks.make(h.dark, time, l.palette), b) { l.pick(b) } }
        Row_("Colors") { for (p in l.all) Card(p.name, p.id == l.palette.id, Inks.make(h.dark, time, p), if (l.backdrop == Backdrop.BLANK) Backdrop.INK else l.backdrop) { l.pick(p) } }
        if (l.backdrop != Backdrop.BLANK) Column(Modifier.padding(horizontal = 16.dp), Arrangement.spacedBy(4.dp)) {
            @Composable fun Slide(name: String, v: Double, set: (Double) -> Unit) = Row(verticalAlignment = Alignment.CenterVertically) { T(name, 15, 500, modifier = Modifier.width(92.dp), lines = 1); Dial(v.toFloat(), name, Modifier.weight(1f)) { set(it.toDouble()) } }
            Slide("Opacity", t.opacity) { l.tune(h.dark, t.copy(opacity = it)) }; Slide("Color", t.color) { l.tune(h.dark, t.copy(color = it)) }; Slide("Softness", t.softness) { l.tune(h.dark, t.copy(softness = it)) }; if (l.backdrop.moves) Slide("Speed", t.speed) { l.tune(h.dark, t.copy(speed = it)) }
            if (t != Tune()) Row { Link("Reset") { l.tune(h.dark, Tune()) } }
        }
        Column(Modifier.padding(horizontal = 16.dp)) { Part("Style") { Segmented(listOf(true to "New", false to "Classic"), true, Modifier.fillMaxWidth()) { if (!it) hide { host.classic() } } } }
    }
}
