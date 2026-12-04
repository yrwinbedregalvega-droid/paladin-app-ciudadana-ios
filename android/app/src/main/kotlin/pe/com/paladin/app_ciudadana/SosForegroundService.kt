package pe.com.paladin.app_ciudadana

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

/**
 * Servicio Foreground táctico para emergencia SOS activa.
 * Mantiene los privilegios de cámara, micrófono, ubicación, CPU (WakeLock)
 * y red (WifiLock) cuando el ciudadano minimiza la app o apaga la pantalla.
 */
class SosForegroundService : Service() {

    companion object {
        private const val TAG = "SosForegroundService"
        const val ACTION_START = "pe.com.paladin.app_ciudadana.START_SOS_STREAM"
        const val ACTION_STOP = "pe.com.paladin.app_ciudadana.STOP_SOS_STREAM"
        const val ACTION_OPEN_SOS = "pe.com.paladin.app_ciudadana.OPEN_SOS"

        const val EXTRA_ALERT_ID = "alertId"
        const val EXTRA_HAS_CAMERA = "hasCamera"
        const val EXTRA_HAS_MICROPHONE = "hasMicrophone"

        private const val CHANNEL_ID = "PaladinSosLiveChannel"
        private const val NOTIFICATION_ID = 995
        private const val REQ_CODE_OPEN_SOS = 2005
        private const val MAX_WAKELOCK_MS = 4 * 60 * 60 * 1000L
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    @Volatile
    private var currentAlertId: String? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSosServiceCompletely()
            return START_NOT_STICKY
        }

        val incomingAlertId = intent?.getStringExtra(EXTRA_ALERT_ID)?.trim()
        if (!incomingAlertId.isNullOrEmpty()) {
            currentAlertId = incomingAlertId
        }
        val hasCamera = intent?.getBooleanExtra(EXTRA_HAS_CAMERA, true) ?: true
        val hasMicrophone = intent?.getBooleanExtra(EXTRA_HAS_MICROPHONE, true) ?: true

        acquireHardwareLocks()
        startForegroundWithLegalTypes(
            buildNotification(currentAlertId, hasCamera, hasMicrophone),
            hasCamera = hasCamera,
            hasMicrophone = hasMicrophone
        )

        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSosServiceCompletely()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        releaseHardwareLocks()
        super.onDestroy()
    }

    private fun stopSosServiceCompletely() {
        currentAlertId = null
        releaseHardwareLocks()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {}
        stopSelf()
    }

    @SuppressLint("WakelockTimeout")
    private fun acquireHardwareLocks() {
        try {
            if (wakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                wakeLock = pm?.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "PaladinCiudadana:SosWakeLock"
                )?.apply {
                    setReferenceCounted(false)
                }
            }
            if (wakeLock?.isHeld == false) {
                wakeLock?.acquire(MAX_WAKELOCK_MS)
            }
        } catch (e: Exception) {
            Log.w(TAG, "No se pudo adquirir WakeLock SOS: ${e.message}")
        }

        try {
            if (wifiLock == null) {
                val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                val lockMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                } else {
                    @Suppress("DEPRECATION")
                    WifiManager.WIFI_MODE_FULL_HIGH_PERF
                }
                wifiLock = wm?.createWifiLock(lockMode, "PaladinCiudadana:SosWifiLock")?.apply {
                    setReferenceCounted(false)
                }
            }
            if (wifiLock?.isHeld == false) {
                wifiLock?.acquire()
            }
        } catch (e: Exception) {
            Log.w(TAG, "No se pudo adquirir WifiLock SOS: ${e.message}")
        }
    }

    private fun releaseHardwareLocks() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {}
        wakeLock = null

        try {
            if (wifiLock?.isHeld == true) {
                wifiLock?.release()
            }
        } catch (_: Exception) {}
        wifiLock = null
    }

    private fun resolveLegalForegroundTypes(hasCamera: Boolean, hasMicrophone: Boolean): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            } else {
                0
            }
        }
        var types = 0
        val camGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.CAMERA
        ) == PackageManager.PERMISSION_GRANTED
        val micGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
        val locGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED || ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED

        if (hasCamera && camGranted) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
        }
        if (hasMicrophone && micGranted) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
        }
        if (locGranted) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
        }
        if (types == 0) {
            types = ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
        }
        return types
    }

    private fun startForegroundWithLegalTypes(
        notification: Notification,
        hasCamera: Boolean,
        hasMicrophone: Boolean
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val primaryTypes = resolveLegalForegroundTypes(hasCamera, hasMicrophone)
            val candidates = mutableListOf(primaryTypes)
            val micLocFallback = resolveLegalForegroundTypes(hasCamera = false, hasMicrophone = hasMicrophone)
            if (micLocFallback != primaryTypes) candidates.add(micLocFallback)
            if (ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC !in candidates) {
                candidates.add(ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            }
            for (typeMask in candidates) {
                try {
                    startForeground(NOTIFICATION_ID, notification, typeMask)
                    return
                } catch (e: Exception) {
                    Log.w(TAG, "FGS fallback tras rechazo de tipo $typeMask: ${e.message}")
                }
            }
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error iniciando foreground SOS: ${e.message}")
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Emergencia SOS en Vivo",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Mantiene la transmisión de audio y video SOS activa en segundo plano."
                setSound(null, null)
                enableVibration(false)
                setShowBadge(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun buildNotification(
        alertId: String?,
        hasCamera: Boolean,
        hasMicrophone: Boolean
    ): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            action = ACTION_OPEN_SOS
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
        }
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            REQ_CODE_OPEN_SOS,
            launchIntent,
            piFlags
        )

        val title = if (!alertId.isNullOrBlank()) {
            "SOS #$alertId Activo — En Vivo"
        } else {
            "Emergencia SOS Activa — En Vivo"
        }
        val mediaSummary = when {
            hasCamera && hasMicrophone -> "Transmitiendo video y audio continuo hacia la Central (incluso minimizada)."
            hasMicrophone -> "Transmitiendo audio continuo hacia la Central (incluso minimizada)."
            else -> "Enlace táctico de emergencia activo en segundo plano."
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(mediaSummary)
            .setStyle(NotificationCompat.BigTextStyle().bigText(mediaSummary))
            .setSmallIcon(R.mipmap.launcher_icon)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setOngoing(true)
            .setSilent(true)
            .setContentIntent(contentPendingIntent)
            .build()
    }
}
