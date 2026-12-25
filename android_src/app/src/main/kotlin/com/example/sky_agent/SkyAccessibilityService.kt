package com.example.sky_agent

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Intent
import android.graphics.Path
import android.graphics.Rect
import android.os.Bundle
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

class SkyAccessibilityService : AccessibilityService() {
    companion object { @Volatile var instance: SkyAccessibilityService? = null }

    override fun onServiceConnected() { super.onServiceConnected(); instance = this }
    override fun onDestroy() { if (instance === this) instance = null; super.onDestroy() }
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}
    override fun onInterrupt() {}

    fun screenText(): String {
        val root = rootInActiveWindow ?: return ""
        val out = StringBuilder()
        fun walk(node: AccessibilityNodeInfo?, depth: Int) {
            if (node == null || depth > 18 || out.length > 7000) return
            val t = node.text?.toString()?.trim().orEmpty()
            val d = node.contentDescription?.toString()?.trim().orEmpty()
            if (t.isNotEmpty()) out.append(t).append('\n')
            else if (d.isNotEmpty()) out.append(d).append('\n')
            for (i in 0 until node.childCount) walk(node.getChild(i), depth + 1)
        }
        walk(root, 0)
        return out.toString().take(7000)
    }

    fun execute(args: Map<*, *>): Boolean {
        return when (args["type"]?.toString()) {
            "back" -> performGlobalAction(GLOBAL_ACTION_BACK)
            "home" -> performGlobalAction(GLOBAL_ACTION_HOME)
            "recents" -> performGlobalAction(GLOBAL_ACTION_RECENTS)
            "click_text" -> clickText(args["text"]?.toString().orEmpty())
            "type_text" -> typeText(args["text"]?.toString().orEmpty())
            "scroll" -> scroll(args["direction"]?.toString() ?: "down")
            "launch_app" -> launchApp(args["package"]?.toString().orEmpty())
            "tap" -> tap((args["x"] as? Number)?.toFloat() ?: -1f, (args["y"] as? Number)?.toFloat() ?: -1f)
            else -> false
        }
    }

    private fun clickText(target: String): Boolean {
        if (target.isBlank()) return false
        val root = rootInActiveWindow ?: return false
        val nodes = root.findAccessibilityNodeInfosByText(target) ?: return false
        for (node in nodes) {
            var candidate: AccessibilityNodeInfo? = node
            var depth = 0
            while (candidate != null && depth++ < 6) {
                if (candidate.isClickable && candidate.isEnabled) return candidate.performAction(AccessibilityNodeInfo.ACTION_CLICK)
                candidate = candidate.parent
            }
        }
        return false
    }

    private fun typeText(value: String): Boolean {
        val root = rootInActiveWindow ?: return false
        val node = findFocused(root) ?: return false
        val b = Bundle().apply { putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, value) }
        return node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, b)
    }

    private fun findFocused(node: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        if (node.isFocused && (node.isEditable || node.className?.toString()?.contains("EditText") == true)) return node
        for (i in 0 until node.childCount) findFocused(node.getChild(i))?.let { return it }
        return null
    }

    private fun scroll(direction: String): Boolean {
        val root = rootInActiveWindow ?: return false
        val action = if (direction.equals("up", true)) AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD else AccessibilityNodeInfo.ACTION_SCROLL_FORWARD
        fun walk(n: AccessibilityNodeInfo): Boolean {
            if (n.isScrollable && n.performAction(action)) return true
            for (i in 0 until n.childCount) if (walk(n.getChild(i))) return true
            return false
        }
        return walk(root)
    }

    private fun launchApp(pkg: String): Boolean {
        if (pkg.isBlank()) return false
        return try {
            val intent = packageManager.getLaunchIntentForPackage(pkg) ?: return false
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (_: Exception) { false }
    }

    private fun tap(x: Float, y: Float): Boolean {
        if (x < 0 || y < 0) return false
        val path = Path().apply { moveTo(x, y) }
        val gesture = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0, 90))
            .build()
        return dispatchGesture(gesture, null, null)
    }
}
