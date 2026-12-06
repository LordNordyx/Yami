package com.lordnordyx.yami.ui.screens

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.size
import androidx.compose.ui.draw.blur
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.unit.sp
import androidx.compose.material.icons.outlined.TextFields
import androidx.compose.material.icons.outlined.MusicNote
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.FolderOpen
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Code
import androidx.compose.material.icons.outlined.Gamepad
import androidx.compose.material.icons.outlined.CatchingPokemon
import androidx.compose.ui.focus.focusRequester
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.offset
import androidx.compose.material.icons.outlined.Memory
import androidx.compose.material.icons.outlined.Event
import androidx.compose.material.icons.outlined.Replay
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material.icons.outlined.AutoFixHigh
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.DriveFileRenameOutline
import androidx.compose.material.icons.outlined.FileDownload
import androidx.compose.material.icons.outlined.FileUpload
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.lordnordyx.yami.ui.ActionRow
import com.lordnordyx.yami.ui.BusyOverlay
import com.lordnordyx.yami.ui.Cover
import com.lordnordyx.yami.ui.GhostButton
import com.lordnordyx.yami.ui.LibraryViewModel
import com.lordnordyx.yami.ui.NavRow
import com.lordnordyx.yami.ui.PrimaryButton
import com.lordnordyx.yami.ui.Section
import com.lordnordyx.yami.ui.focusRing
import com.lordnordyx.yami.ui.glass
import com.lordnordyx.yami.ui.formatPlaytime
import com.lordnordyx.yami.ui.theme.Dark
import com.lordnordyx.yami.ui.theme.Mono
import java.text.DateFormat
import java.util.Date

@Composable
fun GameDetailScreen(vm: LibraryViewModel, id: String, back: () -> Unit, openSettings: () -> Unit) {
    val ctx = LocalContext.current
    val games by vm.repo.games.collectAsState()
    val busy by vm.busy.collectAsState()
    val g = games.firstOrNull { it.id == id } ?: run { Text("Game not found", Modifier.statusBarsPadding().padding(24.dp)); return }
    var renaming by remember { mutableStateOf(false) }
    var confirmRemove by remember { mutableStateOf(false) }
    var showSaves by remember { mutableStateOf(false) }
    var refresh by remember { mutableIntStateOf(0) }

    val exportSaves = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/zip")) { uri ->
        uri?.let { vm.saves.export(g, it); vm.message.value = "Saves exported" }
    }
    val importSaves = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        uri?.let { vm.saves.import(g, it); refresh++; vm.message.value = "Saves imported" }
    }

    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).navigationBarsPadding()) {
            GameHero(vm, g, back = back, onFavorite = { vm.toggleFavorite(id) }, onPlay = { vm.play(ctx, id) },
                onOptimize = { vm.optimize(id, thenPlay = false, ctx = ctx) })

            BuildCard(g)

            Section("Game") {
                NavRow("Settings", if (g.useGlobalSettings) "Following the game defaults" else "Tuned for this game",
                    Icons.Outlined.Tune) { openSettings() }
            }

            g.optimize?.let { o ->
                Section("Optimization") {
                    ActionRow("Status", o.note.ifBlank { "Ready" })
                    ActionRow("Resource index", value = "${o.indexedFiles} files")
                    ActionRow("Maps", value = "${o.maps} · ${o.mapBytes / 1024} KiB")
                    if (o.optimizedTilesets > 0) ActionRow("Compact tilesets", value = "${o.mapVariants} from ${o.optimizedTilesets}")
                    if (o.savedPixels > 0) ActionRow("Texture memory saved", value = "${o.savedPixels * 4 / (1024 * 1024)} MB")
                    if (o.archiveExtracted) ActionRow("Restore original archive", "Removes unpacked files, puts Game.rgssad back") { vm.restoreArchive(id) }
                    ActionRow("Delete optimized maps", value = "Delete", danger = true) { vm.deleteOptimized(id) }
                }
            }

            Section("Saves") {
                NavRow("Manage saves", "A snapshot is taken before every launch", Icons.Outlined.History,
                    value = "${vm.saves.list(g).size}") { showSaves = true }
                ActionRow("Export saves", "As a .zip", icon = Icons.Outlined.FileUpload) { exportSaves.launch("${g.title} saves.zip") }
                ActionRow("Import saves", "From a .zip", icon = Icons.Outlined.FileDownload) { importSaves.launch(arrayOf("application/zip", "application/octet-stream")) }
            }

            Section("Library") {
                ActionRow("Rename", icon = Icons.Outlined.DriveFileRenameOutline) { renaming = true }
                ActionRow("Location", g.path, icon = Icons.Outlined.Folder)
                ActionRow("Remove from library", icon = Icons.Outlined.DeleteOutline, value = "Remove", danger = true) { confirmRemove = true }
            }
            Spacer(Modifier.height(40.dp))
        }
        BusyOverlay(busy, vm::cancel)
    }

    if (renaming) {
        var t by remember { mutableStateOf(g.title) }
        DarkDialog("Rename", onDismiss = { renaming = false },
            confirm = "Save" to { vm.rename(id, t); renaming = false },
            dismiss = "Cancel" to { renaming = false }) {
            OutlinedTextField(t, { t = it }, singleLine = true, shape = RoundedCornerShape(14.dp),
                colors = OutlinedTextFieldDefaults.colors(focusedBorderColor = MaterialTheme.colorScheme.primary,
                    unfocusedBorderColor = Dark.Hairline, cursorColor = MaterialTheme.colorScheme.primary))
        }
    }
    if (confirmRemove) {
        DarkDialog("Remove ${g.title}?", onDismiss = { confirmRemove = false },
            confirm = "Remove" to { vm.remove(id, deleteFiles = true); confirmRemove = false; back() },
            dismiss = "Keep files" to { vm.remove(id, deleteFiles = false); confirmRemove = false; back() }) {
            Text(if (g.inPlace) "The game folder stays where it is. Yami's saves for it are deleted."
                 else "Deletes the imported copy and Yami's saves for it. Export saves first if you want to keep them.",
                style = MaterialTheme.typography.bodyMedium, color = Dark.Mist)
        }
    }
    if (showSaves) {
        val snaps = remember(refresh) { vm.saves.snapshots(g) }
        val files = remember(refresh) { vm.saves.list(g) }
        DarkDialog("Saves", onDismiss = { showSaves = false }, confirm = "Close" to { showSaves = false }) {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                if (files.isEmpty()) Text("No saves yet", color = Dark.Mist)
                files.forEach {
                    Text("${it.file.name}  ·  ${it.location}", fontFamily = Mono, style = MaterialTheme.typography.bodySmall, color = Dark.Ink,
                        modifier = Modifier.padding(vertical = 3.dp))
                }
                if (snaps.isNotEmpty()) {
                    Spacer(Modifier.height(14.dp))
                    Text("SNAPSHOTS — TAP TO RESTORE", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary)
                    snaps.forEach { z ->
                        TextButton({ vm.saves.restore(g, z); refresh++; vm.message.value = "Restored ${z.nameWithoutExtension}" }) {
                            Text(z.nameWithoutExtension, fontFamily = Mono, color = Dark.Ink)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun RoundIcon(icon: @Composable () -> Unit, onClick: () -> Unit) {
    Box(Modifier.clip(CircleShape).background(Color(0x99000000))) {
        IconButton(onClick, Modifier.focusRing(CircleShape)) { icon() }
    }
}

@Composable
private fun StatTile(label: String, value: String, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(16.dp)
    Column(modifier.glass(shape).padding(horizontal = 12.dp, vertical = 10.dp)) {
        Text(label.uppercase(), style = MaterialTheme.typography.labelSmall, color = Dark.Faint, maxLines = 1)
        Spacer(Modifier.height(3.dp))
        Text(value, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Dark.Ink,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** A dialog in Yami's colours. */
@Composable
fun DarkDialog(title: String, onDismiss: () -> Unit, confirm: Pair<String, () -> Unit>, dismiss: Pair<String, () -> Unit>? = null,
               content: @Composable () -> Unit) {
    AlertDialog(onDismissRequest = onDismiss, containerColor = Dark.Shade, titleContentColor = Dark.Ink, textContentColor = Dark.Mist,
        shape = RoundedCornerShape(24.dp), tonalElevation = 0.dp,
        modifier = Modifier.border(1.dp, Dark.Hairline, RoundedCornerShape(24.dp)),
        title = { Text(title, style = MaterialTheme.typography.titleLarge) },
        text = content,
        confirmButton = { TextButton(confirm.second) { Text(confirm.first, color = MaterialTheme.colorScheme.primary) } },
        dismissButton = dismiss?.let { d -> { TextButton(d.second) { Text(d.first, color = Dark.Mist) } } })
}

// ================================================================ hero
/**
 * The game's page opens on its pictures - the title art and the player's own
 * screenshots, swipeable, with page dots - under a rounded hero; the title
 * sits in a glass pill across its lower edge, then stat cards, then a full
 * width gradient Play button.
 */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun GameHero(vm: LibraryViewModel, g: com.lordnordyx.yami.data.Game, back: () -> Unit, onFavorite: () -> Unit,
                     onPlay: () -> Unit, onOptimize: () -> Unit) {
    val ctx = LocalContext.current
    val accent = MaterialTheme.colorScheme.primary
    var snaps by remember(g.id) { mutableStateOf<List<android.net.Uri>>(emptyList()) }
    androidx.compose.runtime.LaunchedEffect(g.id) {
        snaps = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { com.lordnordyx.yami.ui.Snaps.list(ctx, g.title) }
    }
    val pages = 1 + snaps.size
    val pager = androidx.compose.foundation.pager.rememberPagerState { pages }
    var viewing by remember { mutableStateOf<Int?>(null) }
    androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxWidth()) {
        val wide = maxWidth > 600.dp
        Column(Modifier.fillMaxWidth()) {
            val heroShape = RoundedCornerShape(bottomStart = 36.dp, bottomEnd = 36.dp)
            Box(Modifier.fillMaxWidth().height(if (wide) 340.dp else 400.dp).clip(heroShape)
                .background(androidx.compose.ui.graphics.Brush.linearGradient(listOf(accent.copy(alpha = 0.45f),
                    com.lordnordyx.yami.ui.theme.partner(accent).copy(alpha = 0.3f), Dark.Shade)))) {
                androidx.compose.foundation.pager.HorizontalPager(pager, Modifier.fillMaxSize()) { page ->
                    var b by remember(page, snaps.size) { mutableStateOf<android.graphics.Bitmap?>(null) }
                    androidx.compose.runtime.LaunchedEffect(page, snaps.size) {
                        b = if (page == 0) g.coverPath?.let { com.lordnordyx.yami.ui.CoverCache.load(it, 960) }
                            else kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                                com.lordnordyx.yami.ui.Snaps.load(ctx, snaps[page - 1], 1280) }
                    }
                    Box(Modifier.fillMaxSize().clickable(enabled = page > 0) { viewing = page - 1 }) {
                        b?.let {
                            androidx.compose.foundation.Image(it.asImageBitmap(), null, Modifier.fillMaxSize()
                                .then(if (android.os.Build.VERSION.SDK_INT >= 31) Modifier.blur(36.dp) else Modifier)
                                .graphicsLayer { alpha = 0.6f; scaleX = 1.2f; scaleY = 1.2f },
                                contentScale = androidx.compose.ui.layout.ContentScale.Crop)
                            androidx.compose.foundation.Image(it.asImageBitmap(), g.title,
                                Modifier.fillMaxSize().statusBarsPadding().padding(top = 56.dp, bottom = 40.dp, start = 24.dp, end = 24.dp),
                                contentScale = androidx.compose.ui.layout.ContentScale.Fit,
                                filterQuality = androidx.compose.ui.graphics.FilterQuality.None)
                        } ?: com.lordnordyx.yami.ui.EclipseMark(Modifier.size(120.dp).align(Alignment.Center))
                    }
                }
                Box(Modifier.fillMaxSize().background(androidx.compose.ui.graphics.Brush.verticalGradient(
                    0f to Dark.Void.copy(alpha = 0.45f), 0.25f to Color.Transparent, 0.8f to Color.Transparent, 1f to Dark.Void.copy(alpha = 0.7f))))
                if (pages > 1) Row(Modifier.align(Alignment.BottomCenter).padding(bottom = 44.dp)) {
                    for (i in 0 until pages) {
                        val w by androidx.compose.animation.core.animateDpAsState(if (i == pager.currentPage) 26.dp else 10.dp, label = "dot")
                        Box(Modifier.padding(horizontal = 3.dp).height(6.dp).width(w).clip(CircleShape)
                            .background(if (i == pager.currentPage) accent else Color.White.copy(alpha = 0.45f)))
                    }
                }
                Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 14.dp, vertical = 10.dp)) {
                    HeroCircle(back) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = Dark.Ink) }
                    Spacer(Modifier.weight(1f))
                    HeroCircle(onFavorite) {
                        Icon(if (g.favorite) Icons.Default.Favorite else Icons.Outlined.FavoriteBorder, "Favorite",
                            tint = if (g.favorite) accent else Dark.Ink)
                    }
                }
            }
            // the title, in a pill across the hero's edge
            Box(Modifier.fillMaxWidth().offset(y = (-30).dp), contentAlignment = Alignment.Center) {
                Box(Modifier.widthIn(max = 560.dp).clip(RoundedCornerShape(24.dp)).background(Dark.Abyss)
                    .glass(RoundedCornerShape(24.dp), strong = true).padding(horizontal = 30.dp, vertical = 13.dp)) {
                    Text(g.title, style = MaterialTheme.typography.headlineSmall.copy(fontSize = 24.sp), color = accent,
                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            Column(Modifier.fillMaxWidth().offset(y = (-14).dp).padding(horizontal = 18.dp).widthIn(max = 900.dp)
                .align(Alignment.CenterHorizontally)) {
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    StatCard(Icons.Outlined.Schedule, "Played", formatPlaytime(g.playTimeSec), Modifier.weight(1f))
                    StatCard(Icons.Outlined.Replay, "Sessions", g.launches.toString(), Modifier.weight(1f))
                    StatCard(Icons.Outlined.Event, "Last",
                        if (g.lastPlayed > 0) DateFormat.getDateInstance(DateFormat.SHORT).format(Date(g.lastPlayed)) else "Never", Modifier.weight(1f))
                    if (wide) StatCard(Icons.Outlined.Memory, "Engine", "RGSS${g.rgssVersion}", Modifier.weight(1f))
                }
                Spacer(Modifier.height(16.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    val playFocus = remember { androidx.compose.ui.focus.FocusRequester() }
                    androidx.compose.runtime.LaunchedEffect(Unit) { kotlinx.coroutines.delay(250); runCatching { playFocus.requestFocus() } }
                    PrimaryButton(if (g.lastPlayed > 0) "Continue" else "Play", onPlay,
                        Modifier.weight(1f).focusRequester(playFocus),
                        icon = Icons.Default.PlayArrow, height = 58.dp)
                    GhostButton(if (g.optimize == null) "Optimize" else "Re-optimize", onOptimize, icon = Icons.Outlined.AutoFixHigh, height = 58.dp)
                }
            }
        }
    }
    viewing?.let { start -> SnapViewer(snaps, start) { viewing = null } }
}

@Composable
private fun HeroCircle(onClick: () -> Unit, icon: @Composable () -> Unit) {
    Box(Modifier.size(48.dp).focusRing(CircleShape).glass(CircleShape, strong = true).clickable(onClick = onClick),
        contentAlignment = Alignment.Center) { icon() }
}

@Composable
private fun StatCard(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, value: String, modifier: Modifier) {
    val shape = RoundedCornerShape(22.dp)
    Column(modifier.glass(shape).padding(vertical = 16.dp, horizontal = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Icon(icon, null, Modifier.size(24.dp), tint = MaterialTheme.colorScheme.primary)
        Spacer(Modifier.height(8.dp))
        Text(label, style = MaterialTheme.typography.titleSmall, color = Dark.Ink, maxLines = 1)
        Text(value, style = MaterialTheme.typography.bodySmall, color = Dark.Mist, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Screenshots full screen; left/right or LB/RB to flip, tap to close. */
@Composable
private fun SnapViewer(uris: List<android.net.Uri>, start: Int, onClose: () -> Unit) {
    if (uris.isEmpty()) return
    val ctx = LocalContext.current
    var i by remember(start) { mutableIntStateOf(start.coerceIn(0, uris.size - 1)) }
    var b by remember { mutableStateOf<android.graphics.Bitmap?>(null) }
    androidx.compose.runtime.LaunchedEffect(i) {
        b = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { com.lordnordyx.yami.ui.Snaps.load(ctx, uris[i], 1920) }
    }
    androidx.compose.ui.window.Dialog(onClose, androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false)) {
        Box(Modifier.fillMaxSize().background(Color.Black).clickable { onClose() }
            .onPreviewKeyEvent { e ->
                if (e.type != androidx.compose.ui.input.key.KeyEventType.KeyDown) return@onPreviewKeyEvent false
                when (e.nativeKeyEvent.keyCode) {
                    android.view.KeyEvent.KEYCODE_DPAD_LEFT, android.view.KeyEvent.KEYCODE_BUTTON_L1 -> { i = (i - 1 + uris.size) % uris.size; true }
                    android.view.KeyEvent.KEYCODE_DPAD_RIGHT, android.view.KeyEvent.KEYCODE_BUTTON_R1 -> { i = (i + 1) % uris.size; true }
                    else -> false
                }
            }, contentAlignment = Alignment.Center) {
            b?.let {
                androidx.compose.foundation.Image(it.asImageBitmap(), "Screenshot", Modifier.fillMaxSize(),
                    contentScale = androidx.compose.ui.layout.ContentScale.Fit,
                    filterQuality = androidx.compose.ui.graphics.FilterQuality.None)
            }
            Text("${i + 1} / ${uris.size}", style = MaterialTheme.typography.labelMedium, color = Dark.Ink,
                modifier = Modifier.align(Alignment.BottomCenter).padding(16.dp).glass(CircleShape).padding(horizontal = 14.dp, vertical = 6.dp))
        }
    }
}

// ================================================================ how it's built
private data class Trait(val icon: androidx.compose.ui.graphics.vector.ImageVector, val title: String, val detail: String)

/** What Yami can tell about how the game was made, and what it does for it. */
private fun traitsOf(dir: java.io.File, g: com.lordnordyx.yami.data.Game): List<Trait> {
    fun has(vararg path: String): Boolean {
        var f: java.io.File? = dir
        for (p in path) f = f?.listFiles()?.firstOrNull { it.name.equals(p, ignoreCase = true) } ?: return false
        return f != null
    }
    val out = ArrayList<Trait>()
    val names = (dir.list() ?: emptyArray()).map { it.lowercase() }
    val modern = com.lordnordyx.yami.engine.EngineConfig.modernRuby(dir)
    val essentials = has("PBS") || has("Data", "dexdata.dat") || has("Data", "species.dat") || has("Plugins")
    if (essentials) {
        val era = when {
            has("Data", "dexdata.dat") -> "classic (v13–v17)"
            has("Plugins") || modern -> "v19 or newer"
            else -> "v18 or close"
        }
        out += Trait(Icons.Outlined.CatchingPokemon, "Pokémon Essentials, $era",
            "Widescreen map, wide menus and battles, Yami's battle transitions")
    } else {
        out += Trait(Icons.Outlined.Gamepad, g.engineHint.ifBlank { "RPG Maker" }, "Standard RPG Maker game")
    }
    out += if (modern) Trait(Icons.Outlined.Code, "Written for modern Ruby", "Made for mkxp-z: runs as it is, no compatibility layer")
           else Trait(Icons.Outlined.History, "Written for RPG Maker's Ruby 1.8", "Yami translates old syntax and behaviour on the fly")
    when {
        has("Graphics", "CustomBattlers") ->
            out += Trait(Icons.Outlined.AutoAwesome, "Infinite Fusion", "Custom sprites; may download fusion sprites over the internet")
        has("Graphics", "EBDX") -> out += Trait(Icons.Outlined.AutoAwesome, "Elite Battle DX", "Animated battle scenes: spread and extended in 16:9")
        has("Graphics", "EBS") || has("Graphics", "Battlebacks", "EBS") ->
            out += Trait(Icons.Outlined.AutoAwesome, "Elite Battle System", "Animated battle scenes: spread and extended in 16:9")
    }
    val scriptsDir = dir.listFiles()?.firstOrNull { it.isDirectory && it.name.equals("Scripts", true) }
        ?: java.io.File(dir, "Data").listFiles()?.firstOrNull { it.isDirectory && it.name.equals("Scripts", true) }
    if (scriptsDir?.walkTopDown()?.maxDepth(2)?.any { it.extension == "rb" } == true)
        out += Trait(Icons.Outlined.FolderOpen, "Loads its scripts from a folder", "Like Reborn, Rejuvenation and Xenoverse")
    if (names.any { it.endsWith(".rgssad") || it.endsWith(".rgss2a") || it.endsWith(".rgss3a") })
        out += Trait(Icons.Outlined.Lock, "Packed in an encrypted archive", "Read directly, nothing to extract")
    val bgm = has("Audio", "BGM")
    if (bgm && java.io.File(dir, "Audio/BGM").list()?.any { it.lowercase().endsWith(".mid") || it.lowercase().endsWith(".midi") } == true)
        out += Trait(Icons.Outlined.MusicNote, "MIDI music", "Played through the sound font chosen in Audio settings")
    if (has("Fonts")) out += Trait(Icons.Outlined.TextFields, "Ships its own fonts", "Used as the game intended")
    return out
}

@Composable
private fun BuildCard(g: com.lordnordyx.yami.data.Game) {
    var traits by remember(g.id) { mutableStateOf<List<Trait>>(emptyList()) }
    androidx.compose.runtime.LaunchedEffect(g.id) {
        traits = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            runCatching { traitsOf(java.io.File(g.path), g) }.getOrDefault(emptyList())
        }
    }
    if (traits.isEmpty()) return
    Section("How this game is built") {
        traits.forEach { t ->
            Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(38.dp).clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.15f)),
                    contentAlignment = Alignment.Center) {
                    Icon(t.icon, null, Modifier.size(20.dp), tint = MaterialTheme.colorScheme.primary)
                }
                Spacer(Modifier.width(14.dp))
                Column(Modifier.weight(1f)) {
                    Text(t.title, style = MaterialTheme.typography.titleSmall, color = Dark.Ink)
                    Text(t.detail, style = MaterialTheme.typography.bodySmall, color = Dark.Mist)
                }
            }
        }
    }
}
