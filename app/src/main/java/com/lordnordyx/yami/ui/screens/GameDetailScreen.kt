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

            Screenshots(g)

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
 * The game's page opens like a console's game hero: its title art whole and
 * crisp over a blurred, dimmed copy of itself, the title in the pixel face,
 * stats as small tiles and the big Play button - side by side on a wide
 * screen, stacked on a phone.
 */
@Composable
private fun GameHero(vm: LibraryViewModel, g: com.lordnordyx.yami.data.Game, back: () -> Unit, onFavorite: () -> Unit,
                     onPlay: () -> Unit, onOptimize: () -> Unit) {
    val accent = MaterialTheme.colorScheme.primary
    var art by remember(g.coverPath) { mutableStateOf<android.graphics.Bitmap?>(null) }
    androidx.compose.runtime.LaunchedEffect(g.coverPath) { art = g.coverPath?.let { com.lordnordyx.yami.ui.CoverCache.load(it, 960) } }
    androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxWidth()) {
        val wide = maxWidth > 600.dp
        Box(Modifier.fillMaxWidth().height(if (wide) 330.dp else 470.dp)) {
            art?.let {
                androidx.compose.foundation.Image(it.asImageBitmap(), null, Modifier.fillMaxSize()
                    .then(if (android.os.Build.VERSION.SDK_INT >= 31) Modifier.blur(32.dp) else Modifier)
                    .graphicsLayer { alpha = 0.5f; scaleX = 1.15f; scaleY = 1.15f },
                    contentScale = androidx.compose.ui.layout.ContentScale.Crop)
            }
            Box(Modifier.fillMaxSize().background(androidx.compose.ui.graphics.Brush.verticalGradient(
                listOf(Color.Black.copy(alpha = 0.35f), Color.Transparent, Dark.Void))))
            val artBox: @Composable (Modifier) -> Unit = { m ->
                Box(m.clip(androidx.compose.foundation.shape.CutCornerShape(6.dp)).background(Color.Black)
                    .border(2.dp, accent.copy(alpha = 0.7f), androidx.compose.foundation.shape.CutCornerShape(6.dp)).padding(3.dp)) {
                    art?.let {
                        androidx.compose.foundation.Image(it.asImageBitmap(), g.title, Modifier.fillMaxSize(),
                            contentScale = androidx.compose.ui.layout.ContentScale.Fit,
                            filterQuality = androidx.compose.ui.graphics.FilterQuality.None)
                    } ?: com.lordnordyx.yami.ui.EclipseMark(Modifier.size(80.dp).align(Alignment.Center))
                }
            }
            val ratio = art?.let { it.width.toFloat() / it.height } ?: (4f / 3f)
            if (wide) {
                Row(Modifier.fillMaxSize().statusBarsPadding().padding(start = 24.dp, end = 24.dp, top = 56.dp, bottom = 16.dp),
                    horizontalArrangement = Arrangement.spacedBy(28.dp), verticalAlignment = Alignment.CenterVertically) {
                    artBox(Modifier.fillMaxHeight().aspectRatio(ratio))
                    HeroInfo(g, accent, onPlay, onOptimize, Modifier.weight(1f))
                }
            } else {
                Column(Modifier.fillMaxSize().statusBarsPadding().padding(start = 18.dp, end = 18.dp, top = 56.dp, bottom = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    artBox(Modifier.fillMaxWidth().aspectRatio(ratio).weight(1f, fill = false))
                    HeroInfo(g, accent, onPlay, onOptimize, Modifier.fillMaxWidth())
                }
            }
            Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 8.dp, vertical = 6.dp)) {
                RoundIcon({ Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }, back)
                Spacer(Modifier.weight(1f))
                RoundIcon({
                    Icon(if (g.favorite) Icons.Default.Star else Icons.Default.StarBorder, "Favorite",
                        tint = if (g.favorite) Color(0xFFFFD45C) else Dark.Ink)
                }, onFavorite)
            }
        }
    }
}

@Composable
private fun HeroInfo(g: com.lordnordyx.yami.data.Game, accent: Color, onPlay: () -> Unit, onOptimize: () -> Unit, modifier: Modifier) {
    Column(modifier) {
        Text(g.engineHint.ifBlank { "RPG Maker" }.uppercase(), style = androidx.compose.ui.text.TextStyle(
            fontFamily = com.lordnordyx.yami.ui.theme.PixelCaps, fontSize = 12.sp, letterSpacing = 1.sp, color = accent))
        Spacer(Modifier.height(6.dp))
        Text(g.title, maxLines = 2, overflow = TextOverflow.Ellipsis, style = androidx.compose.ui.text.TextStyle(
            fontFamily = com.lordnordyx.yami.ui.theme.PixelTitle, fontSize = 30.sp, color = Dark.Ink, lineHeight = 36.sp,
            shadow = androidx.compose.ui.graphics.Shadow(accent.copy(alpha = 0.5f), androidx.compose.ui.geometry.Offset(0f, 4f), 0f)))
        Spacer(Modifier.height(14.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StatTile("Played", formatPlaytime(g.playTimeSec), Modifier.weight(1f))
            StatTile("Last", if (g.lastPlayed > 0) DateFormat.getDateInstance(DateFormat.SHORT).format(Date(g.lastPlayed)) else "—", Modifier.weight(1f))
            StatTile("Runs", g.launches.toString(), Modifier.weight(1f))
            StatTile("Engine", "RGSS${g.rgssVersion}", Modifier.weight(1f))
        }
        Spacer(Modifier.height(14.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            PrimaryButton(if (g.lastPlayed > 0) "Continue" else "Play", onPlay, Modifier.weight(1f), icon = Icons.Default.PlayArrow, height = 56.dp)
            GhostButton(if (g.optimize == null) "Optimize" else "Re-optimize", onOptimize, icon = Icons.Outlined.AutoFixHigh, height = 56.dp)
        }
    }
}

// ================================================================ screenshots
/** The player's screenshots of this game, newest first; tap one to see it full screen. */
@Composable
private fun Screenshots(g: com.lordnordyx.yami.data.Game) {
    val ctx = LocalContext.current
    var uris by remember(g.id) { mutableStateOf<List<android.net.Uri>>(emptyList()) }
    var open by remember { mutableStateOf<Int?>(null) }
    androidx.compose.runtime.LaunchedEffect(g.id) {
        uris = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { com.lordnordyx.yami.ui.Snaps.list(ctx, g.title) }
    }
    Section("Screenshots") {
        if (uris.isEmpty()) {
            Text("Take screenshots from the in-game menu. They show up here and on the launcher.",
                style = MaterialTheme.typography.bodySmall, color = Dark.Mist, modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp))
        } else {
            androidx.compose.foundation.lazy.LazyRow(contentPadding = androidx.compose.foundation.layout.PaddingValues(12.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                items(uris.size) { i ->
                    var b by remember(uris[i]) { mutableStateOf<android.graphics.Bitmap?>(null) }
                    androidx.compose.runtime.LaunchedEffect(uris[i]) {
                        b = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { com.lordnordyx.yami.ui.Snaps.load(ctx, uris[i], 480) }
                    }
                    Box(Modifier.height(120.dp).aspectRatio(4f / 3f).clip(RoundedCornerShape(10.dp)).background(Color.Black)
                        .focusRing(RoundedCornerShape(10.dp)).clickable { open = i }) {
                        b?.let {
                            androidx.compose.foundation.Image(it.asImageBitmap(), "Screenshot ${i + 1}", Modifier.fillMaxSize(),
                                contentScale = androidx.compose.ui.layout.ContentScale.Crop,
                                filterQuality = androidx.compose.ui.graphics.FilterQuality.None)
                        }
                    }
                }
            }
        }
    }
    open?.let { start ->
        var i by remember(start) { mutableIntStateOf(start) }
        var b by remember { mutableStateOf<android.graphics.Bitmap?>(null) }
        androidx.compose.runtime.LaunchedEffect(i) {
            b = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { com.lordnordyx.yami.ui.Snaps.load(ctx, uris[i], 1920) }
        }
        androidx.compose.ui.window.Dialog({ open = null },
            androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false)) {
            Box(Modifier.fillMaxSize().background(Color.Black).clickable { open = null }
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
                Text("${i + 1} / ${uris.size}   ◀ ▶", style = MaterialTheme.typography.labelMedium, color = Dark.Mist,
                    modifier = Modifier.align(Alignment.BottomCenter).padding(16.dp))
            }
        }
    }
}
