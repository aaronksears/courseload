package com.aaronksears.courseload.frost

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.aaronksears.courseload.Planner
import com.aaronksears.courseload.core.json
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import java.time.LocalTime
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.encodeToJsonElement

@Serializable data class Made(val palettes: List<GlassPalette> = emptyList())
/** The list on screen changes only once the server has it. Reads the newest list first, so a palette made on another device isn't lost. */
private suspend fun save(change: (List<GlassPalette>) -> List<GlassPalette>): Boolean = try { val path = "/preferences/glass-palettes"
    Planner.looks.made(store.send<Made>("PUT", path, json.encodeToJsonElement(Made(change(store.get<Made>(path).palettes)))).palettes); true
} catch (e: CancellationException) { throw e } catch (e: Exception) { store.say("Couldn't save the palette. ${e.message.orEmpty()}".trim(), true); false }

/** Colors and background, changed while you watch. */
@Composable fun LooksSheet(close: () -> Unit) {
    var editing by remember { mutableStateOf<GlassPalette?>(null) }; val host = LocalHost.current
    Up(close, scrim = false) { hide ->
        SheetBar("Colors and Background", { Spacer(Modifier) }) { Round("close", "Close") { hide {} } }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(bottom = 28.dp).navigationBarsPadding(), Arrangement.spacedBy(22.dp)) {
            LookOptions { editing = it }
            Column(Modifier.padding(horizontal = 20.dp), Arrangement.spacedBy(9.dp)) { T("Style", 19, 700, title = true); Segmented(listOf(true to "New", false to "Classic"), true, Modifier.fillMaxWidth()) { if (!it) hide { host.classic() } } }
        }
    }
    editing?.let { PaletteMaker(it) { editing = null } }
}

/** One thing to choose: a small picture with its name under it. */
@Composable private fun Pick(name: String, on: Boolean, tall: Dp = 102.dp, label: String = name, hold: (() -> Unit)? = null, enabled: Boolean = true, pick: () -> Unit, picture: @Composable BoxScope.() -> Unit) { val h = hue; val s = RoundedCornerShape(18.dp)
    Column(Modifier.combinedClickable(remember { androidx.compose.foundation.interaction.MutableInteractionSource() }, null, enabled, role = Role.RadioButton, onLongClick = hold, onLongClickLabel = hold?.let { "More" }, onClick = pick).width(82.dp).clearAndSetSemantics { contentDescription = label; selected = on; role = Role.RadioButton; onClick { pick(); true }; if (hold != null) onLongClick("More") { hold(); true } }, Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
        Box(Modifier.size(78.dp, tall).border(if (on) 3.dp else 1.dp, if (on) h.accent else h.line, s).padding(if (on) 5.dp else 1.dp).clip(RoundedCornerShape(if (on) 13.dp else 17.dp)), Alignment.Center, content = picture); Capped { T(name, 13, if (on) 600 else 500, if (on) h.onChosen else h.ink, lines = 1) } }
}
@Composable private fun Shelf(title: String, at: Int = 0, end: @Composable () -> Unit = {}, content: LazyListScope.() -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
    Row(Modifier.padding(horizontal = 20.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { T(title, 19, 700, title = true, modifier = Modifier.weight(1f)); end() }
    LazyRow(state = rememberLazyListState(maxOf(0, at - 1)), contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), content = content)
}

/** Colors, background, effect and the sliders: in the sheet above, and in Settings. */
@Composable fun LookOptions(edit: (GlassPalette) -> Unit) {
    val l = Planner.looks; val h = hue; val c = LocalContext.current; val scope = rememberCoroutineScope(); val time = remember { TimeOfDay.at(LocalTime.now().hour) }; val t = l.tune(h.dark); val b = l.backdrop; val start = Tune.start(b)
    var busy by remember { mutableStateOf(false) }; var trouble by remember { mutableStateOf<String?>(null) }; var deleting by remember { mutableStateOf<GlassPalette?>(null) }; var menu by remember { mutableStateOf<String?>(null) }
    val chooser = rememberLauncherForActivityResult(PickVisualMedia()) { u: Uri? -> if (u != null) { busy = true; trouble = null; store.act { try { OwnMedia.use(c.applicationContext, u) } catch (e: CancellationException) { throw e } catch (e: Exception) { trouble = e.message } finally { busy = false } } } }
    fun choose() = chooser.launch(PickVisualMediaRequest(PickVisualMedia.ImageAndVideo))
    // These don't show a palette's colors, so its card has to.
    val bare = b == Backdrop.BLANK || b == Backdrop.OWN || b.sky != null
    Segmented(Mode.entries.map { it to it.label }, l.mode, Modifier.fillMaxWidth().padding(horizontal = 16.dp)) { l.pick(it) }
    Shelf("Background", l.scenes.indexOf(b), { if (canPaint) { T("Holidays", 15, color = h.quiet, modifier = Modifier.clearAndSetSemantics {}); Switch(l.holidays, "Holiday backgrounds") { l.holidays(it) } } }) {
        items(l.scenes, { it.id }) { x ->
            if (x == Backdrop.OWN && (l.own == null || busy)) Pick(x.label, false, label = if (busy) "Adding your background" else "Choose a photo or video", enabled = !busy, pick = ::choose) { Box(Modifier.fillMaxSize().background(h.ink.copy(.05f)), Alignment.Center) { if (busy) Spin() else Symbol("add_photo_alternate", 28.dp, h.accent) } }
            else Pick(x.label, x == b, pick = { l.pick(x) }) { Scene(remember(h.dark, time, l.palette(x)) { Inks.make(h.dark, time, l.palette(x)) }, x, l.tune(h.dark, x), false, small = true) }
        }
    }
    if (b == Backdrop.OWN) Row(Modifier.padding(horizontal = 16.dp), Arrangement.spacedBy(10.dp)) { Push("Replace", "image", small = true, enabled = !busy) { choose() }; Push("Remove", "delete", small = true, enabled = !busy) { OwnMedia.remove(c) } }
    trouble?.let { Box(Modifier.padding(horizontal = 20.dp)) { Trouble(it) } }
    Shelf("Effect", l.effect.ordinal) { items(Effect.entries) { e -> Pick(e.label, e == l.effect, 72.dp, pick = { l.pick(e) }) { EffectPicture(e, b, Modifier.fillMaxSize()) } } }
    Shelf("Colors", l.all.indexOfFirst { it.id == l.palette.id }) {
        items(l.all, { it.id }) { p -> val own = l.mine.any { it.id == p.id }
            Box { Pick(p.name, p.id == l.palette.id, hold = { menu = p.id }, pick = { l.pick(p) }) { Scene(remember(h.dark, time, p) { Inks.make(h.dark, time, p) }, if (bare) Backdrop.PLAIN else b, if (bare) Tune() else t, false, small = true) }
                Choices(menu == p.id, { menu = null }) { if (own) Choice("Edit", "edit") { menu = null; edit(p) }; Choice("Make a Copy", "content_copy") { menu = null; edit(p.copy(id = "", name = p.name + " copy")) }; if (own) Choice("Delete", "delete", bad = true) { menu = null; deleting = p } } } }
        item("new") { Pick("New", false, label = "New palette", pick = { edit(l.palette.copy(id = "", name = "")) }) { Box(Modifier.fillMaxSize().background(h.ink.copy(.05f)), Alignment.Center) { Symbol("add", 28.dp, h.accent) } } }
    }
    l.mine.firstOrNull { it.id == l.palette.id }?.let { p -> Row(Modifier.padding(horizontal = 16.dp), Arrangement.spacedBy(10.dp)) { Push("Edit", "edit", small = true) { edit(p) }; Push("Delete", "delete", small = true) { deleting = p } } }
    if (b != Backdrop.BLANK) Column(Modifier.padding(horizontal = 20.dp), Arrangement.spacedBy(4.dp)) {
        @Composable fun Slide(name: String, v: Double, set: (Double) -> Tune) = Row(verticalAlignment = Alignment.CenterVertically) { T(name, 15, 500, modifier = Modifier.width(92.dp), lines = 1); Dial(v.toFloat(), name, Modifier.weight(1f)) { l.tune(h.dark, set(it.toDouble())) } }
        Slide("Opacity", t.opacity) { t.copy(opacity = it) }; Slide("Color", t.color) { t.copy(color = it) }; Slide("Softness", t.softness) { t.copy(softness = it) }
        if (b.film) Slide("Grain", t.grain) { t.copy(grain = it) }
        if (b.moves) Slide("Speed", t.speed) { t.copy(speed = it) }
        if (t != start) Link("Reset") { l.tune(h.dark, start) }
    }
    deleting?.let { p -> Ask("Delete ${p.name}?", "It goes from your other devices too.", { deleting = null }) { Push("Delete", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { deleting = null; scope.launch { save { x -> x.filter { it.id != p.id } } } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { deleting = null } } }
}

/** Makes or changes a palette, with its light and dark versions on show while you work. */
@Composable fun PaletteMaker(start: GlassPalette, close: () -> Unit) = Up(close, tall = true) { hide ->
    val l = Planner.looks; val h = hue; val scope = rememberCoroutineScope(); val new = start.id.isEmpty(); var p by remember { mutableStateOf(start) }; var at by remember { mutableIntStateOf(-1) }; var busy by remember { mutableStateOf(false) }
    SheetBar(if (new) "New palette" else "Edit palette", { Push("Cancel", small = true) { hide {} } }) { Push(if (new) "Add" else "Save", kind = Push_.MAIN, small = true, enabled = !busy && p.name.isNotBlank()) { busy = true; scope.launch {
        val q = p.copy(id = p.id.ifEmpty { UUID.randomUUID().toString() }, name = p.name.trim().take(80)); if (save { x -> if (x.any { it.id == q.id }) x.map { if (it.id == q.id) q else it } else x + q }) { l.pick(q); hide {} }; busy = false } } }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 28.dp).navigationBarsPadding().imePadding(), Arrangement.spacedBy(20.dp)) {
        val shown = p.copy(id = p.id.ifEmpty { "new" }); val scene = l.backdrop.let { if (it.sky != null || it == Backdrop.OWN || it == Backdrop.BLANK) Backdrop.PLAIN else it }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { for (d in listOf(false, true)) Box(Modifier.weight(1f).height(130.dp).clip(RoundedCornerShape(20.dp))) { val a = if (d) shown.accents.second else shown.accents.first
            Scene(remember(shown, d) { Inks.make(d, TimeOfDay.AFTERNOON, shown) }, scene, if (scene == l.backdrop) l.tune(d) else Tune(), false, small = true)
            Box(Modifier.align(Alignment.BottomStart).padding(10.dp).background(rgb(a), CircleShape).padding(horizontal = 12.dp, vertical = 5.dp)) { Capped { T(if (d) "Dark" else "Light", 13, 600, rgb(if (d) 0x15183A else 0xFFFFFF)) } } } }
        Entry(p.name, "Name it", Modifier.fillMaxWidth()) { p = p.copy(name = it) }
        @Composable fun Swatch(i: Int, name: String) = Box(Modifier.press(role = Role.RadioButton) { at = i }.size(46.dp).semantics { contentDescription = name; selected = at == i }.border(2.5.dp, if (at == i) h.ink else androidx.compose.ui.graphics.Color.Transparent, CircleShape), Alignment.Center) { Box(Modifier.size(36.dp).background(rgb(Shade.number(if (i < 0) p.accent else p.shapes[i])), CircleShape).border(1.dp, h.line, CircleShape)) }
        Labeled("Buttons and links") { Swatch(-1, "Buttons and links") }
        Labeled("Background") { Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { for (i in p.shapes.indices) Swatch(i, "Color ${i + 1}") } }
        key(at) { SoftColors(if (at < 0) p.accent else p.shapes[at], if (at < 0) .125 else .085) { x -> p = if (at < 0) p.copy(accent = x) else p.copy(shapes = p.shapes.mapIndexed { i, s -> if (i == at) x else s }) } }
    }
}
