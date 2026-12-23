package com.aaronksears.courseload.ui

import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.lightColorScheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.aaronksears.courseload.R
import org.json.JSONObject

/** The website's colors. It sends the palette picked in Settings, so these screens match it. */
data class Palette(
    val paper: Color, val surface: Color, val ink: Color, val line: Color, val wash: Color,
    val accent: Color, val accentInk: Color, val bloom: Color, val danger: Color, val success: Color,
) {
    val dark get() = paper.luminance() < 0.2f
    val muted get() = ink.copy(alpha = 0.66f)

    companion object {
        val sage = Palette(Color(0xFFF1EEE6), Color(0xFFFBFAF6), Color(0xFF2C3328), Color(0xFFD7D6CD), Color(0xFFE7E5DD),
            Color(0xFF56633A), Color(0xFFFBFAF6), Color(0xFFC98E82), Color(0xFFA94A3C), Color(0xFF56703A))
        val forest = Palette(Color(0xFF1B221E), Color(0xFF242D28), Color(0xFFE8ECE3), Color(0xFF444A45), Color(0xFF303632),
            Color(0xFFA8C58A), Color(0xFF242D28), Color(0xFFD98F6B), Color(0xFFE88070), Color(0xFF9FBE80))

        /** From the page's "r g b" variables, or null if any is missing. */
        fun parse(json: String?): Palette? = runCatching {
            val o = JSONObject(json!!)
            fun c(k: String) = o.getString(k).trim().split(Regex("\\s+")).map { it.toFloat().toInt() }.let { (r, g, b) -> Color(r, g, b) }
            Palette(c("paper"), c("surface"), c("ink"), c("line"), c("wash"), c("accent"), c("accent-ink"), c("bloom"), c("danger"), c("success"))
        }.getOrNull()
    }
}

val LocalPalette = staticCompositionLocalOf { Palette.sage }
val pal: Palette @Composable @ReadOnlyComposable get() = LocalPalette.current
val Fraunces = FontFamily(Font(R.font.fraunces, FontWeight.SemiBold))
val RecordRed = Color(0xFFA94A3C) // the same in light and dark, so white text reads on it

@Composable fun CourseLoadTheme(p: Palette, content: @Composable () -> Unit) {
    val base = if (p.dark) darkColorScheme() else lightColorScheme()
    MaterialTheme(base.copy(primary = p.accent, onPrimary = p.accentInk, surface = p.surface, onSurface = p.ink,
        surfaceContainer = p.surface, background = p.paper, onBackground = p.ink, error = p.danger)) {
        CompositionLocalProvider(LocalPalette provides p, LocalTextStyle provides TextStyle(color = p.ink, fontSize = 16.sp), content = content)
    }
}

@Composable fun Card(modifier: Modifier = Modifier, pad: Dp = 20.dp, content: @Composable ColumnScope.() -> Unit) = Column(
    modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(pal.surface).border(1.dp, pal.line, RoundedCornerShape(24.dp)).padding(pad),
    verticalArrangement = Arrangement.spacedBy(16.dp), content = content)

@Composable fun Title(text: String, size: Int = 32, modifier: Modifier = Modifier, align: TextAlign? = null) =
    Text(text, modifier, fontFamily = Fraunces, fontWeight = FontWeight.SemiBold, fontSize = size.sp, lineHeight = (size * 1.2).sp, color = pal.ink, textAlign = align)

@Composable fun Small(text: String, modifier: Modifier = Modifier, color: Color = pal.muted, align: TextAlign? = null) =
    Text(text, modifier, fontSize = 14.sp, lineHeight = 20.sp, color = color, textAlign = align)

@Composable fun Label(text: String) = Text(text, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = pal.muted)

@Composable fun Ico(id: Int, size: Dp = 20.dp, tint: Color = pal.ink, label: String? = null) = Icon(painterResource(id), label, Modifier.size(size), tint)

enum class Look { PRIMARY, GHOST, DANGER, RECORD }

@Composable fun Btn(text: String, icon: Int? = null, look: Look = Look.PRIMARY, modifier: Modifier = Modifier, enabled: Boolean = true, tall: Boolean = false, onClick: () -> Unit) {
    val p = pal
    val (bg, fg) = when (look) {
        Look.PRIMARY -> p.accent to p.accentInk
        Look.GHOST -> p.wash to p.ink
        Look.DANGER -> p.danger.copy(alpha = 0.14f) to p.danger
        Look.RECORD -> RecordRed to Color.White
    }
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    Row(modifier.heightIn(min = if (tall) 58.dp else 50.dp).clip(CircleShape).background(bg)
        .clickable(source, LocalIndication.current, enabled = enabled, role = Role.Button, onClick = onClick)
        .alpha(if (!enabled) 0.5f else if (pressed) 0.85f else 1f).padding(horizontal = 20.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        icon?.let { Ico(it, 18.dp, fg); Spacer(Modifier.width(8.dp)) }
        Text(text, color = fg, fontWeight = FontWeight.SemiBold, fontSize = if (tall) 18.sp else 16.sp, textAlign = TextAlign.Center)
    }
}

@Composable fun Modifier.field(focused: Boolean = false): Modifier = this.fillMaxWidth().heightIn(min = 50.dp).clip(RoundedCornerShape(14.dp))
    .background(pal.paper).border(if (focused) 2.dp else 1.dp, if (focused) pal.accent else pal.line, RoundedCornerShape(14.dp))

@Composable fun Field(value: String, onChange: (String) -> Unit, hint: String, modifier: Modifier = Modifier,
                      keyboard: KeyboardOptions = KeyboardOptions.Default, actions: KeyboardActions = KeyboardActions.Default,
                      transform: VisualTransformation = VisualTransformation.None) {
    var focused by remember { mutableStateOf(false) }
    BasicTextField(value, onChange, modifier.onFocusChanged { focused = it.isFocused }, singleLine = true,
        textStyle = TextStyle(color = pal.ink, fontSize = 16.sp), cursorBrush = SolidColor(pal.accent),
        keyboardOptions = keyboard, keyboardActions = actions, visualTransformation = transform,
        decorationBox = { inner ->
            Box(Modifier.field(focused).padding(horizontal = 14.dp, vertical = 12.dp), contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) Text(hint, color = pal.ink.copy(alpha = 0.55f), fontSize = 16.sp)
                inner()
            }
        })
}

@Composable fun Problem(text: String) = Small(text, Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(pal.danger.copy(alpha = 0.12f)).padding(12.dp), pal.danger)

/** The stack of books, in the palette's colors. */
@Composable fun AppMark(size: Dp) {
    val p = pal
    Canvas(Modifier.size(size)) {
        val k = this.size.width / 40
        fun bar(x: Float, y: Float, w: Float, h: Float, r: Float, c: Color) = drawRoundRect(c, Offset(x * k, y * k), Size(w * k, h * k), CornerRadius(r * k))
        bar(6f, 27f, 29f, 8f, 2.5f, p.accent); bar(10f, 29.75f, 19f, 2.5f, 1.25f, p.accentInk.copy(alpha = 0.55f))
        bar(9f, 17.5f, 25f, 8f, 2.5f, p.bloom); bar(27f, 17.5f, 3f, 8f, 0f, p.ink.copy(alpha = 0.25f))
        bar(4f, 8f, 27f, 8f, 2.5f, p.ink); bar(8f, 10.75f, 15f, 2.5f, 1.25f, p.paper.copy(alpha = 0.6f))
    }
}
