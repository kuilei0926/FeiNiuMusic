package com.feiniu.music.lyrics

import android.content.Context
import android.content.Intent
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.provider.Settings
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import android.view.View

data class FloatingLyricWord(val text: String, val startMs: Long, val endMs: Long)

private class FloatingLockIconView(context: Context) : View(context) {
    var locked: Boolean = false
        set(value) {
            field = value
            invalidate()
        }

    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = Paint.Style.STROKE
        strokeWidth = 2.2f * resources.displayMetrics.density
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val density = resources.displayMetrics.density
        val cx = width / 2f
        val cy = height / 2f
        val body = RectF(cx - 7f * density, cy - 1f * density, cx + 7f * density, cy + 9f * density)
        canvas.drawRoundRect(body, 1.5f * density, 1.5f * density, paint)
        val shackle = RectF(
            cx - 4.5f * density + if (locked) 0f else 2.5f * density,
            cy - 9f * density,
            cx + 4.5f * density + if (locked) 0f else 2.5f * density,
            cy + 2f * density
        )
        val path = android.graphics.Path().apply {
            if (locked) {
                moveTo(shackle.left, cy + 1f * density)
                lineTo(shackle.left, shackle.top + 5f * density)
                quadTo(shackle.left, shackle.top, cx, shackle.top)
                quadTo(shackle.right, shackle.top, shackle.right, shackle.top + 5f * density)
                lineTo(shackle.right, cy + 1f * density)
            } else {
                moveTo(shackle.left, cy + 1f * density)
                lineTo(shackle.left, shackle.top + 5f * density)
                quadTo(shackle.left, shackle.top, cx, shackle.top)
                quadTo(shackle.right, shackle.top, shackle.right, shackle.top + 5f * density)
            }
        }
        canvas.drawPath(path, paint)
    }
}

/**
 * 系统级歌词悬浮窗。解锁时显示半透明操作底板并允许拖动；锁定时背景透明且隐藏操作按钮。
 */
class OverlayFloatingLyrics(private val context: Context) {
    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val prefs = context.getSharedPreferences("floating_lyrics", Context.MODE_PRIVATE)
    private var root: LinearLayout? = null
    private var currentView: TextView? = null
    private var nextView: TextView? = null
    private var lockView: FloatingLockIconView? = null
    private var closeView: TextView? = null
    private var isLocked = prefs.getBoolean("locked", false)
    private var controlsVisible = !isLocked
    var onClose: (() -> Unit)? = null

    fun hasOverlayPermission(): Boolean = Settings.canDrawOverlays(context)

    fun openOverlaySettings(): Boolean = try {
        context.startActivity(
            Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${context.packageName}"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        true
    } catch (_: Exception) { false }

    fun update(
        current: String,
        next: String,
        textColor: Int,
        fontSize: Float,
        words: List<FloatingLyricWord>,
        positionMs: Long
    ) {
        if (!hasOverlayPermission()) {
            hide()
            return
        }
        if (root == null) createWindow(textColor, fontSize)
        currentView?.text = buildKaraokeText(current, words, positionMs, textColor)
        nextView?.text = next
        currentView?.setTextColor(textColor)
        nextView?.setTextColor((textColor and 0x00FFFFFF) or 0xAA000000.toInt())
        currentView?.textSize = fontSize.coerceIn(14f, 30f)
        nextView?.textSize = (fontSize * 0.78f).coerceIn(11f, 24f)
        updateLockIcon()
        updateWindowAppearance()
        root?.visibility = View.VISIBLE
    }

    private fun buildKaraokeText(
        text: String,
        words: List<FloatingLyricWord>,
        positionMs: Long,
        textColor: Int
    ): CharSequence {
        if (words.isEmpty()) return text
        val result = SpannableString(text)
        var offset = 0
        words.forEach { word ->
            val start = text.indexOf(word.text, offset)
            if (start < 0) return@forEach
            val end = (start + word.text.length).coerceAtMost(text.length)
            val color = if (positionMs >= word.startMs) textColor else 0x99FFFFFF.toInt()
            result.setSpan(ForegroundColorSpan(color), start, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            offset = end
        }
        return result
    }

    private fun updateLockIcon() {
        lockView?.locked = isLocked
        lockView?.contentDescription = if (isLocked) "解锁歌词悬浮窗" else "锁定歌词悬浮窗"
    }

    private fun updateWindowAppearance() {
        val container = root ?: return
        container.background = if (isLocked) {
            null
        } else {
            GradientDrawable().apply {
                setColor(0x66000000)
                cornerRadius = 12f * context.resources.displayMetrics.density
            }
        }
        lockView?.visibility = if (controlsVisible) View.VISIBLE else View.GONE
        closeView?.visibility = if (controlsVisible) View.VISIBLE else View.GONE
    }

    private fun createWindow(textColor: Int, fontSize: Float) {
        val density = context.resources.displayMetrics.density
        fun dp(value: Int) = (value * density).toInt()

        val container = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(8), dp(6), dp(8), dp(6))
            setBackgroundColor(Color.TRANSPARENT)
        }
        val currentRow = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val current = TextView(context).apply {
            setTextColor(textColor)
            textSize = fontSize
            typeface = Typeface.DEFAULT_BOLD
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
            setShadowLayer(dp(3).toFloat(), 0f, dp(1).toFloat(), 0xCC000000.toInt())
        }
        val lock = FloatingLockIconView(context).apply {
            contentDescription = "锁定歌词悬浮窗"
            setPadding(dp(6), dp(4), dp(2), dp(4))
            setOnClickListener {
                isLocked = !isLocked
                controlsVisible = !isLocked
                prefs.edit().putBoolean("locked", isLocked).apply()
                updateLockIcon()
                updateWindowAppearance()
            }
        }
        val close = TextView(context).apply {
            text = "×"
            textSize = 25f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            contentDescription = "关闭悬浮歌词"
            setPadding(dp(4), 0, dp(4), 0)
            setOnClickListener {
                hide()
                onClose?.invoke()
            }
        }
        val next = TextView(context).apply {
            setTextColor(0xAAFFFFFF.toInt())
            textSize = fontSize * 0.78f
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
            setShadowLayer(dp(3).toFloat(), 0f, dp(1).toFloat(), 0xCC000000.toInt())
        }
        currentRow.addView(current, LinearLayout.LayoutParams(0, -2, 1f))
        currentRow.addView(lock, LinearLayout.LayoutParams(dp(32), dp(32)))
        currentRow.addView(close, LinearLayout.LayoutParams(dp(28), dp(32)))
        container.addView(currentRow)
        container.addView(next, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(2) })
        currentView = current
        nextView = next
        lockView = lock
        closeView = close

        val savedX = prefs.getInt("x", -1)
        val savedY = prefs.getInt("y", dp(150))
        val width = (context.resources.displayMetrics.widthPixels * 0.88f).toInt()
        val layout = WindowManager.LayoutParams(
            width, WindowManager.LayoutParams.WRAP_CONTENT,
            if (android.os.Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY else WindowManager.LayoutParams.TYPE_PHONE,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            x = if (savedX >= 0) savedX else 0
            y = savedY
        }
        container.setOnClickListener {
            if (isLocked) {
                controlsVisible = !controlsVisible
                updateWindowAppearance()
            }
        }
        container.setOnTouchListener(object : View.OnTouchListener {
            private var downX = 0f
            private var downY = 0f
            private var startX = 0
            private var startY = 0
            private var dragging = false

            override fun onTouch(view: View, event: MotionEvent): Boolean {
                if (isLocked) return false
                when (event.action) {
                    MotionEvent.ACTION_DOWN -> {
                        downX = event.rawX
                        downY = event.rawY
                        startX = layout.x
                        startY = layout.y
                        dragging = false
                        return true
                    }
                    MotionEvent.ACTION_MOVE -> {
                        val dx = event.rawX - downX
                        val dy = event.rawY - downY
                        if (!dragging && (kotlin.math.abs(dx) > dp(4) || kotlin.math.abs(dy) > dp(4))) {
                            dragging = true
                        }
                        if (dragging) {
                            layout.x = startX + dx.toInt()
                            layout.y = (startY + dy.toInt()).coerceAtLeast(0)
                            try { windowManager.updateViewLayout(container, layout) } catch (_: Exception) {}
                        }
                        return true
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        if (dragging) {
                            prefs.edit().putInt("x", layout.x).putInt("y", layout.y).apply()
                        }
                        return true
                    }
                }
                return false
            }
        })
        try {
            windowManager.addView(container, layout)
            root = container
            updateLockIcon()
            updateWindowAppearance()
        } catch (_: Exception) {
            root = null
        }
    }

    fun hide() {
        val view = root ?: return
        root = null
        currentView = null
        nextView = null
        lockView = null
        closeView = null
        try { windowManager.removeView(view) } catch (_: Exception) {}
    }
}
