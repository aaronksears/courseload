@file:OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)

package com.aaronksears.courseload.look

import androidx.compose.ui.graphics.asComposeShader
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asSkiaPath
import androidx.compose.ui.graphics.toComposeImageBitmap
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.platform.Font
import androidx.compose.ui.graphics.nativeCanvas
import com.aaronksears.courseload.core.MathText
import java.io.File

fun faces(folder: File) = Faces(
    FontFamily(listOf(400, 500, 600, 700, 800).map { Font(File(folder, "InterVariable.ttf"), FontWeight(it), FontStyle.Normal, FontVariation.Settings(FontVariation.weight(it))) }),
    FontFamily(Font(File(folder, "sym0.ttf"), FontWeight.W500)), FontFamily(Font(File(folder, "sym1.ttf"), FontWeight.W700)), DeskPen(File(folder, "math0.otf"), File(folder, "math1.ttf")))

internal actual fun Modifier.systemGestureExclusion2(): Modifier = this

internal actual fun softened(path: Path, frame: Rect, scale: Float, sigma: Float): ImageBitmap {
    val s = org.jetbrains.skia.Surface.makeRasterN32Premul((frame.width * scale).toInt(), (frame.height * scale).toInt())
    s.canvas.scale(scale, scale); s.canvas.translate(-frame.left, -frame.top)
    s.canvas.drawPath(path.asSkiaPath(), org.jetbrains.skia.Paint().apply { color = -1; isAntiAlias = true; isDither = true; maskFilter = org.jetbrains.skia.MaskFilter.makeBlur(org.jetbrains.skia.FilterBlurMode.NORMAL, sigma / scale) })
    return s.makeImageSnapshot().toComposeImageBitmap()
}

class DeskPen(plain: File, bold: File) : MathPen {
    private val faces = listOf(plain, bold).map { org.jetbrains.skia.FontMgr.default.makeFromFile(it.path)!! }
    private fun font(size: Float, heavy: Boolean) = org.jetbrains.skia.Font(faces[if (heavy) 1 else 0], size).apply { isSubpixel = true; isLinearMetrics = true }
    override fun measure(text: String, size: Float, bold: Boolean): MathText.Ink { val f = font(size, bold); val b = f.measureText(text); return MathText.Ink(maxOf(f.measureTextWidth(text), b.right), -b.top, b.bottom) }
    override fun draw(canvas: androidx.compose.ui.graphics.Canvas, d: MathText.Drawing, x: Float, y: Float, color: Int) {
        val c = canvas.nativeCanvas; val fill = org.jetbrains.skia.Paint().apply { this.color = color; isAntiAlias = true }; c.save(); c.translate(x, y); c.scale(d.scale, d.scale)
        for (o in d.ops) when (o) {
            is MathText.Op.Glyphs -> { c.save(); c.translate(o.x, -o.y); c.scale(o.sx, o.sy); c.drawString(o.text, 0f, 0f, font(o.size, o.bold), fill); c.restore() }
            is MathText.Op.Bar -> c.drawRect(org.jetbrains.skia.Rect.makeXYWH(o.x, -o.y - o.h / 2, o.w, o.h), fill)
            is MathText.Op.Path -> { val line = org.jetbrains.skia.Paint().apply { this.color = color; isAntiAlias = true; mode = org.jetbrains.skia.PaintMode.STROKE; strokeWidth = o.thick }; for ((a, b) in o.points.zipWithNext()) c.drawLine(a.first, -a.second, b.first, -b.second, line) }
        }
        c.restore()
    }
}

actual val canPaint get() = true
internal actual class Program actual constructor(source: String) {
    private val effect = org.jetbrains.skia.RuntimeEffect.makeForShader(source)
    actual fun brush(u: FloatArray): androidx.compose.ui.graphics.Brush {
        val b = java.nio.ByteBuffer.allocate(u.size * 4).order(java.nio.ByteOrder.nativeOrder()); u.forEach(b::putFloat)
        return androidx.compose.ui.graphics.ShaderBrush(effect.makeShader(org.jetbrains.skia.Data.makeFromBytes(b.array()), null, null).asComposeShader())
    }
}
internal actual fun pixels(w: Int, h: Int, argb: IntArray): ImageBitmap {
    val b = java.nio.ByteBuffer.allocate(w * h * 4).order(java.nio.ByteOrder.LITTLE_ENDIAN); argb.forEach(b::putInt)
    return org.jetbrains.skia.Image.makeRaster(org.jetbrains.skia.ImageInfo(w, h, org.jetbrains.skia.ColorType.BGRA_8888, org.jetbrains.skia.ColorAlphaType.PREMUL), b.array(), w * 4).toComposeImageBitmap()
}
