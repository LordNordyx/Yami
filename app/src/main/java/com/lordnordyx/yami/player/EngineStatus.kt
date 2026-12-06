package com.lordnordyx.yami.player

import android.os.Handler
import android.os.Looper
import java.io.File

/** Polls the small key=value status file the Ruby runtime writes (fps, turbo…). */
class EngineStatus(private val file: File, private val onUpdate: (Map<String, String>) -> Unit) {
    private val handler = Handler(Looper.getMainLooper())
    private var last: String? = null
    /** Faster while something waits on the game (Yami's menus answer within a frame or two). */
    @Volatile var fast = false
    private val tick = object : Runnable {
        override fun run() {
            // compared by content: two writes within the same clock tick are both seen
            val text = runCatching { if (file.exists()) file.readText() else null }.getOrNull()
            if (text != null && text != last) {
                last = text
                val map = text.lines().filter { '=' in it }.associate { it.substringBefore('=') to it.substringAfter('=') }
                onUpdate(map)
            }
            handler.postDelayed(this, if (fast) 50 else 120)
        }
    }
    fun start() { file.delete(); handler.post(tick) }
    fun stop() = handler.removeCallbacks(tick)
}
