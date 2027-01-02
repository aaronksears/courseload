package com.aaronksears.courseload.frost

import android.view.View
import android.view.ViewGroup
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.aaronksears.courseload.Planner
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.*
import com.aaronksears.courseload.look.Kind as Push_
import kotlinx.coroutines.delay

/** A page this style doesn't have yet: the website's, under this style's buttons, and marked as Classic. */
@Composable fun Classic(p: Page.Classic, live: Boolean) {
    val n = nav; val site = Planner.web; val web = LocalHost.current.web; val root = n.stack.size == 1
    DisposableEffect(p) { site.show(web, p); onDispose { store.act { load() } } } // it may have changed something
    LaunchedEffect(p) { delay(4000); site.settled() }
    Column(Modifier.fillMaxSize().statusBarsPadding().imePadding()) {
        Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 10.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            if (!root) Back { if (!site.webBack(web)) n.pop() }; Row(Modifier.weight(1f), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { T(p.title, if (root) 28 else 19, 700, lines = 1, title = true, fit = true, modifier = Modifier.weight(1f, false)); Box(Modifier.background(hue.sheet, CircleShape).padding(horizontal = 10.dp, vertical = 4.dp)) { T("Classic", 12, 600, hue.quiet, lines = 1) } }
            if (root) { Bar { BarIcon("search", "Search") { n.push(Page.Search) }; BarIcon("mic", "Record") { n.record() } } }
        }
        Box(Modifier.weight(1f).fillMaxWidth().padding(bottom = if (LocalFoot.current > 0.dp) LocalFoot.current + 8.dp else 0.dp).padding(horizontal = 8.dp).clip(RoundedCornerShape(24.dp)).background(hue.solid)) {
            if (live) AndroidView({ web.view.also { (it.parent as? ViewGroup)?.removeView(it) } }, Modifier.fillMaxSize(), onRelease = {}) { it.visibility = if (web.failed) View.INVISIBLE else View.VISIBLE }
            if (web.failed) Column(Modifier.fillMaxSize().padding(28.dp), Arrangement.spacedBy(14.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) { Symbol("wifi_off", 34.dp, hue.quiet); T("Can't reach CourseLoad", 21, 700, align = TextAlign.Center); Push("Try again", kind = Push_.MAIN) { web.reopen(p.at) } }
        }
    }
}
