package com.lordnordyx.yami.ui.screens

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.view.KeyEvent as AndroidKey
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.GridView
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Replay
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lordnordyx.yami.data.Game
import com.lordnordyx.yami.ui.CoverCache
import com.lordnordyx.yami.ui.EclipseMark
import com.lordnordyx.yami.ui.LibraryViewModel
import com.lordnordyx.yami.ui.PrimaryButton
import com.lordnordyx.yami.ui.Sfx
import com.lordnordyx.yami.ui.Snaps
import com.lordnordyx.yami.ui.Wordmark
import com.lordnordyx.yami.ui.focusFrame
import com.lordnordyx.yami.ui.formatPlaytime
import com.lordnordyx.yami.ui.glass
import com.lordnordyx.yami.ui.pressScale
import com.lordnordyx.yami.ui.theme.Dark
import com.lordnordyx.yami.ui.theme.accentGradient
import com.lordnordyx.yami.ui.theme.partner
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/*
 * Home: a featured game as a big glass hero card (its title art and your own
 * screenshots in turn, Play and favourite right there), filter chips, the
 * library as a row of cards, recently played as a list with Play buttons,
 * and a floating glass dock. LB/RB change the featured game, Y opens its
 * page, X favourites it, Start opens settings.
 */

private val LocalCalm = staticCompositionLocalOf { false }

/**
 * Controller navigation for Home, done by hand: the screen is a set of rows
 * (top bar, hero buttons, chips, library cards, each recent game, the dock)
 * and the d-pad / stick moves along a row or to the next row, remembering
 * the column it left each row at. Compose's own focus search guesses from
 * geometry and loses its way between nested scrolling rows and the floating
 * dock; this always moves, and always where you'd expect.
 */
private class NavGrid {
    private val reqs = HashMap<String, FocusRequester>()
    var rows: List<List<String>> = emptyList()
    var current: String? = null
    private val lastCol = HashMap<Int, Int>()

    fun req(k: String) = reqs.getOrPut(k) { FocusRequester() }

    fun focus(k: String): Boolean { runCatching { req(k).requestFocus() }; return true }

    fun move(dr: Int, dc: Int): Boolean {
        val cur = current
        val r = if (cur == null) -1 else rows.indexOfFirst { cur in it }
        if (r < 0) return rows.firstOrNull { it.size > 1 }?.firstOrNull()?.let { focus(it) } ?: true
        val c = rows[r].indexOf(cur)
        if (dc != 0) {
            val nc = c + dc
            if (nc in rows[r].indices) { lastCol[r] = nc; focus(rows[r][nc]) }
            return true
        }
        var nr = r + dr
        while (nr in rows.indices && rows[nr].isEmpty()) nr += dr
        if (nr !in rows.indices) return true
        lastCol[r] = c
        val nc = (lastCol[nr] ?: if (rows[nr].size == rows[r].size) c else 0).coerceIn(0, rows[nr].size - 1)
        return focus(rows[nr][nc])
    }
}

private fun Modifier.nav(grid: NavGrid, key: String): Modifier =
    this.focusRequester(grid.req(key)).onFocusChanged { if (it.isFocused) grid.current = key }
private enum class Chip(val label: String) { ALL("All"), FAVORITES("Favorites"), RECENT("Recent"), NEW("Not started") }

@Composable
fun Home(
    vm: LibraryViewModel,
    games: List<Game>,
    onPlay: (Game) -> Unit,
    onOpen: (Game) -> Unit,
    onFavorite: (Game) -> Unit,
    onSettings: () -> Unit,
    onAdd: () -> Unit,
    onLibrary: () -> Unit,
) {
    if (games.isEmpty()) return
    val settings by vm.settings.collectAsState()
    CompositionLocalProvider(LocalCalm provides settings.reduceMotion) {
        Box(Modifier.fillMaxSize()) { HomeBody(vm, games, onPlay, onOpen, onFavorite, onSettings, onAdd, onLibrary) }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun HomeBody(
    vm: LibraryViewModel, games: List<Game>, onPlayNow: (Game) -> Unit, onOpen: (Game) -> Unit, onFavorite: (Game) -> Unit,
    onSettings: () -> Unit, onAdd: () -> Unit, onLibrary: () -> Unit,
) {
    val ids = games.map { it.id }
    var featuredId by remember { mutableStateOf(games.filter { it.lastPlayed > 0 }.maxByOrNull { it.lastPlayed }?.id ?: games.first().id) }
    if (featuredId !in ids) featuredId = games.first().id
    val featured = games.first { it.id == featuredId }
    var chip by remember { mutableStateOf(Chip.ALL) }
    var launching by remember { mutableStateOf<Game?>(null) }
    val onPlay: (Game) -> Unit = { g -> if (launching == null) { Sfx.play(Sfx.Kind.LAUNCH); launching = g } }
    val list = rememberScrollState()
    val scope = rememberCoroutineScope()
    val grid = remember { NavGrid() }
    val playFocus = grid.req("play")
    LaunchedEffect(Unit) { delay(300); grid.focus("play") }

    fun feature(g: Game) {
        featuredId = g.id
        scope.launch { list.animateScrollTo(0); delay(150); grid.focus("play") }
    }
    fun step(d: Int) { val i = ids.indexOf(featuredId); featuredId = ids[(i + d).mod(ids.size)] }

    val shelf = when (chip) {
        Chip.ALL -> games
        Chip.FAVORITES -> games.filter { it.favorite }
        Chip.RECENT -> games.filter { it.lastPlayed > 0 }.sortedByDescending { it.lastPlayed }
        Chip.NEW -> games.filter { it.lastPlayed == 0L }
    }
    val recent = games.filter { it.lastPlayed > 0 }.sortedByDescending { it.lastPlayed }.take(5)
    grid.rows = buildList {
        add(listOf("settings"))
        add(listOf("play", "fav", "info"))
        add(Chip.entries.map { "chip:" + it.name })
        add(shelf.map { "tile:" + it.id } + "add")
        recent.forEach { add(listOf("recent:" + it.id, "rplay:" + it.id)) }
        add(listOf("dock:home", "dock:lib", "dock:add", "dock:set"))
    }

    BoxWithConstraints(Modifier.fillMaxSize().onPreviewKeyEvent { e ->
        if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
        when (e.nativeKeyEvent.keyCode) {
            AndroidKey.KEYCODE_DPAD_UP -> grid.move(-1, 0)
            AndroidKey.KEYCODE_DPAD_DOWN -> grid.move(1, 0)
            AndroidKey.KEYCODE_DPAD_LEFT -> grid.move(0, -1)
            AndroidKey.KEYCODE_DPAD_RIGHT -> grid.move(0, 1)
            AndroidKey.KEYCODE_BUTTON_L1 -> { step(-1); true }
            AndroidKey.KEYCODE_BUTTON_R1 -> { step(1); true }
            AndroidKey.KEYCODE_BUTTON_Y -> { onOpen(featured); true }
            AndroidKey.KEYCODE_BUTTON_X -> { onFavorite(featured); true }
            AndroidKey.KEYCODE_BUTTON_START, AndroidKey.KEYCODE_MENU -> { onSettings(); true }
            else -> false
        }
    }) {
        val wide = maxWidth > 700.dp
        val side = if (wide) 28.dp else 18.dp
        Column(Modifier.fillMaxSize().verticalScroll(list).padding(bottom = 130.dp)) {
            run { Appear(0) { TopBar(games.size, Modifier.padding(horizontal = side), grid, onSettings) } }
            run {
                Appear(1) {
                    Column(Modifier.padding(horizontal = side).padding(top = 6.dp, bottom = 14.dp)) {
                        Text(greeting(), style = MaterialTheme.typography.bodyLarge, color = Dark.Mist)
                        Text(if (featured.lastPlayed > 0) "Continue your adventure" else "Start something new",
                            style = MaterialTheme.typography.headlineMedium.copy(fontSize = if (wide) 30.sp else 26.sp), color = Dark.Ink)
                    }
                }
            }
            run {
                Appear(2) {
                    Featured(featured, wide, Modifier.padding(horizontal = side), grid,
                        onPlay = { onPlay(featured) }, onOpen = { onOpen(featured) }, onFavorite = { onFavorite(featured) },
                        index = ids.indexOf(featuredId), count = ids.size)
                }
            }
            run {
                Appear(3) {
                    Row(Modifier.padding(top = 22.dp).horizontalScroll(rememberScrollState()).padding(horizontal = side),
                        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Chip.entries.forEach { c -> ChipPill(c.label, c == chip, Modifier.nav(grid, "chip:" + c.name)) { chip = c } }
                    }
                }
            }
            run {
                Appear(4) {
                    SectionTitle(if (chip == Chip.ALL) "Your library" else chip.label, "See all", Modifier.padding(horizontal = side), onLibrary)
                }
            }
            run {
                Appear(5) {
                    if (shelf.isEmpty()) {
                        Text(when (chip) {
                            Chip.FAVORITES -> "No favorites yet. Tap the heart on a game."
                            Chip.NEW -> "You've started every game here."
                            else -> "Nothing here yet."
                        }, style = MaterialTheme.typography.bodyMedium, color = Dark.Mist, modifier = Modifier.padding(horizontal = side, vertical = 18.dp))
                    } else Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = side, vertical = 8.dp),
                        horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        shelf.forEach { g ->
                            androidx.compose.runtime.key(g.id) {
                                GameTile(g, g.id == featuredId, Modifier.nav(grid, "tile:" + g.id),
                                    onClick = { feature(g) }, onLong = { onOpen(g) }, onFavorite = { onFavorite(g) })
                            }
                        }
                        AddTile(Modifier.nav(grid, "add"), onAdd)
                    }
                }
            }
            if (recent.isNotEmpty()) {
                Appear(6) { SectionTitle("Recently played", null, Modifier.padding(horizontal = side), null) }
                recent.forEach { g ->
                    androidx.compose.runtime.key("r" + g.id) {
                        Appear(7) {
                            RecentRow(g, Modifier.padding(horizontal = side).padding(bottom = 12.dp).widthIn(max = 980.dp),
                                grid, onOpen = { onOpen(g) }, onPlay = { onPlay(g) })
                        }
                    }
                }
            }
        }
        Dock(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 14.dp), grid,
            onLibrary = onLibrary, onAdd = onAdd, onSettings = onSettings)
    }
    launching?.let { g -> LaunchZoom(g) { onPlayNow(g); launching = null } }
}

private fun greeting(): String = when (Calendar.getInstance().get(Calendar.HOUR_OF_DAY)) {
    in 5..11 -> "Good morning"
    in 12..17 -> "Good afternoon"
    in 18..22 -> "Good evening"
    else -> "Up late?"
}

/** Fades and rises into place, a beat after the item above it. */
@Composable
private fun Appear(order: Int, content: @Composable () -> Unit) {
    val calm = LocalCalm.current
    val a = remember { Animatable(if (calm) 1f else 0f) }
    LaunchedEffect(Unit) { if (!calm) { delay(60L * order); a.animateTo(1f, tween(480, easing = FastOutSlowInEasing)) } }
    Box(Modifier.graphicsLayer { alpha = a.value; translationY = (1 - a.value) * 28.dp.toPx() }) { content() }
}

// ================================================================ top bar
@Composable
private fun TopBar(count: Int, modifier: Modifier, grid: NavGrid, onSettings: () -> Unit) {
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
    Row(modifier.fillMaxWidth().statusBarsPadding().padding(top = 14.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        EclipseMark(Modifier.size(38.dp))
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            Wordmark(24)
            Text(if (count == 1) "1 game" else "$count games", style = MaterialTheme.typography.bodySmall, color = Dark.Mist)
        }
        Row(Modifier.glass(CircleShape).padding(horizontal = 16.dp, vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(now)), style = MaterialTheme.typography.titleSmall, color = Dark.Ink)
            if (battery >= 0) {
                Spacer(Modifier.width(10.dp))
                Box(Modifier.size(4.dp).clip(CircleShape).background(Dark.Faint))
                Spacer(Modifier.width(10.dp))
                Text("$battery%", style = MaterialTheme.typography.titleSmall,
                    color = if (battery <= 20) Dark.Danger else Dark.Ink)
            }
        }
        Spacer(Modifier.width(10.dp))
        GlassCircle(Icons.Outlined.Settings, "Settings", Modifier.nav(grid, "settings"), onClick = onSettings)
    }
}

@Composable
private fun GlassCircle(icon: ImageVector, desc: String, modifier: Modifier = Modifier, size: Int = 46, tint: Color = Dark.Ink,
                        onClick: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    val focused by src.collectIsFocusedAsState()
    val accent = MaterialTheme.colorScheme.primary
    Box(modifier.size(size.dp).pressScale(src)
        .then(if (focused) Modifier.focusFrame(CircleShape, 2.dp, accent) else Modifier)
        .glass(CircleShape, strong = true).clickable(interactionSource = src, indication = null, onClick = onClick),
        contentAlignment = Alignment.Center) {
        Icon(icon, desc, Modifier.size((size * 0.46f).dp), tint = tint)
    }
}

// ================================================================ featured
@Composable
private fun Featured(g: Game, wide: Boolean, modifier: Modifier, grid: NavGrid,
                     onPlay: () -> Unit, onOpen: () -> Unit, onFavorite: () -> Unit, index: Int, count: Int) {
    val ctx = LocalContext.current
    val calm = LocalCalm.current
    val accent = MaterialTheme.colorScheme.primary
    val shape = RoundedCornerShape(30.dp)
    // slides: the title art, then the player's own screenshots
    var snaps by remember(g.id) { mutableStateOf<List<Uri>>(emptyList()) }
    var slide by remember(g.id) { mutableIntStateOf(0) }
    LaunchedEffect(g.id) { snaps = withContext(Dispatchers.IO) { Snaps.list(ctx, g.title, 6) } }
    LaunchedEffect(g.id, snaps.size) {
        if (snaps.isEmpty()) return@LaunchedEffect
        while (true) { delay(6500); slide = (slide + 1) % (snaps.size + 1) }
    }
    var art by remember(g.id) { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(g.coverPath, slide, snaps.size) {
        art = if (slide == 0 || snaps.isEmpty()) g.coverPath?.let { CoverCache.load(it, 960) }
              else withContext(Dispatchers.IO) { Snaps.load(ctx, snaps[(slide - 1) % snaps.size], 960) }
    }
    val t = rememberInfiniteTransition(label = "hero")
    val drift by t.animateFloat(0f, 1f, infiniteRepeatable(tween(16_000, easing = LinearEasing), RepeatMode.Reverse), label = "drift")

    Box(modifier.fillMaxWidth().height(if (wide) 300.dp else 380.dp).clip(shape)
        .background(Brush.linearGradient(listOf(accent.copy(alpha = 0.35f), partner(accent).copy(alpha = 0.2f), Dark.Shade)))
        .border(1.dp, Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.3f), Color.White.copy(alpha = 0.04f))), shape)) {
        Crossfade(art, animationSpec = tween(650), label = "art") { b ->
            if (b == null) Box(Modifier.fillMaxSize()) {
                EclipseMark(Modifier.size(120.dp).align(if (wide) Alignment.CenterEnd else Alignment.TopCenter).padding(24.dp))
            } else Box(Modifier.fillMaxSize()) {
                // the art blurred across the whole card...
                Image(b.asImageBitmap(), null, Modifier.fillMaxSize()
                    .then(if (Build.VERSION.SDK_INT >= 31) Modifier.blur(36.dp) else Modifier)
                    .graphicsLayer { alpha = 0.6f; scaleX = 1.2f; scaleY = 1.2f }, contentScale = ContentScale.Crop)
                // ...and whole and crisp: right side on a wide screen, top on a phone
                val artMod = if (wide) Modifier.fillMaxHeight().aspectRatio(b.width.toFloat() / b.height).align(Alignment.CenterEnd)
                             else Modifier.fillMaxWidth().aspectRatio(b.width.toFloat() / b.height).align(Alignment.TopCenter)
                Image(b.asImageBitmap(), g.title, artMod.graphicsLayer {
                    val z = if (calm) 1f else 1f + 0.06f * drift
                    scaleX = z; scaleY = z
                }, contentScale = ContentScale.Crop, filterQuality = FilterQuality.None)
            }
        }
        // shade for the text: from the left on a wide screen, from the bottom on a phone
        Box(Modifier.fillMaxSize().background(
            if (wide) Brush.horizontalGradient(0f to Dark.Void.copy(alpha = 0.96f), 0.42f to Dark.Void.copy(alpha = 0.75f), 0.75f to Color.Transparent)
            else Brush.verticalGradient(0.25f to Color.Transparent, 0.62f to Dark.Void.copy(alpha = 0.85f), 1f to Dark.Void.copy(alpha = 0.97f))))

        Column(Modifier.align(if (wide) Alignment.CenterStart else Alignment.BottomStart)
            .then(if (wide) Modifier.fillMaxWidth(0.55f) else Modifier.fillMaxWidth()).padding(24.dp)) {
            Box(Modifier.clip(CircleShape).background(accentGradient()).padding(horizontal = 12.dp, vertical = 4.dp)) {
                Text(if (g.lastPlayed > 0) "Continue" else "New", style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.SemiBold),
                    color = Dark.Void)
            }
            Spacer(Modifier.height(10.dp))
            Text(g.title, style = MaterialTheme.typography.headlineMedium.copy(fontSize = if (wide) 32.sp else 28.sp, lineHeight = 36.sp),
                color = Dark.Ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(8.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Meta(Icons.Outlined.Schedule, formatPlaytime(g.playTimeSec))
                Spacer(Modifier.width(16.dp))
                Meta(Icons.Outlined.Replay, if (g.launches == 1) "1 session" else "${g.launches} sessions")
            }
            Text(g.engineHint.ifBlank { "RPG Maker" }, style = MaterialTheme.typography.bodySmall, color = accent,
                modifier = Modifier.padding(top = 4.dp))
            Spacer(Modifier.height(18.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                PrimaryButton(if (g.lastPlayed > 0) "Continue" else "Play", onPlay, Modifier.nav(grid, "play"),
                    icon = Icons.Default.PlayArrow, height = 54.dp)
                Spacer(Modifier.width(12.dp))
                GlassCircle(if (g.favorite) Icons.Default.Favorite else Icons.Outlined.FavoriteBorder, "Favorite",
                    Modifier.nav(grid, "fav"), 52, tint = if (g.favorite) accent else Dark.Ink, onClick = onFavorite)
                Spacer(Modifier.width(10.dp))
                GlassCircle(Icons.Outlined.Info, "Game page", Modifier.nav(grid, "info"), 52, onClick = onOpen)
            }
        }
        // where we are: slides (title + snapshots), and which game of how many
        Row(Modifier.align(if (wide) Alignment.BottomEnd else Alignment.TopEnd).padding(18.dp)
            .glass(CircleShape).padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            for (i in 0..snaps.size) {
                val w by animateDpAsState(if (i == slide) 22.dp else 7.dp, spring(stiffness = 300f), label = "dot")
                Box(Modifier.padding(horizontal = 2.dp).height(7.dp).width(w).clip(CircleShape)
                    .background(if (i == slide) accentGradient() else Brush.linearGradient(listOf(Dark.Mist.copy(alpha = 0.5f), Dark.Mist.copy(alpha = 0.5f)))))
            }
            if (count > 1) {
                Spacer(Modifier.width(10.dp))
                Text("LB  ${index + 1}/$count  RB", style = MaterialTheme.typography.labelSmall, color = Dark.Mist)
            }
        }
    }
}

@Composable
private fun Meta(icon: ImageVector, text: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(16.dp), tint = Dark.Mist)
        Spacer(Modifier.width(5.dp))
        Text(text, style = MaterialTheme.typography.bodyMedium, color = Dark.Mist)
    }
}

// ================================================================ chips & titles
@Composable
private fun ChipPill(label: String, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    val focused by src.collectIsFocusedAsState()
    val accent = MaterialTheme.colorScheme.primary
    val on by animateFloatAsState(if (selected) 1f else 0f, tween(260), label = "chip")
    Box(modifier.pressScale(src).then(if (focused) Modifier.focusFrame(CircleShape, 2.dp, accent) else Modifier)
        .clip(CircleShape).background(Color.White.copy(alpha = 0.04f))
        .border(1.5.dp, if (selected) Color.Transparent else Dark.Hairline, CircleShape)
        .clickable(interactionSource = src, indication = null, onClick = onClick)) {
        Box(Modifier.matchParentSize().graphicsLayer { alpha = on }.background(accentGradient()))
        Text(label, style = MaterialTheme.typography.titleSmall, color = if (selected) Dark.Void else Dark.Mist,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 10.dp))
    }
}

@Composable
private fun SectionTitle(title: String, action: String?, modifier: Modifier, onAction: (() -> Unit)?) {
    Row(modifier.fillMaxWidth().padding(top = 26.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, style = MaterialTheme.typography.titleLarge.copy(fontSize = 21.sp, fontWeight = FontWeight.Bold),
            color = Dark.Ink, modifier = Modifier.weight(1f))
        if (action != null && onAction != null) {
            Text(action, style = MaterialTheme.typography.titleSmall, color = Dark.Mist,
                modifier = Modifier.clip(CircleShape).clickable(onClick = onAction).padding(horizontal = 10.dp, vertical = 6.dp))
        }
    }
}

// ================================================================ cards
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun GameTile(g: Game, featured: Boolean, modifier: Modifier, onClick: () -> Unit, onLong: () -> Unit, onFavorite: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    val focused by src.collectIsFocusedAsState()
    val accent = MaterialTheme.colorScheme.primary
    val lift by animateFloatAsState(if (focused) 1f else 0f, spring(dampingRatio = 0.6f, stiffness = 400f), label = "lift")
    val shape = RoundedCornerShape(24.dp)
    Column(modifier.width(220.dp)
        .graphicsLayer { scaleX = 1f + lift * 0.04f; scaleY = 1f + lift * 0.04f; translationY = -lift * 4.dp.toPx() }
        .pressScale(src)
        .then(if (focused) Modifier.focusFrame(shape, 2.dp, accent) else Modifier)
        .glass(shape, strong = featured)
        .combinedClickable(interactionSource = src, indication = null, onClick = onClick, onLongClick = onLong)) {
        Box(Modifier.fillMaxWidth().height(130.dp).padding(6.dp).clip(RoundedCornerShape(19.dp))) {
            var bmp by remember(g.coverPath) { mutableStateOf<Bitmap?>(null) }
            LaunchedEffect(g.coverPath) { bmp = g.coverPath?.let { CoverCache.load(it, 480) } }
            Box(Modifier.fillMaxSize().background(Brush.linearGradient(listOf(accent.copy(alpha = 0.4f), partner(accent).copy(alpha = 0.25f)))))
            bmp?.let { Image(it.asImageBitmap(), g.title, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, filterQuality = FilterQuality.None) }
                ?: EclipseMark(Modifier.size(50.dp).align(Alignment.Center))
            Box(Modifier.align(Alignment.TopEnd).padding(8.dp).size(34.dp).clip(CircleShape)
                .background(Color.Black.copy(alpha = 0.35f))
                .pointerInput(onFavorite) { detectTapGestures { onFavorite() } }, contentAlignment = Alignment.Center) {
                Icon(if (g.favorite) Icons.Default.Favorite else Icons.Outlined.FavoriteBorder, "Favorite", Modifier.size(18.dp),
                    tint = if (g.favorite) accent else Color.White)
            }
            if (featured) Box(Modifier.align(Alignment.TopStart).padding(8.dp).clip(CircleShape).background(accentGradient())
                .padding(horizontal = 10.dp, vertical = 3.dp)) {
                Text("Featured", style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.SemiBold), color = Dark.Void)
            }
        }
        Row(Modifier.padding(start = 16.dp, end = 12.dp, top = 6.dp, bottom = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(g.title, style = MaterialTheme.typography.titleMedium, color = accent, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(2.dp))
                Meta(Icons.Outlined.Schedule, formatPlaytime(g.playTimeSec))
            }
            Box(Modifier.size(40.dp).clip(CircleShape).border(1.5.dp, Dark.Mist.copy(alpha = 0.5f), CircleShape),
                contentAlignment = Alignment.Center) {
                Icon(Icons.AutoMirrored.Filled.ArrowForward, null, Modifier.size(20.dp), tint = Dark.Ink)
            }
        }
    }
}

@Composable
private fun AddTile(modifier: Modifier, onClick: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    val focused by src.collectIsFocusedAsState()
    val accent = MaterialTheme.colorScheme.primary
    val shape = RoundedCornerShape(24.dp)
    Column(modifier.width(150.dp).height(214.dp).pressScale(src)
        .then(if (focused) Modifier.focusFrame(shape, 2.dp, accent) else Modifier)
        .clip(shape).border(1.5.dp, Dark.Hairline, shape).background(Color.White.copy(alpha = 0.03f))
        .clickable(interactionSource = src, indication = null, onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Box(Modifier.size(54.dp).clip(CircleShape).background(accentGradient()), contentAlignment = Alignment.Center) {
            Icon(Icons.Outlined.Add, "Add game", Modifier.size(28.dp), tint = Dark.Void)
        }
        Spacer(Modifier.height(12.dp))
        Text("Add game", style = MaterialTheme.typography.titleSmall, color = Dark.Mist)
    }
}

@Composable
private fun RecentRow(g: Game, modifier: Modifier, grid: NavGrid, onOpen: () -> Unit, onPlay: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    val focused by src.collectIsFocusedAsState()
    val accent = MaterialTheme.colorScheme.primary
    val shape = RoundedCornerShape(22.dp)
    Row(modifier.fillMaxWidth().nav(grid, "recent:" + g.id).pressScale(src, 0.98f)
        .then(if (focused) Modifier.focusFrame(shape, 2.dp, accent) else Modifier)
        .glass(shape).clickable(interactionSource = src, indication = null, onClick = onOpen).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically) {
        var bmp by remember(g.coverPath) { mutableStateOf<Bitmap?>(null) }
        LaunchedEffect(g.coverPath) { bmp = g.coverPath?.let { CoverCache.load(it, 240) } }
        Box(Modifier.size(72.dp).clip(RoundedCornerShape(16.dp))
            .background(Brush.linearGradient(listOf(accent.copy(alpha = 0.4f), partner(accent).copy(alpha = 0.25f))))) {
            bmp?.let { Image(it.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, filterQuality = FilterQuality.None) }
        }
        Column(Modifier.weight(1f).padding(horizontal = 16.dp)) {
            Text(g.title, style = MaterialTheme.typography.titleMedium.copy(fontSize = 17.sp), color = accent,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(4.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Meta(Icons.Outlined.Schedule, formatPlaytime(g.playTimeSec))
                Spacer(Modifier.width(14.dp))
                Meta(Icons.Outlined.Replay, "${g.launches}")
            }
        }
        val playSrc = remember { MutableInteractionSource() }
        val playFocused by playSrc.collectIsFocusedAsState()
        Box(Modifier.nav(grid, "rplay:" + g.id).pressScale(playSrc).then(if (playFocused) Modifier.focusFrame(CircleShape, 2.dp, accent) else Modifier)
            .clip(CircleShape).border(1.5.dp, Dark.Mist.copy(alpha = 0.6f), CircleShape)
            .clickable(interactionSource = playSrc, indication = null, onClick = onPlay)
            .padding(horizontal = 20.dp, vertical = 10.dp)) {
            Text("Play", style = MaterialTheme.typography.titleSmall, color = Dark.Ink)
        }
    }
}

// ================================================================ dock
/** The floating glass dock: Home, Library, Add, Settings. */
@Composable
private fun Dock(modifier: Modifier, grid: NavGrid, onLibrary: () -> Unit, onAdd: () -> Unit, onSettings: () -> Unit) {
    val a = remember { Animatable(0f) }
    LaunchedEffect(Unit) { delay(250); a.animateTo(1f, spring(dampingRatio = 0.7f, stiffness = 220f)) }
    Row(modifier.graphicsLayer { translationY = (1 - a.value) * 120.dp.toPx(); alpha = a.value }
        .glass(CircleShape, strong = true).background(Dark.Void.copy(alpha = 0.35f))
        .padding(horizontal = 10.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        DockItem(Icons.Outlined.Home, "Home", selected = true, Modifier.nav(grid, "dock:home")) { grid.focus("play") }
        DockItem(Icons.Outlined.GridView, "Library", selected = false, Modifier.nav(grid, "dock:lib"), onClick = onLibrary)
        val src = remember { MutableInteractionSource() }
        val focused by src.collectIsFocusedAsState()
        Box(Modifier.padding(horizontal = 6.dp).nav(grid, "dock:add").size(52.dp).pressScale(src)
            .then(if (focused) Modifier.focusFrame(CircleShape, 2.dp, Color.White) else Modifier)
            .clip(CircleShape).background(accentGradient()).clickable(interactionSource = src, indication = null, onClick = onAdd),
            contentAlignment = Alignment.Center) {
            Icon(Icons.Outlined.Add, "Add game", Modifier.size(28.dp), tint = Dark.Void)
        }
        DockItem(Icons.Outlined.Settings, "Settings", selected = false, Modifier.nav(grid, "dock:set"), onClick = onSettings)
    }
}

@Composable
private fun DockItem(icon: ImageVector, desc: String, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    val focused by src.collectIsFocusedAsState()
    val accent = MaterialTheme.colorScheme.primary
    Column(modifier.size(width = 58.dp, height = 52.dp).pressScale(src)
        .then(if (focused) Modifier.focusFrame(RoundedCornerShape(18.dp), 2.dp, accent) else Modifier)
        .clip(RoundedCornerShape(18.dp))
        .background(if (focused) Color.White.copy(alpha = 0.10f) else Color.Transparent)
        .clickable(interactionSource = src, indication = null, onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Icon(icon, desc, Modifier.size(26.dp), tint = if (selected) accent else Dark.Mist)
        Spacer(Modifier.height(4.dp))
        Box(Modifier.size(width = if (selected) 18.dp else 0.dp, height = 4.dp).clip(CircleShape).background(accentGradient()))
    }
}

// ================================================================ launch
/** Starting a game: its art grows from the card to fill the screen and fades into the dark. */
@Composable
private fun LaunchZoom(g: Game, done: () -> Unit) {
    val grow = remember { Animatable(0f) }
    var bmp by remember { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(g.id) {
        bmp = g.coverPath?.let { CoverCache.load(it, 960) }
        grow.animateTo(1f, tween(560, easing = FastOutSlowInEasing))
        done()
    }
    Box(Modifier.fillMaxSize().graphicsLayer { alpha = (grow.value * 3f).coerceAtMost(1f) }.background(Dark.Void),
        contentAlignment = Alignment.Center) {
        bmp?.let {
            Image(it.asImageBitmap(), null, Modifier.fillMaxSize().graphicsLayer {
                val z = 0.75f + grow.value * 0.5f
                scaleX = z; scaleY = z
                alpha = 1f - ((grow.value - 0.55f) / 0.45f).coerceIn(0f, 1f)
            }, contentScale = ContentScale.Fit, filterQuality = FilterQuality.None)
        } ?: EclipseMark(Modifier.size(140.dp).graphicsLayer { scaleX = 1f + grow.value; scaleY = 1f + grow.value })
    }
}
