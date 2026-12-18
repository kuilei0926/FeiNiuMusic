package com.feiniu.music.lyrics

import android.content.Context
import android.content.Intent
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView

/**
 * 系统级歌词悬浮窗。窗口不获取焦点，拖动位置持久化；Flutter 只推送歌词状态，
 * 原生层不参与歌词解析或播放控制。
 */
class OverlayFloatingLyrics(private val context: Context) {
    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val prefs = context.getSharedPreferences("floating_lyrics", Context.MODE_PRIVATE)
    private var root: View? = null
    private var currentView: TextView? = null
    private var nextView: TextView? = null
    private var progressView: View? = null

    fun hasOverlayPermission(): Boolean = Settings.canDrawOverlays(context)

    fun openOverlaySettings(): Boolean = try {
        context.startActivity(
            Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${context.packageName}"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        true
    } catch (_: Exception) { false }

    fun update(current: String, next: String, progress: Float, textColor: Int, highlightColor: Int, fontSize: Float) {
        if (!hasOverlayPermission()) {
            hide()
            return
        }
        if (root == null) createWindow(textColor, highlightColor, fontSize)
        currentView?.text = current
        nextView?.text = next
        currentView?.setTextColor(textColor)
        nextView?.setTextColor((textColor and 0x00FFFFFF) or 0x99000000.toInt())
        currentView?.textSize = fontSize.coerceIn(14f, 30f)
        nextView?.textSize = (fontSize * 0.78f).coerceIn(11f, 24f)
        (progressView?.background as? GradientDrawable)?.setColor(highlightColor)
        progressView?.layoutParams?.width = ((context.resources.displayMetrics.widthPixels * 0.68f) * progress.coerceIn(0f, 1f)).toInt()
        progressView?.requestLayout()
        root?.visibility = View.VISIBLE
    }

    private fun createWindow(textColor: Int, highlightColor: Int, fontSize: Float) {
        val density = context.resources.displayMetrics.density
        fun dp(value: Int) = (value * density).toInt()
        val card = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(10), dp(16), dp(9))
            background = GradientDrawable().apply {
                setColor(0xE6222429.toInt())
                cornerRadius = dp(16).toFloat()
                setStroke(dp(1), 0x33FFFFFF)
            }
            elevation = dp(8).toFloat()
        }
        val title = TextView(context).apply {
            text = "歌词"
            setTextColor(0x99FFFFFF.toInt())
            textSize = 10f
            typeface = Typeface.DEFAULT_BOLD
        }
        val current = TextView(context).apply {
            setTextColor(textColor)
            textSize = fontSize
            typeface = Typeface.DEFAULT_BOLD
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        val next = TextView(context).apply {
            setTextColor(0x99FFFFFF.toInt())
            textSize = fontSize * 0.78f
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        val track = View(context).apply {
            background = GradientDrawable().apply {
                setColor(0x33FFFFFF)
                cornerRadius = dp(2).toFloat()
            }
        }
        val progress = View(context).apply {
            background = GradientDrawable().apply {
                setColor(highlightColor)
                cornerRadius = dp(2).toFloat()
            }
        }
        val progressContainer = android.widget.FrameLayout(context).apply {
            addView(track, android.widget.FrameLayout.LayoutParams(-1, dp(2)))
            addView(progress, android.widget.FrameLayout.LayoutParams(0, dp(2)))
        }
        card.addView(title)
        card.addView(current, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(2) })
        card.addView(next, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(2) })
        card.addView(progressContainer, LinearLayout.LayoutParams(-1, dp(2)).apply { topMargin = dp(7) })
        currentView = current
        nextView = next
        progressView = progress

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
        card.setOnTouchListener(object : View.OnTouchListener {
            private var downX = 0f
            private var downY = 0f
            private var startX = 0
            private var startY = 0
            override fun onTouch(view: View, event: MotionEvent): Boolean {
                when (event.action) {
                    MotionEvent.ACTION_DOWN -> {
                        downX = event.rawX
                        downY = event.rawY
                        startX = layout.x
                        startY = layout.y
                        return true
                    }
                    MotionEvent.ACTION_MOVE -> {
                        layout.x = startX + (event.rawX - downX).toInt()
                        layout.y = (startY + (event.rawY - downY).toInt()).coerceAtLeast(0)
                        try { windowManager.updateViewLayout(card, layout) } catch (_: Exception) {}
                        return true
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        prefs.edit().putInt("x", layout.x).putInt("y", layout.y).apply()
                        return true
                    }
                }
                return false
            }
        })
        try {
            windowManager.addView(card, layout)
            root = card
        } catch (_: Exception) {
            root = null
        }
    }

    fun hide() {
        val view = root ?: return
        root = null
        currentView = null
        nextView = null
        progressView = null
        try { windowManager.removeView(view) } catch (_: Exception) {}
    }
}
