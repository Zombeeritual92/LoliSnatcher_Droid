package com.noaisu.loliSnatcher

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.drawable.Icon
import android.os.Build
import kotlin.math.max

/**
 * Puts a shortcut on the home screen that opens the app with a picture the user chose.
 *
 * Android has no way to change an app's own launcher icon to any image, so this is the closest
 * thing: the user can then remove the normal icon from the home screen and keep this one.
 */
object HomeShortcut {
    // adaptive icons are 108dp, of which the middle 72dp is visible
    private const val SIZE = 432
    private const val VISIBLE = 288

    /** Returns "ok", "unsupported" or "bad_image". */
    fun pin(activity: Activity, bytes: ByteArray): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return "unsupported"
        val manager = activity.getSystemService(ShortcutManager::class.java) ?: return "unsupported"
        if (!manager.isRequestPinShortcutSupported) return "unsupported"

        val source = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return "bad_image"
        val icon = makeAdaptive(source)
        source.recycle()

        // open the same launcher entry the app icon uses, so an already open app is brought back
        // instead of starting a second copy
        val launcher = findLauncherComponent(activity)
        val intent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
            component = launcher
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        }
        val label = activity.packageManager.getApplicationLabel(activity.applicationInfo).toString()

        val info = ShortcutInfo.Builder(activity, "custom_icon_${System.currentTimeMillis()}")
            .setShortLabel(label)
            .setIcon(Icon.createWithAdaptiveBitmap(icon))
            .setIntent(intent)
            .build()
        return if (manager.requestPinShortcut(info, null)) "ok" else "unsupported"
    }

    private fun findLauncherComponent(activity: Activity): ComponentName {
        val query = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER).setPackage(activity.packageName)
        val found = activity.packageManager.queryIntentActivities(query, 0).firstOrNull()?.activityInfo
        return if (found != null) ComponentName(found.packageName, found.name) else ComponentName(activity, MainActivity::class.java)
    }

    /** Scales the picture so it fills the visible part of the icon; the hidden border gets its average colour. */
    private fun makeAdaptive(source: Bitmap): Bitmap {
        val out = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val average = Bitmap.createScaledBitmap(source, 1, 1, true)
        canvas.drawColor(average.getPixel(0, 0) or (0xFF shl 24))
        average.recycle()

        val scale = max(VISIBLE.toFloat() / source.width, VISIBLE.toFloat() / source.height)
        val w = source.width * scale
        val h = source.height * scale
        val left = (SIZE - w) / 2f
        val top = (SIZE - h) / 2f
        canvas.drawBitmap(source, null, RectF(left, top, left + w, top + h), Paint(Paint.FILTER_BITMAP_FLAG))
        return out
    }
}
