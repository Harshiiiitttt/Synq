package dev.synq.synq_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.ResultReceiver

/** Keeps the Flutter LAN server runnable while an explicitly started session is active. */
class SharingService : Service() {
    private var cpuLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val ready = intent?.getParcelableExtra<ResultReceiver>("ready")
        try {
            startForeground(1, sessionNotification())
            if (cpuLock == null) {
                cpuLock = getSystemService(PowerManager::class.java)
                    .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Synq:sharing")
                    .apply { acquire() }
            }
            if (wifiLock == null) {
                wifiLock = applicationContext.getSystemService(WifiManager::class.java)
                    .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "Synq:sharing")
                    .apply { acquire() }
            }
            if (multicastLock == null) {
                try {
                    multicastLock = applicationContext.getSystemService(WifiManager::class.java)
                        .createMulticastLock("Synq:sharing-discovery")
                        .apply { setReferenceCounted(false); acquire() }
                } catch (_: RuntimeException) {
                    // Still accept direct QR and code connections.
                }
            }
            ready?.send(1, null)
        } catch (_: RuntimeException) {
            ready?.send(0, null)
            stopSelf()
        }
        return START_NOT_STICKY
    }

    @Suppress("DEPRECATION")
    private fun sessionNotification(): Notification {
        val channel = "synq_sharing"
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(channel, "Local sharing", NotificationManager.IMPORTANCE_LOW)
            )
            Notification.Builder(this, channel)
        } else {
            Notification.Builder(this)
        }
        val launch = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return builder
            .setSmallIcon(android.R.drawable.stat_sys_upload)
            .setContentTitle("Synq is sharing")
            .setContentText("Tap to open the session or end sharing.")
            .setContentIntent(PendingIntent.getActivity(this, 0, launch, PendingIntent.FLAG_IMMUTABLE))
            .setOngoing(true)
            .build()
    }

    override fun onDestroy() {
        multicastLock?.takeIf { it.isHeld }?.release()
        wifiLock?.takeIf { it.isHeld }?.release()
        cpuLock?.takeIf { it.isHeld }?.release()
        super.onDestroy()
    }
}
