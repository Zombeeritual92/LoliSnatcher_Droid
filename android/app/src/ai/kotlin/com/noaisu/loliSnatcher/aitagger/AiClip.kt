package com.noaisu.loliSnatcher.aitagger

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import android.util.Log
import java.io.File
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Optional CLIP image encoder (OpenAI CLIP ViT-B/32, MIT, int8 ONNX export by Xenova), ~89 MB, user-downloaded.
 *
 * Turns an image into a 512-number "what it looks like" vector. Dart compares it against fixed descriptions
 * ("a real photo", "an anime drawing"...) to catch photos / deepfakes / edits, and against posts the user flagged.
 */
object AiClip {
    private const val TAG = "LSAiClip"
    private const val REVISION = "6b7c523703ae26e39be4b03774966f8571c7f523"
    private const val URL_MODEL =
        "https://huggingface.co/Xenova/clip-vit-base-patch32/resolve/$REVISION/onnx/vision_model_quantized.onnx"
    const val MODEL_NAME = "clip-vit-base-patch32 (int8)"
    private const val SIZE = 224
    private const val IDLE_RELEASE_MS = 3 * 60 * 1000L

    private val MEAN = floatArrayOf(0.48145466f, 0.4578275f, 0.40821073f)
    private val STD = floatArrayOf(0.26862954f, 0.26130258f, 0.27577711f)

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile private var downloading = false
    @Volatile private var cancelRequested = false
    @Volatile private var downloadedBytes = 0L
    @Volatile private var totalBytes = 0L
    @Volatile private var lastError: String? = null

    private var session: OrtSession? = null
    private var lastInferenceMs = 0L
    private val releaseRunnable = Runnable { executor.execute { releaseSession() } }

    private fun dir(context: Context) = File(context.filesDir, "ai_clip").apply { mkdirs() }
    private fun modelFile(context: Context) = File(dir(context), "vision_model_quantized.onnx")

    fun isDownloaded(context: Context) = modelFile(context).isFile

    fun status(context: Context): Map<String, Any?> = mapOf(
        "model" to MODEL_NAME,
        "supported" to AiTagger.isSupported,
        "downloaded" to isDownloaded(context),
        "sizeBytes" to (if (modelFile(context).isFile) modelFile(context).length() else 0L),
        "downloading" to downloading,
        "downloadedBytes" to downloadedBytes,
        "totalBytes" to totalBytes,
        "loaded" to (session != null),
        "lastInferenceMs" to lastInferenceMs,
        "error" to lastError,
    )

    fun startDownload(context: Context) {
        if (downloading || !AiTagger.isSupported) return
        downloading = true
        cancelRequested = false
        lastError = null
        downloadedBytes = 0L
        totalBytes = 0L
        Thread({
            try {
                if (dir(context).usableSpace < 200L * 1024 * 1024 && !modelFile(context).isFile) {
                    throw IllegalStateException("Not enough free storage (needs about 200 MB)")
                }
                download(URL_MODEL, modelFile(context))
                Log.i(TAG, "Model downloaded (${modelFile(context).length()} bytes)")
            } catch (e: Exception) {
                lastError = if (cancelRequested) "Download cancelled" else (e.localizedMessage ?: e.toString())
                Log.w(TAG, "Download failed: $lastError")
            } finally {
                downloading = false
            }
        }, "ai-clip-download").start()
    }

    fun cancelDownload() {
        cancelRequested = true
    }

    private fun download(url: String, target: File) {
        if (target.isFile && target.length() > 0) return
        val part = File(target.path + ".part")
        val existing = if (part.isFile) part.length() else 0L
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            instanceFollowRedirects = true
            connectTimeout = 20_000
            readTimeout = 60_000
            setRequestProperty("User-Agent", "LoliSnatcher")
            if (existing > 0) setRequestProperty("Range", "bytes=$existing-")
        }
        try {
            val code = conn.responseCode
            val resumed = code == HttpURLConnection.HTTP_PARTIAL
            if (code != HttpURLConnection.HTTP_OK && !resumed) throw IllegalStateException("HTTP $code")
            val start = if (resumed) existing else 0L
            val length = conn.contentLengthLong
            totalBytes = if (length > 0) start + length else 0L
            downloadedBytes = start
            RandomAccessFile(part, "rw").use { out ->
                out.setLength(start)
                out.seek(start)
                conn.inputStream.use { input ->
                    val buf = ByteArray(256 * 1024)
                    while (true) {
                        if (cancelRequested) throw InterruptedException("cancelled")
                        val n = input.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                        downloadedBytes += n
                    }
                }
            }
            if (!part.renameTo(target)) throw IllegalStateException("Could not save ${target.name}")
        } finally {
            conn.disconnect()
        }
    }

    fun delete(context: Context) {
        cancelDownload()
        executor.execute {
            releaseSession()
            dir(context).listFiles()?.forEach { it.delete() }
        }
    }

    fun release() {
        executor.execute { releaseSession() }
    }

    /** Returns the L2-normalised image embedding (512 floats) on the main thread. */
    fun embed(context: Context, bytes: ByteArray, callback: (Result<FloatArray>) -> Unit) {
        executor.execute {
            val result = runCatching { embedBlocking(context, bytes) }
            mainHandler.removeCallbacks(releaseRunnable)
            mainHandler.postDelayed(releaseRunnable, IDLE_RELEASE_MS)
            mainHandler.post { callback(result) }
        }
    }

    private fun ensureSession(context: Context): OrtSession {
        session?.let { return it }
        if (!AiTagger.isSupported) throw IllegalStateException("Only available on 64-bit ARM devices")
        if (!isDownloaded(context)) throw IllegalStateException("CLIP model is not downloaded")
        val started = System.currentTimeMillis()
        val options = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads(2)
            setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
        }
        val s = OrtEnvironment.getEnvironment().createSession(modelFile(context).absolutePath, options)
        session = s
        Log.i(TAG, "Model loaded in ${System.currentTimeMillis() - started} ms")
        return s
    }

    private fun releaseSession() {
        session?.close()
        session = null
    }

    private fun embedBlocking(context: Context, bytes: ByteArray): FloatArray {
        val s = ensureSession(context)
        val started = System.currentTimeMillis()
        val input = preprocess(bytes)
        val vec = OnnxTensor.createTensor(OrtEnvironment.getEnvironment(), input, longArrayOf(1, 3, SIZE.toLong(), SIZE.toLong()))
            .use { tensor ->
                s.run(mapOf("pixel_values" to tensor)).use { output ->
                    @Suppress("UNCHECKED_CAST")
                    (output[0].value as Array<FloatArray>)[0].copyOf()
                }
            }
        var norm = 0f
        for (v in vec) norm += v * v
        norm = sqrt(norm).takeIf { it > 0f } ?: 1f
        for (i in vec.indices) vec[i] /= norm
        lastInferenceMs = System.currentTimeMillis() - started
        return vec
    }

    /** CLIP preprocessing: shortest side to 224, centre crop, RGB, mean/std normalised, NCHW. */
    private fun preprocess(bytes: ByteArray): java.nio.FloatBuffer {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw IllegalArgumentException("Not a decodable image")
        var sample = 1
        while (min(bounds.outWidth, bounds.outHeight) / (sample * 2) >= SIZE) sample *= 2
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }) ?: throw IllegalArgumentException("Not a decodable image")

        val scale = SIZE.toFloat() / min(decoded.width, decoded.height)
        val w = max(SIZE, (decoded.width * scale).toInt())
        val h = max(SIZE, (decoded.height * scale).toInt())
        val left = (w - SIZE) / 2
        val top = (h - SIZE) / 2
        val out = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
        Canvas(out).drawBitmap(decoded, null, Rect(-left, -top, w - left, h - top), Paint(Paint.FILTER_BITMAP_FLAG))
        decoded.recycle()

        val pixels = IntArray(SIZE * SIZE)
        out.getPixels(pixels, 0, SIZE, 0, 0, SIZE, SIZE)
        out.recycle()

        val plane = SIZE * SIZE
        val buffer = ByteBuffer.allocateDirect(plane * 3 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
        for (c in 0 until 3) {
            val shift = 16 - c * 8 // R, G, B
            for (i in 0 until plane) {
                buffer.put((((pixels[i] shr shift) and 0xFF) / 255f - MEAN[c]) / STD[c])
            }
        }
        buffer.rewind()
        return buffer
    }
}
