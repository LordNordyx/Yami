package com.lordnordyx.yami.ui

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random

/**
 * Behind every screen: a deep navy sky with three soft glows of colour (the
 * accent, its partner hue and a cool blue) drifting slowly past each other -
 * the colour the frosted panels on top pick up, like iOS glass over a
 * wallpaper.
 */
@Composable
fun DarkBackdrop(modifier: Modifier = Modifier) {
    val accent = MaterialTheme.colorScheme.primary
    val second = com.lordnordyx.yami.ui.theme.partner(accent, 60f)
    val cool = Color(0xFF2B5BFF)
    val t = rememberInfiniteTransition(label = "backdrop")
    val phase by t.animateFloat(0f, (2 * Math.PI).toFloat(),
        infiniteRepeatable(tween(36_000, easing = LinearEasing), RepeatMode.Restart), label = "phase")
    val dust = remember {
        val r = Random(7)
        List(36) { floatArrayOf(r.nextFloat(), r.nextFloat(), r.nextFloat() * 6.28f) }
    }
    Canvas(modifier.fillMaxSize()) {
        val w = size.width; val h = size.height
        val big = maxOf(w, h)
        drawRect(Brush.verticalGradient(listOf(Color(0xFF0A1024), Color(0xFF070B17), Color(0xFF05070F))))
        fun glow(c: Color, alpha: Float, at: Offset, r: Float) =
            drawCircle(Brush.radialGradient(listOf(c.copy(alpha = alpha), c.copy(alpha = alpha * 0.35f), Color.Transparent), at, r), r, at)
        glow(accent, 0.30f, Offset(w * (0.15f + 0.12f * sin(phase)), h * (0.18f + 0.10f * cos(phase * 1.3f))), big * 0.42f)
        glow(second, 0.22f, Offset(w * (0.85f + 0.10f * cos(phase + 1.1f)), h * (0.35f + 0.12f * sin(phase * 0.8f + 0.4f))), big * 0.38f)
        glow(cool, 0.20f, Offset(w * (0.50f + 0.20f * sin(phase * 0.7f + 2f)), h * (1.00f + 0.06f * cos(phase))), big * 0.50f)
        // a little floating dust catching the light
        val px = 1.4f * density
        for (s in dust) {
            val alpha = 0.06f + 0.14f * (0.5f + 0.5f * sin(phase * 4 + s[2]))
            drawCircle(Color.White.copy(alpha = alpha), px, Offset(s[0] * w, ((s[1] - phase / 6.28f * 0.15f) % 1f + 1f) % 1f * h))
        }
    }
}
