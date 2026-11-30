package com.lordnordyx.yami.ui.screens

import android.content.Context
import android.graphics.Bitmap
import android.os.BatteryManager
import android.view.KeyEvent as AndroidKey
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CutCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.GridView
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lordnordyx.yami.data.Game
import com.lordnordyx.yami.ui.CoverCache
import com.lordnordyx.yami.ui.EclipseMark
import com.lordnordyx.yami.ui.LibraryViewModel
import com.lordnordyx.yami.ui.Sfx
import com.lordnordyx.yami.ui.Snaps
import com.lordnordyx.yami.ui.focusFrame
import androidx.compose.runtime.collectAsState
import com.lordnordyx.yami.ui.formatPlaytime
import com.lordnordyx.yami.ui.theme.Dark
import com.lordnordyx.yami.ui.theme.PixelCaps
import com.lordnordyx.yami.ui.theme.PixelTitle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.PI
import kotlin.math.max
import kotlin.math.sin
import kotlin.random.Random

/*
 * The launcher: a game's title screen as the stage, a pixel-panel menu on the
 * left with an RPG cursor, the library as a row of cartridges, and a dialogue
 * box that types out what Yami knows about the game. LB/RB (or the cartridge
 * row) switch games, A starts, Y opens the game's page, Start opens settings.
 */

private val PanelShape = CutCornerShape(6.dp)
/** "Reduce motion" (settings): no motes, mosaic or shine. */
private val LocalCalm = androidx.compose.runtime.staticCompositionLocalOf { false }
private val SmallCut = CutCornerShape(4.dp)

/** A chunky pixel panel: dark fill, a 2-step bevel, cut corners. */
private fun Modifier.pixelPanel(accent: Color, lit: Boolean = false, fill: Color = Color(0xE60B0B12)): Modifier = this
    .clip(PanelShape)
    .background(fill)
    .border(2.dp, if (lit) accent else Color(0xFF2A2A38), PanelShape)
    .drawWithContent {
        drawContent()
        val p = 2.dp.toPx()
        // inner bevel: light top-left, dark bottom-right
        drawRect(Color.White.copy(alpha = 0.07f), Offset(p * 3, p), Size(size.width - p * 6, p))
        drawRect(Color.White.copy(alpha = 0.05f), Offset(p, p * 3), Size(p, size.height - p * 6))
        drawRect(Color.Black.copy(alpha = 0.45f), Offset(p * 3, size.height - p * 2), Size(size.width - p * 6, p))
        drawRect(Color.Black.copy(alpha = 0.35f), Offset(size.width - p * 2, p * 3), Size(p, size.height - p * 6))
    }

private fun pixelText(size: Int, color: Color, shadow: Color = Color.Black) = TextStyle(
    fontFamily = PixelTitle, fontSize = size.sp, color = color,
    shadow = Shadow(shadow, Offset(0f, size * 0.12f), 0f),
)

private fun capsText(size: Int, color: Color) = TextStyle(fontFamily = PixelCaps, fontSize = size.sp, color = color, letterSpacing = 1.sp)

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun Launcher(
    vm: LibraryViewModel,
    games: List<Game>,
    onPlay: (Game) -> Unit,
    onOpen: (Game) -> Unit,
    onFavorite: (Game) -> Unit,
    onSettings: () -> Unit,
    onAdd: () -> Unit,
    onLibraryView: () -> Unit,
) {
    if (games.isEmpty()) return
    val appSettings by vm.settings.collectAsState()
    androidx.compose.runtime.CompositionLocalProvider(LocalCalm provides appSettings.reduceMotion) {
        Box(Modifier.fillMaxSize()) { LauncherBody(vm, games, onPlay, onOpen, onFavorite, onSettings, onAdd, onLibraryView) }
    }
}

@Composable
private fun LauncherBody(
    vm: LibraryViewModel,
    games: List<Game>,
    onPlayNow: (Game) -> Unit,
    onOpen: (Game) -> Unit,
    onFavorite: (Game) -> Unit,
    onSettings: () -> Unit,
    onAdd: () -> Unit,
    onLibraryView: () -> Unit,
) {
    val accent = MaterialTheme.colorScheme.primary
    // starting a game: its art grows to fill the screen and fades to black, then the game opens
    var launching by remember { mutableStateOf<Game?>(null) }
    val onPlay: (Game) -> Unit = { g -> if (launching == null) { Sfx.play(Sfx.Kind.LAUNCH); launching = g } }
    val ids = games.map { it.id }
    var index by remember(ids) {
        mutableIntStateOf(games.indices.maxByOrNull { games[it].lastPlayed }?.takeIf { games[it].lastPlayed > 0 } ?: 0)
    }
    val sel = index.coerceIn(0, games.size - 1)
    val game = games[sel]
    val firstFocus = remember { FocusRequester() }
    val shelf = rememberLazyListState()
    LaunchedEffect(Unit) { delay(350); runCatching { firstFocus.requestFocus() } }
    LaunchedEffect(sel) { runCatching { shelf.animateScrollToItem(max(0, sel - 1)) } }
    fun step(d: Int) { index = (sel + d).mod(games.size) }

    // entrance: panels slide in one after another
    val intro = remember { List(5) { Animatable(0f) } }
    LaunchedEffect(Unit) {
        intro.forEachIndexed { i, a -> launch { delay(70L * i); a.animateTo(1f, tween(420, easing = FastOutSlowInEasing)) } }
    }
    fun Modifier.enter(i: Int, dx: Float = 0f, dy: Float = 0f) = graphicsLayer {
        val t = intro[i].value
        alpha = t
        translationX = (1 - t) * dx * density
        translationY = (1 - t) * dy * density
    }

    BoxWithConstraints(
        Modifier.fillMaxSize().onPreviewKeyEvent { e ->
            if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            when (e.nativeKeyEvent.keyCode) {
                AndroidKey.KEYCODE_BUTTON_L1 -> { step(-1); true }
                AndroidKey.KEYCODE_BUTTON_R1 -> { step(1); true }
                AndroidKey.KEYCODE_BUTTON_Y -> { onOpen(game); true }
                AndroidKey.KEYCODE_BUTTON_X -> { onFavorite(game); true }
                AndroidKey.KEYCODE_BUTTON_START, AndroidKey.KEYCODE_MENU -> { onSettings(); true }
                else -> false
            }
        },
    ) {
        val wide = maxWidth > maxHeight * 1.1f
        val railW = (maxWidth * 0.27f).coerceIn(230.dp, 360.dp)
        Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = 16.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            TitleBar(accent, games.size, Modifier.enter(0, dy = -20f))
            if (wide) {
                Row(Modifier.weight(1f).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    // scrolls only if a small screen can't fit the whole menu
                    Column(Modifier.width(railW).fillMaxHeight().enter(1, dx = -40f)
                        .pixelPanel(accent).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 18.dp)) {
                        GameLogo(game, accent)
                        Spacer(Modifier.height(18.dp))
                        MainMenu(game, accent, firstFocus, onPlay, onOpen, onLibraryView, onAdd, onSettings)
                    }
                    Column(Modifier.weight(1f).fillMaxHeight(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Stage(vm, game, accent, Modifier.weight(1f).fillMaxWidth().enter(2, dy = 16f))
                        Row(Modifier.height(150.dp).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            Shelf(games, sel, accent, shelf, Modifier.weight(1.25f).fillMaxHeight().enter(3, dy = 30f),
                                onSelect = { index = it }, onPlay = { onPlay(games[it]) }, onAdd = onAdd)
                            Dialogue(vm, game, accent, Modifier.weight(1f).fillMaxHeight().enter(4, dy = 30f))
                        }
                    }
                }
            } else {
                Stage(vm, game, accent, Modifier.fillMaxWidth().aspectRatio(4f / 3f).enter(2, dy = 16f))
                Row(Modifier.fillMaxWidth().enter(1, dx = -40f).pixelPanel(accent).padding(12.dp)) {
                    Column(Modifier.weight(1f)) {
                        GameLogo(game, accent)
                        Spacer(Modifier.height(10.dp))
                        MainMenu(game, accent, firstFocus, onPlay, onOpen, onLibraryView, onAdd, onSettings)
                    }
                }
                Shelf(games, sel, accent, shelf, Modifier.fillMaxWidth().height(150.dp).enter(3, dy = 30f),
                    onSelect = { index = it }, onPlay = { onPlay(games[it]) }, onAdd = onAdd)
                Dialogue(vm, game, accent, Modifier.fillMaxWidth().weight(1f).enter(4, dy = 30f))
            }
        }
    }
    launching?.let { g -> LaunchZoom(g, accent) { onPlayNow(g); launching = null } }
}

// ================================================================ launch
@Composable
private fun LaunchZoom(g: Game, accent: Color, done: () -> Unit) {
    val grow = remember { Animatable(0f) }
    var bmp by remember { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(g.id) {
        bmp = g.coverPath?.let { CoverCache.load(it, 960) }
        grow.animateTo(1f, tween(520, easing = FastOutSlowInEasing))
        done()
    }
    Box(Modifier.fillMaxSize().graphicsLayer { alpha = (grow.value * 3f).coerceAtMost(1f) }.background(Color.Black),
        contentAlignment = Alignment.Center) {
        bmp?.let {
            Image(it.asImageBitmap(), null, Modifier.fillMaxSize().graphicsLayer {
                val z = 0.7f + grow.value * 0.6f
                scaleX = z; scaleY = z
                alpha = 1f - ((grow.value - 0.55f) / 0.45f).coerceIn(0f, 1f)
            }, contentScale = ContentScale.Fit, filterQuality = FilterQuality.None)
        } ?: EclipseMark(Modifier.size(140.dp).graphicsLayer { scaleX = 1f + grow.value; scaleY = 1f + grow.value }, accent)
    }
}

// ================================================================ top bar
@Composable
private fun TitleBar(accent: Color, count: Int, modifier: Modifier) {
    val t = rememberInfiniteTransition(label = "status")
    val pulse by t.animateFloat(0.4f, 1f, infiniteRepeatable(tween(1100), RepeatMode.Reverse), label = "pulse")
    val ctx = LocalContext.current
    var now by remember { mutableStateOf(System.currentTimeMillis()) }
    var battery by remember { mutableIntStateOf(-1) }
    LaunchedEffect(Unit) {
        while (true) {
            now = System.currentTimeMillis()
            battery = runCatching {
                (ctx.getSystemService(Context.BATTERY_SERVICE) as BatteryManager).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            }.getOrDefault(-1)
            delay(15_000)
        }
    }
    Row(modifier.fillMaxWidth().height(44.dp).pixelPanel(accent).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
        EclipseMark(Modifier.size(24.dp))
        Spacer(Modifier.width(10.dp))
        Text("YAMI", style = capsText(14, Dark.Ink))
        Text("  ▸  ", style = capsText(12, accent))
        Text("LAUNCHER", style = capsText(12, Dark.Mist))
        Spacer(Modifier.width(18.dp))
        Box(Modifier.size(8.dp).graphicsLayer { alpha = pulse }.background(Color(0xFF4CE07A)))
        Spacer(Modifier.width(6.dp))
        Text("$count GAMES", style = capsText(11, Color(0xFF4CE07A)))
        Spacer(Modifier.weight(1f))
        ButtonHint("LB", "RB", "GAME")
        Spacer(Modifier.width(16.dp))
        ButtonHint("Y", null, "OPTIONS")
        Spacer(Modifier.width(20.dp))
        if (battery >= 0) {
            BatteryGlyph(battery, accent)
            Spacer(Modifier.width(6.dp))
            Text("$battery%", style = capsText(11, Dark.Ink))
            Spacer(Modifier.width(18.dp))
        }
        Text(SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(now)), style = capsText(15, Dark.Ink))
    }
}

@Composable
private fun ButtonHint(a: String, b: String?, label: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        KeyCap(a)
        if (b != null) { Spacer(Modifier.width(3.dp)); KeyCap(b) }
        Spacer(Modifier.width(6.dp))
        Text(label, style = capsText(11, Dark.Mist))
    }
}

@Composable
private fun KeyCap(t: String) {
    Box(Modifier.clip(SmallCut).background(Color(0xFF1C1C27)).border(1.dp, Color(0xFF34344A), SmallCut)
        .padding(horizontal = 6.dp, vertical = 2.dp)) {
        Text(t, style = capsText(11, Dark.Ink))
    }
}

@Composable
private fun BatteryGlyph(level: Int, accent: Color) {
    Canvas(Modifier.size(width = 20.dp, height = 10.dp)) {
        val p = 1.5.dp.toPx()
        val body = size.width - p * 2
        drawRect(Dark.Mist, Offset.Zero, Size(body, size.height))
        drawRect(Color.Black, Offset(p, p), Size(body - p * 2, size.height - p * 2))
        drawRect(Dark.Mist, Offset(body, size.height * 0.3f), Size(p * 2, size.height * 0.4f))
        val cells = 4
        val filled = ((level + 12) / 25).coerceIn(0, cells)
        val cw = (body - p * 3) / cells
        val col = if (level <= 20) Dark.Danger else accent
        for (i in 0 until filled) drawRect(col, Offset(p * 1.5f + i * cw + p * 0.25f, p * 1.5f), Size(cw - p * 0.5f, size.height - p * 3))
    }
}

// ================================================================ the game's logo
@Composable
private fun GameLogo(g: Game, accent: Color) {
    val t = rememberInfiniteTransition(label = "logo")
    val bob by t.animateFloat(0f, 1f, infiniteRepeatable(tween(2400, easing = LinearEasing), RepeatMode.Restart), label = "bob")
    Column(Modifier.fillMaxWidth()) {
        Text(g.title.uppercase(), maxLines = 2, overflow = TextOverflow.Ellipsis,
            style = pixelText(if (g.title.length > 16) 21 else 26, Dark.Ink, accent.copy(alpha = 0.55f)),
            modifier = Modifier.offset(y = (sin(bob * 2 * PI) * 2).dp))
        Spacer(Modifier.height(6.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(6.dp).background(accent))
            Spacer(Modifier.width(6.dp))
            Text(g.engineHint.ifBlank { rgssName(g.rgssVersion) }.uppercase(), style = capsText(11, accent), maxLines = 1,
                overflow = TextOverflow.Ellipsis)
            if (g.favorite) {
                Spacer(Modifier.width(6.dp))
                Icon(Icons.Default.Star, "Favorite", Modifier.size(12.dp), tint = Color(0xFFFFD45C))
            }
        }
    }
}

private fun rgssName(v: Int) = when (v) { 2 -> "RPG Maker VX"; 3 -> "RPG Maker VX Ace"; else -> "RPG Maker XP" }

// ================================================================ menu
@Composable
private fun MainMenu(
    g: Game, accent: Color, firstFocus: FocusRequester,
    onPlay: (Game) -> Unit, onOpen: (Game) -> Unit, onLibraryView: () -> Unit, onAdd: () -> Unit, onSettings: () -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        MenuItem(if (g.lastPlayed > 0) "Continue" else "Start", Icons.Default.PlayArrow, accent, primary = true,
            modifier = Modifier.focusRequester(firstFocus)) { onPlay(g) }
        MenuItem("Game options", Icons.Outlined.Tune, accent) { onOpen(g) }
        MenuItem("All games", Icons.Outlined.GridView, accent, onClick = onLibraryView)
        MenuItem("Settings", Icons.Outlined.Settings, accent, onClick = onSettings)
    }
}

/** A menu button with an RPG cursor (▶) that bounces beside it when selected. */
@Composable
private fun MenuItem(label: String, icon: ImageVector, accent: Color, primary: Boolean = false,
                     modifier: Modifier = Modifier, onClick: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    val focused by src.collectIsFocusedAsState()
    val t = rememberInfiniteTransition(label = "menu")
    val bounce by t.animateFloat(0f, 1f, infiniteRepeatable(tween(560, easing = LinearEasing), RepeatMode.Reverse), label = "b")
    val shine by t.animateFloat(-0.4f, 1.4f, infiniteRepeatable(tween(2600, easing = LinearEasing), RepeatMode.Restart), label = "s")
    val lift by animateFloatAsState(if (focused) 1f else 0f, spring(dampingRatio = 0.55f, stiffness = 500f), label = "lift")
    val h = if (primary) 54.dp else 46.dp
    val calm = LocalCalm.current
    Box(modifier.fillMaxWidth().height(h)) {
        // the cursor sits in the margin to the left of the button
        if (focused) Text("▶", style = pixelText(14, accent), modifier = Modifier.align(Alignment.CenterStart).offset(x = (bounce * 3).dp))
        val fill = when {
            primary -> Brush.verticalGradient(listOf(lerpColor(accent, Color.White, 0.25f), accent, lerpColor(accent, Color.Black, 0.3f)))
            focused -> Brush.verticalGradient(listOf(accent.copy(alpha = 0.28f), accent.copy(alpha = 0.14f)))
            else -> Brush.verticalGradient(listOf(Color(0xFF191924), Color(0xFF111119)))
        }
        Row(Modifier.padding(start = 20.dp, end = 4.dp).fillMaxSize()
            .graphicsLayer { translationX = lift * 4.dp.toPx(); scaleX = 1f + lift * 0.02f; scaleY = 1f + lift * 0.02f }
            .clip(SmallCut).background(fill)
            .then(if (focused) Modifier.focusFrame(SmallCut, 2.dp, if (primary) Color.White else accent)
                  else Modifier.border(2.dp, Color(0xFF2A2A38), SmallCut))
            .drawWithContent {
                drawContent()
                val p = 2.dp.toPx()
                drawRect(Color.White.copy(alpha = if (primary) 0.35f else 0.06f), Offset(p * 2, p), Size(size.width - p * 4, p))
                drawRect(Color.Black.copy(alpha = 0.35f), Offset(p * 2, size.height - p * 2), Size(size.width - p * 4, p))
                if (primary && !calm) {
                    // a band of light sweeping across, like a title screen
                    val x = shine * size.width
                    drawRect(Brush.horizontalGradient(listOf(Color.Transparent, Color.White.copy(alpha = 0.28f), Color.Transparent),
                        x - 40.dp.toPx(), x + 40.dp.toPx()), Offset(x - 40.dp.toPx(), 0f), Size(80.dp.toPx(), size.height))
                }
            }
            .clickable(interactionSource = src, indication = null, onClick = onClick)
            .padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            val ink = if (primary) Dark.Void else if (focused) Dark.Ink else Dark.Mist
            Icon(icon, null, Modifier.size(if (primary) 22.dp else 18.dp), tint = ink)
            Spacer(Modifier.width(12.dp))
            Text(label, style = pixelText(if (primary) 21 else 17, ink, if (primary) Color.White.copy(alpha = 0.35f) else Color.Black),
                maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

private fun lerpColor(a: Color, b: Color, t: Float) = Color(
    a.red + (b.red - a.red) * t, a.green + (b.green - a.green) * t, a.blue + (b.blue - a.blue) * t, a.alpha)

// ================================================================ the stage
/**
 * The game's title art, crisp, slowly panning; when the game changes it
 * resolves out of big pixels (a mosaic wipe), with drifting motes of light
 * and soft scanlines on top. A card in the corner says where you left off.
 */
@Composable
private fun Stage(vm: LibraryViewModel, g: Game, accent: Color, modifier: Modifier) {
    val ctx = LocalContext.current
    val calm = LocalCalm.current
    var full by remember { mutableStateOf<Bitmap?>(null) }
    var shown by remember { mutableStateOf<Bitmap?>(null) }
    // the title art, then the player's own screenshots of this game, in turn
    var snaps by remember(g.id) { mutableStateOf<List<android.net.Uri>>(emptyList()) }
    var slide by remember(g.id) { mutableIntStateOf(0) }
    LaunchedEffect(g.id) { snaps = withContext(Dispatchers.IO) { Snaps.list(ctx, g.title, 8) } }
    LaunchedEffect(g.id, snaps.size) {
        if (snaps.isEmpty()) return@LaunchedEffect
        while (true) { delay(7000); slide = (slide + 1) % (snaps.size + 1) }
    }
    LaunchedEffect(g.coverPath, slide, snaps.size) {
        val b = if (slide == 0 || snaps.isEmpty()) g.coverPath?.let { CoverCache.load(it, 960) }
                else withContext(Dispatchers.IO) { Snaps.load(ctx, snaps[(slide - 1) % snaps.size], 960) }
        full = b
        if (b == null) { shown = null; return@LaunchedEffect }
        if (calm) { shown = b; return@LaunchedEffect }
        // mosaic: from blocks of 24 px down to the real picture
        for (k in intArrayOf(24, 16, 10, 6, 3)) {
            shown = withContext(Dispatchers.Default) {
                runCatching { Bitmap.createScaledBitmap(b, max(1, b.width / k), max(1, b.height / k), false) }.getOrNull()
            } ?: b
            delay(45)
        }
        shown = b
    }
    val t = rememberInfiniteTransition(label = "stage")
    val pan by t.animateFloat(0f, 1f, infiniteRepeatable(tween(24_000, easing = LinearEasing), RepeatMode.Reverse), label = "pan")
    val time by t.animateFloat(0f, 1f, infiniteRepeatable(tween(12_000, easing = LinearEasing), RepeatMode.Restart), label = "t")
    val motes = remember { val r = Random(3); List(26) { floatArrayOf(r.nextFloat(), r.nextFloat(), 0.4f + r.nextFloat(), r.nextFloat() * 6.28f) } }

    Box(modifier.pixelPanel(accent, fill = Color.Black).padding(4.dp).clip(CutCornerShape(3.dp))) {
        val b = shown
        if (b != null) {
            // behind: the same art, filling the panel, blurred and dimmed
            full?.let { f ->
                Image(f.asImageBitmap(), null, Modifier.fillMaxSize()
                    .then(if (android.os.Build.VERSION.SDK_INT >= 31) Modifier.blur(28.dp) else Modifier)
                    .graphicsLayer { alpha = 0.45f; val z = 1.1f + 0.05f * pan; scaleX = z; scaleY = z },
                    contentScale = ContentScale.Crop)
            }
            // in front: the whole title screen, crisp, breathing slightly
            Image(b.asImageBitmap(), g.title, Modifier.fillMaxHeight().aspectRatio(b.width.toFloat() / b.height)
                .align(Alignment.CenterStart).graphicsLayer {
                    val z = 1f + 0.025f * pan
                    scaleX = z; scaleY = z
                }.border(2.dp, Color.Black), contentScale = ContentScale.Fit, filterQuality = FilterQuality.None)
        } else {
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0xFF0E0E18), Color.Black))), contentAlignment = Alignment.Center) {
                EclipseMark(Modifier.size(96.dp))
            }
        }
        Canvas(Modifier.fillMaxSize()) {
            // motes of light rising
            val px = 2.dp.toPx()
            if (!calm) for (m in motes) {
                val y = ((m[1] - time * m[2]) % 1f + 1f) % 1f
                val x = m[0] + 0.012f * sin(time * 2 * PI.toFloat() * 3 + m[3])
                val a = 0.25f + 0.35f * sin(time * 2 * PI.toFloat() * 4 + m[3]).coerceAtLeast(0f)
                drawRect(accent.copy(alpha = a), Offset(x * size.width, y * size.height), Size(px, px))
            }
            // scanlines and a vignette
            var yy = 0f
            val gap = 3.dp.toPx()
            while (yy < size.height) { drawRect(Color.Black.copy(alpha = 0.10f), Offset(0f, yy), Size(size.width, 1.dp.toPx())); yy += gap }
            drawRect(Brush.verticalGradient(0f to Color.Transparent, 0.6f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.6f)))
        }
        LastPlayedCard(vm, g, accent, Modifier.align(Alignment.CenterEnd).padding(14.dp))
        if (snaps.isNotEmpty()) {
            // which picture this is: title art, then each snapshot
            Row(Modifier.align(Alignment.BottomStart).padding(12.dp).clip(SmallCut).background(Color(0xCC0B0B12))
                .padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(if (slide == 0) "TITLE" else "SNAPSHOT", style = capsText(10, Dark.Ink))
                Spacer(Modifier.width(8.dp))
                for (i in 0..snaps.size) {
                    Box(Modifier.padding(horizontal = 2.dp).size(if (i == slide) 8.dp else 5.dp)
                        .background(if (i == slide) accent else Dark.Mist.copy(alpha = 0.5f)))
                }
            }
        }
    }
}

@Composable
private fun LastPlayedCard(vm: LibraryViewModel, g: Game, accent: Color, modifier: Modifier) {
    var saves by remember(g.id) { mutableIntStateOf(-1) }
    var newest by remember(g.id) { mutableStateOf(0L) }
    var states by remember(g.id) { mutableIntStateOf(0) }
    LaunchedEffect(g.id) {
        withContext(Dispatchers.IO) {
            val list = runCatching { vm.saves.list(g) }.getOrDefault(emptyList())
            saves = list.size
            newest = list.maxOfOrNull { it.file.lastModified() } ?: 0L
            states = runCatching {
                File(vm.repo.saveDir(g.id), ".states").listFiles { f -> f.name.matches(Regex("slot\\d+\\.txt")) }?.size ?: 0
            }.getOrDefault(0)
        }
    }
    Column(modifier.width(230.dp).pixelPanel(accent, fill = Color(0xF20B0B12)).padding(horizontal = 16.dp, vertical = 14.dp)) {
        Text(if (g.lastPlayed > 0) "LAST PLAYED" else "NEW GAME", style = capsText(11, accent))
        Spacer(Modifier.height(6.dp))
        Text(if (g.lastPlayed > 0) ago(g.lastPlayed) else "Not started yet", style = pixelText(19, Dark.Ink))
        Spacer(Modifier.height(10.dp))
        StatLine("TIME", formatPlaytime(g.playTimeSec))
        StatLine("RUNS", g.launches.toString())
        if (saves > 0) StatLine("SAVE", ago(newest))
        if (states > 0) StatLine("STATES", "$states slot" + if (states == 1) "" else "s")
    }
}

@Composable
private fun StatLine(k: String, v: String) {
    Row(Modifier.fillMaxWidth().padding(vertical = 3.dp)) {
        Text(k, style = capsText(11, Dark.Mist), modifier = Modifier.width(72.dp))
        Text(v, style = capsText(11, Dark.Ink), maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

private fun ago(t: Long): String {
    if (t <= 0) return "—"
    val m = (System.currentTimeMillis() - t) / 60_000
    return when {
        m < 1 -> "Just now"
        m < 60 -> "${m}m ago"
        m < 60 * 24 -> "${m / 60}h ago"
        m < 60 * 24 * 7 -> "${m / 60 / 24}d ago"
        else -> SimpleDateFormat("d MMM", Locale.getDefault()).format(Date(t))
    }
}

// ================================================================ cartridges
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Shelf(games: List<Game>, index: Int, accent: Color, state: androidx.compose.foundation.lazy.LazyListState,
                  modifier: Modifier, onSelect: (Int) -> Unit, onPlay: (Int) -> Unit, onAdd: () -> Unit) {
    val most = games.maxOfOrNull { it.playTimeSec }?.coerceAtLeast(1) ?: 1
    Column(modifier.pixelPanel(accent).padding(horizontal = 14.dp, vertical = 12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("LIBRARY", style = capsText(12, accent))
            Spacer(Modifier.width(8.dp))
            Text("${index + 1}/${games.size}", style = capsText(11, Dark.Mist))
        }
        Spacer(Modifier.height(10.dp))
        LazyRow(state = state, horizontalArrangement = Arrangement.spacedBy(12.dp), contentPadding = PaddingValues(end = 8.dp),
            modifier = Modifier.fillMaxSize()) {
            itemsIndexed(games, key = { _, g -> g.id }) { i, g ->
                Cartridge(g, i == index, accent, g.playTimeSec.toFloat() / most,
                    onClick = { if (i == index) onPlay(i) else onSelect(i) }, onLong = { onSelect(i) })
            }
            item(key = "add") { AddCartridge(accent, onAdd) }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Cartridge(g: Game, selected: Boolean, accent: Color, xp: Float, onClick: () -> Unit, onLong: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    val focused by src.collectIsFocusedAsState()
    val on = selected || focused
    val lift by animateFloatAsState(if (on) 1f else 0f, spring(dampingRatio = 0.5f, stiffness = 400f), label = "lift")
    var bmp by remember(g.coverPath) { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(g.coverPath) { bmp = g.coverPath?.let { CoverCache.load(it, 320) } }
    Column(Modifier.width(118.dp).fillMaxHeight().graphicsLayer { translationY = -lift * 3.dp.toPx() }
        .clip(SmallCut).background(if (on) accent.copy(alpha = 0.16f) else Color(0xFF13131C))
        .then(if (focused) Modifier.focusFrame(SmallCut, 2.dp, accent)
              else Modifier.border(2.dp, if (selected) accent else Color(0xFF2A2A38), SmallCut))
        .combinedClickable(interactionSource = src, indication = null, onClick = onClick, onLongClick = onLong)
        .padding(5.dp)) {
        Box(Modifier.fillMaxWidth().weight(1f).clip(CutCornerShape(2.dp)).background(Color.Black)) {
            bmp?.let { Image(it.asImageBitmap(), g.title, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, filterQuality = FilterQuality.None) }
                ?: EclipseMark(Modifier.size(28.dp).align(Alignment.Center), accent.copy(alpha = 0.5f), glow = false)
            if (!on) Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.35f)))
            if (g.favorite) Icon(Icons.Default.Star, null, Modifier.align(Alignment.TopEnd).padding(2.dp).size(10.dp), tint = Color(0xFFFFD45C))
        }
        Spacer(Modifier.height(5.dp))
        Text(g.title, style = capsText(10, if (on) Dark.Ink else Dark.Mist), maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.height(4.dp))
        // play time as an XP bar
        Box(Modifier.fillMaxWidth().height(5.dp).background(Color(0xFF26263A))) {
            Box(Modifier.fillMaxHeight().fillMaxWidth(xp.coerceIn(0.04f, 1f)).background(if (on) accent else accent.copy(alpha = 0.5f)))
        }
    }
}

/** The empty slot at the end of the row: add a game. */
@Composable
private fun AddCartridge(accent: Color, onClick: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    val focused by src.collectIsFocusedAsState()
    Column(Modifier.width(84.dp).fillMaxHeight().clip(SmallCut)
        .border(2.dp, if (focused) Color.White else Color(0xFF2A2A38), SmallCut)
        .clickable(interactionSource = src, indication = null, onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Icon(Icons.Outlined.Add, "Add game", Modifier.size(28.dp), tint = if (focused) accent else Dark.Mist)
        Spacer(Modifier.height(6.dp))
        Text("ADD", style = capsText(10, if (focused) Dark.Ink else Dark.Mist))
    }
}

// ================================================================ dialogue box
/** A message box that types out lines about the game, with the blinking ▼. */
@Composable
private fun Dialogue(vm: LibraryViewModel, g: Game, accent: Color, modifier: Modifier) {
    val lines = remember(g.id, g.lastPlayed, g.playTimeSec) { linesFor(g) }
    var line by remember(g.id) { mutableIntStateOf(0) }
    var shown by remember(g.id) { mutableIntStateOf(0) }
    val text = lines[line % lines.size]
    LaunchedEffect(g.id, line) {
        shown = 0
        while (shown < text.length) { delay(22); shown++ }
        delay(4200)
        line++
    }
    val t = rememberInfiniteTransition(label = "dlg")
    val blink by t.animateFloat(0f, 1f, infiniteRepeatable(tween(900, easing = LinearEasing), RepeatMode.Restart), label = "blink")
    Box(modifier.pixelPanel(accent).clickable { if (shown < text.length) shown = text.length else line++ }.padding(horizontal = 18.dp, vertical = 14.dp)) {
        Column {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(6.dp).background(accent))
                Spacer(Modifier.width(6.dp))
                Text("YAMI", style = capsText(12, accent))
            }
            Spacer(Modifier.height(10.dp))
            Text(text.take(shown), style = pixelText(17, Dark.Ink).copy(lineHeight = 24.sp), maxLines = 3, overflow = TextOverflow.Ellipsis)
        }
        if (shown >= text.length && blink < 0.6f)
            Text("▼", style = pixelText(12, accent), modifier = Modifier.align(Alignment.BottomEnd))
    }
}

private fun linesFor(g: Game): List<String> {
    val out = ArrayList<String>()
    out += if (g.lastPlayed > 0) "Welcome back. Your adventure in ${g.title} awaits." else "${g.title} is ready. A new adventure awaits…"
    if (g.playTimeSec > 0) out += "You've spent ${formatPlaytime(g.playTimeSec)} here over ${g.launches} session" + (if (g.launches == 1) "." else "s.")
    out += "Tip: open the in-game menu to make a save state before a tough fight."
    out += "Tip: LB and RB switch games. Y opens this game's options."
    if (g.favorite) out += "One of your favorites." else out += "Tip: press X to mark a favorite."
    out += "Something wrong in a game? Use Report a problem in the in-game menu."
    return out
}
