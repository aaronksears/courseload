@file:OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)

package com.aaronksears.courseload.look

import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Paint
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asAndroidPath
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.text.font.*

/** From the app's assets, which are kotlin/look/fonts. */
fun faces(assets: AssetManager) = Faces(
    FontFamily(listOf(400, 500, 600, 700, 800).map { Font("InterVariable.ttf", assets, FontWeight(it), FontStyle.Normal, FontVariation.Settings(FontVariation.weight(it))) }),
    FontFamily(Font("sym0.ttf", assets, FontWeight.W500)), FontFamily(Font("sym1.ttf", assets, FontWeight.W700)))

internal actual fun Modifier.systemGestureExclusion2(): Modifier = systemGestureExclusion()

internal actual fun softened(path: Path, frame: Rect, scale: Float, sigma: Float): ImageBitmap {
    val b = Bitmap.createBitmap((frame.width * scale).toInt(), (frame.height * scale).toInt(), Bitmap.Config.ARGB_8888)
    // Blurred at its final size: a mask filter ignores the canvas's scale.
    val m = android.graphics.Matrix().apply { setTranslate(-frame.left, -frame.top); postScale(scale, scale) }
    val p = android.graphics.Path(path.asAndroidPath()).apply { transform(m) }
    Canvas(b).drawPath(p, Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG).apply { color = -1; maskFilter = BlurMaskFilter(((sigma - .5f) / .57735f).coerceAtLeast(1f), BlurMaskFilter.Blur.NORMAL) })
    return b.asImageBitmap()
}
