package com.noaisu.loliSnatcher.wallpaper

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Bitmap decoding and the "baked" effects (blur, saturation, tint). Dim and vignette are cheap
 * overlays drawn per frame by the engine, so changing them doesn't need re-processing.
 */
object WallpaperEffects {
    private const val MAX_DIMENSION = 4096
    private const val BACKGROUND_BLUR = 20

    /** Decodes [file] subsampled so it is not much larger than the screen. */
    fun decode(file: File, screenW: Int, screenH: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.absolutePath, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        // need ~1.5x the screen on the longer side for parallax / zoom headroom
        val reqW = max(1, (screenW * 1.5f).roundToInt())
        val reqH = max(1, (screenH * 1.5f).roundToInt())
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= reqW && bounds.outHeight / (sample * 2) >= reqH) {
            sample *= 2
        }
        while (bounds.outWidth / sample > MAX_DIMENSION || bounds.outHeight / sample > MAX_DIMENSION) {
            sample *= 2
        }
        val opts = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        return try {
            BitmapFactory.decodeFile(file.absolutePath, opts)
        } catch (_: OutOfMemoryError) {
            null
        }
    }

    /** Returns a new bitmap with blur / colour effects applied, or [src] itself if none are enabled. */
    fun apply(src: Bitmap, config: WallpaperConfig): Bitmap {
        var result = src

        if (config.blur > 0) {
            result = blur(result, config.blur, factor = 4)
        }

        return applyColor(src, result, config)
    }

    /**
     * Heavily blurred, small copy of [src] used to fill the screen behind images that don't match
     * the screen shape. Colour effects are applied too so it matches the foreground.
     */
    fun background(src: Bitmap, config: WallpaperConfig): Bitmap {
        val blurred = blur(src, BACKGROUND_BLUR, factor = 8)
        return applyColor(src, blurred, config)
    }

    private fun applyColor(src: Bitmap, input: Bitmap, config: WallpaperConfig): Bitmap {
        var result = input
        val needsColor = config.saturation != 100 || config.tintStrength > 0
        if (needsColor) {
            val out = Bitmap.createBitmap(result.width, result.height, Bitmap.Config.ARGB_8888)
            val paint = Paint(Paint.FILTER_BITMAP_FLAG).apply {
                colorFilter = ColorMatrixColorFilter(colorMatrix(config))
            }
            Canvas(out).drawBitmap(result, 0f, 0f, paint)
            if (result !== src) result.recycle()
            result = out
        }

        return result
    }

    private fun colorMatrix(config: WallpaperConfig): ColorMatrix {
        val matrix = ColorMatrix().apply { setSaturation(config.saturation / 100f) }
        if (config.tintStrength > 0) {
            val t = config.tintStrength / 100f
            val keep = 1f - t
            val tint = ColorMatrix(
                floatArrayOf(
                    keep, 0f, 0f, 0f, Color.red(config.tintColor) * t,
                    0f, keep, 0f, 0f, Color.green(config.tintColor) * t,
                    0f, 0f, keep, 0f, Color.blue(config.tintColor) * t,
                    0f, 0f, 0f, 1f, 0f,
                ),
            )
            matrix.postConcat(tint)
        }
        return matrix
    }

    /**
     * Fast blur: downscale, run three box blur passes (≈ gaussian), keep it small -
     * the engine upscales it with bitmap filtering when drawing, which smooths it further.
     */
    private fun blur(src: Bitmap, strength: Int, factor: Int): Bitmap {
        val w = max(1, src.width / factor)
        val h = max(1, src.height / factor)
        val small = Bitmap.createScaledBitmap(src, w, h, true)
        val radius = max(1, (strength * 0.6f).roundToInt())

        val pixels = IntArray(w * h)
        small.getPixels(pixels, 0, w, 0, 0, w, h)
        val buffer = IntArray(w * h)
        repeat(3) {
            boxBlurHorizontal(pixels, buffer, w, h, radius)
            boxBlurVertical(buffer, pixels, w, h, radius)
        }
        // createScaledBitmap may return src itself (same size) - never modify or recycle the source
        val out = if (small.isMutable && small !== src) small else small.copy(Bitmap.Config.ARGB_8888, true)
        out.setPixels(pixels, 0, w, 0, 0, w, h)
        if (out !== small && small !== src) small.recycle()
        return out
    }

    private fun boxBlurHorizontal(src: IntArray, dst: IntArray, w: Int, h: Int, r: Int) {
        val div = r * 2 + 1
        for (y in 0 until h) {
            val row = y * w
            var sr = 0; var sg = 0; var sb = 0
            for (i in -r..r) {
                val p = src[row + i.coerceIn(0, w - 1)]
                sr += (p shr 16) and 0xFF; sg += (p shr 8) and 0xFF; sb += p and 0xFF
            }
            for (x in 0 until w) {
                dst[row + x] = (0xFF shl 24) or ((sr / div) shl 16) or ((sg / div) shl 8) or (sb / div)
                val pOut = src[row + (x - r).coerceIn(0, w - 1)]
                val pIn = src[row + (x + r + 1).coerceIn(0, w - 1)]
                sr += ((pIn shr 16) and 0xFF) - ((pOut shr 16) and 0xFF)
                sg += ((pIn shr 8) and 0xFF) - ((pOut shr 8) and 0xFF)
                sb += (pIn and 0xFF) - (pOut and 0xFF)
            }
        }
    }

    private fun boxBlurVertical(src: IntArray, dst: IntArray, w: Int, h: Int, r: Int) {
        val div = r * 2 + 1
        for (x in 0 until w) {
            var sr = 0; var sg = 0; var sb = 0
            for (i in -r..r) {
                val p = src[i.coerceIn(0, h - 1) * w + x]
                sr += (p shr 16) and 0xFF; sg += (p shr 8) and 0xFF; sb += p and 0xFF
            }
            for (y in 0 until h) {
                dst[y * w + x] = (0xFF shl 24) or ((sr / div) shl 16) or ((sg / div) shl 8) or (sb / div)
                val pOut = src[(y - r).coerceIn(0, h - 1) * w + x]
                val pIn = src[(y + r + 1).coerceIn(0, h - 1) * w + x]
                sr += ((pIn shr 16) and 0xFF) - ((pOut shr 16) and 0xFF)
                sg += ((pIn shr 8) and 0xFF) - ((pOut shr 8) and 0xFF)
                sb += (pIn and 0xFF) - (pOut and 0xFF)
            }
        }
    }
}
