package com.lordnordyx.yami.ui

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.MediaStore
import android.util.LruCache

/**
 * The player's own screenshots of a game (in-game menu → Screenshot saves
 * them to Pictures/Yami as "<title>_<time>.png"), used like a front-end's
 * "snaps": the launcher cycles through them and the game page shows them.
 */
object Snaps {
    private val cache = LruCache<String, Bitmap>(12)

    private fun prefix(title: String) = "${title}_".replace(Regex("[^\\w.\\- ]"), "_")

    /** Newest first. Only files Yami wrote are visible to it, which is exactly these. */
    fun list(ctx: Context, title: String, limit: Int = 24): List<Uri> = runCatching {
        val out = ArrayList<Uri>()
        val p = prefix(title).replace("%", "\\%")
        ctx.contentResolver.query(
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
            arrayOf(MediaStore.Images.Media._ID, MediaStore.Images.Media.DISPLAY_NAME),
            "${MediaStore.Images.Media.DISPLAY_NAME} LIKE ? ESCAPE '\\' AND ${MediaStore.Images.Media.RELATIVE_PATH} LIKE ?",
            arrayOf("$p%", "Pictures/Yami%"),
            "${MediaStore.Images.Media.DATE_ADDED} DESC",
        )?.use { c ->
            val id = c.getColumnIndexOrThrow(MediaStore.Images.Media._ID)
            val name = c.getColumnIndexOrThrow(MediaStore.Images.Media.DISPLAY_NAME)
            while (c.moveToNext() && out.size < limit) {
                // the LIKE's "_" matches any character: check the real prefix
                if (c.getString(name)?.startsWith(prefix(title)) == true)
                    out += ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, c.getLong(id))
            }
        }
        out
    }.getOrDefault(emptyList())

    /** Decoded at most [maxW] wide, cached. Call off the main thread. */
    fun load(ctx: Context, uri: Uri, maxW: Int): Bitmap? {
        val key = "$uri@$maxW"
        cache.get(key)?.let { return it }
        return runCatching {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            ctx.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= maxW) sample *= 2
            ctx.contentResolver.openInputStream(uri)?.use {
                BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
            }
        }.getOrNull()?.also { cache.put(key, it) }
    }
}
