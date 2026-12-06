package com.lordnordyx.yami.player

import android.graphics.BitmapFactory
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Yami's menus: what the runtime (yami_menus.rb) reads out of the game - the
 * party, bag, trainer, PC boxes, or an RPG Maker XP party - parsed from its
 * state.json. Every name comes from the game, in the game's language.
 */
object GameMenu {
    data class Type(val id: String, val name: String)
    data class Move(val name: String, val pp: Int, val maxPp: Int, val type: Type?)
    data class Item(val name: String, val icon: String?)
    data class Mon(
        val name: String, val species: String, val level: Int, val hp: Int, val maxHp: Int,
        val egg: Boolean, val shiny: Boolean, val gender: Int, val status: String?,
        val icon: String?, val front: String?, val item: Item?, val types: List<Type>,
        val stats: List<Int>?, val moves: List<Move>, val ability: String?, val nature: String?,
        val exp: Int?, val next: Int?, val ot: String?,
    )
    data class BagItem(val i: Int, val name: String, val qty: Int, val icon: String?, val desc: String, val use: Boolean)
    data class Pocket(val i: Int, val name: String, val items: List<BagItem>)
    data class Skill(val name: String, val sp: Int)
    data class Actor(
        val name: String, val cls: String, val level: Int, val hp: Int, val maxHp: Int, val sp: Int, val maxSp: Int,
        val exp: Int, val next: String, val states: List<String>, val stats: List<Int>, val equips: List<Item?>,
        val skills: List<Skill>, val icon: String?, val front: String?,
    )
    data class Trainer(
        val name: String, val id: String?, val money: Int, val badges: Int?, val time: Long, val start: String?,
        val seen: Int?, val owned: Int?, val dex: Boolean, val sprite: String?, val map: String, val steps: Int?,
    )
    data class Boxes(val count: Int, val current: Int, val names: List<String>, val fill: List<Int>, val slots: List<Mon?>)
    data class Entry(val id: String, val name: String)
    data class State(
        val seq: Int, val kind: String, val flavor: String, val msg: String?, val trainer: Trainer,
        val party: List<Mon>, val actors: List<Actor>, val pockets: List<Pocket>, val more: List<Entry>,
        val saveAllowed: Boolean, val boxes: Boxes?,
    ) {
        val rmxp get() = flavor == "rmxp"
        val pc get() = kind == "pc"
    }

    // ------------------------------------------------------------ parsing
    private fun JSONObject.str(k: String): String? = if (has(k) && !isNull(k)) optString(k) else null
    private fun JSONObject.int(k: String): Int? = if (has(k) && !isNull(k)) optInt(k) else null
    private fun <T> JSONArray?.list(f: (Any?) -> T?): List<T> =
        if (this == null) emptyList() else (0 until length()).mapNotNull { f(if (isNull(it)) null else get(it)) }

    private fun type(o: Any?) = (o as? JSONObject)?.let { Type(it.optString("id"), it.optString("name")) }
    private fun item(o: Any?) = (o as? JSONObject)?.let { Item(it.optString("name"), it.str("icon")) }

    private fun mon(o: Any?): Mon? {
        val j = o as? JSONObject ?: return null
        return Mon(
            name = j.optString("name"), species = j.optString("species"), level = j.optInt("level"),
            hp = j.optInt("hp"), maxHp = j.optInt("maxhp").coerceAtLeast(1), egg = j.optBoolean("egg"),
            shiny = j.optBoolean("shiny"), gender = j.optInt("gender", 2), status = j.str("status"),
            icon = j.str("icon"), front = j.str("front"), item = item(j.opt("item")),
            types = j.optJSONArray("types").list(::type),
            stats = j.optJSONArray("stats")?.let { a -> (0 until a.length()).map { a.optInt(it) } },
            moves = j.optJSONArray("moves").list { m ->
                (m as? JSONObject)?.let { Move(it.optString("name"), it.optInt("pp"), it.optInt("maxpp"), type(it.opt("type"))) }
            },
            ability = j.str("ability"), nature = j.str("nature"), exp = j.int("exp"), next = j.int("next"), ot = j.str("ot"),
        )
    }

    fun parse(file: File): State? = runCatching {
        val j = JSONObject(file.readText())
        val t = j.optJSONObject("trainer") ?: JSONObject()
        State(
            seq = j.optInt("seq"), kind = j.optString("kind"), flavor = j.optString("flavor"), msg = j.str("msg"),
            trainer = Trainer(
                name = t.optString("name"), id = t.str("id"), money = t.optInt("money"), badges = t.int("badges"),
                time = t.optLong("time"), start = t.str("start"), seen = t.int("seen"), owned = t.int("owned"),
                dex = t.optBoolean("dex"), sprite = t.str("sprite"), map = t.optString("map"), steps = t.int("steps"),
            ),
            party = j.optJSONArray("party").list(::mon),
            actors = j.optJSONArray("actors").list { o ->
                (o as? JSONObject)?.let { a ->
                    Actor(
                        a.optString("name"), a.optString("cls"), a.optInt("level"), a.optInt("hp"), a.optInt("maxhp").coerceAtLeast(1),
                        a.optInt("sp"), a.optInt("maxsp"), a.optInt("exp"), a.optString("next"),
                        a.optJSONArray("states").list { it as? String },
                        a.optJSONArray("stats")?.let { s -> (0 until s.length()).map { s.optInt(it) } } ?: emptyList(),
                        a.optJSONArray("equips")?.let { e -> (0 until e.length()).map { if (e.isNull(it)) null else item(e.get(it)) } } ?: emptyList(),
                        a.optJSONArray("skills").list { s -> (s as? JSONObject)?.let { Skill(it.optString("name"), it.optInt("sp")) } },
                        a.str("icon"), a.str("front"),
                    )
                }
            },
            pockets = j.optJSONObject("bag")?.optJSONArray("pockets").list { o ->
                (o as? JSONObject)?.let { p ->
                    Pocket(p.optInt("i"), p.optString("name"), p.optJSONArray("items").list { x ->
                        (x as? JSONObject)?.let {
                            BagItem(it.optInt("i"), it.optString("name"), it.optInt("qty"), it.str("icon"), it.optString("desc"), it.optBoolean("use"))
                        }
                    })
                }
            },
            more = j.optJSONArray("more").list { o -> (o as? JSONObject)?.let { Entry(it.optString("id"), it.optString("name")) } },
            saveAllowed = j.optJSONObject("save")?.optBoolean("allowed", true) ?: true,
            boxes = j.optJSONObject("boxes")?.let { b ->
                Boxes(
                    b.optInt("count"), b.optInt("current"),
                    b.optJSONArray("names").list { it as? String },
                    b.optJSONArray("fill")?.let { f -> (0 until f.length()).map { f.optInt(it) } } ?: emptyList(),
                    b.optJSONArray("slots")?.let { s -> (0 until s.length()).map { if (s.isNull(it)) null else mon(s.get(it)) } } ?: emptyList(),
                )
            },
        )
    }.onFailure { android.util.Log.w("Yami", "menu state", it) }.getOrNull()

    // ------------------------------------------------------------ pictures
    private val images = object : android.util.LruCache<String, ImageBitmap>(160) {}
    private val missing = HashSet<String>()

    /** The game's picture as the runtime wrote it (pixel art: drawn without smoothing). */
    fun image(path: String?): ImageBitmap? {
        if (path.isNullOrEmpty() || path in missing) return null
        images.get(path)?.let { return it }
        val b = runCatching { BitmapFactory.decodeFile(path) }.getOrNull()
        if (b == null) { missing += path; return null }
        return b.asImageBitmap().also { images.put(path, it) }
    }

    /** Type colours as the main series draws them, by the game's own type ids. */
    fun typeColor(id: String): Long = when (id.uppercase()) {
        "NORMAL" -> 0xFFA8A77A; "FIRE" -> 0xFFEE8130; "WATER" -> 0xFF6390F0; "ELECTRIC" -> 0xFFF7D02C
        "GRASS" -> 0xFF7AC74C; "ICE" -> 0xFF96D9D6; "FIGHTING" -> 0xFFC22E28; "POISON" -> 0xFFA33EA1
        "GROUND" -> 0xFFE2BF65; "FLYING" -> 0xFFA98FF3; "PSYCHIC" -> 0xFFF95587; "BUG" -> 0xFFA6B91A
        "ROCK" -> 0xFFB6A136; "GHOST" -> 0xFF735797; "DRAGON" -> 0xFF6F35FC; "DARK" -> 0xFF705746
        "STEEL" -> 0xFFB7B7CE; "FAIRY" -> 0xFFD685AD; "SOUND" -> 0xFF5ACBD6; "QMARKS", "SHADOW" -> 0xFF68A090
        else -> 0xFF7A8099
    }

    fun statusLabel(s: String?): Pair<String, Long>? = when (s?.uppercase()) {
        null, "", "NONE" -> null
        "SLEEP" -> "SLP" to 0xFF8C8C9E
        "POISON" -> "PSN" to 0xFFA33EA1
        "BURN" -> "BRN" to 0xFFEE8130
        "PARALYSIS" -> "PAR" to 0xFFE5C02C
        "FROZEN" -> "FRZ" to 0xFF6CC4D6
        else -> (s ?: "").take(3).uppercase() to 0xFF7A8099
    }
}
