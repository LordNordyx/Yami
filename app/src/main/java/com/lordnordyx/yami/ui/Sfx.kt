package com.lordnordyx.yami.ui

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.sin

/**
 * Menu sounds, the way console home screens have them: a soft tick when the
 * cursor moves, a chime to select, a lower blip for back, a rising sweep when
 * a game starts. All generated here (no sound files): short 8-bit-style tones,
 * quiet, each on its own static AudioTrack so they start instantly.
 */
object Sfx {
    enum class Kind { MOVE, SELECT, BACK, LAUNCH }

    @Volatile var enabled = true
    private const val RATE = 22050
    private val tracks = HashMap<Kind, AudioTrack>()
    private var lastMove = 0L

    fun play(k: Kind) {
        if (!enabled) return
        if (k == Kind.MOVE) {
            val now = System.currentTimeMillis()
            if (now - lastMove < 45) return   // held d-pad: no machine-gun ticks
            lastMove = now
        }
        runCatching {
            val t = synchronized(tracks) { tracks.getOrPut(k) { build(k) } }
            t.stop()
            t.reloadStaticData()
            t.play()
        }
    }

    private fun build(k: Kind): AudioTrack {
        val pcm = when (k) {
            Kind.MOVE -> tone(listOf(1320.0), 0.030, 0.16, square = true)
            Kind.SELECT -> tone(listOf(988.0, 1319.0), 0.055, 0.20, square = true)
            Kind.BACK -> tone(listOf(660.0, 440.0), 0.050, 0.18, square = true)
            Kind.LAUNCH -> sweep(330.0, 1320.0, 0.32, 0.20)
        }
        val t = AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
            .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(RATE)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
            .setTransferMode(AudioTrack.MODE_STATIC)
            .setBufferSizeInBytes(pcm.size * 2)
            .build()
        t.write(pcm, 0, pcm.size)
        return t
    }

    /** Notes played one after another, each [noteSec] long, with a quick decay. */
    private fun tone(notes: List<Double>, noteSec: Double, vol: Double, square: Boolean): ShortArray {
        val per = (RATE * noteSec).toInt()
        val out = ShortArray(per * notes.size)
        notes.forEachIndexed { n, f ->
            for (i in 0 until per) {
                val t = i.toDouble() / RATE
                val s = sin(2 * PI * f * t)
                val wave = if (square) (if (s >= 0) 0.6 else -0.6) + 0.4 * s else s
                val env = exp(-t / (noteSec * 0.45)) * minOf(1.0, i / 40.0)
                out[n * per + i] = (wave * env * vol * Short.MAX_VALUE).toInt().toShort()
            }
        }
        return out
    }

    private fun sweep(f0: Double, f1: Double, sec: Double, vol: Double): ShortArray {
        val n = (RATE * sec).toInt()
        val out = ShortArray(n)
        var phase = 0.0
        for (i in 0 until n) {
            val p = i.toDouble() / n
            val f = f0 * Math.pow(f1 / f0, p)
            phase += 2 * PI * f / RATE
            val s = sin(phase)
            val wave = (if (s >= 0) 0.5 else -0.5) + 0.5 * s
            val env = minOf(1.0, i / 60.0) * (1 - p) * (1 - p * 0.3)
            out[i] = (wave * env * vol * Short.MAX_VALUE).toInt().toShort()
        }
        return out
    }
}
