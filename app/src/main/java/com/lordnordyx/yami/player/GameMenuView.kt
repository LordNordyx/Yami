package com.lordnordyx.yami.player

import android.annotation.SuppressLint
import android.content.Context
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.widget.FrameLayout
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.findViewTreeLifecycleOwner
import androidx.lifecycle.setViewTreeLifecycleOwner
import androidx.savedstate.SavedStateRegistry
import androidx.savedstate.SavedStateRegistryController
import androidx.savedstate.SavedStateRegistryOwner
import androidx.savedstate.setViewTreeSavedStateRegistryOwner
import com.lordnordyx.yami.ui.Sfx
import com.lordnordyx.yami.ui.theme.Poppins
import kotlin.math.abs

/**
 * Yami's menus over the game: party, bag, trainer, save and the game's own
 * screens; the PC boxes; an RPG Maker XP party. Night glass like the rest of
 * the app, laid out for the wide screen, driven by the d-pad and A/B/Y/L/R
 * (or touch). The game waits in yami_menus.rb; every choice goes back to it
 * as one command.
 */
@SuppressLint("ViewConstructor")
class GameMenuView(
    context: Context,
    accent: Int,
    sounds: Boolean,
    onCommand: (String) -> Unit,
) : FrameLayout(context) {

    val model = MenuModel(onCommand) { k -> if (sounds) Sfx.play(k) }
    private val owner = OverlayOwner()

    init {
        visibility = View.GONE
        isClickable = true
        val cv = ComposeView(context).apply {
            setViewTreeLifecycleOwner(owner)
            setViewTreeSavedStateRegistryOwner(owner)
            setContent { MenuRoot(model, Color(accent)) }
        }
        setViewTreeLifecycleOwner(owner)
        setViewTreeSavedStateRegistryOwner(owner)
        addView(cv, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))
    }

    /**
     * Compose finds its lifecycle from the window's content view (SDL's
     * layout), not from this view: the engine's activity has none of its own,
     * so ours goes on the window's root. Runs before the ComposeView below is
     * attached (a parent is attached before its children).
     */
    /** Puts this view's lifecycle on [v] (and so on everything inside it) unless it has one. */
    fun installOwner(v: View) {
        if (v.findViewTreeLifecycleOwner() == null) {
            v.setViewTreeLifecycleOwner(owner)
            v.setViewTreeSavedStateRegistryOwner(owner)
        }
    }

    override fun onAttachedToWindow() {
        val root = rootView
        if (root.findViewTreeLifecycleOwner() == null) {
            root.setViewTreeLifecycleOwner(owner)
            root.setViewTreeSavedStateRegistryOwner(owner)
        }
        super.onAttachedToWindow()
    }

    val shown get() = visibility == View.VISIBLE

    fun show(s: GameMenu.State) {
        model.update(s)
        visibility = View.VISIBLE
    }

    /** A game screen is up (or the menu closed): out of the way, cursors kept. */
    fun hide(closed: Boolean) {
        visibility = View.GONE
        model.waiting = false
        if (closed) model.reset()
    }

    fun handleKey(e: KeyEvent): Boolean {
        val b = when (e.keyCode) {
            KeyEvent.KEYCODE_DPAD_UP -> MenuModel.Btn.UP
            KeyEvent.KEYCODE_DPAD_DOWN -> MenuModel.Btn.DOWN
            KeyEvent.KEYCODE_DPAD_LEFT -> MenuModel.Btn.LEFT
            KeyEvent.KEYCODE_DPAD_RIGHT -> MenuModel.Btn.RIGHT
            KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_SPACE,
            KeyEvent.KEYCODE_BUTTON_X -> MenuModel.Btn.A
            KeyEvent.KEYCODE_BUTTON_B, KeyEvent.KEYCODE_BACK, KeyEvent.KEYCODE_ESCAPE -> MenuModel.Btn.B
            KeyEvent.KEYCODE_BUTTON_Y -> MenuModel.Btn.Y
            KeyEvent.KEYCODE_BUTTON_L1, KeyEvent.KEYCODE_PAGE_UP, KeyEvent.KEYCODE_BUTTON_L2 -> MenuModel.Btn.L
            KeyEvent.KEYCODE_BUTTON_R1, KeyEvent.KEYCODE_PAGE_DOWN, KeyEvent.KEYCODE_BUTTON_R2 -> MenuModel.Btn.R
            KeyEvent.KEYCODE_BUTTON_START, KeyEvent.KEYCODE_BUTTON_SELECT, KeyEvent.KEYCODE_MENU -> MenuModel.Btn.START
            else -> return false
        }
        if (e.action == KeyEvent.ACTION_DOWN) model.press(b)
        return true
    }

    private var lastX = 0
    private var lastY = 0

    fun handleMotion(e: MotionEvent): Boolean {
        if (e.source and InputDevice.SOURCE_JOYSTICK != InputDevice.SOURCE_JOYSTICK) return false
        fun dir(hat: Float, stick: Float): Int {
            val v = if (abs(hat) > 0.5f) hat else if (abs(stick) > 0.6f) stick else 0f
            return if (v < 0f) -1 else if (v > 0f) 1 else 0
        }
        val y = dir(e.getAxisValue(MotionEvent.AXIS_HAT_Y), e.getAxisValue(MotionEvent.AXIS_Y))
        val x = dir(e.getAxisValue(MotionEvent.AXIS_HAT_X), e.getAxisValue(MotionEvent.AXIS_X))
        if (y != lastY && y != 0) model.press(if (y < 0) MenuModel.Btn.UP else MenuModel.Btn.DOWN)
        if (x != lastX && x != 0) model.press(if (x < 0) MenuModel.Btn.LEFT else MenuModel.Btn.RIGHT)
        lastX = x
        lastY = y
        return true
    }

    /** Compose needs a lifecycle; the engine's activity is a plain SDL one. */
    private class OverlayOwner : LifecycleOwner, SavedStateRegistryOwner {
        private val registry = LifecycleRegistry(this)
        private val saved = SavedStateRegistryController.create(this)
        override val lifecycle: Lifecycle get() = registry
        override val savedStateRegistry: SavedStateRegistry get() = saved.savedStateRegistry
        init {
            saved.performRestore(null)
            registry.currentState = Lifecycle.State.RESUMED
        }
    }
}

// ============================================================== the model
class MenuModel(private val onCommand: (String) -> Unit, private val sfx: (Sfx.Kind) -> Unit) {
    enum class Btn { UP, DOWN, LEFT, RIGHT, A, B, Y, L, R, START }

    var state by mutableStateOf<GameMenu.State?>(null)
    var tab by mutableIntStateOf(0)
    var party by mutableIntStateOf(0)
    var swapFrom by mutableStateOf<Int?>(null)
    var pocket by mutableIntStateOf(0)
    var item by mutableIntStateOf(0)
    var more by mutableIntStateOf(0)
    var action by mutableStateOf<Int?>(null)
    var pcCol by mutableIntStateOf(1)
    var pcRow by mutableIntStateOf(0)
    var held by mutableStateOf<Pair<Int, Int>?>(null)
    var heldMon by mutableStateOf<GameMenu.Mon?>(null)
    var waiting by mutableStateOf(false)
    var toast by mutableStateOf<String?>(null)
    var toastSeq by mutableIntStateOf(0)

    fun tabs(): List<String> {
        val s = state ?: return emptyList()
        return when {
            s.pc -> emptyList()
            s.rmxp -> listOf("Party", "Items", "Save", "More")
            else -> listOf("Party", "Bag", "Trainer", "Save", "More")
        }
    }
    fun tabName() = tabs().getOrNull(tab) ?: ""

    fun moreEntries(): List<GameMenu.Entry> {
        val s = state ?: return emptyList()
        return s.more + GameMenu.Entry("game_menu", "The game's own menu")
    }

    fun update(s: GameMenu.State) {
        state = s
        waiting = false
        tab = tab.coerceIn(0, (tabs().size - 1).coerceAtLeast(0))
        val n = if (s.rmxp) s.actors.size else s.party.size
        party = party.coerceIn(0, (n - 1).coerceAtLeast(0))
        pocket = pocket.coerceIn(0, (s.pockets.size - 1).coerceAtLeast(0))
        item = item.coerceIn(0, ((s.pockets.getOrNull(pocket)?.items?.size ?: 1) - 1).coerceAtLeast(0))
        more = more.coerceIn(0, (moreEntries().size - 1).coerceAtLeast(0))
        s.msg?.let { say(it) }
    }

    fun reset() {
        state = null
        swapFrom = null; action = null; held = null; heldMon = null; waiting = false
    }

    fun say(m: String) { toast = m; toastSeq++ }

    private fun send(cmd: String) {
        if (waiting) return
        waiting = true
        sfx(Sfx.Kind.SELECT)
        onCommand(cmd)
    }

    private fun moved() = sfx(Sfx.Kind.MOVE)

    private fun gameScreen(vararg ids: String) {
        val e = state?.more?.firstOrNull { it.id in ids }
        if (e != null) send(if (state?.rmxp == true) "rmxp:${e.id}:0" else "more:${e.id}") else say("This game has no such screen")
    }

    fun press(b: Btn) {
        val s = state ?: return
        if (waiting) return
        if (s.pc) return pressPc(b, s)
        when (b) {
            Btn.START -> { sfx(Sfx.Kind.BACK); send("close"); return }
            Btn.L, Btn.R -> {
                val n = tabs().size
                if (n > 0) { tab = (tab + (if (b == Btn.R) 1 else -1) + n) % n; swapFrom = null; action = null; moved() }
                return
            }
            Btn.B -> {
                when {
                    swapFrom != null -> { swapFrom = null; sfx(Sfx.Kind.BACK) }
                    action != null -> { action = null; sfx(Sfx.Kind.BACK) }
                    else -> { sfx(Sfx.Kind.BACK); waiting = false; send("close") }
                }
                return
            }
            else -> {}
        }
        when (tabName()) {
            "Party" -> pressParty(b, s)
            "Bag", "Items" -> pressBag(b, s)
            "Trainer" -> if (b == Btn.Y) gameScreen("h:trainer_card", "card")
            "Save" -> if (b == Btn.A) {
                if (!s.saveAllowed) say("Saving isn't allowed right now")
                else send(if (s.rmxp) "rmxp:save:0" else "save")
            }
            "More" -> {
                val list = moreEntries()
                when (b) {
                    Btn.UP -> if (more > 0) { more--; moved() }
                    Btn.DOWN -> if (more < list.size - 1) { more++; moved() }
                    Btn.A -> list.getOrNull(more)?.let { e ->
                        send(when {
                            e.id == "game_menu" -> "game_menu"
                            s.rmxp -> "rmxp:${e.id}:0"
                            else -> "more:${e.id}"
                        })
                    }
                    else -> {}
                }
            }
        }
    }

    private fun gridMove(b: Btn, n: Int) {
        val before = party
        when (b) {
            Btn.UP -> if (party - 2 >= 0) party -= 2
            Btn.DOWN -> if (party + 2 < n) party += 2
            Btn.LEFT -> if (party % 2 == 1) party -= 1
            Btn.RIGHT -> if (party % 2 == 0 && party + 1 < n) party += 1
            else -> {}
        }
        if (party != before) moved()
    }

    private fun pressParty(b: Btn, s: GameMenu.State) {
        if (s.rmxp) {
            val a = action
            if (a != null) {
                when (b) {
                    Btn.LEFT -> if (a > 0) { action = a - 1; moved() }
                    Btn.RIGHT -> if (a < 2) { action = a + 1; moved() }
                    Btn.A -> send("rmxp:${listOf("status", "skill", "equip")[a]}:$party")
                    else -> {}
                }
                return
            }
            if (b == Btn.A && s.actors.isNotEmpty()) { action = 0; sfx(Sfx.Kind.SELECT) } else gridMove(b, s.actors.size)
            return
        }
        when (b) {
            Btn.A -> {
                val f = swapFrom
                when {
                    s.party.size < 2 -> say("Only one in the party")
                    f == null -> { swapFrom = party; sfx(Sfx.Kind.SELECT) }
                    f == party -> { swapFrom = null; sfx(Sfx.Kind.BACK) }
                    else -> { swapFrom = null; send("swap:$f:$party") }
                }
            }
            Btn.Y -> gameScreen("h:pokemon", "h:party", "party")
            else -> gridMove(b, s.party.size)
        }
    }

    private fun pressBag(b: Btn, s: GameMenu.State) {
        val p = s.pockets.getOrNull(pocket)
        when (b) {
            Btn.UP -> if (item > 0) { item--; moved() }
            Btn.DOWN -> if (p != null && item < p.items.size - 1) { item++; moved() }
            Btn.LEFT -> if (pocket > 0) { pocket--; item = 0; moved() }
            Btn.RIGHT -> if (pocket < s.pockets.size - 1) { pocket++; item = 0; moved() }
            Btn.A -> {
                val it = p?.items?.getOrNull(item) ?: return
                when {
                    s.rmxp -> send("rmxp:item:0")
                    it.use -> send("use:${p.i}:${it.i}")
                    else -> say("${it.name} can't be used from here")
                }
            }
            Btn.Y -> if (!s.rmxp) gameScreen("h:bag", "bag")
            else -> {}
        }
    }

    // PC: column 0 is the party (6 rows), columns 1-6 the box (5 rows)
    fun pcAt(s: GameMenu.State, col: Int, row: Int): GameMenu.Mon? =
        if (col == 0) s.party.getOrNull(row) else s.boxes?.slots?.getOrNull(row * 6 + col - 1)

    private fun pressPc(b: Btn, s: GameMenu.State) {
        val bx = s.boxes ?: return
        val rows = if (pcCol == 0) 6 else 5
        when (b) {
            Btn.UP -> if (pcRow > 0) { pcRow--; moved() }
            Btn.DOWN -> if (pcRow < rows - 1) { pcRow++; moved() }
            Btn.LEFT -> if (pcCol > 0) { pcCol--; if (pcCol == 0) pcRow = pcRow.coerceAtMost(5); moved() }
            Btn.RIGHT -> if (pcCol < 6) { pcCol++; pcRow = pcRow.coerceAtMost(4); moved() }
            Btn.L, Btn.R -> if (bx.count > 1) send("box:${(bx.current + (if (b == Btn.R) 1 else -1) + bx.count) % bx.count}")
            Btn.A -> {
                val loc = if (pcCol == 0) -1 to pcRow else bx.current to (pcRow * 6 + pcCol - 1)
                val h = held
                if (h == null) {
                    val m = pcAt(s, pcCol, pcRow) ?: return
                    held = loc; heldMon = m; sfx(Sfx.Kind.SELECT)
                } else {
                    held = null; heldMon = null
                    if (h == loc) { sfx(Sfx.Kind.BACK); return }
                    val target = if (loc.first == -1 && s.party.getOrNull(loc.second) == null) -1 else loc.second
                    send("pcmove:${h.first}:${h.second}:${loc.first}:$target")
                }
            }
            Btn.B, Btn.START -> if (held != null) { held = null; heldMon = null; sfx(Sfx.Kind.BACK) } else { sfx(Sfx.Kind.BACK); send("close") }
            Btn.Y -> {}
        }
    }
}

// ============================================================== drawing
private val Ink = Color(0xFFF3F5FB)
private val Mist = Color(0xFF9CA6C2)
private val Faint = Color(0xFF5D6787)
private val Panel = RoundedCornerShape(22.dp)
private val Chip = RoundedCornerShape(50)
private val Cell = RoundedCornerShape(14.dp)

private fun Modifier.glassy(shape: Shape, strong: Boolean = false): Modifier = this
    .clip(shape)
    .background(if (strong) Color(0x2EFFFFFF) else Color(0x17FFFFFF))
    .background(Brush.verticalGradient(0f to Color(0x14FFFFFF), 0.5f to Color.Transparent))
    .border(1.dp, Brush.verticalGradient(listOf(Color(0x40FFFFFF), Color(0x0AFFFFFF))), shape)

private fun Modifier.selected(on: Boolean, accent: Color, shape: Shape): Modifier =
    if (!on) this else this
        .border(2.dp, Brush.horizontalGradient(listOf(accent, accent.copy(alpha = 0.55f))), shape)
        .background(accent.copy(alpha = 0.16f), shape)

private fun Modifier.tap(f: () -> Unit): Modifier =
    this.clickable(interactionSource = MutableInteractionSource(), indication = null, onClick = f)

@Composable
private fun T(text: String, size: TextUnit = 14.sp, color: Color = Ink, weight: FontWeight = FontWeight.Medium,
              modifier: Modifier = Modifier, lines: Int = 1) =
    Text(text, modifier = modifier, color = color, fontSize = size, fontFamily = Poppins, fontWeight = weight,
        maxLines = lines, overflow = TextOverflow.Ellipsis, lineHeight = (size.value * 1.25f).sp)

@Composable
private fun Pic(path: String?, size: Dp, modifier: Modifier = Modifier) {
    val img = remember(path) { GameMenu.image(path) }
    if (img != null) {
        Image(img, null, modifier.size(size), contentScale = ContentScale.Fit, filterQuality = FilterQuality.None)
    } else Spacer(modifier.size(size))
}

@Composable
private fun Bar(value: Float, color: Color, modifier: Modifier = Modifier, height: Dp = 6.dp) {
    val v by animateFloatAsState(value.coerceIn(0f, 1f), tween(260), label = "bar")
    Box(modifier.height(height).clip(Chip).background(Color(0x22FFFFFF))) {
        Box(Modifier.fillMaxWidth(v).fillMaxHeight().clip(Chip).background(Brush.horizontalGradient(listOf(color, color.copy(alpha = 0.75f)))))
    }
}

private fun hpColor(f: Float) = when {
    f > 0.5f -> Color(0xFF4BE08F)
    f > 0.2f -> Color(0xFFF7C948)
    else -> Color(0xFFFF4D6D)
}

@Composable
private fun TypeChip(t: GameMenu.Type) {
    Box(Modifier.clip(Chip).background(Color(GameMenu.typeColor(t.id))).padding(horizontal = 10.dp, vertical = 2.dp)) {
        T(t.name, 11.sp, Color.White, FontWeight.SemiBold)
    }
}

@Composable
private fun SmallChip(text: String, color: Color) {
    Box(Modifier.clip(Chip).background(color).padding(horizontal = 7.dp, vertical = 1.dp)) {
        T(text, 10.sp, Color.White, FontWeight.Bold)
    }
}

private fun playtime(sec: Long) = "%d:%02d".format(sec / 3600, (sec / 60) % 60)

@Composable
fun MenuRoot(m: MenuModel, accent: Color) {
    val s = m.state ?: return
    Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0xC0070B17), Color(0xE0070B17))))) {
        Column(Modifier.fillMaxSize().padding(horizontal = 22.dp, vertical = 14.dp)) {
            TopBar(m, s, accent)
            Spacer(Modifier.height(12.dp))
            Box(Modifier.weight(1f).fillMaxWidth()) {
                when {
                    s.pc -> PcScreen(m, s, accent)
                    else -> when (m.tabName()) {
                        "Party" -> if (s.rmxp) ActorsTab(m, s, accent) else PartyTab(m, s, accent)
                        "Bag", "Items" -> BagTab(m, s, accent)
                        "Trainer" -> TrainerTab(s, accent)
                        "Save" -> SaveTab(m, s, accent)
                        "More" -> MoreTab(m, accent)
                    }
                }
            }
            Spacer(Modifier.height(8.dp))
            Footer(m, s)
        }
        Toast(m)
    }
}

@Composable
private fun TopBar(m: MenuModel, s: GameMenu.State, accent: Color) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        if (s.pc) {
            T("PC Boxes", 22.sp, weight = FontWeight.Bold)
        } else {
            T("L", 12.sp, Faint, FontWeight.Bold, Modifier.padding(end = 8.dp))
            m.tabs().forEachIndexed { i, name ->
                val on = i == m.tab
                Box(
                    Modifier.padding(end = 8.dp).clip(Chip)
                        .then(if (on) Modifier.background(Brush.horizontalGradient(listOf(accent, accent.copy(alpha = 0.7f)))) else Modifier.glassy(Chip))
                        .tap { m.tab = i; m.swapFrom = null; m.action = null }
                        .padding(horizontal = 18.dp, vertical = 7.dp)
                ) { T(name, 15.sp, if (on) Color.White else Mist, if (on) FontWeight.Bold else FontWeight.Medium) }
            }
            T("R", 12.sp, Faint, FontWeight.Bold)
        }
        Spacer(Modifier.weight(1f))
        val t = s.trainer
        if (t.map.isNotBlank()) InfoChip(t.map)
        InfoChip(if (s.rmxp) "${t.money} G" else "₽ ${"%,d".format(t.money)}")
        InfoChip("⏱ ${playtime(t.time)}")
    }
}

@Composable
private fun InfoChip(text: String) {
    Box(Modifier.padding(start = 8.dp).glassy(Chip).padding(horizontal = 14.dp, vertical = 6.dp)) { T(text, 13.sp, Mist) }
}

@Composable
private fun Footer(m: MenuModel, s: GameMenu.State) {
    val hint = when {
        s.pc -> if (m.held != null) "A put down · B cancel · L/R box" else "A pick up · L/R box · B close"
        m.tabName() == "Party" && s.rmxp -> if (m.action != null) "◀ ▶ choose · A open · B back" else "A choose · L/R tabs · B close"
        m.tabName() == "Party" -> if (m.swapFrom != null) "A move here · B cancel" else "A move · Y the game's party screen · L/R tabs · B close"
        m.tabName() == "Bag" -> "A use · ◀ ▶ pocket · Y the game's bag · B close"
        m.tabName() == "Items" -> "A the game's item screen · ◀ ▶ list · B close"
        m.tabName() == "Trainer" -> "Y the game's trainer card · L/R tabs · B close"
        m.tabName() == "Save" -> "A save · L/R tabs · B close"
        else -> "A open · L/R tabs · B close"
    }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        T("YAMI", 11.sp, Faint, FontWeight.Bold)
        Spacer(Modifier.width(12.dp))
        T(hint, 12.sp, Faint)
        Spacer(Modifier.weight(1f))
        if (m.waiting) T("…", 14.sp, Mist)
    }
}

@Composable
private fun BoxScope.Toast(m: MenuModel) {
    var shown by remember { mutableStateOf(false) }
    LaunchedEffect(m.toastSeq) {
        if (m.toast != null) { shown = true; kotlinx.coroutines.delay(2200); shown = false }
    }
    AnimatedVisibility(shown, Modifier.align(Alignment.BottomCenter).padding(bottom = 44.dp), enter = fadeIn(), exit = fadeOut()) {
        Box(Modifier.glassy(Chip, strong = true).background(Color(0xCC111A30), Chip).padding(horizontal = 22.dp, vertical = 10.dp)) {
            T(m.toast ?: "", 14.sp)
        }
    }
}

// -------------------------------------------------------------- party
@Composable
private fun PartyTab(m: MenuModel, s: GameMenu.State, accent: Color) {
    Row(Modifier.fillMaxSize()) {
        Column(Modifier.weight(1f).fillMaxHeight(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            for (r in 0 until 3) Row(Modifier.weight(1f).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                for (c in 0 until 2) {
                    val i = r * 2 + c
                    val mon = s.party.getOrNull(i)
                    Box(Modifier.weight(1f).fillMaxHeight()) {
                        if (mon != null) MonCard(mon, i == m.party, i == m.swapFrom, accent) {
                            if (m.party == i) m.press(MenuModel.Btn.A) else { m.party = i }
                        } else Box(Modifier.fillMaxSize().glassy(Cell).background(Color(0x08000000)))
                    }
                }
            }
        }
        Spacer(Modifier.width(14.dp))
        Box(Modifier.weight(1.08f).fillMaxHeight()) {
            s.party.getOrNull(m.party)?.let { MonSummary(it, accent) }
        }
    }
}

@Composable
private fun MonCard(p: GameMenu.Mon, on: Boolean, moving: Boolean, accent: Color, onTap: () -> Unit) {
    val f = p.hp.toFloat() / p.maxHp
    Row(
        Modifier.fillMaxSize().glassy(Cell, strong = on).selected(on, accent, Cell)
            .then(if (moving) Modifier.border(2.dp, Color(0xFFF7C948), Cell) else Modifier)
            .tap(onTap).padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(56.dp).clip(RoundedCornerShape(16.dp)).background(Color(0x14FFFFFF)), contentAlignment = Alignment.Center) {
            Pic(p.icon, 54.dp)
        }
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                T(p.name, 15.sp, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f, fill = false))
                if (p.shiny) T(" ✦", 12.sp, Color(0xFFF7C948))
                gender(p.gender)?.let { (g, c) -> T(" $g", 13.sp, c) }
            }
            if (p.egg) T("Egg", 12.sp, Mist) else {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    T("Lv ${p.level}", 12.sp, Mist)
                    Spacer(Modifier.width(6.dp))
                    GameMenu.statusLabel(if (p.hp == 0) "FNT" else p.status)?.let { (l, c) ->
                        SmallChip(if (p.hp == 0) "FNT" else l, if (p.hp == 0) Color(0xFFFF4D6D) else Color(c))
                    }
                    Spacer(Modifier.weight(1f))
                    T("${p.hp}/${p.maxHp}", 11.sp, Mist)
                }
                Spacer(Modifier.height(3.dp))
                Bar(f, hpColor(f), Modifier.fillMaxWidth())
            }
        }
        p.item?.let { Spacer(Modifier.width(6.dp)); Pic(it.icon, 22.dp) }
    }
}

private fun gender(g: Int): Pair<String, Color>? = when (g) {
    0 -> "♂" to Color(0xFF6CB4FF)
    1 -> "♀" to Color(0xFFFF7AB0)
    else -> null
}

@Composable
private fun MonSummary(p: GameMenu.Mon, accent: Color, compact: Boolean = false) {
    Column(Modifier.fillMaxSize().glassy(Panel).padding(16.dp).verticalScroll(rememberScrollState())) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(if (compact) 72.dp else 104.dp).clip(RoundedCornerShape(20.dp))
                .background(Brush.radialGradient(listOf(accent.copy(alpha = 0.28f), Color.Transparent))),
                contentAlignment = Alignment.Center) {
                Pic(p.front ?: p.icon, if (compact) 68.dp else 100.dp)
            }
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    T(p.name, 20.sp, weight = FontWeight.Bold, modifier = Modifier.weight(1f, fill = false))
                    gender(p.gender)?.let { (g, c) -> T(" $g", 16.sp, c) }
                    if (p.shiny) T(" ✦", 14.sp, Color(0xFFF7C948))
                }
                if (!p.egg) {
                    T("${p.species} · Lv ${p.level}", 13.sp, Mist)
                    Spacer(Modifier.height(5.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) { p.types.forEach { TypeChip(it) } }
                }
            }
        }
        if (p.egg) { Spacer(Modifier.height(12.dp)); T("It's an Egg. It seems to move now and then.", 13.sp, Mist, lines = 3); return@Column }
        Spacer(Modifier.height(12.dp))
        val info = listOfNotNull(p.ability?.let { "Ability" to it }, p.nature?.let { "Nature" to it },
            p.item?.let { "Item" to it.name }, p.ot?.let { "OT" to it })
        info.chunked(2).forEach { row ->
            Row(Modifier.fillMaxWidth().padding(vertical = 2.dp)) {
                row.forEach { (k, v) ->
                    Row(Modifier.weight(1f)) { T("$k ", 12.sp, Faint); T(v, 12.sp, Ink) }
                }
                if (row.size == 1) Spacer(Modifier.weight(1f))
            }
        }
        p.stats?.let { st ->
            Spacer(Modifier.height(10.dp))
            val names = listOf("HP", "Attack", "Defense", "Sp. Atk", "Sp. Def", "Speed")
            val top = (st.maxOrNull() ?: 1).coerceAtLeast(1)
            st.forEachIndexed { i, v ->
                Row(Modifier.fillMaxWidth().padding(vertical = 1.dp), verticalAlignment = Alignment.CenterVertically) {
                    T(names.getOrElse(i) { "" }, 11.sp, Mist, modifier = Modifier.width(62.dp))
                    T(if (i == 0) "${p.hp}/$v" else "$v", 11.sp, Ink, FontWeight.SemiBold, Modifier.width(58.dp))
                    Bar(v.toFloat() / top, accent, Modifier.weight(1f), 5.dp)
                }
            }
        }
        if (p.exp != null && p.next != null && p.next > 0) {
            Spacer(Modifier.height(6.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                T("To next Lv", 11.sp, Faint, modifier = Modifier.width(62.dp))
                T("${(p.next - p.exp).coerceAtLeast(0)}", 11.sp, Mist)
            }
        }
        if (p.moves.isNotEmpty()) {
            Spacer(Modifier.height(10.dp))
            p.moves.chunked(2).forEach { row ->
                Row(Modifier.fillMaxWidth().padding(vertical = 3.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    row.forEach { mv -> MoveCell(mv, Modifier.weight(1f)) }
                    if (row.size == 1) Spacer(Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
private fun MoveCell(mv: GameMenu.Move, modifier: Modifier) {
    val c = Color(GameMenu.typeColor(mv.type?.id ?: ""))
    Row(modifier.clip(RoundedCornerShape(12.dp)).background(c.copy(alpha = 0.22f))
        .border(1.dp, c.copy(alpha = 0.6f), RoundedCornerShape(12.dp)).padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            T(mv.name, 13.sp, weight = FontWeight.SemiBold)
            mv.type?.let { T(it.name, 10.sp, Mist) }
        }
        T("${mv.pp}/${mv.maxPp}", 11.sp, Mist)
    }
}

// -------------------------------------------------------------- RPG Maker XP party
@Composable
private fun ActorsTab(m: MenuModel, s: GameMenu.State, accent: Color) {
    Row(Modifier.fillMaxSize()) {
        Column(Modifier.weight(1f).fillMaxHeight(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            val rows = ((s.actors.size + 1) / 2).coerceAtLeast(1).coerceAtMost(4)
            for (r in 0 until maxOf(rows, 2)) Row(Modifier.weight(1f).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                for (c in 0 until 2) {
                    val i = r * 2 + c
                    val a = s.actors.getOrNull(i)
                    Box(Modifier.weight(1f).fillMaxHeight()) {
                        if (a != null) ActorCard(a, i == m.party, accent) { if (m.party == i) m.press(MenuModel.Btn.A) else { m.party = i; m.action = null } }
                    }
                }
            }
        }
        Spacer(Modifier.width(14.dp))
        Box(Modifier.weight(1.08f).fillMaxHeight()) {
            s.actors.getOrNull(m.party)?.let { ActorSummary(it, m, accent) }
        }
    }
}

@Composable
private fun ActorCard(a: GameMenu.Actor, on: Boolean, accent: Color, onTap: () -> Unit) {
    Row(Modifier.fillMaxSize().glassy(Cell, strong = on).selected(on, accent, Cell).tap(onTap).padding(10.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Pic(a.icon, 52.dp)
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            T(a.name, 15.sp, weight = FontWeight.SemiBold)
            T("${a.cls} · Lv ${a.level}", 12.sp, Mist)
            Spacer(Modifier.height(3.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                T("HP", 10.sp, Faint, modifier = Modifier.width(22.dp))
                Bar(a.hp.toFloat() / a.maxHp, hpColor(a.hp.toFloat() / a.maxHp), Modifier.weight(1f))
                T(" ${a.hp}/${a.maxHp}", 10.sp, Mist)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                T("SP", 10.sp, Faint, modifier = Modifier.width(22.dp))
                Bar(if (a.maxSp > 0) a.sp.toFloat() / a.maxSp else 0f, Color(0xFF4DA3FF), Modifier.weight(1f))
                T(" ${a.sp}/${a.maxSp}", 10.sp, Mist)
            }
        }
    }
}

@Composable
private fun ActorSummary(a: GameMenu.Actor, m: MenuModel, accent: Color) {
    Column(Modifier.fillMaxSize().glassy(Panel).padding(16.dp)) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Pic(a.front ?: a.icon, 96.dp)
                Spacer(Modifier.width(12.dp))
                Column {
                    T(a.name, 20.sp, weight = FontWeight.Bold)
                    T("${a.cls} · Lv ${a.level}", 13.sp, Mist)
                    T("Next level: ${a.next}", 12.sp, Faint)
                    if (a.states.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) { a.states.forEach { SmallChip(it, Color(0xFFA33EA1)) } }
                }
            }
            Spacer(Modifier.height(10.dp))
            val names = listOf("Attack", "Phys. Def", "Mag. Def", "Strength", "Dexterity", "Agility", "Intellect")
            val top = (a.stats.maxOrNull() ?: 1).coerceAtLeast(1)
            a.stats.forEachIndexed { i, v ->
                Row(Modifier.fillMaxWidth().padding(vertical = 1.dp), verticalAlignment = Alignment.CenterVertically) {
                    T(names.getOrElse(i) { "" }, 11.sp, Mist, modifier = Modifier.width(74.dp))
                    T("$v", 11.sp, Ink, FontWeight.SemiBold, Modifier.width(40.dp))
                    Bar(v.toFloat() / top, accent, Modifier.weight(1f), 5.dp)
                }
            }
            Spacer(Modifier.height(8.dp))
            a.equips.filterNotNull().forEach { e ->
                Row(verticalAlignment = Alignment.CenterVertically) { Pic(e.icon, 20.dp); Spacer(Modifier.width(6.dp)); T(e.name, 12.sp) }
            }
            if (a.skills.isNotEmpty()) {
                Spacer(Modifier.height(8.dp))
                T(a.skills.joinToString(" · ") { "${it.name} (${it.sp})" }, 12.sp, Mist, lines = 4)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 8.dp)) {
            listOf("Status", "Skills", "Equipment").forEachIndexed { i, n ->
                val on = m.action == i
                Box(Modifier.clip(Chip)
                    .then(if (on) Modifier.background(Brush.horizontalGradient(listOf(accent, accent.copy(alpha = 0.7f)))) else Modifier.glassy(Chip))
                    .tap { m.action = i; m.press(MenuModel.Btn.A) }
                    .padding(horizontal = 16.dp, vertical = 7.dp)) { T(n, 13.sp, if (on) Color.White else Mist) }
            }
        }
    }
}

// -------------------------------------------------------------- bag
@Composable
private fun BagTab(m: MenuModel, s: GameMenu.State, accent: Color) {
    Row(Modifier.fillMaxSize()) {
        Column(Modifier.width(170.dp).fillMaxHeight().glassy(Panel).padding(8.dp)) {
            s.pockets.forEachIndexed { i, p ->
                val on = i == m.pocket
                Row(Modifier.fillMaxWidth().padding(vertical = 2.dp).clip(Cell).selected(on, accent, Cell)
                    .tap { m.pocket = i; m.item = 0 }.padding(horizontal = 12.dp, vertical = 9.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    T(p.name, 14.sp, if (on) Ink else Mist, if (on) FontWeight.SemiBold else FontWeight.Medium, Modifier.weight(1f))
                    T("${p.items.size}", 11.sp, Faint)
                }
            }
        }
        Spacer(Modifier.width(12.dp))
        val pocket = s.pockets.getOrNull(m.pocket)
        val items = pocket?.items ?: emptyList()
        val list = rememberLazyListState()
        LaunchedEffect(m.item, m.pocket) { if (items.isNotEmpty()) list.animateScrollToItem((m.item - 3).coerceAtLeast(0)) }
        Box(Modifier.weight(1f).fillMaxHeight().glassy(Panel).padding(8.dp)) {
            if (items.isEmpty()) T("Nothing here", 14.sp, Faint, modifier = Modifier.align(Alignment.Center))
            LazyColumn(state = list, modifier = Modifier.fillMaxSize()) {
                itemsIndexed(items) { i, it ->
                    val on = i == m.item
                    Row(Modifier.fillMaxWidth().padding(vertical = 2.dp).clip(Cell).selected(on, accent, Cell)
                        .tap { if (m.item == i) m.press(MenuModel.Btn.A) else { m.item = i } }
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Pic(it.icon, 30.dp)
                        Spacer(Modifier.width(10.dp))
                        T(it.name, 14.sp, if (it.use || s.rmxp) Ink else Mist, modifier = Modifier.weight(1f))
                        T("×${it.qty}", 13.sp, Mist)
                    }
                }
            }
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.width(250.dp).fillMaxHeight().glassy(Panel).padding(16.dp)) {
            items.getOrNull(m.item)?.let { it ->
                Box(Modifier.size(84.dp).clip(RoundedCornerShape(20.dp)).background(Brush.radialGradient(listOf(accent.copy(alpha = 0.25f), Color.Transparent))),
                    contentAlignment = Alignment.Center) { Pic(it.icon, 56.dp) }
                Spacer(Modifier.height(10.dp))
                T(it.name, 17.sp, weight = FontWeight.Bold, lines = 2)
                T("In bag: ${it.qty}", 12.sp, Mist)
                Spacer(Modifier.height(8.dp))
                T(it.desc, 13.sp, Mist, lines = 8)
            }
        }
    }
}

// -------------------------------------------------------------- trainer
@Composable
private fun TrainerTab(s: GameMenu.State, accent: Color) {
    val t = s.trainer
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Row(Modifier.fillMaxWidth(0.78f).glassy(Panel, strong = true)
            .background(Brush.linearGradient(listOf(accent.copy(alpha = 0.22f), Color.Transparent)), Panel)
            .padding(22.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(150.dp).clip(RoundedCornerShape(26.dp)).background(Color(0x14FFFFFF)), contentAlignment = Alignment.Center) {
                Pic(t.sprite, 140.dp)
            }
            Spacer(Modifier.width(22.dp))
            Column(Modifier.weight(1f)) {
                T("TRAINER CARD", 11.sp, accent, FontWeight.Bold)
                T(t.name, 26.sp, weight = FontWeight.Bold)
                Spacer(Modifier.height(10.dp))
                val rows = listOfNotNull(
                    t.id?.let { "ID No." to it },
                    "Money" to "₽ ${"%,d".format(t.money)}",
                    t.badges?.let { "Badges" to "$it" },
                    if (t.dex && t.seen != null) "Pokédex" to "${t.owned ?: 0} caught · ${t.seen} seen" else null,
                    "Time" to playtime(t.time),
                    t.start?.let { "Started" to it },
                )
                rows.forEach { (k, v) ->
                    Row(Modifier.fillMaxWidth().padding(vertical = 3.dp)) {
                        T(k, 14.sp, Mist, modifier = Modifier.width(110.dp))
                        T(v, 14.sp, Ink, FontWeight.SemiBold)
                    }
                }
            }
        }
    }
}

// -------------------------------------------------------------- save / more
@Composable
private fun SaveTab(m: MenuModel, s: GameMenu.State, accent: Color) {
    val t = s.trainer
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Column(Modifier.fillMaxWidth(0.55f).glassy(Panel).padding(22.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            T("Save the game", 22.sp, weight = FontWeight.Bold)
            Spacer(Modifier.height(6.dp))
            T(listOf(t.map, playtime(t.time), t.badges?.let { "$it badges" }, if (!s.rmxp && s.party.isNotEmpty()) "${s.party.size} Pokémon" else null)
                .filterNotNull().filter { it.isNotBlank() }.joinToString(" · "), 13.sp, Mist)
            Spacer(Modifier.height(16.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) { s.party.take(6).forEach { Pic(it.icon, 44.dp) } }
            Spacer(Modifier.height(16.dp))
            Box(Modifier.clip(Chip)
                .background(if (s.saveAllowed) Brush.horizontalGradient(listOf(accent, accent.copy(alpha = 0.7f))) else Brush.horizontalGradient(listOf(Color(0x22FFFFFF), Color(0x22FFFFFF))))
                .tap { m.press(MenuModel.Btn.A) }.padding(horizontal = 34.dp, vertical = 11.dp)) {
                T(if (s.saveAllowed) "Save  (A)" else "Can't save here", 15.sp, Color.White, FontWeight.Bold)
            }
            Spacer(Modifier.height(8.dp))
            T("The game's own save, in its usual file", 11.sp, Faint)
        }
    }
}

@Composable
private fun MoreTab(m: MenuModel, accent: Color) {
    val list = m.moreEntries()
    val state = rememberLazyListState()
    LaunchedEffect(m.more) { if (list.isNotEmpty()) state.animateScrollToItem((m.more - 3).coerceAtLeast(0)) }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(state = state, modifier = Modifier.fillMaxWidth(0.6f).fillMaxHeight().glassy(Panel).padding(10.dp)) {
            itemsIndexed(list) { i, e ->
                val on = i == m.more
                Row(Modifier.fillMaxWidth().padding(vertical = 2.dp).clip(Cell).selected(on, accent, Cell)
                    .tap { if (m.more == i) m.press(MenuModel.Btn.A) else { m.more = i } }
                    .padding(horizontal = 16.dp, vertical = 11.dp)) {
                    T(e.name, 16.sp, if (e.id == "game_menu") Mist else Ink, if (on) FontWeight.SemiBold else FontWeight.Medium)
                }
            }
        }
    }
}

// -------------------------------------------------------------- PC boxes
@Composable
private fun PcScreen(m: MenuModel, s: GameMenu.State, accent: Color) {
    val bx = s.boxes ?: return
    Row(Modifier.fillMaxSize()) {
        Column(Modifier.width(190.dp).fillMaxHeight().glassy(Panel).padding(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            T("Party", 13.sp, Mist, FontWeight.SemiBold, Modifier.padding(start = 6.dp, top = 2.dp))
            for (r in 0 until 6) {
                val p = s.party.getOrNull(r)
                val on = m.pcCol == 0 && m.pcRow == r
                Row(Modifier.weight(1f).fillMaxWidth().clip(Cell).selected(on, accent, Cell)
                    .then(if (m.held == (-1 to r)) Modifier.border(2.dp, Color(0xFFF7C948), Cell) else Modifier)
                    .tap { m.pcCol = 0; m.pcRow = r; m.press(MenuModel.Btn.A) }
                    .padding(horizontal = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (p != null) {
                        Pic(p.icon, 40.dp)
                        Spacer(Modifier.width(6.dp))
                        Column {
                            T(p.name, 12.sp, weight = FontWeight.SemiBold)
                            if (!p.egg) T("Lv ${p.level}", 10.sp, Mist)
                        }
                    }
                }
            }
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f).fillMaxHeight().glassy(Panel).padding(10.dp)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                T("‹ L", 13.sp, Faint, FontWeight.Bold, Modifier.tap { m.press(MenuModel.Btn.L) }.padding(8.dp))
                Spacer(Modifier.weight(1f))
                T(bx.names.getOrElse(bx.current) { "Box ${bx.current + 1}" }, 18.sp, weight = FontWeight.Bold)
                T("  ${bx.fill.getOrElse(bx.current) { 0 }}/${bx.slots.size}", 12.sp, Mist)
                Spacer(Modifier.weight(1f))
                T("R ›", 13.sp, Faint, FontWeight.Bold, Modifier.tap { m.press(MenuModel.Btn.R) }.padding(8.dp))
            }
            Spacer(Modifier.height(6.dp))
            Column(Modifier.weight(1f).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                for (r in 0 until 5) Row(Modifier.weight(1f).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    for (c in 1..6) {
                        val p = bx.slots.getOrNull(r * 6 + c - 1)
                        val on = m.pcCol == c && m.pcRow == r
                        Box(Modifier.weight(1f).fillMaxHeight().clip(Cell).background(Color(0x10FFFFFF)).selected(on, accent, Cell)
                            .then(if (m.held == (bx.current to r * 6 + c - 1)) Modifier.border(2.dp, Color(0xFFF7C948), Cell) else Modifier)
                            .tap { m.pcCol = c; m.pcRow = r; m.press(MenuModel.Btn.A) },
                            contentAlignment = Alignment.Center) {
                            if (p != null) Pic(p.icon, 46.dp)
                            if (on && m.heldMon != null) Pic(m.heldMon?.icon, 40.dp, Modifier.align(Alignment.TopEnd).padding(2.dp))
                        }
                    }
                }
            }
        }
        Spacer(Modifier.width(12.dp))
        Box(Modifier.width(270.dp).fillMaxHeight()) {
            val p = m.heldMon ?: m.pcAt(s, m.pcCol, m.pcRow)
            if (p != null) MonSummary(p, accent, compact = true)
            else Box(Modifier.fillMaxSize().glassy(Panel), contentAlignment = Alignment.Center) { T("Empty", 14.sp, Faint) }
        }
    }
}
