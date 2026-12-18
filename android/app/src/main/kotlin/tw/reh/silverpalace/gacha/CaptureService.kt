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
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.util.Log
import io.flutter.plugin.common.MethodChannel

/**
 * 擷取期間的前景服務（`specialUse`）：玩家切到遊戲後本 App 在背景，Android 會擋背景 App 的網路，
 * 靠前景服務讓行程保持可連網，本機轉送代理才能繼續運作。
 *
 * 服務與 App 同行程（看門狗用 `pidof` 偵測 App 是否存活）。服務結束時若系統的 `http_proxy`
 * 仍指向本機代理，且有 `WRITE_SECURE_SETTINGS`，就寫回原值作為最後一道還原。
 */
class CaptureService : Service() {
    companion object {
        private const val TAG = "capture.service"
        private const val CHANNEL_ID = "capture"
        private const val NOTIFICATION_ID = 4203
        private const val ACTION_START = "start"
        private const val ACTION_UPDATE = "update"
        private const val ACTION_STOP = "stop"
        private const val ACTION_CANCEL = "cancel"
        private const val EXTRA_CHANNEL_NAME = "channelName"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_TEXT = "text"
        private const val EXTRA_CANCEL_LABEL = "cancelLabel"
        private const val EXTRA_PROXY_PORT = "proxyPort"
        private const val EXTRA_ORIGINAL_PROXY = "originalProxy"
        private const val HTTP_PROXY = "http_proxy"

        /** 目前的 Flutter channel；engine 被回收時為 null。由 [CaptureChannel] 設定。 */
        @Volatile var channel: MethodChannel? = null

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

        /** 更新通知的標題與內容。 */
        fun update(context: Context, title: String, text: String) {
            context.startService(
                Intent(context, CaptureService::class.java)
                    .setAction(ACTION_UPDATE)
                    .putExtra(EXTRA_TITLE, title)
                    .putExtra(EXTRA_TEXT, text)
            )
        }

        /** Dart 要求停止服務（不會通知 Dart）。 */
        fun stop(context: Context) {
            context.startService(Intent(context, CaptureService::class.java).setAction(ACTION_STOP))
        }
    }

    private var cancelLabel = ""
    private var proxyPort = 0
    private var originalProxy: String? = null

    /** 本次停止是否由 Dart 要求；不是的話（系統或玩家停止）`onDestroy` 要通知 Dart。 */
    private var stoppedByDart = false

    /** 本實例是否收過 [ACTION_START]；沒收過的實例（系統重建後收到更新或取消）直接結束。 */
    private var started = false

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
            ACTION_UPDATE -> getSystemService(NotificationManager::class.java).notify(
                NOTIFICATION_ID,
                notification(intent.getStringExtra(EXTRA_TITLE).orEmpty(), intent.getStringExtra(EXTRA_TEXT).orEmpty()),
            )
            ACTION_CANCEL -> {
                Log.i(TAG, "cancel requested from notification")
                val ch = channel
                if (ch == null) Log.w(TAG, "cancel requested but flutter engine is gone") else ch.invokeMethod("cancelRequested", null)
            }
            else -> {
                stoppedByDart = true
                stopForeground(STOP_FOREGROUND_REMOVE)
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
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                intent.getStringExtra(EXTRA_CHANNEL_NAME).orEmpty(),
                NotificationManager.IMPORTANCE_LOW,
            )
        )
        val n = notification(intent.getStringExtra(EXTRA_TITLE).orEmpty(), intent.getStringExtra(EXTRA_TEXT).orEmpty())
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, n)
        }
        Log.i(TAG, "capture service started port=$proxyPort originalProxySet=${originalProxy != null}")
    }

    private fun notification(title: String, text: String): Notification =
        Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setContentIntent(openAppIntent())
            .addAction(cancelAction())
            .build()

    private fun openAppIntent(): PendingIntent = PendingIntent.getActivity(
        this, 0,
        Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun cancelAction(): Notification.Action = Notification.Action.Builder(
        Icon.createWithResource(this, R.mipmap.ic_launcher),
        cancelLabel,
        PendingIntent.getService(
            this, 1,
            Intent(this, CaptureService::class.java).setAction(ACTION_CANCEL),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        ),
    ).build()

    /** 系統的代理仍指向本機代理時寫回原值；沒有 `WRITE_SECURE_SETTINGS` 或寫入被拒絕就略過。 */
    private fun restoreProxyIfStillOurs() {
        if (proxyPort <= 0) return
        try {
            if (Settings.Global.getString(contentResolver, HTTP_PROXY) != "127.0.0.1:$proxyPort") return
            if (checkSelfPermission(Manifest.permission.WRITE_SECURE_SETTINGS) != PackageManager.PERMISSION_GRANTED) {
                Log.w(TAG, "proxy still points at the local proxy but WRITE_SECURE_SETTINGS is not granted")
                return
            }
            val original = originalProxy
            if (original != null) {
                Settings.Global.putString(contentResolver, HTTP_PROXY, original)
            } else {
                Settings.Global.putString(contentResolver, HTTP_PROXY, ":0")
                Settings.Global.putString(contentResolver, HTTP_PROXY, null)
            }
            Log.i(TAG, "restored system proxy on service destroy originalProxySet=${original != null}")
        } catch (e: SecurityException) {
            Log.w(TAG, "restoring system proxy was denied", e)
        } catch (e: Exception) {
            Log.w(TAG, "restoring system proxy failed", e)
        }
    }

    override fun onDestroy() {
        restoreProxyIfStillOurs()
        if (!stoppedByDart) {
            Log.i(TAG, "capture service destroyed without a stop request")
            channel?.invokeMethod("serviceStopped", null)
        }
        super.onDestroy()
    }
}
