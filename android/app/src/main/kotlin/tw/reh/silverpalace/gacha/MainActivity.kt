package tw.reh.silverpalace.gacha

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var logAccess: LogAccessChannel? = null
    private var appPrefs: AppPrefsChannel? = null
    private var playUpdateProgress: PlayUpdateProgressChannel? = null
    private var sisterApps: SisterAppsChannel? = null
    private var capture: CaptureChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        logAccess = LogAccessChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        appPrefs = AppPrefsChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        playUpdateProgress =
            PlayUpdateProgressChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        sisterApps = SisterAppsChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        capture = CaptureChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onResume() {
        super.onResume()
        CaptureService.onAppResumed(this)
    }

    override fun onPause() {
        CaptureService.appResumed = false
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        logAccess?.detach()
        logAccess = null
        appPrefs?.detach()
        appPrefs = null
        playUpdateProgress?.detach()
        playUpdateProgress = null
        sisterApps?.detach()
        sisterApps = null
        capture?.detach()
        capture = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (logAccess?.onRequestPermissionsResult(requestCode, grantResults) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
