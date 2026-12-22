package com.noaisu.loliSnatcher.aitagger

import android.app.Activity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Method channel `com.noaisu.loliSnatcher/ai_tagger` used by the Dart AI tag filter.
 */
object AiTaggerChannel {
    private const val CHANNEL = "com.noaisu.loliSnatcher/ai_tagger"

    fun register(flutterEngine: FlutterEngine, activity: Activity) {
        val context = activity.applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(AiTagger.status(context))
                "download" -> {
                    AiTagger.startDownload(context)
                    result.success(true)
                }
                "cancelDownload" -> {
                    AiTagger.cancelDownload()
                    result.success(true)
                }
                "delete" -> {
                    AiTagger.delete(context)
                    result.success(true)
                }
                "release" -> {
                    AiTagger.release()
                    result.success(true)
                }
                "vocabulary" -> AiTagger.vocabulary(context) { r ->
                    r.fold({ result.success(it) }, { result.error("AI_TAGGER_ERROR", it.localizedMessage, null) })
                }
                "tag" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null) {
                        result.error("BAD_ARGS", "bytes expected", null)
                    } else {
                        AiTagger.tag(context, bytes) { r ->
                            r.fold({ result.success(it) }, { result.error("AI_TAGGER_ERROR", it.localizedMessage, null) })
                        }
                    }
                }
                // ---- CLIP (photo / deepfake detector, look-alikes of flagged posts)
                "clipStatus" -> result.success(AiClip.status(context))
                "clipDownload" -> {
                    AiClip.startDownload(context)
                    result.success(true)
                }
                "clipCancelDownload" -> {
                    AiClip.cancelDownload()
                    result.success(true)
                }
                "clipDelete" -> {
                    AiClip.delete(context)
                    result.success(true)
                }
                "clipEmbed" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null) {
                        result.error("BAD_ARGS", "bytes expected", null)
                    } else {
                        AiClip.embed(context, bytes) { r ->
                            r.fold({ result.success(it) }, { result.error("AI_CLIP_ERROR", it.localizedMessage, null) })
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
