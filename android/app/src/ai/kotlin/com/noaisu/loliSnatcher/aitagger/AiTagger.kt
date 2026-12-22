package com.noaisu.loliSnatcher.aitagger

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import ai.onnxruntime.TensorInfo
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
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

@Volatile private var telemetryOff = false

/** Shared ONNX Runtime environment, with its telemetry turned off before first use. */
internal fun ortEnvironment(): OrtEnvironment {
    val env = OrtEnvironment.getEnvironment()
    if (!telemetryOff) {
        runCatching { env.setTelemetry(false) }
            .onFailure { Log.w("AiTagger", "could not disable ONNX Runtime telemetry", it) }
        telemetryOff = true
    }
    return env
}

/**
 * Optional on-device image tagger (WD ViT tagger v3, Apache-2.0, by SmilingWolf).
 *
 * The model is not bundled: the user downloads it (~380 MB) from Hugging Face on demand.
 * Used to recover tags that a booru stripped, so the user's filters can still hide those posts.
 */
object AiTagger {
    private const val TAG = "LSAiTagger"
    private const val REPO = "https://huggingface.co/SmilingWolf/wd-vit-tagger-v3/resolve/main"
    const val MODEL_NAME = "wd-vit-tagger-v3"

    /** Only scores at or above this are returned to Dart (the user's thresholds are applied there). */
    private const val MIN_RETURNED_SCORE = 0.1f
    private const val IDLE_RELEASE_MS = 3 * 60 * 1000L

    private val inferenceExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile private var downloading = false
    @Volatile private var cancelRequested = false
    @Volatile private var downloadedBytes = 0L
    @Volatile private var totalBytes = 0L
    @Volatile private var lastError: String? = null

    // only touched on inferenceExecutor
    private var env: OrtEnvironment? = null
    private var session: OrtSession? = null
    private var inputName = ""
    private var inputSize = 448
    private var labels: List<String> = emptyList()
    private var categories: IntArray = IntArray(0)
    private var lastInferenceMs = 0L

    private val releaseRunnable = Runnable { inferenceExecutor.execute { releaseSession() } }

    private fun dir(context: Context) = File(context.filesDir, "ai_tagger").apply { mkdirs() }
    private fun modelFile(context: Context) = File(dir(context), "model.onnx")
    private fun tagsFile(context: Context) = File(dir(context), "selected_tags.csv")

    fun isDownloaded(context: Context) = modelFile(context).isFile && tagsFile(context).isFile

    /** The ONNX Runtime engine is only shipped for 64-bit ARM (see packaging excludes in build.gradle.kts). */
    val isSupported: Boolean by lazy {
        android.os.Process.is64Bit() && System.getProperty("os.arch").orEmpty().let { it == "aarch64" || it.startsWith("arm64") }
    }

    fun status(context: Context): Map<String, Any?> = mapOf(
        "model" to MODEL_NAME,
        "supported" to isSupported,
        "downloaded" to isDownloaded(context),
        "sizeBytes" to (if (modelFile(context).isFile) modelFile(context).length() else 0L),
        "downloading" to downloading,
        "downloadedBytes" to downloadedBytes,
        "totalBytes" to totalBytes,
        "loaded" to (session != null),
        "lastInferenceMs" to lastInferenceMs,
        "error" to lastError,
    )

    // ---------------------------------------------------------------- download

    fun startDownload(context: Context) {
        if (downloading || !isSupported) return
        downloading = true
        cancelRequested = false
        lastError = null
        downloadedBytes = 0L
        totalBytes = 0L
        Thread({
            try {
                val dir = dir(context)
                if (dir.usableSpace < 600L * 1024 * 1024 && !modelFile(context).isFile) {
                    throw IllegalStateException("Not enough free storage (needs about 600 MB)")
                }
                download("$REPO/selected_tags.csv", tagsFile(context), trackProgress = false)
                download("$REPO/model.onnx", modelFile(context), trackProgress = true)
                Log.i(TAG, "Model downloaded (${modelFile(context).length()} bytes)")
            } catch (e: Exception) {
                lastError = if (cancelRequested) "Download cancelled" else (e.localizedMessage ?: e.toString())
                Log.w(TAG, "Download failed: $lastError")
            } finally {
                downloading = false
            }
        }, "ai-tagger-download").start()
    }

    fun cancelDownload() {
        cancelRequested = true
    }

    /** Downloads to a .part file, resuming it if present, then renames. */
    private fun download(url: String, target: File, trackProgress: Boolean) {
        if (target.isFile && target.length() > 0) {
            if (trackProgress) { downloadedBytes = target.length(); totalBytes = target.length() }
            return
        }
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
            if (code != HttpURLConnection.HTTP_OK && !resumed) {
                throw IllegalStateException("HTTP $code while downloading ${target.name}")
            }
            val start = if (resumed) existing else 0L
            val length = conn.contentLengthLong
            if (trackProgress) {
                totalBytes = if (length > 0) start + length else 0L
                downloadedBytes = start
            }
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
                        if (trackProgress) downloadedBytes += n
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
        inferenceExecutor.execute {
            releaseSession()
            dir(context).listFiles()?.forEach { it.delete() }
        }
    }

    // ---------------------------------------------------------------- inference

    /** Runs on the inference thread; [callback] is invoked on the main thread. */
    fun tag(context: Context, bytes: ByteArray, callback: (Result<Map<String, Double>>) -> Unit) {
        inferenceExecutor.execute {
            val result = runCatching { tagBlocking(context, bytes) }
            mainHandler.removeCallbacks(releaseRunnable)
            mainHandler.postDelayed(releaseRunnable, IDLE_RELEASE_MS)
            mainHandler.post { callback(result) }
        }
    }

    fun vocabulary(context: Context, callback: (Result<List<String>>) -> Unit) {
        inferenceExecutor.execute {
            val result = runCatching {
                if (labels.isEmpty()) loadLabels(context)
                labels.filterIndexed { i, _ -> categories[i] == 0 }
            }
            mainHandler.post { callback(result) }
        }
    }

    fun release() {
        inferenceExecutor.execute { releaseSession() }
    }

    private fun loadLabels(context: Context) {
        val names = ArrayList<String>(11000)
        val cats = ArrayList<Int>(11000)
        tagsFile(context).bufferedReader().useLines { lines ->
            lines.drop(1).forEach { line ->
                // tag_id,name,category,count  (names never contain commas)
                val cols = line.split(',')
                if (cols.size >= 3) {
                    names.add(cols[1])
                    cats.add(cols[2].trim().toIntOrNull() ?: -1)
                }
            }
        }
        labels = names
        categories = cats.toIntArray()
    }

    private fun ensureSession(context: Context): OrtSession {
        session?.let { return it }
        if (!isSupported) throw IllegalStateException("AI tag filter is only available on 64-bit ARM devices")
        if (!isDownloaded(context)) throw IllegalStateException("AI tagger model is not downloaded")
        val started = System.currentTimeMillis()
        if (labels.isEmpty()) loadLabels(context)
        val environment = env ?: ortEnvironment().also { env = it }
        val options = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads(4)
            setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
        }
        val s = environment.createSession(modelFile(context).absolutePath, options)
        inputName = s.inputNames.first()
        val shape = (s.inputInfo[inputName]?.info as? TensorInfo)?.shape
        // NHWC: [batch, height, width, channels]
        inputSize = shape?.getOrNull(1)?.takeIf { it > 0 }?.toInt() ?: 448
        session = s
        Log.i(TAG, "Model loaded in ${System.currentTimeMillis() - started} ms (input $inputSize px, ${labels.size} labels)")
        return s
    }

    private fun releaseSession() {
        session?.close()
        session = null
    }

    private fun tagBlocking(context: Context, bytes: ByteArray): Map<String, Double> {
        val s = ensureSession(context)
        val started = System.currentTimeMillis()
        val size = inputSize
        val input = preprocess(bytes, size)
        val environment = env!!
        val scores = OnnxTensor.createTensor(environment, input, longArrayOf(1, size.toLong(), size.toLong(), 3)).use { tensor ->
            s.run(mapOf(inputName to tensor)).use { output ->
                @Suppress("UNCHECKED_CAST")
                (output[0].value as Array<FloatArray>)[0]
            }
        }
        val out = HashMap<String, Double>()
        for (i in scores.indices) {
            if (i >= labels.size) break
            val cat = categories[i]
            if ((cat == 0 || cat == 4) && scores[i] >= MIN_RETURNED_SCORE) {
                out[labels[i]] = scores[i].toDouble()
            }
        }
        lastInferenceMs = System.currentTimeMillis() - started
        return out
    }

    /** Same as the reference implementation: white background, pad to a white square, resize, BGR float 0-255. */
    private fun preprocess(bytes: ByteArray, size: Int): java.nio.FloatBuffer {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw IllegalArgumentException("Not a decodable image")
        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= size) sample *= 2
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }) ?: throw IllegalArgumentException("Not a decodable image")

        val square = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(square)
        canvas.drawColor(Color.WHITE)
        val scale = size.toFloat() / max(decoded.width, decoded.height)
        val w = (decoded.width * scale).toInt()
        val h = (decoded.height * scale).toInt()
        val left = (size - w) / 2
        val top = (size - h) / 2
        canvas.drawBitmap(decoded, null, Rect(left, top, left + w, top + h), Paint(Paint.FILTER_BITMAP_FLAG))
        decoded.recycle()

        val pixels = IntArray(size * size)
        square.getPixels(pixels, 0, size, 0, 0, size, size)
        square.recycle()

        val buffer = ByteBuffer.allocateDirect(size * size * 3 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
        for (p in pixels) {
            buffer.put((p and 0xFF).toFloat())          // B
            buffer.put(((p shr 8) and 0xFF).toFloat())  // G
            buffer.put(((p shr 16) and 0xFF).toFloat()) // R
        }
        buffer.rewind()
        return buffer
    }
}
