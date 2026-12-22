package com.noaisu.loliSnatcher.wallpaper

import android.app.KeyguardManager
import android.app.WallpaperColors
import android.app.WallpaperManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LightingColorFilter
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.Shader
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.service.wallpaper.WallpaperService
import android.util.Log
import android.view.SurfaceHolder
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * LoliSnatcher live wallpaper. Images come from a playlist built by the Flutter side
 * (using LoliSnatcher's own booru handlers), see [WallpaperRepository].
 *
 * Features: crop / fit / fill, parallax with launcher pages, Ken Burns drift, crossfade,
 * blur / saturation / tint / dim / vignette effects, double tap for next image, timed rotation
 * and dynamic (Material You) colours. Nothing is drawn or scheduled while invisible.
 */
class BooruWallpaperService : WallpaperService() {

    override fun onCreateEngine(): Engine = BooruEngine()

    /**
     * A processed image plus, for images that don't fit the screen shape, its blurred backdrop,
     * and a strongly blurred copy for the lock screen (discreet mode).
     */
    private class Frame(val image: Bitmap, val background: Bitmap?, val locked: Bitmap?)

    inner class BooruEngine : Engine(), WallpaperRepository.Listener {
        private val handler = Handler(Looper.getMainLooper())
        private val processExecutor = Executors.newSingleThreadExecutor { r ->
            Thread(r, "ls-wallpaper-process").apply { isDaemon = true }
        }

        private var config: WallpaperConfig = WallpaperConfig()

        private var rawBitmap: Bitmap? = null
        private var currentFrame: Frame? = null
        private var previousFrame: Frame? = null
        private var loadGeneration = 0
        private var computedColors: Any? = null // WallpaperColors on API 27+

        private var crossfading = false
        private var crossfadeStart = 0L

        private var visible = false
        private var surfaceValid = false
        private var width = 0
        private var height = 0
        private var xOffset = 0.5f

        private var lastTapAt = 0L
        private var lastTapX = 0
        private var lastTapY = 0

        private val bitmapPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        private val backgroundPaint = Paint(Paint.FILTER_BITMAP_FLAG).apply {
            // darken the blurred backdrop so the real image stands out
            colorFilter = LightingColorFilter(0xFF8A8A8A.toInt(), 0)
        }
        private val vignettePaint = Paint()
        private val clockPaint = Paint()
        private val keyguardManager by lazy { ctx.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager }
        private var unlockReceiver: BroadcastReceiver? = null
        private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textAlign = Paint.Align.CENTER
        }
        private val matrix = Matrix()

        private val drawRunnable = Runnable { drawFrame() }
        private val rotationRunnable = Runnable { onRotationTick() }

        private val ctx: Context get() = this@BooruWallpaperService

        // ------------------------------------------------------------ lifecycle

        override fun onCreate(surfaceHolder: SurfaceHolder) {
            super.onCreate(surfaceHolder)
            setOffsetNotificationsEnabled(true)
            config = WallpaperRepository.getConfig(ctx)
            computedColors = loadColors()
            WallpaperRepository.addListener(ctx, this)
            // redraw without the discreet blur as soon as the phone is unlocked
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(c: Context, intent: Intent) {
                    if (config.lockScreenBlur > 0) handler.post { drawFrame() }
                }
            }
            val filter = IntentFilter(Intent.ACTION_USER_PRESENT).apply { addAction(Intent.ACTION_SCREEN_ON) }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                ctx.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                ctx.registerReceiver(receiver, filter)
            }
            unlockReceiver = receiver
        }

        override fun onDestroy() {
            WallpaperRepository.removeListener(ctx, this)
            unlockReceiver?.let {
                try {
                    ctx.unregisterReceiver(it)
                } catch (_: Exception) {
                }
            }
            unlockReceiver = null
            handler.removeCallbacksAndMessages(null)
            processExecutor.shutdownNow()
            rawBitmap = null
            currentFrame = null
            previousFrame = null
            super.onDestroy()
        }

        override fun onSurfaceChanged(holder: SurfaceHolder, format: Int, w: Int, h: Int) {
            super.onSurfaceChanged(holder, format, w, h)
            val sizeChanged = w != width || h != height
            width = w
            height = h
            surfaceValid = true
            updateVignette()
            if (rawBitmap == null || sizeChanged) {
                loadCurrent(animate = false)
            }
            drawFrame()
        }

        override fun onSurfaceDestroyed(holder: SurfaceHolder) {
            surfaceValid = false
            handler.removeCallbacks(drawRunnable)
            super.onSurfaceDestroyed(holder)
        }

        override fun onVisibilityChanged(isVisible: Boolean) {
            super.onVisibilityChanged(isVisible)
            if (visible != isVisible) Log.d(TAG, "visible=$isVisible preview=$isPreview")
            visible = isVisible
            if (isVisible) {
                drawFrame()
                scheduleRotation()
            } else {
                handler.removeCallbacks(drawRunnable)
                handler.removeCallbacks(rotationRunnable)
            }
        }

        override fun onOffsetsChanged(
            xOffset: Float,
            yOffset: Float,
            xOffsetStep: Float,
            yOffsetStep: Float,
            xPixelOffset: Int,
            yPixelOffset: Int,
        ) {
            this.xOffset = xOffset
            if (config.parallax && !config.kenBurns) drawFrame()
        }

        override fun onCommand(
            action: String?,
            x: Int,
            y: Int,
            z: Int,
            extras: Bundle?,
            resultRequested: Boolean,
        ): Bundle? {
            if (action == WallpaperManager.COMMAND_TAP && config.doubleTapNext) {
                val now = SystemClock.uptimeMillis()
                if (now - lastTapAt < DOUBLE_TAP_MS && hypot((x - lastTapX).toFloat(), (y - lastTapY).toFloat()) < DOUBLE_TAP_SLOP) {
                    lastTapAt = 0L
                    WallpaperRepository.advance(ctx, force = true)
                } else {
                    lastTapAt = now
                    lastTapX = x
                    lastTapY = y
                }
            }
            return super.onCommand(action, x, y, z, extras, resultRequested)
        }

        override fun onComputeColors(): WallpaperColors? {
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) computedColors as? WallpaperColors else null
        }

        // ------------------------------------------------------------ repository callbacks (any thread)

        override fun onConfigChanged(config: WallpaperConfig) {
            handler.post {
                val old = this.config
                this.config = config
                updateVignette()
                val raw = rawBitmap
                if (config.wideMode == WallpaperConfig.WIDE_SKIP && old.wideMode != config.wideMode &&
                    raw != null && WallpaperConfig.isMismatched(raw.width, raw.height, width, height)
                ) {
                    // current image is one the user now wants skipped
                    WallpaperRepository.advance(ctx, force = true)
                } else if (old.blur != config.blur || old.saturation != config.saturation ||
                    old.tintStrength != config.tintStrength || old.tintColor != config.tintColor ||
                    old.wideMode != config.wideMode || old.lockScreenBlur != config.lockScreenBlur
                ) {
                    reprocess()
                }
                if (old.intervalMinutes != config.intervalMinutes) scheduleRotation()
                drawFrame()
            }
        }

        override fun onImageChanged(file: File) {
            handler.post { loadCurrent(animate = true) }
        }

        // ------------------------------------------------------------ image loading

        private fun targetSize(): Pair<Int, Int> {
            if (width > 0 && height > 0) return width to height
            val dm = ctx.resources.displayMetrics
            return dm.widthPixels to dm.heightPixels
        }

        private fun loadCurrent(animate: Boolean) {
            val generation = ++loadGeneration
            val (w, h) = targetSize()
            val cfg = config
            val file = WallpaperRepository.currentImageFile(ctx)
            processExecutor.execute {
                if (!file.exists()) {
                    if (WallpaperRepository.getPlaylist(ctx).isNotEmpty()) {
                        WallpaperRepository.advance(ctx, force = true)
                    }
                    return@execute
                }
                try {
                    val raw = WallpaperEffects.decode(file, w, h) ?: return@execute
                    val frame = buildFrame(raw, cfg, w, h)
                    val colors = computeColors(frame.image)
                    handler.post {
                        if (generation == loadGeneration) setImage(raw, frame, colors, animate)
                    }
                } catch (e: Throwable) {
                    Log.w(TAG, "Failed to load wallpaper image", e)
                }
            }
        }

        private fun reprocess() {
            val raw = rawBitmap ?: return
            val generation = ++loadGeneration
            val cfg = config
            val (w, h) = targetSize()
            processExecutor.execute {
                try {
                    val frame = buildFrame(raw, cfg, w, h)
                    val colors = computeColors(frame.image)
                    handler.post {
                        if (generation == loadGeneration) setImage(raw, frame, colors, animate = false)
                    }
                } catch (e: Throwable) {
                    Log.w(TAG, "Failed to apply effects", e)
                }
            }
        }

        private fun buildFrame(raw: Bitmap, cfg: WallpaperConfig, w: Int, h: Int): Frame {
            val image = WallpaperEffects.apply(raw, cfg)
            val needsBackground = cfg.wideMode == WallpaperConfig.WIDE_BLUR &&
                WallpaperConfig.isMismatched(raw.width, raw.height, w, h)
            val background = if (needsBackground) WallpaperEffects.background(raw, cfg) else null
            val locked = if (cfg.lockScreenBlur > 0) {
                WallpaperEffects.apply(raw, cfg.copy(blur = max(cfg.blur, cfg.lockScreenBlur)))
            } else {
                null
            }
            return Frame(image, background, locked)
        }

        private fun colorPrefs() = ctx.getSharedPreferences("ls_wallpaper_colors", Context.MODE_PRIVATE)

        private fun saveColors(colors: WallpaperColors) {
            colorPrefs().edit()
                .putInt("primary", colors.primaryColor.toArgb())
                .putInt("secondary", colors.secondaryColor?.toArgb() ?: 0)
                .putInt("tertiary", colors.tertiaryColor?.toArgb() ?: 0)
                .apply()
        }

        private fun loadColors(): Any? {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O_MR1) return null
            val prefs = colorPrefs()
            if (!prefs.contains("primary")) return null
            fun color(key: String): Color? = prefs.getInt(key, 0).takeIf { it != 0 }?.let { Color.valueOf(it) }
            return WallpaperColors(Color.valueOf(prefs.getInt("primary", 0)), color("secondary"), color("tertiary"))
        }

        private fun computeColors(bitmap: Bitmap): Any? {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O_MR1) return null
            return try {
                val scale = 112f / max(bitmap.width, bitmap.height)
                val small = Bitmap.createScaledBitmap(
                    bitmap,
                    max(1, (bitmap.width * scale).toInt()),
                    max(1, (bitmap.height * scale).toInt()),
                    true,
                )
                WallpaperColors.fromBitmap(small)
            } catch (_: Exception) {
                null
            }
        }

        private fun setImage(raw: Bitmap, frame: Frame, colors: Any?, animate: Boolean) {
            val shouldFade = animate && currentFrame != null && config.crossfadeMs > 0
            if (shouldFade) {
                previousFrame = currentFrame
                crossfadeStart = SystemClock.uptimeMillis()
                crossfading = true
            } else {
                previousFrame = null
                crossfading = false
            }
            rawBitmap = raw
            currentFrame = frame
            // Report colours only once and then keep them. When the phone takes its system colours
            // from the wallpaper, every colour change makes Android rebuild the theme and restart the
            // screens of all open apps (this app too, which then lost the user's place in the feed).
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1 && colors != null && computedColors == null) {
                computedColors = colors
                saveColors(colors as WallpaperColors)
                notifyColorsChanged()
            }
            scheduleRotation()
            drawFrame()
        }

        // ------------------------------------------------------------ rotation

        private fun scheduleRotation() {
            handler.removeCallbacks(rotationRunnable)
            if (!visible || config.intervalMinutes <= 0) return
            val intervalMs = config.intervalMinutes * 60_000L
            val elapsed = System.currentTimeMillis() - WallpaperRepository.lastChangeAt(ctx)
            val delay = (intervalMs - elapsed).coerceAtLeast(0L)
            handler.postDelayed(rotationRunnable, delay)
        }

        private fun onRotationTick() {
            if (!visible) return
            if (WallpaperRepository.isChangeDue(ctx)) {
                WallpaperRepository.advance(ctx, force = false)
                // retry later if the change fails (offline, metered...), success reschedules via setImage
                handler.postDelayed(rotationRunnable, RETRY_MS)
            } else {
                scheduleRotation()
            }
        }

        // ------------------------------------------------------------ drawing

        private fun updateVignette() {
            // status bar / clock readability: darkening gradient over the top quarter
            clockPaint.shader = if (width > 0 && height > 0 && config.clockGradient > 0) {
                LinearGradient(
                    0f, 0f, 0f, height * 0.28f,
                    Color.argb((config.clockGradient / 100f * 200).toInt().coerceIn(0, 255), 0, 0, 0),
                    Color.TRANSPARENT,
                    Shader.TileMode.CLAMP,
                )
            } else {
                null
            }
            if (width <= 0 || height <= 0 || config.vignette <= 0) {
                vignettePaint.shader = null
                return
            }
            val edgeAlpha = (config.vignette / 100f * 235).toInt().coerceIn(0, 255)
            vignettePaint.shader = RadialGradient(
                width / 2f,
                height / 2f,
                hypot(width.toFloat(), height.toFloat()) / 2f,
                intArrayOf(Color.TRANSPARENT, Color.TRANSPARENT, Color.argb(edgeAlpha, 0, 0, 0)),
                floatArrayOf(0f, 0.45f, 1f),
                Shader.TileMode.CLAMP,
            )
        }

        /** Scale mode actually used for a frame's foreground image. */
        private fun placementFor(image: Bitmap): String {
            if (WallpaperConfig.isMismatched(image.width, image.height, width, height)) {
                return when (config.wideMode) {
                    WallpaperConfig.WIDE_BLUR, WallpaperConfig.WIDE_BARS -> WallpaperConfig.SCALE_FIT
                    else -> WallpaperConfig.SCALE_CROP // crop & pan (skip mode only reaches here before skipping)
                }
            }
            return config.scaleMode
        }

        private fun buildMatrix(bitmap: Bitmap, now: Long, placement: String): Matrix {
            val bw = bitmap.width.toFloat()
            val bh = bitmap.height.toFloat()
            val cw = width.toFloat()
            val ch = height.toFloat()
            matrix.reset()

            when (placement) {
                WallpaperConfig.SCALE_FIT -> {
                    val s = min(cw / bw, ch / bh)
                    matrix.setScale(s, s)
                    matrix.postTranslate((cw - bw * s) / 2f, (ch - bh * s) / 2f)
                }
                WallpaperConfig.SCALE_FILL -> matrix.setScale(cw / bw, ch / bh)
                else -> {
                    var s = max(cw / bw, ch / bh)
                    if (config.parallax && bw * s < cw * PARALLAX_MIN_EXTRA) {
                        s = cw * PARALLAX_MIN_EXTRA / bw
                    }
                    matrix.setScale(s, s)
                    val extraX = bw * s - cw
                    val dx = if (config.parallax) -extraX * xOffset else -extraX / 2f
                    // tall images: choose which part stays visible (top suits most portrait art)
                    matrix.postTranslate(dx, (ch - bh * s) * (config.cropFocus / 100f))
                }
            }

            if (config.kenBurns) {
                val phase = (now % KEN_BURNS_PERIOD_MS) / KEN_BURNS_PERIOD_MS.toFloat()
                val tri = if (phase < 0.5f) phase * 2f else (1f - phase) * 2f
                val eased = tri * tri * (3f - 2f * tri) // smoothstep
                val zoom = 1f + KEN_BURNS_ZOOM * eased
                matrix.postScale(zoom, zoom, cw * (0.35f + 0.3f * eased), ch * (0.4f + 0.2f * eased))
            }
            return matrix
        }

        private fun drawFrame() {
            handler.removeCallbacks(drawRunnable)
            if (!visible || !surfaceValid || width <= 0 || height <= 0) return

            val now = SystemClock.uptimeMillis()
            var progress = 1f
            if (crossfading) {
                progress = ((now - crossfadeStart).toFloat() / max(1, config.crossfadeMs)).coerceIn(0f, 1f)
                if (progress >= 1f) {
                    crossfading = false
                    previousFrame = null
                }
            }

            val holder = surfaceHolder
            val canvas: Canvas = try {
                holder.lockCanvas()
            } catch (_: Exception) {
                null
            } ?: return

            try {
                canvas.drawColor(config.backgroundColor)

                val prev = previousFrame
                if (crossfading && prev != null) {
                    drawLayer(canvas, prev, 255, now)
                }

                val curr = currentFrame
                if (curr != null) {
                    drawLayer(canvas, curr, if (crossfading) (progress * 255).toInt().coerceIn(0, 255) else 255, now)
                } else {
                    drawPlaceholder(canvas)
                }

                if (config.dim > 0) {
                    canvas.drawColor(Color.argb((config.dim / 100f * 255).toInt(), 0, 0, 0))
                }
                if (vignettePaint.shader != null) {
                    canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), vignettePaint)
                }
                if (clockPaint.shader != null) {
                    canvas.drawRect(0f, 0f, width.toFloat(), height * 0.28f, clockPaint)
                }
            } finally {
                try {
                    holder.unlockCanvasAndPost(canvas)
                } catch (_: Exception) {
                }
            }

            if (crossfading) {
                handler.postDelayed(drawRunnable, FRAME_MS)
            } else if (config.kenBurns && currentFrame != null) {
                handler.postDelayed(drawRunnable, KEN_BURNS_FRAME_MS)
            }
        }

        private fun isLockScreen(): Boolean = try {
            keyguardManager?.isKeyguardLocked == true
        } catch (_: Exception) {
            false
        }

        private fun drawLayer(canvas: Canvas, frame: Frame, alpha: Int, now: Long) {
            val lockedImage = frame.locked
            val image = if (lockedImage != null && !lockedImage.isRecycled && isLockScreen()) lockedImage else frame.image
            if (image.isRecycled) return
            val placement = placementFor(image)

            // when fading in over another image, first fade in our own backdrop, otherwise the old
            // image would stay visible around a fitted one until the fade ends
            if (alpha < 255) {
                canvas.drawColor(Color.argb(alpha, Color.red(config.backgroundColor), Color.green(config.backgroundColor), Color.blue(config.backgroundColor)))
            }

            val background = frame.background
            if (background != null && !background.isRecycled && placement == WallpaperConfig.SCALE_FIT) {
                backgroundPaint.alpha = alpha
                canvas.drawBitmap(background, buildMatrix(background, now, WallpaperConfig.SCALE_CROP), backgroundPaint)
            }

            bitmapPaint.alpha = alpha
            canvas.drawBitmap(image, buildMatrix(image, now, placement), bitmapPaint)
        }

        private fun drawPlaceholder(canvas: Canvas) {
            textPaint.textSize = width / 22f
            val lines = if (WallpaperRepository.getPlaylist(ctx).isEmpty()) {
                listOf("LoliSnatcher Live Wallpaper", "Open LoliSnatcher > Settings >", "Live wallpaper to pick images")
            } else {
                listOf("Loading image...")
            }
            val lineHeight = textPaint.textSize * 1.4f
            var y = height / 2f - lineHeight * (lines.size - 1) / 2f
            lines.forEach {
                canvas.drawText(it, width / 2f, y, textPaint)
                y += lineHeight
            }
        }
    }

    companion object {
        private const val TAG = "LSWallpaper"
        private const val FRAME_MS = 16L
        private const val KEN_BURNS_FRAME_MS = 33L
        private const val KEN_BURNS_PERIOD_MS = 40_000L
        private const val KEN_BURNS_ZOOM = 0.12f
        private const val PARALLAX_MIN_EXTRA = 1.15f
        private const val DOUBLE_TAP_MS = 400L
        private const val DOUBLE_TAP_SLOP = 150f
        private const val RETRY_MS = 5 * 60_000L

        fun component(context: Context) = ComponentName(context, BooruWallpaperService::class.java)

        fun isActive(context: Context): Boolean {
            return try {
                val info = WallpaperManager.getInstance(context).wallpaperInfo
                info?.component == component(context)
            } catch (_: Exception) {
                false
            }
        }
    }
}
