package com.aaronksears.courseload.frost

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.input.pointer.*
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.input.*
import androidx.compose.ui.unit.*
import com.aaronksears.courseload.*
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import kotlin.math.*
import kotlinx.coroutines.launch
import kotlinx.serialization.json.*

/** Explanations of a lecture's harder parts: the saved ones, and a place to select words for another (ios/App/Native/Explain.swift). */
@Composable fun ExplainSheet(r: Recording, close: () -> Unit) {
    val h = hue; val scope = rememberCoroutineScope(); val path = "/recordings/${r.id}"; var x by remember { mutableStateOf<Explanations?>(null) }; var s by remember { mutableStateOf<ClaudeSettings?>(null) }; var failed by remember { mutableStateOf(false) }; var from by rememberSaveable { mutableStateOf(if (r.summaryMd.isNullOrBlank()) "transcript" else "summary") }
    var page by rememberSaveable { mutableStateOf("saved") }; var text by remember { mutableStateOf(TextFieldValue("")) }; var chosen by rememberSaveable { mutableStateOf("") }; var style by rememberSaveable { mutableStateOf("simpler") }; var busy by remember { mutableStateOf(false) }; var answer by remember { mutableStateOf<Explanation?>(null) }; var removing by remember { mutableStateOf<Explanation?>(null) }
    suspend fun load() { runCatching { store.fresh<Explanations>("$path/explanations") }.onSuccess { x = it }.onFailure { failed = x == null } }
    LaunchedEffect(r.id) { x = store.recall("$path/explanations"); if (x?.items?.isEmpty() == true) page = "pick"; load(); if (x?.items?.isEmpty() == true && page == "saved") page = "pick"; runCatching { store.get<ClaudeSettings>("/claude/settings") }.onSuccess { s = it } }
    val source = remember(from, r) { if (from == "transcript") r.lines.joinToString("\n\n") { it.text } else plainMarkdown(r.summaryMd.orEmpty()) }; LaunchedEffect(source) { text = TextFieldValue(source) }
    val picked = wholeWords(text.text, text.selection.start, text.selection.end)
    val inline = LocalInline.current; Up(close, tall = true) { hide -> SheetBar("Explain", { if (page == "saved" || page == "pick" && x?.items.isNullOrEmpty()) { if (!inline) Round("close", "Close") { hide {} } } else Round("arrow_back", "Back") { page = if (page == "pick") "saved" else if (answer != null) "saved" else "pick"; answer = null } }) { if (page == "pick") Push("Explain", "lightbulb", Push_.MAIN, small = true, enabled = picked.length in 3..4000) { chosen = picked; page = "ask" } else if (page == "saved") Round("add", "Explain something else") { page = "pick" } }
        if (page == "pick") Column(Modifier.fillMaxHeight().padding(horizontal = 16.dp).padding(bottom = 16.dp).navigationBarsPadding(), Arrangement.spacedBy(12.dp)) {
            if (!r.summaryMd.isNullOrBlank() && r.hasLines) Segmented(listOf("summary" to "Summary", "transcript" to "Transcript"), from, Modifier.fillMaxWidth()) { from = it }
            T(if (picked.length > 4000) "That's a lot of text. Select a paragraph or two." else if (picked.length >= 3) "“${picked.take(90)}${if (picked.length > 90) "…" else ""}”" else "Select the words to explain.", 15, color = if (picked.length > 4000) h.late else h.quiet, lines = 2)
            androidx.compose.foundation.text.BasicTextField(text, { text = it.copy(text = text.text) }, Modifier.weight(1f).fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(h.row).padding(16.dp).semantics { contentDescription = "The $from" }, readOnly = true, textStyle = words(LocalFaces.current.text, 16.0, 400, h.ink, tall = 1.45), cursorBrush = SolidColor(h.accent)) }
        else Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 30.dp).navigationBarsPadding(), Arrangement.spacedBy(16.dp)) {
            @Composable fun Quoted(t: String, lines: Int) = Row(Modifier.height(IntrinsicSize.Min), Arrangement.spacedBy(12.dp)) { Box(Modifier.width(3.dp).fillMaxHeight().background(h.accent.copy(.5f), CircleShape)); T(t, 15, color = h.quiet, lines = lines) }
            if (page == "saved") { val l = x?.items; if (l == null) Empty(if (failed) "Can't reach your server right now." else "Loading…") else if (l.isEmpty()) Empty("Nothing explained yet.") else for (e in l) key(e.id) { Sheet(pad = 16.dp, gap = 12.dp) { Row(verticalAlignment = Alignment.CenterVertically) { T(e.label + if (e.source == "transcript") ", from the transcript" else "", 14, 600, h.onChosen, Modifier.weight(1f)); BarIcon("delete", "Delete this explanation", h.quiet) { removing = e } }; Quoted(e.passage, 3); SelectionContainer { Formatted(e.answerMd) } } } }
            else { Quoted(chosen, 6); val a = answer
                if (a != null) { Sheet(pad = 16.dp) { SelectionContainer { Formatted(a.answerMd) } }; Push("Try another way", "refresh", modifier = Modifier.fillMaxWidth()) { answer = null } }
                else { Segmented(Explanation.styles, style, Modifier.fillMaxWidth()) { style = it }; val e = if (from == "transcript") x?.estimateTranscript else x?.estimate
                    Sheet(pad = 16.dp) { AskClaude(s?.let { c -> x?.model?.ifEmpty { null }?.let { c.copy(model = it) } ?: c }, e?.let { it.inputTokens + (chosen.length / 3.6).toInt() to it.outputTokens }, if (busy) "Explaining…" else "Explain", "lightbulb", busy, modes = false) { model, _ -> busy = true; scope.launch { store.ask { send<Explanation>("POST", "$path/explain", element(mapOf("passage" to chosen, "style" to style, "source" to from, "model" to model))) }?.let { answer = it; load() }; busy = false } } } } }
        } }
    removing?.let { e -> Ask("Delete this explanation?", close = { removing = null }) { Push("Delete", kind = Push_.BAD, modifier = Modifier.fillMaxWidth()) { removing = null; store.act { ask { ok("DELETE", "/explanations/${e.id}") }; load() } }; Push("Cancel", modifier = Modifier.fillMaxWidth()) { removing = null } } }
}
/** A summary as plain words to select from: bullets kept, Markdown's marks gone. */
fun plainMarkdown(md: String) = md.lines().map { it.trim() }.filter { it.isNotEmpty() && !it.all { c -> c == '-' || c == '*' } }.joinToString("\n\n") { l -> val t = if (l.startsWith("#")) l.trimStart('#').trim() else if (l.startsWith("- ") || l.startsWith("* ")) "•  " + l.drop(2) else l; t.replace(Regex("\\*\\*(.+?)\\*\\*|__(.+?)__|`([^`]+)`|(?<![*\\w])\\*([^*\\s][^*]*?)\\*|\\[([^\\]]+)]\\([^)\\s]+\\)")) { m -> m.groupValues.drop(1).first { it.isNotEmpty() } } }
