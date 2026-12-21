package tw.reh.silverpalace.gacha

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.os.Build
import android.os.IBinder
import android.os.Process
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.Settings
import android.util.Log
import android.widget.Toast
import io.flutter.plugin.common.MethodChannel

/**
 * 擷取期間的前景服務（`specialUse`）：玩家切到遊戲後本 App 在背景，Android 會擋背景 App 的網路，
 * 靠前景服務讓行程保持可連網，本機轉送代理才能繼續運作。
 *
 * 服務與 App 同行程（看門狗用 `pidof` 偵測 App 是否存活）。服務結束時若系統的 `http_proxy`
 * 仍指向本機代理，且有 `WRITE_SECURE_SETTINGS`，就寫回原值作為最後一道還原。
 *
 * 前景服務會讓行程在 Flutter engine 被回收（玩家滑掉 App、系統回收 Activity）後繼續存活，
 * 但 Dart 的本機代理已隨 engine 停止，系統代理卻還指著它，玩家會斷網，看門狗也看不到行程死亡。
 * 所以 engine 脫離（[CaptureChannel.detach]）、任務被移除、通知取消時 channel 已空，都要結束服務；
 * [onDestroy] 若仍無法還原，且 Dart 不在或任務已被滑掉，就殺掉行程交給 shell 看門狗還原。
 * channel 還在且任務沒被移除時（例如玩家在系統設定停止服務）不殺行程，交給 Dart 的 `serviceStopped` 流程。
 */
class CaptureService : Service() {
    companion object {
        /** logcat 標籤。 */
        private const val TAG = "capture.service"
        /** 擷取通知頻道 ID。 */
        private const val CHANNEL_ID = "capture_v2"
        /** 舊的低重要性頻道 ID（通知會落在「靜音」區），建立新頻道時一併刪除。 */
        private const val LEGACY_CHANNEL_ID = "capture"
        /** 前景服務通知 ID。 */
        private const val NOTIFICATION_ID = 4203
        /** Dart 要求開始擷取的 action。 */
        private const val ACTION_START = "start"
        /** Dart 要求更新通知文字的 action。 */
        private const val ACTION_UPDATE = "update"
        /** Dart 要求停止服務的 action。 */
        private const val ACTION_STOP = "stop"
        /** 通知上「取消」按鈕的 action。 */
        private const val ACTION_CANCEL = "cancel"
        /** 通知頻道名稱的 extra。 */
        private const val EXTRA_CHANNEL_NAME = "channelName"
        /** 通知標題的 extra。 */
        private const val EXTRA_TITLE = "title"
        /** 通知內文的 extra。 */
        private const val EXTRA_TEXT = "text"
        /** 取消按鈕文字的 extra。 */
        private const val EXTRA_CANCEL_LABEL = "cancelLabel"
        /** 通知是否顯示取消按鈕的 extra。 */
        private const val EXTRA_SHOW_CANCEL = "showCancel"
        /** 停止時是否保留最後通知的 extra。 */
        private const val EXTRA_KEEP_NOTIFICATION = "keepNotification"
        /** 本機代理連接埠的 extra。 */
        private const val EXTRA_PROXY_PORT = "proxyPort"
        /** 擷取前原本代理值的 extra。 */
        private const val EXTRA_ORIGINAL_PROXY = "originalProxy"
        /** `Settings.Global` 的全域代理鍵名。 */
        private const val HTTP_PROXY = "http_proxy"

        /** 目前的 Flutter channel；engine 被回收時為 null。由 [CaptureChannel] 設定。 */
        @Volatile var channel: MethodChannel? = null

        /** 本 App 的畫面是否在前景（由 MainActivity 設定）；在前景時擷取結束不必留通知。 */
        @Volatile var appResumed = false

        /** 服務是否在擷取中；[CaptureChannel.detach] 用來決定要不要停止服務。 */
        @Volatile var running = false
            private set

        /** 讀取系統的全域代理（`Settings.Global.HTTP_PROXY`），不需權限；沒設定時為 null。 */
        fun readGlobalProxy(context: Context): String? =
            Settings.Global.getString(context.contentResolver, HTTP_PROXY)

        /**
         * 把全域代理寫成 [value]（null 表示清除：只寫 `:0`，不刪除。系統非同步讀當下的值、非空才更新
         * `global_http_proxy_host`／`port`，緊接著刪除會讓它讀到空值而跳過，全域代理就殘留在本機代理上）。
         * 沒有 `WRITE_SECURE_SETTINGS` 或寫入被拒絕時記 warning 並回 false。
         */
        fun writeGlobalProxy(context: Context, value: String?): Boolean {
            if (context.checkSelfPermission(Manifest.permission.WRITE_SECURE_SETTINGS) != PackageManager.PERMISSION_GRANTED) {
                Log.w(TAG, "writing system proxy skipped: WRITE_SECURE_SETTINGS is not granted")
                return false
            }
            return try {
                val resolver = context.contentResolver
                if (value != null) {
                    Settings.Global.putString(resolver, HTTP_PROXY, value)
                } else {
                    Settings.Global.putString(resolver, HTTP_PROXY, ":0")
                }
                true
            } catch (e: SecurityException) {
                Log.w(TAG, "writing system proxy was denied", e)
                false
            } catch (e: Exception) {
                Log.w(TAG, "writing system proxy failed", e)
                false
            }
        }

        /** 啟動前景服務並顯示通知。 */
        fun start(
            context: Context,
            notificationChannelName: String,
            title: String,
            text: String,
            cancelLabel: String,
            proxyPort: Int,
            originalProxy: String?,
        ) {
            context.startForegroundService(
                Intent(context, CaptureService::class.java)
                    .setAction(ACTION_START)
                    .putExtra(EXTRA_CHANNEL_NAME, notificationChannelName)
                    .putExtra(EXTRA_TITLE, title)
                    .putExtra(EXTRA_TEXT, text)
                    .putExtra(EXTRA_CANCEL_LABEL, cancelLabel)
                    .putExtra(EXTRA_PROXY_PORT, proxyPort)
                    .putExtra(EXTRA_ORIGINAL_PROXY, originalProxy)
            )
        }

        /** 更新通知的標題與內容；[showCancel] 為 false 時拿掉取消按鈕。 */
        fun update(context: Context, title: String, text: String, showCancel: Boolean) {
            context.startService(
                Intent(context, CaptureService::class.java)
                    .setAction(ACTION_UPDATE)
                    .putExtra(EXTRA_TITLE, title)
                    .putExtra(EXTRA_TEXT, text)
                    .putExtra(EXTRA_SHOW_CANCEL, showCancel)
            )
        }

        /** 提示震動的長度（毫秒）。 */
        private const val ANNOUNCE_VIBRATE_MS = 80L

        /** 「讀取中」提示的停留時間（毫秒）。 */
        private const val READING_MS = 5000L

        /** 「已取得全部卡池」提示的停留時間（毫秒）。 */
        private const val LAST_MS = 4000L

        /** 一般「已取得」提示的停留時間（毫秒）。 */
        private const val OBTAINED_MS = 2500L

        /** 最後一則 [announce] 顯示的 Toast，新的提示要先取消它才不會排隊；只在主執行緒存取。 */
        private var lastToast: Toast? = null

        /**
         * 在遊戲上顯示提示：優先用 [CaptureOverlay] 的懸浮膠囊（不受背景 Toast 限流影響），
         * 不行時退回純文字 Toast（Android 11 起背景只能顯示純文字）；不論哪種都先取消上一則還在顯示的 Toast，避免兩者重疊。
         * [vibrate] 為 true 時另外短震動；[spinner] 為 true 時是含轉圈的「讀取中」提示；[last] 為「已取得全部卡池」，停留較久。
         * 必須在主執行緒呼叫；回傳 `overlay` 或 `toast:<原因>`。失敗只記 log，不影響擷取。
         */
        fun announce(
            context: Context,
            text: String,
            vibrate: Boolean = true,
            spinner: Boolean = false,
            last: Boolean = false,
        ): String {
            val app = context.applicationContext
            val durationMs = if (spinner) READING_MS else if (last) LAST_MS else OBTAINED_MS
            val failure = CaptureOverlay.show(app, text, spinner = spinner, durationMs = durationMs)
            lastToast?.cancel()
            lastToast = null
            if (failure != null) {
                try {
                    lastToast = Toast.makeText(
                        app,
                        text,
                        if (spinner || last) Toast.LENGTH_LONG else Toast.LENGTH_SHORT,
                    ).also { it.show() }
                } catch (e: Exception) {
                    Log.w(TAG, "announce toast failed type=${e.javaClass.simpleName}")
                }
            }
            if (vibrate) vibrateOnce(app)
            return if (failure == null) "overlay" else "toast:$failure"
        }

        /** 短震動一下提示玩家；背景的 App 要標成通知類震動，否則系統不會震。失敗只記 log。 */
        private fun vibrateOnce(app: Context) {
            try {
                val vibrator = app.getSystemService(Vibrator::class.java)
                val effect = VibrationEffect.createOneShot(ANNOUNCE_VIBRATE_MS, VibrationEffect.DEFAULT_AMPLITUDE)
                if (Build.VERSION.SDK_INT >= 33) {
                    vibrator.vibrate(effect, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_NOTIFICATION))
                } else {
                    @Suppress("DEPRECATION")
                    vibrator.vibrate(
                        effect,
                        AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT).build(),
                    )
                }
            } catch (e: Exception) {
                Log.w(TAG, "announce vibrate failed type=${e.javaClass.simpleName}")
            }
        }

        /**
         * Dart 要求停止服務（不會通知 Dart）；[keepNotification] 為 true 時把最後的通知留著提示玩家回到 App。
         * [keepNotification] 只在取得全部卡池後為 true，即擷取完成：最後一則懸浮提示照原本的時間顯示完；其餘情況立刻移除。
         */
        fun stop(context: Context, keepNotification: Boolean = false) {
            if (keepNotification) {
                CaptureOverlay.finish()
            } else {
                CaptureOverlay.hide()
                lastToast?.cancel()
                lastToast = null
            }
            context.startService(
                Intent(context, CaptureService::class.java)
                    .setAction(ACTION_STOP)
                    .putExtra(EXTRA_KEEP_NOTIFICATION, keepNotification)
            )
        }

        /** App 回到前景時記下狀態並收掉擷取結束後留下的通知；擷取進行中（服務在前景）時不動通知。 */
        fun onAppResumed(context: Context) {
            appResumed = true
            if (running) return
            context.getSystemService(NotificationManager::class.java).cancel(NOTIFICATION_ID)
        }
    }

    /** 通知上取消按鈕的文字，由 [ACTION_START] 帶入。 */
    private var cancelLabel = ""

    /** 目前通知的標題，停止時保留通知要用。 */
    private var title = ""

    /** 目前通知的內文，停止時保留通知要用。 */
    private var text = ""

    /** 本機代理的連接埠，保底還原時用來判斷系統代理是否仍是本機代理。 */
    private var proxyPort = 0

    /** 擷取前的系統代理值；null 表示當時無代理。 */
    private var originalProxy: String? = null

    /** 本次停止是否由 Dart 要求；不是的話（系統或玩家停止）`onDestroy` 要通知 Dart。 */
    private var stoppedByDart = false

    /** 本實例是否收過 [ACTION_START]；沒收過的實例（系統重建後收到更新或取消）直接結束。 */
    private var started = false

    /** 玩家是否已從最近使用畫面滑掉 App；滑掉後即使 channel 還在，[onDestroy] 也要能殺行程。 */
    private var taskRemoved = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (!started && action != ACTION_START) {
            stoppedByDart = true
            stopSelf()
            return START_NOT_STICKY
        }
        when (action) {
            ACTION_START -> begin(intent!!)
            ACTION_UPDATE -> {
                title = intent.getStringExtra(EXTRA_TITLE).orEmpty()
                text = intent.getStringExtra(EXTRA_TEXT).orEmpty()
                getSystemService(NotificationManager::class.java).notify(
                    NOTIFICATION_ID,
                    notification(title, text, intent.getBooleanExtra(EXTRA_SHOW_CANCEL, true)),
                )
            }
            ACTION_CANCEL -> {
                Log.i(TAG, "cancel requested from notification")
                val ch = channel
                if (ch == null) {
                    Log.w(TAG, "cancel requested but flutter engine is gone, stopping service")
                    stopSelf()
                } else {
                    ch.invokeMethod("cancelRequested", null)
                }
            }
            else -> {
                stoppedByDart = true
                // 擷取已結束：之後到 onDestroy 之間 App 回到前景時，onAppResumed 才會收掉下面保留的通知。
                running = false
                // 玩家已經回到 App 時不用再提示。
                if (intent?.getBooleanExtra(EXTRA_KEEP_NOTIFICATION, false) == true && !appResumed) {
                    // 先脫離前景再重發：還是前景服務的通知時系統會強制維持常駐。
                    stopForeground(STOP_FOREGROUND_DETACH)
                    getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, keptNotification())
                } else {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                }
                stopSelf()
            }
        }
        return START_NOT_STICKY
    }

    /** 記下保底還原所需的資訊，建立通知頻道並進入前景。 */
    private fun begin(intent: Intent) {
        cancelLabel = intent.getStringExtra(EXTRA_CANCEL_LABEL).orEmpty()
        proxyPort = intent.getIntExtra(EXTRA_PROXY_PORT, 0)
        originalProxy = intent.getStringExtra(EXTRA_ORIGINAL_PROXY)
        stoppedByDart = false
        started = true
        running = true
        val manager = getSystemService(NotificationManager::class.java)
        manager.deleteNotificationChannel(LEGACY_CHANNEL_ID)
        // 一般重要性才不會落在「靜音」區；不出聲、不震動（提示震動由 announce 另外處理）。
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                intent.getStringExtra(EXTRA_CHANNEL_NAME).orEmpty(),
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                setSound(null, null)
                enableVibration(false)
            }
        )
        title = intent.getStringExtra(EXTRA_TITLE).orEmpty()
        text = intent.getStringExtra(EXTRA_TEXT).orEmpty()
        val n = notification(title, text)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, n)
        }
        Log.i(TAG, "capture service started port=$proxyPort originalProxySet=${originalProxy != null}")
        // engine 在 ACTION_START 送出後、服務啟動前就脫離：Dart 端已不在，沒人會停服務。
        // 必須先 startForeground 才能停，否則會違反 startForegroundService 的承諾。
        if (channel == null) {
            Log.w(TAG, "flutter engine is gone before the service began, stopping service")
            stoppedByDart = true
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
    }

    /** 組出前景服務通知（點擊開啟 App；[showCancel] 時附取消按鈕）。 */
    private fun notification(title: String, text: String, showCancel: Boolean = true): Notification =
        Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openAppIntent())
            .apply { if (showCancel) addAction(cancelAction()) }
            .build()

    /** 擷取結束後留下的通知：沒有取消按鈕、可滑掉，點了開啟 App 並收掉。 */
    private fun keptNotification(): Notification =
        Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(text)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openAppIntent())
            .build()

    /** 點通知本體時開啟主畫面的 PendingIntent。 */
    private fun openAppIntent(): PendingIntent = PendingIntent.getActivity(
        this, 0,
        Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    /** 通知上的取消按鈕，送出 [ACTION_CANCEL] 給本服務。 */
    private fun cancelAction(): Notification.Action = Notification.Action.Builder(
        Icon.createWithResource(this, R.mipmap.ic_launcher),
        cancelLabel,
        PendingIntent.getService(
            this, 1,
            Intent(this, CaptureService::class.java).setAction(ACTION_CANCEL),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        ),
    ).build()

    /** 系統的 `http_proxy` 目前是否仍指向本機代理；讀取失敗記 warning 並視為否。 */
    private fun proxyStillOurs(): Boolean = try {
        proxyPort > 0 && Settings.Global.getString(contentResolver, HTTP_PROXY) == "127.0.0.1:$proxyPort"
    } catch (e: Exception) {
        Log.w(TAG, "reading system proxy failed port=$proxyPort", e)
        false
    }

    /** 系統的代理仍指向本機代理時寫回原值；沒有 `WRITE_SECURE_SETTINGS` 或寫入被拒絕就略過。 */
    private fun restoreProxyIfStillOurs() {
        if (!proxyStillOurs()) return
        if (writeGlobalProxy(this, originalProxy)) {
            Log.i(TAG, "restored system proxy on service destroy originalProxySet=${originalProxy != null}")
        } else {
            Log.w(TAG, "restoring system proxy on service destroy failed port=$proxyPort")
        }
    }

    /** 玩家從最近使用畫面滑掉 App：擷取中就結束服務，由 [onDestroy] 處理代理還原。 */
    override fun onTaskRemoved(rootIntent: Intent?) {
        if (started) {
            Log.i(TAG, "task removed during capture, stopping service")
            taskRemoved = true
            stopSelf()
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        running = false
        // Dart 要求的停止已在 [stop] 處理過懸浮提示（完成時要讓最後一則照計時顯示完）。
        if (!stoppedByDart) CaptureOverlay.hide()
        restoreProxyIfStillOurs()
        val dartAlive = channel != null
        if (!stoppedByDart) {
            Log.i(TAG, "capture service destroyed without a stop request")
            channel?.invokeMethod("serviceStopped", null)
        }
        // 還原不了、Dart 不在或任務已被滑掉：殺掉行程，讓 shell 看門狗偵測到死亡後還原代理。
        val stillOurs = started && proxyStillOurs()
        val kill = stillOurs && (!dartAlive || taskRemoved)
        Log.i(TAG, "service destroyed proxyStillOurs=$stillOurs dartAlive=$dartAlive taskRemoved=$taskRemoved killProcess=$kill")
        if (kill) Process.killProcess(Process.myPid())
        super.onDestroy()
    }
}
