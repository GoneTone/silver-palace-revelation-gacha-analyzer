package tw.reh.silverpalace.gacha

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 擷取前景服務的橋接，對應 Dart 端 `CaptureServicePlatform`。
 * Dart → Kotlin：`start`、`update`、`announce`、`stop`、`readGlobalProxy`、`writeGlobalProxy`、`apkPath`；Kotlin → Dart（由 [CaptureService] 經 [CaptureService.channel] 呼叫）：
 * `cancelRequested`、`serviceStopped`。
 */
class CaptureChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "tw.reh.silverpalace.gacha/capture"
    }

    /** 與 Dart 溝通的 MethodChannel，建立時同步登記到 [CaptureService.channel]。 */
    private val channel = MethodChannel(messenger, CHANNEL).also {
        it.setMethodCallHandler(this)
        CaptureService.channel = it
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                CaptureService.start(
                    context,
                    notificationChannelName = call.argument<String>("notificationChannelName").orEmpty(),
                    title = call.argument<String>("title").orEmpty(),
                    text = call.argument<String>("text").orEmpty(),
                    cancelLabel = call.argument<String>("cancelLabel").orEmpty(),
                    proxyPort = call.argument<Int>("proxyPort") ?: 0,
                    originalProxy = call.argument<String>("originalProxy"),
                )
                result.success(null)
            }
            "update" -> {
                CaptureService.update(
                    context,
                    title = call.argument<String>("title").orEmpty(),
                    text = call.argument<String>("text").orEmpty(),
                    showCancel = call.argument<Boolean>("showCancel") ?: true,
                )
                result.success(null)
            }
            "announce" -> {
                result.success(
                    CaptureService.announce(
                        context,
                        call.argument<String>("text").orEmpty(),
                        call.argument<Boolean>("vibrate") ?: true,
                        call.argument<Boolean>("spinner") ?: false,
                        call.argument<Boolean>("last") ?: false,
                    )
                )
            }
            "stop" -> {
                CaptureService.stop(context, call.argument<Boolean>("keepNotification") ?: false)
                result.success(null)
            }
            "readGlobalProxy" -> result.success(CaptureService.readGlobalProxy(context))
            "writeGlobalProxy" -> result.success(CaptureService.writeGlobalProxy(context, call.argument<String>("value")))
            "apkPath" -> result.success(context.applicationInfo.sourceDir)
            else -> result.notImplemented()
        }
    }

    /** 解除 channel handler；Dart 端（代理）隨 engine 消失，擷取中的服務也要停止，否則系統代理會卡住。 */
    fun detach() {
        channel.setMethodCallHandler(null)
        if (CaptureService.channel === channel) CaptureService.channel = null
        if (CaptureService.running) CaptureService.stop(context)
    }
}
