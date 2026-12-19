package tw.reh.silverpalace.gacha

import android.app.ActivityManager
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.TextUtils
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView

/**
 * 擷取期間畫在遊戲上的懸浮提示膠囊：不可觸碰、不搶焦點，玩家照常操作遊戲。
 *
 * 背景的 App 顯示 Toast 會被系統限流（約 20 秒 3 則），所以優先用本物件，沒權限或失敗時由 [CaptureService.announce] 退回 Toast。
 * 所有方法只能在主執行緒呼叫（MethodChannel handler 本來就在主執行緒）。
 */
object CaptureOverlay {
    /** logcat 標籤。 */
    private const val TAG = "capture.overlay"

    /** 膠囊背景色（不透明；整體透明度由視窗 alpha 控制）。 */
    private const val BACKGROUND_COLOR = 0xFF141C30.toInt()

    /** 膠囊邊框與轉圈的強調色。 */
    private const val ACCENT_COLOR = 0xFFD6A268.toInt()

    /** 膠囊文字色。 */
    private const val TEXT_COLOR = 0xFFDDE3EE.toInt()

    /** 整個視窗的透明度。 */
    private const val WINDOW_ALPHA = 0.8f

    /** 膠囊最大寬度（dp）。 */
    private const val MAX_WIDTH_DP = 480

    /** 膠囊左右與螢幕邊緣的最小間距（dp）。 */
    private const val SCREEN_MARGIN_DP = 16

    /** 膠囊離螢幕下緣的距離（dp）。 */
    private const val BOTTOM_OFFSET_DP = 48

    /** 膠囊圓角（dp）。 */
    private const val CORNER_DP = 24

    /** 膠囊水平內距（dp）。 */
    private const val PADDING_H_DP = 16

    /** 膠囊垂直內距（dp）。 */
    private const val PADDING_V_DP = 10

    /** 邊框粗細（dp）。 */
    private const val STROKE_DP = 1

    /** 轉圈大小（dp）。 */
    private const val SPINNER_DP = 16

    /** 轉圈與文字的間距（dp）。 */
    private const val SPINNER_GAP_DP = 8

    /** 文字大小（sp）。 */
    private const val TEXT_SP = 14f

    /** 文字最多行數。 */
    private const val MAX_LINES = 2

    /** 在主執行緒上排程自動移除。 */
    private val main = Handler(Looper.getMainLooper())

    /** 目前加在視窗管理員上的膠囊；沒有顯示時為 null。 */
    private var pill: LinearLayout? = null

    /** 膠囊內的文字。 */
    private var label: TextView? = null

    /** 膠囊內的轉圈。 */
    private var spinnerView: ProgressBar? = null

    /** 加過膠囊的視窗管理員，移除時要用同一個。 */
    private var windowManager: WindowManager? = null

    /** 本次擷取是否曾經顯示成功；之後沒權限就代表玩家中途關掉了權限。 */
    private var shownThisCapture = false

    /** 時間到自動移除膠囊（保留「曾顯示成功」的記錄）。 */
    private val expire = Runnable { removePill() }

    /** 膠囊被系統從視窗拿掉（不是本物件移除的）時清掉參照，下一次 [show] 才會重新加回去，而不是更新一個看不到的 View。 */
    private val detachWatcher = object : View.OnAttachStateChangeListener {
        override fun onViewAttachedToWindow(v: View) = Unit

        override fun onViewDetachedFromWindow(v: View) {
            if (v !== pill) return
            Log.i(TAG, "overlay removed by system")
            main.removeCallbacks(expire)
            pill = null
            label = null
            spinnerView = null
            windowManager = null
        }
    }

    /** 懸浮權限狀態：`unsupported`（Android 8 以前沒有 `TYPE_APPLICATION_OVERLAY`，或低記憶體裝置）、`granted` 或 `denied`。 */
    fun permission(context: Context): String = when {
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O -> "unsupported"
        context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true -> "unsupported"
        Settings.canDrawOverlays(context) -> "granted"
        else -> "denied"
    }

    /**
     * 顯示（或更新）膠囊並在 [durationMs] 後自動移除，新提示取代舊提示並重新計時；[spinner] 為 true 時文字前有轉圈。
     * 成功回 null，失敗回原因：`unsupported`、`noPermission`、`revoked`（本次擷取顯示過、現在沒權限）、`addViewFailed`。
     */
    fun show(context: Context, text: String, spinner: Boolean, durationMs: Long): String? {
        val app = context.applicationContext
        when (permission(app)) {
            "unsupported" -> return "unsupported"
            "denied" -> {
                removePill()
                return if (shownThisCapture) "revoked" else "noPermission"
            }
        }
        main.removeCallbacks(expire)
        try {
            val view = pill ?: createPill(app)
            update(app, text, spinner)
            if (view !== pill) {
                val manager = app.getSystemService(WindowManager::class.java)
                manager.addView(view, layoutParams(app))
                pill = view
                windowManager = manager
            }
        } catch (e: Exception) {
            Log.w(TAG, "overlay show failed type=${e.javaClass.simpleName}")
            removePill()
            return "addViewFailed"
        }
        shownThisCapture = true
        main.postDelayed(expire, durationMs)
        return null
    }

    /** 立刻移除膠囊並清掉「本次曾顯示成功」；擷取取消、出錯或服務被停掉時呼叫。 */
    fun hide() {
        removePill()
        shownThisCapture = false
    }

    /** 擷取完成：只清掉「本次曾顯示成功」，最後一則膠囊照原本的計時顯示完才移除；下一次擷取的 [show] 會直接取代它。 */
    fun finish() {
        shownThisCapture = false
    }

    /** 取消計時並把膠囊從視窗管理員移除；移除失敗只記型別。 */
    private fun removePill() {
        main.removeCallbacks(expire)
        val view = pill ?: return
        pill = null
        label = null
        spinnerView = null
        try {
            windowManager?.removeView(view)
        } catch (e: Exception) {
            Log.w(TAG, "overlay remove failed type=${e.javaClass.simpleName}")
        }
        windowManager = null
    }

    /** 換上新的文字與轉圈，並依螢幕寬度限制文字的最大寬度。 */
    private fun update(context: Context, text: String, spinner: Boolean) {
        val textView = label ?: return
        val spinnerWidth = if (spinner) dp(context, SPINNER_DP + SPINNER_GAP_DP) else 0
        val pillMax = minOf(
            context.resources.displayMetrics.widthPixels - dp(context, SCREEN_MARGIN_DP * 2),
            dp(context, MAX_WIDTH_DP),
        )
        textView.maxWidth = pillMax - dp(context, PADDING_H_DP * 2 + STROKE_DP * 2) - spinnerWidth
        textView.text = text
        spinnerView?.visibility = if (spinner) View.VISIBLE else View.GONE
    }

    /** 組出膠囊的 View 並記下文字與轉圈的參照。 */
    private fun createPill(context: Context): LinearLayout {
        val spinner = ProgressBar(context).apply {
            isIndeterminate = true
            indeterminateTintList = ColorStateList.valueOf(ACCENT_COLOR)
            layoutParams = LinearLayout.LayoutParams(dp(context, SPINNER_DP), dp(context, SPINNER_DP)).apply {
                marginEnd = dp(context, SPINNER_GAP_DP)
            }
        }
        val text = TextView(context).apply {
            setTextColor(TEXT_COLOR)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, TEXT_SP)
            maxLines = MAX_LINES
            ellipsize = TextUtils.TruncateAt.END
        }
        spinnerView = spinner
        label = text
        return LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(
                dp(context, PADDING_H_DP), dp(context, PADDING_V_DP),
                dp(context, PADDING_H_DP), dp(context, PADDING_V_DP),
            )
            background = GradientDrawable().apply {
                setColor(BACKGROUND_COLOR)
                cornerRadius = dp(context, CORNER_DP).toFloat()
                setStroke(dp(context, STROKE_DP), ACCENT_COLOR)
            }
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            addOnAttachStateChangeListener(detachWatcher)
            addView(spinner)
            addView(text)
        }
    }

    /** 不可觸碰、不搶焦點的應用程式覆蓋視窗參數，置於螢幕下方中間。 */
    private fun layoutParams(context: Context) = WindowManager.LayoutParams(
        WindowManager.LayoutParams.WRAP_CONTENT,
        WindowManager.LayoutParams.WRAP_CONTENT,
        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
        WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
        PixelFormat.TRANSLUCENT,
    ).apply {
        gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
        y = dp(context, BOTTOM_OFFSET_DP)
        alpha = WINDOW_ALPHA
    }

    /** 把 [value] dp 換成像素。 */
    private fun dp(context: Context, value: Int): Int =
        (value * context.resources.displayMetrics.density).toInt()
}
