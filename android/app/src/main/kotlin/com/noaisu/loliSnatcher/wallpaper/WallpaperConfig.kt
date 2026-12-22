package com.noaisu.loliSnatcher.wallpaper

import org.json.JSONObject

/**
 * User configuration of the live wallpaper. Persisted as JSON by [WallpaperRepository]
 * and exchanged with Flutter as a plain map over the wallpaper method channel.
 */
data class WallpaperConfig(
    /** Minutes between automatic image changes, 0 = never change automatically. */
    val intervalMinutes: Int = 60,
    /** Load a new image whenever the screen turns off, so every wake shows a new one. */
    val changeOnWake: Boolean = false,
    /** "crop", "fit" or "fill" - used for images with roughly the screen's shape. */
    val scaleMode: String = SCALE_CROP,
    /**
     * How to show images whose shape is far from the screen's (landscape on a phone, very tall...):
     * "blur" (fit over blurred copy), "bars" (fit over background colour), "crop" or "skip".
     */
    val wideMode: String = WIDE_BLUR,
    /** Blur strength, 0..25. */
    val blur: Int = 0,
    /** Darkening overlay, 0..90 percent. */
    val dim: Int = 0,
    /** Colour saturation, 0 (grayscale)..200 percent. */
    val saturation: Int = 100,
    /** ARGB tint colour. */
    val tintColor: Int = 0xFFFF80AB.toInt(),
    /** Tint strength, 0..100 percent. */
    val tintStrength: Int = 0,
    /** Edge darkening, 0..100 percent. */
    val vignette: Int = 0,
    /** Scroll the image along with launcher home screen pages. */
    val parallax: Boolean = true,
    /** Slow pan & zoom animation while the wallpaper is visible. */
    val kenBurns: Boolean = false,
    val crossfadeMs: Int = 1000,
    val wifiOnly: Boolean = false,
    val shuffle: Boolean = true,
    /** Double tap on an empty home screen area to show the next image. */
    val doubleTapNext: Boolean = true,
    val backgroundColor: Int = 0xFF000000.toInt(),
    /** Name of the LoliSnatcher booru config used to build the playlist (informational). */
    val booruName: String = "",
    val tags: String = "",
    /** Max amount of posts fetched into the playlist. */
    val postLimit: Int = 100,
    /** Let LoliSnatcher re-fetch the playlist when it is opened and the playlist is older than a day. */
    val autoRefreshOnLaunch: Boolean = true,
    /** Blur strength while the lock screen is showing (discreet mode), 0 = off. */
    val lockScreenBlur: Int = 0,
    /** Vertical focus when cropping tall images: 0 = keep the top, 50 = centre, 100 = bottom. */
    val cropFocus: Int = 50,
    /** Darkening gradient behind the status bar / clock, 0..100 percent. */
    val clockGradient: Int = 0,
    /** Don't change automatically while Battery Saver is on. */
    val pauseOnBatterySaver: Boolean = true,
    /** Download the next image ahead of time on unmetered networks, so changes are instant. */
    val prefetch: Boolean = true,
    /** Playlist quality filters, applied when fetching (0 = off). */
    val minScore: Int = 0,
    /** Minimum length of the image's shorter side in px (0 = off). */
    val minResolution: Int = 0,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "intervalMinutes" to intervalMinutes,
        "changeOnWake" to changeOnWake,
        "scaleMode" to scaleMode,
        "wideMode" to wideMode,
        "blur" to blur,
        "dim" to dim,
        "saturation" to saturation,
        // send colours as unsigned values so Dart gets 0xAARRGGBB
        "tintColor" to (tintColor.toLong() and 0xFFFFFFFFL),
        "tintStrength" to tintStrength,
        "vignette" to vignette,
        "parallax" to parallax,
        "kenBurns" to kenBurns,
        "crossfadeMs" to crossfadeMs,
        "wifiOnly" to wifiOnly,
        "shuffle" to shuffle,
        "doubleTapNext" to doubleTapNext,
        "backgroundColor" to (backgroundColor.toLong() and 0xFFFFFFFFL),
        "booruName" to booruName,
        "tags" to tags,
        "postLimit" to postLimit,
        "autoRefreshOnLaunch" to autoRefreshOnLaunch,
        "lockScreenBlur" to lockScreenBlur,
        "cropFocus" to cropFocus,
        "clockGradient" to clockGradient,
        "pauseOnBatterySaver" to pauseOnBatterySaver,
        "prefetch" to prefetch,
        "minScore" to minScore,
        "minResolution" to minResolution,
    )

    fun toJson(): String = JSONObject(toMap()).toString()

    companion object {
        const val SCALE_CROP = "crop"
        const val SCALE_FIT = "fit"
        const val SCALE_FILL = "fill"

        const val WIDE_BLUR = "blur"
        const val WIDE_BARS = "bars"
        const val WIDE_CROP = "crop"
        const val WIDE_SKIP = "skip"
        private val WIDE_MODES = setOf(WIDE_BLUR, WIDE_BARS, WIDE_CROP, WIDE_SKIP)

        /** Image/screen aspect ratio difference above which an image counts as "not fitting" the screen. */
        const val MISMATCH_RATIO = 1.35f

        fun isMismatched(imageW: Int, imageH: Int, screenW: Int, screenH: Int): Boolean {
            if (imageW <= 0 || imageH <= 0 || screenW <= 0 || screenH <= 0) return false
            val ratio = (imageW.toFloat() / imageH) / (screenW.toFloat() / screenH)
            return ratio > MISMATCH_RATIO || ratio < 1f / MISMATCH_RATIO
        }

        fun fromMap(map: Map<*, *>): WallpaperConfig {
            val d = WallpaperConfig()
            fun int(key: String, def: Int, min: Int, max: Int): Int =
                ((map[key] as? Number)?.toInt() ?: def).coerceIn(min, max)
            fun color(key: String, def: Int): Int = (map[key] as? Number)?.toLong()?.toInt() ?: def
            fun bool(key: String, def: Boolean): Boolean = map[key] as? Boolean ?: def
            fun str(key: String, def: String): String = map[key] as? String ?: def

            return WallpaperConfig(
                intervalMinutes = int("intervalMinutes", d.intervalMinutes, 0, 60 * 24 * 7),
                changeOnWake = bool("changeOnWake", d.changeOnWake),
                scaleMode = str("scaleMode", d.scaleMode).takeIf { it in setOf(SCALE_CROP, SCALE_FIT, SCALE_FILL) } ?: SCALE_CROP,
                wideMode = str("wideMode", d.wideMode).takeIf { it in WIDE_MODES } ?: WIDE_BLUR,
                blur = int("blur", d.blur, 0, 25),
                dim = int("dim", d.dim, 0, 90),
                saturation = int("saturation", d.saturation, 0, 200),
                tintColor = color("tintColor", d.tintColor),
                tintStrength = int("tintStrength", d.tintStrength, 0, 100),
                vignette = int("vignette", d.vignette, 0, 100),
                parallax = bool("parallax", d.parallax),
                kenBurns = bool("kenBurns", d.kenBurns),
                crossfadeMs = int("crossfadeMs", d.crossfadeMs, 0, 5000),
                wifiOnly = bool("wifiOnly", d.wifiOnly),
                shuffle = bool("shuffle", d.shuffle),
                doubleTapNext = bool("doubleTapNext", d.doubleTapNext),
                backgroundColor = color("backgroundColor", d.backgroundColor),
                booruName = str("booruName", d.booruName),
                tags = str("tags", d.tags),
                postLimit = int("postLimit", d.postLimit, 1, 1000),
                autoRefreshOnLaunch = bool("autoRefreshOnLaunch", d.autoRefreshOnLaunch),
                lockScreenBlur = int("lockScreenBlur", d.lockScreenBlur, 0, 25),
                cropFocus = int("cropFocus", d.cropFocus, 0, 100),
                clockGradient = int("clockGradient", d.clockGradient, 0, 100),
                pauseOnBatterySaver = bool("pauseOnBatterySaver", d.pauseOnBatterySaver),
                prefetch = bool("prefetch", d.prefetch),
                minScore = int("minScore", d.minScore, 0, 100_000),
                minResolution = int("minResolution", d.minResolution, 0, 10_000),
            )
        }

        fun fromJson(json: String?): WallpaperConfig {
            if (json.isNullOrBlank()) return WallpaperConfig()
            return try {
                val obj = JSONObject(json)
                val map = obj.keys().asSequence().associateWith { obj.get(it) }
                fromMap(map)
            } catch (_: Exception) {
                WallpaperConfig()
            }
        }
    }
}

/** A single image the wallpaper can show. */
data class PlaylistItem(
    val url: String,
    val headers: Map<String, String> = emptyMap(),
    val postUrl: String = "",
    val id: String = "",
    /** Booru base url whose webview cookies (e.g. cf_clearance) should be sent, read fresh at download time. */
    val cookieUrl: String = "",
    /** Small preview for the history strip in the settings page. */
    val thumbUrl: String = "",
    /** When it was shown (history entries only). */
    val shownAt: Long = 0L,
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("url", url)
        put("headers", JSONObject(headers))
        put("postUrl", postUrl)
        put("id", id)
        put("cookieUrl", cookieUrl)
        put("thumbUrl", thumbUrl)
        put("shownAt", shownAt)
    }

    fun toMap(): Map<String, Any?> = mapOf(
        "url" to url,
        "headers" to headers,
        "postUrl" to postUrl,
        "id" to id,
        "thumbUrl" to thumbUrl,
        "shownAt" to shownAt,
    )

    companion object {
        fun fromMap(map: Map<*, *>): PlaylistItem? {
            val url = map["url"] as? String ?: return null
            if (url.isBlank()) return null
            val headers = (map["headers"] as? Map<*, *>)
                ?.mapNotNull { (k, v) -> if (k is String && v != null) k to v.toString() else null }
                ?.toMap()
                ?: emptyMap()
            return PlaylistItem(
                url = url,
                headers = headers,
                postUrl = map["postUrl"] as? String ?: "",
                id = map["id"]?.toString() ?: "",
                cookieUrl = map["cookieUrl"] as? String ?: "",
                thumbUrl = map["thumbUrl"] as? String ?: "",
                shownAt = (map["shownAt"] as? Number)?.toLong() ?: 0L,
            )
        }

        fun fromJson(obj: JSONObject): PlaylistItem? {
            val headersObj = obj.optJSONObject("headers")
            val headers = headersObj?.keys()?.asSequence()?.associateWith { headersObj.optString(it) } ?: emptyMap()
            return fromMap(
                mapOf(
                    "url" to obj.optString("url"),
                    "headers" to headers,
                    "postUrl" to obj.optString("postUrl"),
                    "id" to obj.optString("id"),
                    "cookieUrl" to obj.optString("cookieUrl"),
                    "thumbUrl" to obj.optString("thumbUrl"),
                    "shownAt" to obj.optLong("shownAt"),
                ),
            )
        }
    }
}
