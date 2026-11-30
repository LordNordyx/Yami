package com.lordnordyx.yami

import android.content.Intent
import android.os.Bundle
import android.view.KeyEvent
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import com.lordnordyx.yami.ui.Sfx
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import com.lordnordyx.yami.ui.LibraryViewModel
import com.lordnordyx.yami.ui.YamiNav
import com.lordnordyx.yami.ui.theme.YamiTheme

class MainActivity : ComponentActivity() {

    companion object {
        /** Sent by the engine process to relaunch a game in a fresh process. */
        const val EXTRA_RELAUNCH = "relaunch"
    }

    private val vm: LibraryViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        immersive()
        handleRelaunch(intent)
        setContent {
            YamiTheme(vm) {
                val s by vm.settings.collectAsState()
                LaunchedEffect(s.uiSounds) { Sfx.enabled = s.uiSounds }
                YamiNav(vm)
            }
        }
    }

    /**
     * Controllers: A selects and B goes back everywhere in the app (the
     * library, settings, sheets, dialogs), whatever the device's own key
     * mapping does with gamepad buttons.
     */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN) when (event.keyCode) {
            KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT,
            KeyEvent.KEYCODE_BUTTON_L1, KeyEvent.KEYCODE_BUTTON_R1 -> Sfx.play(Sfx.Kind.MOVE)
            KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER ->
                if (event.repeatCount == 0) Sfx.play(Sfx.Kind.SELECT)
            KeyEvent.KEYCODE_BUTTON_B, KeyEvent.KEYCODE_BACK -> if (event.repeatCount == 0) Sfx.play(Sfx.Kind.BACK)
        }
        val mapped = when (event.keyCode) {
            KeyEvent.KEYCODE_BUTTON_A -> KeyEvent.KEYCODE_DPAD_CENTER
            KeyEvent.KEYCODE_BUTTON_B -> KeyEvent.KEYCODE_BACK
            else -> return super.dispatchKeyEvent(event)
        }
        return super.dispatchKeyEvent(KeyEvent(event.downTime, event.eventTime, event.action, mapped, event.repeatCount,
            event.metaState, event.deviceId, event.scanCode, event.flags, event.source))
    }

    // ---- left stick -> d-pad, with a steady repeat while it is held
    private val stickHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private var stickDir = 0
    private val stickRepeat = object : Runnable {
        override fun run() {
            if (stickDir == 0) return
            sendDpad(stickDir)
            stickHandler.postDelayed(this, 120)
        }
    }

    private fun sendDpad(code: Int) {
        val t = android.os.SystemClock.uptimeMillis()
        dispatchKeyEvent(KeyEvent(t, t, KeyEvent.ACTION_DOWN, code, 0))
        dispatchKeyEvent(KeyEvent(t, t, KeyEvent.ACTION_UP, code, 0))
    }

    /**
     * The stick moves the selection like the d-pad: one step when pushed,
     * then repeating while held. (The d-pad's hat events are left to
     * Android, which turns them into d-pad keys itself.)
     */
    override fun dispatchGenericMotionEvent(ev: android.view.MotionEvent): Boolean {
        if (ev.isFromSource(android.view.InputDevice.SOURCE_JOYSTICK) && ev.action == android.view.MotionEvent.ACTION_MOVE) {
            val hx = ev.getAxisValue(android.view.MotionEvent.AXIS_HAT_X)
            val hy = ev.getAxisValue(android.view.MotionEvent.AXIS_HAT_Y)
            if (kotlin.math.abs(hx) > 0.5f || kotlin.math.abs(hy) > 0.5f) return super.dispatchGenericMotionEvent(ev)
            val x = ev.getAxisValue(android.view.MotionEvent.AXIS_X)
            val y = ev.getAxisValue(android.view.MotionEvent.AXIS_Y)
            val ax = kotlin.math.abs(x); val ay = kotlin.math.abs(y)
            val dir = when {
                ax >= ay && ax > 0.55f -> if (x > 0) KeyEvent.KEYCODE_DPAD_RIGHT else KeyEvent.KEYCODE_DPAD_LEFT
                ay > 0.55f -> if (y > 0) KeyEvent.KEYCODE_DPAD_DOWN else KeyEvent.KEYCODE_DPAD_UP
                ax < 0.35f && ay < 0.35f -> 0
                else -> stickDir   // in between: keep what it was (no flicker)
            }
            if (dir != stickDir) {
                stickDir = dir
                stickHandler.removeCallbacks(stickRepeat)
                if (dir != 0) { sendDpad(dir); stickHandler.postDelayed(stickRepeat, 380) }
            }
            return true
        }
        return super.dispatchGenericMotionEvent(ev)
    }

    override fun onPause() {
        super.onPause()
        stickDir = 0
        stickHandler.removeCallbacks(stickRepeat)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleRelaunch(intent)
    }

    /** Full screen, like a console's home screen: the launcher has its own clock and battery.
     *  A swipe from the edge shows the system bars for a moment. */
    private fun immersive() {
        androidx.core.view.WindowCompat.getInsetsController(window, window.decorView).apply {
            hide(androidx.core.view.WindowInsetsCompat.Type.systemBars())
            systemBarsBehavior = androidx.core.view.WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) immersive()
    }

    override fun onResume() {
        super.onResume()
        vm.onReturnFromEngine()
    }

    private fun handleRelaunch(i: Intent?) {
        val id = i?.getStringExtra(EXTRA_RELAUNCH) ?: return
        i.removeExtra(EXTRA_RELAUNCH)
        // play() waits for the old engine process to exit before starting a new one.
        vm.play(this, id, skipOptimize = true)
    }
}
