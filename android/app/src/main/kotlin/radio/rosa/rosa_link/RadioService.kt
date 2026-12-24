// SPDX-License-Identifier: GPL-3.0-or-later
package radio.rosa.rosa_link

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager

/** Keeps the existing Flutter BLE session running. Never opens a device or keys RF. */
class RadioService : Service() {
    companion object {
        private const val CHANNEL = "connected_radio"
        private const val LEASE_MS = 45000L
        private var current: RadioService? = null

        // Both method channel calls and service callbacks run on the main thread.
        fun renew(): Boolean {
            val service = current ?: return false
            service.extendLease()
            return true
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private val expire = Runnable { stopSelf() }
    private lateinit var cpu: PowerManager.WakeLock

    override fun onCreate() {
        super.onCreate()
        cpu = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "RosaLink:BleSession")
            .apply { setReferenceCounted(false) }
    }

    private fun extendLease() {
        // A suspended CPU would miss the radio's 6.8 s deadline. Only the
        // connected Dart session renews this bounded lock. No screen lock.
        cpu.acquire(LEASE_MS + 5000L)
        handler.removeCallbacks(expire)
        handler.postDelayed(expire, LEASE_MS)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val open = PendingIntent.getActivity(this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(CHANNEL, "Radio conectada", NotificationManager.IMPORTANCE_LOW)
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder.setSmallIcon(R.drawable.ic_radio_link)
            .setContentTitle("Rosa Link · Radio conectada")
            .setContentText("Toca para volver a la app o desconectar la radio.")
            .setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false)
            .setContentIntent(open).build()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(904, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } else {
            startForeground(904, notification)
        }
        current = this
        extendLease()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (current === this) current = null
        handler.removeCallbacks(expire)
        if (cpu.isHeld) cpu.release()
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
