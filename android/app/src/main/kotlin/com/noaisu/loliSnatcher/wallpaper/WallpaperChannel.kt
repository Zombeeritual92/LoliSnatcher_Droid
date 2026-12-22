package com.noaisu.loliSnatcher.wallpaper

import android.app.Activity
import android.app.WallpaperManager
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Method channel `com.noaisu.loliSnatcher/wallpaper` used by the Flutter live wallpaper settings page.
 */
object WallpaperChannel {
    private const val CHANNEL = "com.noaisu.loliSnatcher/wallpaper"
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun register(flutterEngine: FlutterEngine, activity: Activity) {
        val context = activity.applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            // file IO off the main thread, reply on it
            fun async(block: () -> Any?) {
                executor.execute {
                    try {
                        val value = block()
                        mainHandler.post { result.success(value) }
                    } catch (e: Exception) {
                        mainHandler.post { result.error("WALLPAPER_ERROR", e.localizedMessage, null) }
                    }
                }
            }

            when (call.method) {
                "getConfig" -> async { WallpaperRepository.getConfig(context).toMap() }
                "setConfig" -> {
                    val map = call.arguments as? Map<*, *>
                    if (map == null) {
                        result.error("BAD_ARGS", "config map expected", null)
                    } else {
                        async {
                            WallpaperRepository.setConfig(context, WallpaperConfig.fromMap(map))
                            true
                        }
                    }
                }
                "setPlaylist" -> {
                    val items = (call.argument<List<*>>("items") ?: emptyList<Any>())
                        .mapNotNull { entry -> (entry as? Map<*, *>)?.let { PlaylistItem.fromMap(it) } }
                    val showNow = call.argument<Boolean>("showNow") ?: true
                    async { WallpaperRepository.setPlaylist(context, items, showNow) }
                }
                "clear" -> async {
                    WallpaperRepository.clear(context)
                    true
                }
                "getStatus" -> async { WallpaperRepository.getStatus(context) }
                "reportError" -> {
                    val message = call.argument<String>("message") ?: "Unknown error"
                    val blocked = call.argument<Boolean>("blocked") ?: false
                    async {
                        WallpaperRepository.reportError(context, message, blocked)
                        true
                    }
                }
                "next" -> {
                    WallpaperRepository.advance(context, force = true)
                    result.success(true)
                }
                "openPicker" -> result.success(openPicker(activity))
                "getHistory" -> async { WallpaperRepository.getHistory(context).map { it.toMap() } }
                "showHistory" -> {
                    val url = call.argument<String>("url")
                    if (url == null) {
                        result.error("BAD_ARGS", "url expected", null)
                    } else {
                        WallpaperRepository.showHistory(context, url)
                        result.success(true)
                    }
                }
                // url = null -> the image currently shown
                "neverShow" -> async {
                    WallpaperRepository.neverShow(context, call.argument<String>("url"))
                    true
                }
                "clearNeverShow" -> async {
                    WallpaperRepository.clearNeverShow(context)
                    true
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Opens the system preview for this wallpaper, falling back to the generic live wallpaper chooser. */
    private fun openPicker(activity: Activity): Boolean {
        val direct = Intent(WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER).putExtra(
            WallpaperManager.EXTRA_LIVE_WALLPAPER_COMPONENT,
            BooruWallpaperService.component(activity),
        )
        val chooser = Intent(WallpaperManager.ACTION_LIVE_WALLPAPER_CHOOSER)
        for (intent in listOf(direct, chooser)) {
            try {
                activity.startActivity(intent)
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }
}
