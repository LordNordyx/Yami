package com.lordnordyx.yami.data

import kotlinx.serialization.Serializable

@Serializable
enum class WidescreenMode(val label: String, val blurb: String) {
    AUTO("Auto", "Fills the screen: Panoramic for Pokémon Essentials games, Widescreen for others"),
    OFF("Original", "Native 4:3 picture, as the developer made it"),
    FULL("Widescreen", "Resizes the game screen; scripts lay out to the new width"),
    PANORAMIC("Panoramic", "Map fills the screen, menus and UI stay at original width, centered"),
}

/** One choice for the overall picture: scaling, fit and shader together. */
enum class Look(val label: String, val blurb: String, val fit: ScreenFit?, val scaling: ScalingFilter?, val shader: String?) {
    SHARP("Sharp", "Crisp pixels filling the screen", ScreenFit.FIT, ScalingFilter.NEAREST, "none"),
    SMOOTH("Smooth", "Soft scaling, no effects", ScreenFit.FIT, ScalingFilter.BILINEAR, "none"),
    PIXEL("Pixel perfect", "Every pixel exactly the same size. May leave thin borders", ScreenFit.INTEGER, ScalingFilter.NEAREST, "none"),
    LCD3X("LCD3x", "A handheld LCD: red, green and blue stripes in every pixel, soft row gaps", ScreenFit.FIT, ScalingFilter.NEAREST, "lcd3x"),
    CRT("CRT", "Scanlines, aperture mask, glow and a gentle curve", ScreenFit.FIT, ScalingFilter.NEAREST, "crt"),
    DARKNESS("Darkness", "Edges sink into black, deeper blacks", ScreenFit.FIT, ScalingFilter.NEAREST, "darkness"),
    CUSTOM("Custom", "Your own mix (Fine-tune)", null, null, null);

    fun applyTo(s: GameSettings) = s.copy(fit = fit ?: s.fit, scaling = scaling ?: s.scaling, shader = shader ?: s.shader)

    companion object {
        val presets get() = entries.filter { it != CUSTOM }
        fun of(s: GameSettings) = presets.firstOrNull { it.fit == s.fit && it.scaling == s.scaling && it.shader == s.shader } ?: CUSTOM
    }
}

@Serializable
enum class BattleIntro(val label: String, val blurb: String) {
    YAMI("Yami's", "The map is pulled into a swirl that keeps turning until the battle opens out of it. The same in every game"),
    GAME("The game's own", "Each game's own transition (drawn across the whole wide screen)"),
}

@Serializable
enum class IntroStyle(val label: String) {
    RANDOM("Random"), SHATTER("Shatter"), SLICE("Slice"), VORTEX("Vortex"), PIXELS("Pixels"), IRIS("Iris"),
}

@Serializable
enum class MenuSides(val label: String, val blurb: String) {
    ART("Blurred art", "The menu's own picture, blurred and dimmed, fills the sides"),
    DIM("Dimmed", "The same, much darker"),
    BLACK("Pure black", "AMOLED black: the sides are simply off"),
    PANELS("Side panels", "Glass panels with your party and the time (when wide menus are off)"),
}

@Serializable
enum class AspectPreset(val label: String, val ratio: Float) {
    DEVICE("Match device", 0f),
    R16_10("16:10", 16f / 10f),
    R16_9("16:9", 16f / 9f),
    R20_9("20:9", 20f / 9f),
}

/** Values match mkxp-z's smoothScaling enum (etc.h). */
@Serializable
enum class ScalingFilter(val code: Int, val label: String) {
    NEAREST(0, "Nearest (sharp pixels)"),
    BILINEAR(1, "Bilinear"),
    BICUBIC(2, "Bicubic (experimental)"),
    LANCZOS3(3, "Lanczos3 (experimental)"),
    XBRZ(4, "xBRZ (experimental)"),
}

@Serializable
enum class TurboMode(val label: String) {
    FRAMERATE("Raise frame rate"),
    FRAMESKIP("Skip frames"),
    HYBRID("Frame rate + skip"),
}

@Serializable
enum class ScreenFit(val label: String) {
    FIT("Fit (keep aspect)"),
    INTEGER("Integer scale"),
    STRETCH("Stretch to fill"),
}

@Serializable
enum class ControllerProfile(val label: String) {
    AUTO("Auto-detect"),
    XBOX("Xbox / generic (A = confirm)"),
    NINTENDO("Nintendo (B position = confirm)"),
    PLAYSTATION("PlayStation (✕ = confirm)"),
}

@Serializable
data class GameSettings(
    // Display
    val widescreen: WidescreenMode = WidescreenMode.AUTO,
    val aspect: AspectPreset = AspectPreset.DEVICE,
    val fit: ScreenFit = ScreenFit.FIT,
    val scaling: ScalingFilter = ScalingFilter.BILINEAR,
    val xbrzFactor: Int = 2,
    val bicubicSharpness: Int = 100,
    val shader: String = "none",
    val shaderIntensity: Float = 1f,
    val internalResolution: Float = 1f,
    val hiresTextures: Boolean = false,
    val hiresTextureScale: Float = 2f,
    val vsync: Boolean = true,
    val fixedFramerate: Int = 0,
    val frameSkip: Boolean = false,
    val showEngineFps: Boolean = false,
    // Overlays
    val showInfo: Boolean = false,
    val showTouchControls: Boolean = true,
    val touchOpacity: Float = 0.55f,
    // Speed
    val turboMode: TurboMode = TurboMode.FRAMERATE,
    val turboSpeed: Int = 3,
    val turboToggle: Boolean = true,
    // Performance
    val mapCache: Boolean = true,
    val mapCacheMb: Int = 192,
    /** Experimental: rewrites tileset ids per map; opt-in only. */
    val optimizedMaps: Boolean = false,
    val warmGraphics: Boolean = false,
    /** Draw maps with the engine's GPU tilemap instead of the game's Ruby one. */
    val gpuMaps: Boolean = true,
    /** Decode character graphics ahead of time (no hitch when a sprite appears). */
    val graphicsCache: Boolean = true,
    /** Run RPG Maker XP games (40 fps) at 60 fps, like Kirin's option. */
    val force60: Boolean = false,
    /** Show dialogue at once instead of letter by letter (Pokémon Essentials). */
    val instantText: Boolean = true,
    /** Small map of the current area in the top-right corner. */
    val minimap: Boolean = false,
    /** 16:9 menus: the game's menus and battles spread out to the screen edges (panoramic widescreen). */
    val wideUi: Boolean = true,
    /** With wide menus: full-screen backgrounds (battles, menus) continue into the sides, mirrored. */
    val wideBackgrounds: Boolean = true,
    /** Battle start/end animation: Yami's own or the game's. */
    val battleIntro: BattleIntro = BattleIntro.YAMI,
    val introStyle: IntroStyle = IntroStyle.SHATTER,
    /** Yami's own pause menu, party, bag and PC over the game (Essentials, RPG Maker XP), built from the game's data. */
    val yamiMenus: Boolean = true,
    /** What fills the sides of 4:3 menus in panoramic mode. */
    val menuSides: MenuSides = MenuSides.ART,
    /** Shiny odds for new Pokémon: 0 = the game's own, else 1 in N (512, 256, 128). */
    val shinyOdds: Int = 0,
    // Audio
    val soundFont: String = "",
    val midiReverb: Boolean = true,
    val midiChorus: Boolean = false,
    // Input
    val controllerProfile: ControllerProfile = ControllerProfile.AUTO,
    val autofireRateHz: Int = 12,
    val vibration: Boolean = true,
    // Compatibility
    val rgssVersionOverride: Int = 0,
    val fontScale: Float = 0f,
    val redirectSaves: Boolean = true,
)

@Serializable
data class OptimizeReport(
    val at: Long = 0,
    val archiveExtracted: Boolean = false,
    val indexedFiles: Int = 0,
    val maps: Int = 0,
    val mapBytes: Long = 0,
    val optimizedTilesets: Int = 0,
    val mapVariants: Int = 0,
    val savedPixels: Long = 0,
    val missingRefs: Int = 0,
    val note: String = "",
)

@Serializable
data class Game(
    val id: String,
    val title: String,
    val path: String,
    val rgssVersion: Int = 1,
    val engineHint: String = "",
    val iconPath: String? = null,
    val coverPath: String? = null,
    val addedAt: Long = System.currentTimeMillis(),
    val lastPlayed: Long = 0,
    val playTimeSec: Long = 0,
    val launches: Int = 0,
    val favorite: Boolean = false,
    val inPlace: Boolean = false,
    val tags: List<String> = emptyList(),
    val useGlobalSettings: Boolean = true,
    val settings: GameSettings = GameSettings(),
    val optimize: OptimizeReport? = null,
)

@Serializable
data class AppSettings(
    /** Bumped when defaults change in a way stored settings must follow (see GameRepository.migrate).
     *  Files written before this field existed decode as 1. */
    val schema: Int = 1,
    val libraryView: LibraryView = LibraryView.LAUNCHER,
    val sort: LibrarySort = LibrarySort.RECENT,
    val hideFromGallery: Boolean = true,
    val rtpPaths: List<String> = emptyList(),
    val defaultSoundFont: String = "",
    val defaults: GameSettings = GameSettings(),
    val accent: Long = 0xFF7C5CFF,
    val amoled: Boolean = true,
    val optimizeOnImport: Boolean = true,
    val haptics: Boolean = true,
    /** Menu sounds: cursor ticks, select/back chimes, a launch sweep. */
    val uiSounds: Boolean = true,
    /** Fewer moving parts in the launcher (no motes, mosaic or shine) for slower devices. */
    val reduceMotion: Boolean = false,
) {
    companion object { const val SCHEMA = 6 }
}

@Serializable enum class LibraryView { LAUNCHER, CAROUSEL, COVERS, GRID, LIST }
@Serializable enum class LibrarySort(val label: String) {
    RECENT("Recently played"), TITLE("Title"), ADDED("Recently added"), PLAYTIME("Play time")
}
