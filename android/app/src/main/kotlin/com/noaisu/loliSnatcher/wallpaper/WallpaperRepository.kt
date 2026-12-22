package com.noaisu.loliSnatcher.wallpaper

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.BitmapFactory
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import android.webkit.CookieManager
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Process-wide store for the live wallpaper: config, playlist, rotation state and the
 * currently shown image file. Shared by the wallpaper engines and the Flutter method channel
 * (both live in the app process).
 */
object WallpaperRepository {
    private const val TAG = "LSWallpaper"
    private const val DIR = "live_wallpaper"
    private const val PREFS = "live_wallpaper_state"
    private const val KEY_INDEX = "index"
    private const val KEY_LAST_CHANGE = "lastChangeAt"
    private const val KEY_PLAYLIST_UPDATED = "playlistUpdatedAt"
    private const val KEY_CURRENT_ID = "currentId"
    private const val KEY_CURRENT_POST = "currentPostUrl"
    private const val KEY_LAST_ERROR = "lastError"
    private const val KEY_LAST_ERROR_AT = "lastErrorAt"
    private const val KEY_FAILURES = "consecutiveFailures"
    private const val KEY_BLOCKED_COUNT = "blockedCount"
    private const val KEY_DOWNLOAD_COUNT = "downloadCount"
    private const val KEY_CURRENT_ITEM = "currentItem"
    private const val KEY_PREFETCH_URL = "prefetchUrl"
    private const val HISTORY_MAX = 50
    private const val MAX_ATTEMPTS = 5
    private const val MAX_ATTEMPTS_SKIPPING = 15
    /** Minimum time between "change on wake" changes, so quick off/on presses don't spam downloads. */
    private const val WAKE_MIN_GAP_MS = 15_000L

    interface Listener {
        fun onConfigChanged(config: WallpaperConfig)
        fun onImageChanged(file: File)
    }

    /** Result of fetching one playlist item. [blocked] = server refused us (captcha / rate limit / auth). */
    private data class Outcome(val error: String? = null, val blocked: Boolean = false) {
        val ok get() = error == null
    }

    private val listeners = CopyOnWriteArraySet<Listener>()
    private val ioExecutor: ExecutorService = Executors.newSingleThreadExecutor { r ->
        Thread(r, "ls-wallpaper-io").apply { isDaemon = true }
    }
    private val advancing = AtomicBoolean(false)
    private val prefetchExecutor: ExecutorService = Executors.newSingleThreadExecutor { r ->
        Thread(r, "ls-wallpaper-prefetch").apply { isDaemon = true }
    }
    private val prefetchLock = Any()
    private val lock = Any()

    @Volatile private var cachedConfig: WallpaperConfig? = null
    @Volatile private var cachedPlaylist: List<PlaylistItem>? = null

    @Volatile private var screenReceiver: BroadcastReceiver? = null

    /** Registers a wallpaper engine. The first one also starts listening for screen off (change on wake). */
    fun addListener(context: Context, listener: Listener) {
        listeners.add(listener)
        synchronized(lock) {
            if (screenReceiver == null) {
                val appContext = context.applicationContext
                val receiver = object : BroadcastReceiver() {
                    override fun onReceive(c: Context, intent: Intent) {
                        if (intent.action == Intent.ACTION_SCREEN_OFF) onScreenOff(appContext)
                    }
                }
                val filter = IntentFilter(Intent.ACTION_SCREEN_OFF)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    appContext.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
                } else {
                    appContext.registerReceiver(receiver, filter)
                }
                screenReceiver = receiver
            }
        }
    }

    fun removeListener(context: Context, listener: Listener) {
        listeners.remove(listener)
        synchronized(lock) {
            val receiver = screenReceiver
            if (listeners.isEmpty() && receiver != null) {
                try {
                    context.applicationContext.unregisterReceiver(receiver)
                } catch (_: Exception) {
                }
                screenReceiver = null
            }
        }
    }

    private fun onScreenOff(context: Context) {
        if (!getConfig(context).changeOnWake) return
        if (System.currentTimeMillis() - lastChangeAt(context) < WAKE_MIN_GAP_MS) {
            Log.i(TAG, "Screen off - skipping change, last one was < ${WAKE_MIN_GAP_MS / 1000}s ago")
            return
        }
        Log.i(TAG, "Screen off - preparing next image for wake")
        advance(context, force = false, ignoreInterval = true)
    }

    private fun dir(context: Context): File = File(context.filesDir, DIR).apply { mkdirs() }
    private fun configFile(context: Context) = File(dir(context), "config.json")
    private fun playlistFile(context: Context) = File(dir(context), "playlist.json")
    fun currentImageFile(context: Context) = File(dir(context), "current.img")
    private fun historyFile(context: Context) = File(dir(context), "history.json")
    private fun blockedFile(context: Context) = File(dir(context), "never_show.json")
    private fun prefetchFile(context: Context) = File(dir(context), "prefetched.img")
    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    // ---------------------------------------------------------------- config

    fun getConfig(context: Context): WallpaperConfig {
        cachedConfig?.let { return it }
        synchronized(lock) {
            val file = configFile(context)
            val config = if (file.exists()) WallpaperConfig.fromJson(file.readText()) else WallpaperConfig()
            cachedConfig = config
            return config
        }
    }

    fun setConfig(context: Context, config: WallpaperConfig) {
        synchronized(lock) {
            configFile(context).writeText(config.toJson())
            cachedConfig = config
        }
        listeners.forEach { it.onConfigChanged(config) }
    }

    // ---------------------------------------------------------------- playlist

    fun getPlaylist(context: Context): List<PlaylistItem> {
        cachedPlaylist?.let { return it }
        synchronized(lock) {
            val file = playlistFile(context)
            val list = try {
                if (file.exists()) {
                    val arr = JSONArray(file.readText())
                    (0 until arr.length()).mapNotNull { PlaylistItem.fromJson(arr.getJSONObject(it)) }
                } else {
                    emptyList()
                }
            } catch (e: Exception) {
                Log.w(TAG, "Failed to read playlist", e)
                emptyList()
            }
            cachedPlaylist = list
            return list
        }
    }

    private fun writePlaylist(context: Context, items: List<PlaylistItem>) {
        val arr = JSONArray()
        items.forEach { arr.put(it.toJson()) }
        playlistFile(context).writeText(arr.toString())
        cachedPlaylist = items
    }

    /**
     * Replaces the playlist and immediately shows its first image.
     * @return amount of stored items
     */
    fun setPlaylist(context: Context, items: List<PlaylistItem>, showNow: Boolean = true): Int {
        val config = getConfig(context)
        val blocked = getBlocked(context)
        val unique = items.distinctBy { it.url }.filterNot { isBlocked(it, blocked) }
        val ordered = if (config.shuffle) unique.shuffled() else unique
        synchronized(lock) {
            writePlaylist(context, ordered)
            prefs(context).edit()
                .putInt(KEY_INDEX, -1)
                .putLong(KEY_PLAYLIST_UPDATED, System.currentTimeMillis())
                .apply()
        }
        if (showNow && ordered.isNotEmpty()) {
            advance(context, force = true)
        }
        return ordered.size
    }

    fun clear(context: Context) {
        synchronized(lock) {
            writePlaylist(context, emptyList())
            currentImageFile(context).delete()
            prefetchFile(context).delete()
            prefs(context).edit().clear().apply()
        }
    }

    /** Lets the Flutter side record problems that happen while building the playlist (search errors). */
    fun reportError(context: Context, message: String, blocked: Boolean) {
        val p = prefs(context)
        p.edit()
            .putString(KEY_LAST_ERROR, message)
            .putLong(KEY_LAST_ERROR_AT, System.currentTimeMillis())
            .putInt(KEY_BLOCKED_COUNT, p.getInt(KEY_BLOCKED_COUNT, 0) + if (blocked) 1 else 0)
            .apply()
        Log.w(TAG, "Reported error (blocked=$blocked): $message")
    }

    fun getStatus(context: Context): Map<String, Any?> {
        val p = prefs(context)
        return mapOf(
            "isActive" to BooruWallpaperService.isActive(context),
            "playlistSize" to getPlaylist(context).size,
            "index" to p.getInt(KEY_INDEX, -1),
            "lastChangeAt" to p.getLong(KEY_LAST_CHANGE, 0L),
            "playlistUpdatedAt" to p.getLong(KEY_PLAYLIST_UPDATED, 0L),
            "currentId" to p.getString(KEY_CURRENT_ID, ""),
            "currentPostUrl" to p.getString(KEY_CURRENT_POST, ""),
            "hasImage" to currentImageFile(context).exists(),
            "lastError" to p.getString(KEY_LAST_ERROR, ""),
            "lastErrorAt" to p.getLong(KEY_LAST_ERROR_AT, 0L),
            "consecutiveFailures" to p.getInt(KEY_FAILURES, 0),
            "blockedCount" to p.getInt(KEY_BLOCKED_COUNT, 0),
            "downloadCount" to p.getInt(KEY_DOWNLOAD_COUNT, 0),
            "current" to currentItem(context)?.toMap(),
            "neverShowCount" to getBlocked(context).size,
            "batterySaverPaused" to (getConfig(context).pauseOnBatterySaver && isPowerSave(context)),
        )
    }

    private fun currentItem(context: Context): PlaylistItem? = try {
        prefs(context).getString(KEY_CURRENT_ITEM, null)?.let { PlaylistItem.fromJson(JSONObject(it)) }
    } catch (_: Exception) {
        null
    }

    // ---------------------------------------------------------------- history / never show again

    fun getHistory(context: Context): List<PlaylistItem> = synchronized(lock) {
        try {
            val file = historyFile(context)
            if (!file.exists()) return emptyList()
            val arr = JSONArray(file.readText())
            (0 until arr.length()).mapNotNull { PlaylistItem.fromJson(arr.getJSONObject(it)) }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun addToHistory(context: Context, item: PlaylistItem) {
        synchronized(lock) {
            val list = listOf(item.copy(shownAt = System.currentTimeMillis())) +
                getHistory(context).filterNot { it.url == item.url }
            val arr = JSONArray()
            list.take(HISTORY_MAX).forEach { arr.put(it.toJson()) }
            historyFile(context).writeText(arr.toString())
        }
    }

    /** Shows a history entry again (user initiated). */
    fun showHistory(context: Context, url: String) {
        val item = getHistory(context).firstOrNull { it.url == url } ?: return
        val appContext = context.applicationContext
        if (!advancing.compareAndSet(false, true)) return
        ioExecutor.execute {
            try {
                val tmp = File(dir(appContext), "next.tmp")
                val started = SystemClock.elapsedRealtime()
                val outcome = fetch(appContext, item, tmp)
                val size = if (outcome.ok) imageSize(tmp) else null
                if (size != null) {
                    // keep the playlist position, just swap the image
                    applyImage(appContext, item, tmp, size, prefs(appContext).getInt(KEY_INDEX, -1), started, 1)
                } else {
                    tmp.delete()
                    reportError(appContext, outcome.error ?: "Could not load image again", outcome.blocked)
                }
            } finally {
                advancing.set(false)
            }
        }
    }

    private fun getBlocked(context: Context): Set<String> = synchronized(lock) {
        try {
            val file = blockedFile(context)
            if (!file.exists()) return emptySet()
            val arr = JSONArray(file.readText())
            (0 until arr.length()).map { arr.getString(it) }.toSet()
        } catch (_: Exception) {
            emptySet()
        }
    }

    private fun keyOf(item: PlaylistItem) = item.postUrl.ifBlank { item.url }

    private fun isBlocked(item: PlaylistItem, blocked: Set<String>) = keyOf(item) in blocked || item.url in blocked

    /** Never show [url] (or the current image when null) again: drops it from the playlist and moves on. */
    fun neverShow(context: Context, url: String?) {
        val item = (if (url == null) currentItem(context) else null)
            ?: getHistory(context).firstOrNull { it.url == url }
            ?: getPlaylist(context).firstOrNull { it.url == url }
            ?: return
        val isCurrent = currentItem(context)?.url == item.url
        synchronized(lock) {
            val blocked = getBlocked(context) + keyOf(item)
            val arr = JSONArray()
            blocked.forEach { arr.put(it) }
            blockedFile(context).writeText(arr.toString())

            val playlist = getPlaylist(context)
            val removedAt = playlist.indexOfFirst { it.url == item.url }
            if (removedAt >= 0) {
                writePlaylist(context, playlist.filterIndexed { i, _ -> i != removedAt })
                val index = prefs(context).getInt(KEY_INDEX, -1)
                if (removedAt <= index) prefs(context).edit().putInt(KEY_INDEX, index - 1).apply()
            }
            val history = getHistory(context).filterNot { it.url == item.url }
            val histArr = JSONArray()
            history.forEach { histArr.put(it.toJson()) }
            historyFile(context).writeText(histArr.toString())
        }
        Log.i(TAG, "Never showing post ${item.id} again")
        if (isCurrent) advance(context, force = true)
    }

    fun clearNeverShow(context: Context) {
        synchronized(lock) { blockedFile(context).delete() }
    }

    fun lastChangeAt(context: Context): Long = prefs(context).getLong(KEY_LAST_CHANGE, 0L)

    // ---------------------------------------------------------------- rotation

    /** Whether an automatic change is due according to the configured interval. */
    fun isChangeDue(context: Context): Boolean {
        val interval = getConfig(context).intervalMinutes
        if (interval <= 0) return false
        return System.currentTimeMillis() - lastChangeAt(context) >= interval * 60_000L
    }

    /**
     * Downloads the next playlist item in the background and notifies listeners.
     * @param force user initiated (ignores interval and Wi-Fi only restrictions)
     * @param ignoreInterval change now regardless of the interval, but still respect Wi-Fi only (change on wake)
     */
    fun advance(context: Context, force: Boolean, ignoreInterval: Boolean = false) {
        val appContext = context.applicationContext
        if (!advancing.compareAndSet(false, true)) return
        ioExecutor.execute {
            try {
                advanceBlocking(appContext, force, ignoreInterval)
            } catch (e: Exception) {
                Log.w(TAG, "advance failed", e)
            } finally {
                advancing.set(false)
            }
        }
    }

    private fun advanceBlocking(context: Context, force: Boolean, ignoreInterval: Boolean) {
        if (!force && !ignoreInterval && !isChangeDue(context)) return
        val config = getConfig(context)
        if (!force && config.wifiOnly && isMeteredNetwork(context)) {
            Log.d(TAG, "Skipping change, metered network")
            return
        }
        if (!force && config.pauseOnBatterySaver && isPowerSave(context)) {
            Log.i(TAG, "Skipping change, Battery Saver is on")
            return
        }

        var playlist = getPlaylist(context)
        if (playlist.isEmpty()) return

        val p = prefs(context)
        var index = p.getInt(KEY_INDEX, -1)
        val tmp = File(dir(context), "next.tmp")

        val skipMismatched = config.wideMode == WallpaperConfig.WIDE_SKIP
        val dm = context.resources.displayMetrics
        val attempts = if (skipMismatched) MAX_ATTEMPTS_SKIPPING else MAX_ATTEMPTS
        var lastFailure: Outcome? = null

        for (attempt in 0 until minOf(attempts, playlist.size)) {
            index++
            if (index >= playlist.size) {
                index = 0
                if (config.shuffle && playlist.size > 1) {
                    synchronized(lock) {
                        playlist = playlist.shuffled()
                        writePlaylist(context, playlist)
                    }
                }
            }
            val item = playlist[index]
            val started = SystemClock.elapsedRealtime()
            val outcome = if (takePrefetched(context, item, tmp)) Outcome() else fetch(context, item, tmp)

            if (outcome.ok) {
                val size = imageSize(tmp)
                when {
                    size == null -> lastFailure = Outcome("Downloaded file is not an image")
                    skipMismatched && WallpaperConfig.isMismatched(size.first, size.second, dm.widthPixels, dm.heightPixels) -> {
                        tmp.delete()
                        continue // expected skip, not an error
                    }
                    else -> {
                        applyImage(context, item, tmp, size, index, started, attempt + 1)
                        schedulePrefetch(context, playlist, index + 1)
                        return
                    }
                }
            } else {
                lastFailure = outcome
            }
            tmp.delete()
            Log.w(TAG, "Item ${item.id} failed: ${lastFailure?.error} (${item.url})")

            // the server is refusing us - trying more items right now only makes it worse
            if (lastFailure?.blocked == true) break
        }

        // all attempts failed - remember position and the reason
        val failure = lastFailure ?: Outcome("No suitable image found")
        p.edit()
            .putInt(KEY_INDEX, index)
            .putString(KEY_LAST_ERROR, failure.error)
            .putLong(KEY_LAST_ERROR_AT, System.currentTimeMillis())
            .putInt(KEY_FAILURES, p.getInt(KEY_FAILURES, 0) + 1)
            .putInt(KEY_BLOCKED_COUNT, p.getInt(KEY_BLOCKED_COUNT, 0) + if (failure.blocked) 1 else 0)
            .apply()
    }

    /** Makes [tmp] the current image and records it (state, history, listeners). */
    private fun applyImage(
        context: Context,
        item: PlaylistItem,
        tmp: File,
        size: Pair<Int, Int>,
        index: Int,
        started: Long,
        attempt: Int,
    ) {
        val p = prefs(context)
        val current = currentImageFile(context)
        current.delete()
        if (!tmp.renameTo(current)) {
            tmp.copyTo(current, overwrite = true)
            tmp.delete()
        }
        p.edit()
            .putInt(KEY_INDEX, index)
            .putLong(KEY_LAST_CHANGE, System.currentTimeMillis())
            .putString(KEY_CURRENT_ID, item.id)
            .putString(KEY_CURRENT_POST, item.postUrl)
            .putString(KEY_CURRENT_ITEM, item.toJson().toString())
            .putInt(KEY_FAILURES, 0)
            .putInt(KEY_DOWNLOAD_COUNT, p.getInt(KEY_DOWNLOAD_COUNT, 0) + 1)
            .apply()
        addToHistory(context, item)
        Log.i(
            TAG,
            "Showing post ${item.id} from ${hostOf(item.url)} " +
                "(${size.first}x${size.second}, ${SystemClock.elapsedRealtime() - started} ms, attempt $attempt)",
        )
        listeners.forEach { it.onImageChanged(current) }
    }

    // ---------------------------------------------------------------- prefetch

    /** Downloads the image after [nextIndex] in the background (unmetered networks only). */
    private fun schedulePrefetch(context: Context, playlist: List<PlaylistItem>, nextIndex: Int) {
        val config = getConfig(context)
        if (!config.prefetch || playlist.size < 2 || isMeteredNetwork(context)) return
        val item = playlist[if (nextIndex >= playlist.size) 0 else nextIndex]
        prefetchExecutor.execute {
            val p = prefs(context)
            val target = prefetchFile(context)
            if (p.getString(KEY_PREFETCH_URL, null) == item.url && target.exists()) return@execute
            // download without holding the lock, so a change happening meanwhile isn't blocked
            val tmp = File(dir(context), "prefetch.tmp")
            val outcome = fetch(context, item, tmp)
            synchronized(prefetchLock) {
                if (outcome.ok && imageSize(tmp) != null) {
                    target.delete()
                    tmp.renameTo(target)
                    p.edit().putString(KEY_PREFETCH_URL, item.url).apply()
                    Log.d(TAG, "Prefetched post ${item.id}")
                } else {
                    tmp.delete()
                }
            }
        }
    }

    /** Moves the prefetched file to [tmp] when it is the image for [item]. */
    private fun takePrefetched(context: Context, item: PlaylistItem, tmp: File): Boolean {
        synchronized(prefetchLock) {
            val p = prefs(context)
            val file = prefetchFile(context)
            if (p.getString(KEY_PREFETCH_URL, null) != item.url || !file.exists()) return false
            tmp.delete()
            val ok = file.renameTo(tmp)
            p.edit().remove(KEY_PREFETCH_URL).apply()
            if (ok) Log.d(TAG, "Using prefetched post ${item.id}")
            return ok
        }
    }

    private fun isPowerSave(context: Context): Boolean =
        (context.getSystemService(Context.POWER_SERVICE) as? PowerManager)?.isPowerSaveMode == true

    // ---------------------------------------------------------------- downloading

    private fun fetch(context: Context, item: PlaylistItem, target: File): Outcome {
        val url = item.url
        return try {
            when {
                url.startsWith("http://") || url.startsWith("https://") -> fetchHttp(item, target)
                else -> {
                    val input: InputStream = when {
                        url.startsWith("content://") -> context.contentResolver.openInputStream(Uri.parse(url))
                        url.startsWith("file://") -> Uri.parse(url).path?.let { File(it).inputStream() }
                        url.startsWith("/") -> File(url).inputStream()
                        else -> null
                    } ?: return Outcome("Unsupported or missing file")
                    input.use { i -> target.outputStream().use { o -> i.copyTo(o) } }
                    if (target.length() > 0) Outcome() else Outcome("Empty file")
                }
            }
        } catch (e: Exception) {
            Outcome("${e.javaClass.simpleName}: ${e.localizedMessage}")
        }
    }

    private fun fetchHttp(item: PlaylistItem, target: File): Outcome {
        var current = URL(item.url)
        // follow redirects manually so cross-protocol redirects also work
        repeat(5) {
            val connection = (current.openConnection() as HttpURLConnection).apply {
                connectTimeout = 20_000
                readTimeout = 30_000
                instanceFollowRedirects = false
                buildHeaders(item, current.toString()).forEach { (k, v) -> setRequestProperty(k, v) }
            }
            try {
                val code = connection.responseCode
                val challenge = connection.getHeaderField("cf-mitigated")?.equals("challenge", ignoreCase = true) == true
                val contentType = connection.contentType.orEmpty()
                when {
                    challenge -> return Outcome("Cloudflare challenge (captcha) from ${current.host}", blocked = true)
                    code in 300..399 -> {
                        val location = connection.getHeaderField("Location") ?: return Outcome("Redirect without location")
                        current = URL(current, location)
                    }
                    code == 403 || code == 429 || code == 503 ->
                        return Outcome("HTTP $code from ${current.host} (blocked: captcha, rate limit or login)", blocked = true)
                    code !in 200..299 -> return Outcome("HTTP $code from ${current.host}")
                    contentType.startsWith("text/html", ignoreCase = true) ->
                        return Outcome("Got a web page instead of an image from ${current.host} (captcha?)", blocked = true)
                    else -> {
                        connection.inputStream.use { i -> target.outputStream().use { o -> i.copyTo(o) } }
                        return if (target.length() > 0) Outcome() else Outcome("Empty response")
                    }
                }
            } finally {
                connection.disconnect()
            }
        }
        return Outcome("Too many redirects")
    }

    /**
     * Headers saved with the playlist, but with cookies read fresh from LoliSnatcher's webview cookie
     * store - so a captcha solved later in the app (new cf_clearance) is used by the wallpaper too.
     */
    private fun buildHeaders(item: PlaylistItem, requestUrl: String): Map<String, String> {
        val headers = item.headers.filterKeys { !it.startsWith("LS-", ignoreCase = true) }.toMutableMap()
        val fresh = listOfNotNull(
            item.cookieUrl.takeIf { it.isNotBlank() }?.let { webviewCookies(it) },
            webviewCookies(requestUrl),
        ).filter { it.isNotBlank() }.distinct().joinToString("; ")
        if (fresh.isNotBlank()) {
            headers.keys.filter { it.equals("Cookie", ignoreCase = true) }.forEach { headers.remove(it) }
            headers["Cookie"] = fresh
        }
        return headers
    }

    private fun webviewCookies(url: String): String? = try {
        CookieManager.getInstance().getCookie(url)
    } catch (_: Throwable) {
        null // no WebView available
    }

    private fun hostOf(url: String): String = try {
        URL(url).host
    } catch (_: Exception) {
        "local"
    }

    /** Image dimensions, or null if the file can't be decoded. */
    private fun imageSize(file: File): Pair<Int, Int>? {
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.absolutePath, opts)
        return if (opts.outWidth > 0 && opts.outHeight > 0) opts.outWidth to opts.outHeight else null
    }

    private fun isMeteredNetwork(context: Context): Boolean {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return true
            return !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        }
        @Suppress("DEPRECATION")
        return cm.isActiveNetworkMetered
    }
}
