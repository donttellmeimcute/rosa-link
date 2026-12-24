// SPDX-License-Identifier: GPL-3.0-or-later
package radio.rosa.rosa_link

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val serviceIntent get() = Intent(this, RadioService::class.java)
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rosa/radio_session")
        channel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> try {
                    if (Build.VERSION.SDK_INT >= 26) startForegroundService(serviceIntent)
                    else startService(serviceIntent)
                    // Denying notifications does not revoke permission to use Bluetooth.
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
                        !getPreferences(MODE_PRIVATE).getBoolean("askedForNotifications", false)) {
                        getPreferences(MODE_PRIVATE).edit().putBoolean("askedForNotifications", true).apply()
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 904)
                    }
                    result.success(null)
                } catch (e: RuntimeException) {
                    result.error("service", "No se pudo mantener el enlace en segundo plano.", null)
                }
                "renew" -> result.success(RadioService.renew())
                "stop" -> {
                    stopService(serviceIntent)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        stopService(serviceIntent)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
