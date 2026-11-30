package com.lordnordyx.yami.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.lordnordyx.yami.R
import com.lordnordyx.yami.ui.LibraryViewModel

/*
 * Yami — night-time glass. A deep navy sky with slow colour drifting through
 * it, frosted panels floating on top, rounded everything, one vivid accent
 * that runs into a second hue as a gradient.
 */
object Dark {
    val Void = Color(0xFF070B17)       // background: deep navy
    val Abyss = Color(0xFF0B1122)      // sheets, bars
    val Shade = Color(0xFF111A30)      // cards
    val Dusk = Color(0xFF1A2440)       // pressed / raised, icon wells
    val Hairline = Color(0xFF26314F)   // borders, dividers
    val Ink = Color(0xFFF3F5FB)        // primary text
    val Mist = Color(0xFF9CA6C2)       // secondary text
    val Faint = Color(0xFF5D6787)      // tertiary text, inactive controls
    val Danger = Color(0xFFFF4D6D)
}

/** The accent's partner hue: the accent turned a little around the colour wheel, for gradients. */
fun partner(accent: Color, turn: Float = 38f): Color {
    val hsv = FloatArray(3)
    android.graphics.Color.colorToHSV(accent.toArgb(), hsv)
    hsv[0] = (hsv[0] + turn + 360f) % 360f
    hsv[1] = (hsv[1] * 1.05f).coerceAtMost(1f)
    return Color(android.graphics.Color.HSVToColor(hsv))
}

/** Accent → partner, left to right: buttons, selected chips, highlights. */
@Composable
fun accentGradient(): androidx.compose.ui.graphics.Brush {
    val a = MaterialTheme.colorScheme.primary
    return androidx.compose.ui.graphics.Brush.horizontalGradient(listOf(a, partner(a)))
}

/** Accents, named for the dark. The first is the default. */
data class Accent(val name: String, val argb: Long)

val ACCENTS = listOf(
    Accent("Eclipse", 0xFF8B6CFF),
    Accent("Neon", 0xFFFF3D9A),
    Accent("Mint", 0xFF4BE08F),
    Accent("Lagoon", 0xFF2BD9C2),
    Accent("Sky", 0xFF4DA3FF),
    Accent("Ember", 0xFFFF7A3D),
    Accent("Blood Moon", 0xFFE5394F),
)

/** Kept for code that shows paths or numbers in a fixed-width face. */
val Mono = FontFamily.Monospace

/** Poppins (OFL): a round geometric sans, bold for titles. */
val Poppins = FontFamily(
    Font(R.font.poppins_regular, FontWeight.Normal),
    Font(R.font.poppins_medium, FontWeight.Medium),
    Font(R.font.poppins_semibold, FontWeight.SemiBold),
    Font(R.font.poppins_bold, FontWeight.Bold),
    Font(R.font.poppins_extrabold, FontWeight.ExtraBold),
)
/** Older names for the display faces; everything is Poppins now. */
val PixelCaps = Poppins
val PixelTitle = Poppins

/** Frosted glass over the night sky: translucent white, a sheen at the top, a bright top edge. */
object Glass {
    val Fill = Color(0x14FFFFFF)
    val FillStrong = Color(0x24FFFFFF)
    val Sheen = Color(0x14FFFFFF)
    val EdgeTop = Color(0x40FFFFFF)
    val EdgeBottom = Color(0x0AFFFFFF)
}

@Composable
fun YamiTheme(vm: LibraryViewModel, content: @Composable () -> Unit) {
    val s by vm.settings.collectAsState()
    val accent = Color(s.accent)
    val scheme = darkColorScheme(
        primary = accent,
        onPrimary = Dark.Void,
        primaryContainer = accent.copy(alpha = 0.16f),
        onPrimaryContainer = accent,
        secondary = accent,
        onSecondary = Dark.Void,
        secondaryContainer = Dark.Dusk,
        onSecondaryContainer = Dark.Ink,
        tertiary = accent,
        background = Dark.Void,
        onBackground = Dark.Ink,
        surface = Dark.Void,
        onSurface = Dark.Ink,
        surfaceVariant = Dark.Shade,
        onSurfaceVariant = Dark.Mist,
        surfaceContainerLowest = Dark.Void,
        surfaceContainerLow = Dark.Abyss,
        surfaceContainer = Dark.Shade,
        surfaceContainerHigh = Dark.Dusk,
        surfaceContainerHighest = Dark.Dusk,
        surfaceBright = Dark.Dusk,
        surfaceDim = Dark.Void,
        inverseSurface = Dark.Ink,
        inverseOnSurface = Dark.Void,
        outline = Dark.Hairline,
        outlineVariant = Dark.Hairline,
        error = Dark.Danger,
        onError = Dark.Void,
        scrim = Color(0xE6000000),
    )
    val base = Typography()
    fun TextStyle.sans() = copy(fontFamily = Poppins)
    val type = Typography(
        displayLarge = base.displayLarge.sans(),
        displayMedium = base.displayMedium.sans(),
        displaySmall = base.displaySmall.sans(),
        headlineLarge = base.headlineLarge.sans().copy(fontWeight = FontWeight.Bold, letterSpacing = (-0.5).sp),
        headlineMedium = base.headlineMedium.sans().copy(fontWeight = FontWeight.Bold, letterSpacing = (-0.3).sp),
        headlineSmall = base.headlineSmall.sans().copy(fontWeight = FontWeight.Bold),
        titleLarge = base.titleLarge.sans().copy(fontWeight = FontWeight.SemiBold),
        titleMedium = base.titleMedium.sans().copy(fontWeight = FontWeight.SemiBold),
        titleSmall = base.titleSmall.sans().copy(fontWeight = FontWeight.SemiBold),
        bodyLarge = base.bodyLarge.sans().copy(fontSize = 16.sp, letterSpacing = 0.1.sp),
        bodyMedium = base.bodyMedium.sans(),
        bodySmall = base.bodySmall.sans().copy(lineHeight = 17.sp),
        labelLarge = base.labelLarge.sans().copy(fontWeight = FontWeight.SemiBold, letterSpacing = 0.4.sp),
        labelMedium = base.labelMedium.sans(),
        // small labels: medium weight, slightly tracked
        labelSmall = TextStyle(fontFamily = Poppins, fontSize = 11.sp, fontWeight = FontWeight.Medium, letterSpacing = 0.6.sp),
    )
    MaterialTheme(colorScheme = scheme, typography = type, content = content)
}
