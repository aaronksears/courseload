@file:OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)

package com.aaronksears.courseload.look

import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asSkiaPath
import androidx.compose.ui.graphics.toComposeImageBitmap
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.platform.Font
import java.io.File

fun faces(folder: File) = Faces(
    FontFamily(listOf(400, 500, 600, 700, 800).map { Font(File(folder, "InterVariable.ttf"), FontWeight(it), FontStyle.Normal, FontVariation.Settings(FontVariation.weight(it))) }),
    FontFamily(Font(File(folder, "sym0.ttf"), FontWeight.W500)), FontFamily(Font(File(folder, "sym1.ttf"), FontWeight.W700)))

internal actual fun Modifier.systemGestureExclusion2(): Modifier = this

internal actual fun softened(path: Path, frame: Rect, scale: Float, sigma: Float): ImageBitmap {
    val s = org.jetbrains.skia.Surface.makeRasterN32Premul((frame.width * scale).toInt(), (frame.height * scale).toInt())
    s.canvas.scale(scale, scale); s.canvas.translate(-frame.left, -frame.top)
    s.canvas.drawPath(path.asSkiaPath(), org.jetbrains.skia.Paint().apply { color = -1; isAntiAlias = true; isDither = true; maskFilter = org.jetbrains.skia.MaskFilter.makeBlur(org.jetbrains.skia.FilterBlurMode.NORMAL, sigma / scale) })
    return s.makeImageSnapshot().toComposeImageBitmap()
}
