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
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.text.font.*
import com.aaronksears.courseload.core.MathText

/** From the app's assets, which are kotlin/look/fonts. */
fun faces(assets: AssetManager) = Faces(
    FontFamily(listOf(400, 500, 600, 700, 800).map { Font("InterVariable.ttf", assets, FontWeight(it), FontStyle.Normal, FontVariation.Settings(FontVariation.weight(it))) }),
    FontFamily(Font("sym0.ttf", assets, FontWeight.W500)), FontFamily(Font("sym1.ttf", assets, FontWeight.W700)),
    DroidPen(android.graphics.Typeface.createFromAsset(assets, "math0.otf"), android.graphics.Typeface.createFromAsset(assets, "math1.ttf")))

internal actual fun Modifier.systemGestureExclusion2(): Modifier = systemGestureExclusion()

internal actual fun softened(path: Path, frame: Rect, scale: Float, sigma: Float): ImageBitmap {
    val b = Bitmap.createBitmap((frame.width * scale).toInt(), (frame.height * scale).toInt(), Bitmap.Config.ARGB_8888)
    // Blurred at its final size: a mask filter ignores the canvas's scale.
    val m = android.graphics.Matrix().apply { setTranslate(-frame.left, -frame.top); postScale(scale, scale) }
    val p = android.graphics.Path(path.asAndroidPath()).apply { transform(m) }
    Canvas(b).drawPath(p, Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG).apply { color = -1; maskFilter = BlurMaskFilter(((sigma - .5f) / .57735f).coerceAtLeast(1f), BlurMaskFilter.Blur.NORMAL) })
    return b.asImageBitmap()
}

/** Measures and draws formulas with Android's own text. */
class DroidPen(private val plain: android.graphics.Typeface, private val bold: android.graphics.Typeface) : MathPen {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.LINEAR_TEXT_FLAG or Paint.SUBPIXEL_TEXT_FLAG); private val known = HashMap<Pair<String, Boolean>, FloatArray>(); private val frame = android.graphics.Rect(); private val path = android.graphics.Path()
    private fun set(size: Float, heavy: Boolean) { paint.style = Paint.Style.FILL; paint.typeface = if (heavy) bold else plain; paint.textSize = size }
    @Synchronized override fun measure(text: String, size: Float, bold: Boolean): MathText.Ink {
        val m = known.getOrPut(text to bold) { if (known.size > 2000) known.clear(); set(200f, bold); paint.getTextBounds(text, 0, text.length, frame); floatArrayOf(maxOf(paint.measureText(text), frame.right.toFloat()) / 200, -frame.top / 200f, frame.bottom / 200f) }
        return MathText.Ink(m[0] * size, m[1] * size, m[2] * size)
    }
    override fun draw(canvas: androidx.compose.ui.graphics.Canvas, d: MathText.Drawing, x: Float, y: Float, color: Int) = draw(canvas.nativeCanvas, d, x, y, color)
    @Synchronized fun draw(c: Canvas, d: MathText.Drawing, x: Float, y: Float, color: Int) {
        c.save(); c.translate(x, y); c.scale(d.scale, d.scale); paint.color = color
        for (o in d.ops) when (o) {
            is MathText.Op.Glyphs -> { set(o.size, o.bold); if (o.sx == 1f && o.sy == 1f) c.drawText(o.text, o.x, -o.y, paint) else { c.save(); c.translate(o.x, -o.y); c.scale(o.sx, o.sy); c.drawText(o.text, 0f, 0f, paint); c.restore() } }
            is MathText.Op.Bar -> { paint.style = Paint.Style.FILL; c.drawRect(o.x, -o.y - o.h / 2, o.x + o.w, -o.y + o.h / 2, paint) }
            is MathText.Op.Path -> { path.reset(); o.points.forEachIndexed { i, (a, b) -> if (i == 0) path.moveTo(a, -b) else path.lineTo(a, -b) }; paint.style = Paint.Style.STROKE; paint.strokeWidth = o.thick; c.drawPath(path, paint) }
        }
        c.restore()
    }
}

actual val canPaint get() = android.os.Build.VERSION.SDK_INT >= 33
@androidx.annotation.RequiresApi(33) internal actual class Program actual constructor(source: String) {
    private val shader = android.graphics.RuntimeShader(source)
    actual fun brush(u: FloatArray): androidx.compose.ui.graphics.Brush { shader.setFloatUniform("u", u); return androidx.compose.ui.graphics.ShaderBrush(shader) }
}
internal actual fun pixels(w: Int, h: Int, argb: IntArray): ImageBitmap {
    val b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888); val x = java.nio.IntBuffer.wrap(IntArray(argb.size) { val c = argb[it]; c and 0xFF00FF00.toInt() or (c shr 16 and 255) or (c and 255 shl 16) }); b.copyPixelsFromBuffer(x); return b.asImageBitmap()
}
