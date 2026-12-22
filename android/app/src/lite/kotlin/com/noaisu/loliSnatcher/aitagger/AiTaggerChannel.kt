package com.noaisu.loliSnatcher.aitagger

import android.app.Activity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Lite build (--dart-define=LS_AI=false): no AI engine is bundled, so the channel only ever reports "unsupported".
 * The Dart side hides every AI feature in these builds anyway; this just keeps stray calls from failing.
 * The full implementation lives in src/ai/kotlin.
 */
object AiTaggerChannel {
    private const val CHANNEL = "com.noaisu.loliSnatcher/ai_tagger"

    fun register(flutterEngine: FlutterEngine, @Suppress("UNUSED_PARAMETER") activity: Activity) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "status", "clipStatus" -> result.success(mapOf("supported" to false, "downloaded" to false))
                "vocabulary" -> result.success(emptyList<String>())
                else -> result.error("AI_UNAVAILABLE", "This build has no AI filter", null)
            }
        }
    }
}
