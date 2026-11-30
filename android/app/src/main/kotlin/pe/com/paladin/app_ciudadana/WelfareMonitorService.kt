package pe.com.paladin.app_ciudadana

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.net.URLEncoder
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.math.max

/**
 * Servicio en primer plano nativo para Verificación de Bienestar.
 * - Mantiene GPS y temporizador activos con pantalla apagada.
 * - Al vencer el tiempo sin confirmación, mantiene la alerta viva enviando ubicación GPS
 *   y consultando el estado en Central hasta que el operador confirme el bienestar y cierre el incidente.
 */
class WelfareMonitorService : Service() {

    companion object {
        private const val TAG = "WelfareMonitorService"
        const val ACTION_START = "pe.com.paladin.app_ciudadana.START_WELFARE"
        const val ACTION_STOP = "pe.com.paladin.app_ciudadana.STOP_WELFARE"
        const val ACTION_PRE_WARN = "pe.com.paladin.app_ciudadana.WELFARE_PRE_WARN"
        const val ACTION_CHECK_EXPIRE = "pe.com.paladin.app_ciudadana.CHECK_WELFARE_EXPIRE"
        const val ACTION_OPEN_WELFARE = "pe.com.paladin.app_ciudadana.OPEN_WELFARE"

        const val EXTRA_CHECK_ID = "checkId"
        const val EXTRA_END_TIME_MS = "endTimeMs"
        const val EXTRA_BASE_URL = "baseUrl"
        const val EXTRA_AUTH_TOKEN = "authToken"
        const val EXTRA_USER_ID = "userId"
        const val EXTRA_PENDING_CONFIRMATION = "pendingConfirmation"
        const val EXTRA_NAVIGATE_TO = "navigate_to"

        private const val PREFS_NAME = "paladin_welfare_prefs"
        private const val KEY_ACTIVE = "active"
        private const val KEY_CHECK_ID = "check_id"
        private const val KEY_END_TIME_MS = "end_time_ms"
        private const val KEY_START_TIME_MS = "start_time_ms"
        private const val KEY_BASE_URL = "base_url"
        private const val KEY_AUTH_TOKEN = "auth_token"
        private const val KEY_USER_ID = "user_id"
        private const val KEY_PRE_WARN_SHOWN = "pre_warn_shown"
        private const val KEY_PENDING_CONFIRMATION = "pending_confirmation"
        private const val KEY_EXPIRY_ALERT_SHOWN = "expiry_alert_shown"

        private const val MONITOR_CHANNEL_ID = "PaladinWelfareMonitor"
        private const val ALERT_CHANNEL_ID = "PaladinWelfareAlert"
        private const val NOTIFICATION_ID = 997
        private const val ALERT_NOTIFICATION_ID = 996
        private const val REQ_CODE_OPEN = 2001
        private const val REQ_CODE_PRE_WARN = 2002
        private const val REQ_CODE_EXPIRE = 2003
        private const val TICK_INTERVAL_MS = 15_000L
    }

    private data class HttpResult(val code: Int, val body: String)

    private val httpClient = OkHttpClient.Builder()
        .connectTimeout(8, TimeUnit.SECONDS)
        .writeTimeout(8, TimeUnit.SECONDS)
        .readTimeout(8, TimeUnit.SECONDS)
        .build()

    private val networkExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var locationThread: HandlerThread? = null
    private var locationManager: LocationManager? = null
    private var wakeLock: PowerManager.WakeLock? = null

    @Volatile private var activeCheckId: String? = null
    @Volatile private var endTimeMs: Long = 0L
    @Volatile private var startTimeMs: Long = 0L
    @Volatile private var baseUrl: String = ""
    @Volatile private var authToken: String = ""
    @Volatile private var userId: String = ""
    @Volatile private var preWarnShown: Boolean = false
    @Volatile private var pendingConfirmation: Boolean = false
    @Volatile private var expiryAlertShown: Boolean = false
    @Volatile private var latestLocation: Location? = null
    @Volatile private var isLocationRegistered: Boolean = false
    @Volatile private var isStopped: Boolean = false

    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            if (isBetterLocation(location, latestLocation)) {
                latestLocation = location
            }
        }
        @Deprecated("Deprecated in Android API 29")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {}
    }

    private val periodicRunnable = object : Runnable {
        override fun run() {
            if (isStopped || activeCheckId.isNullOrBlank()) return
            val now = System.currentTimeMillis()
            val remainingMs = endTimeMs - now

            if (!pendingConfirmation && remainingMs <= 0L) {
                enterPendingConfirmationMode(triggerFinalPing = true)
                mainHandler.postDelayed(this, TICK_INTERVAL_MS)
                return
            }

            if (pendingConfirmation) {
                updateOngoingText(
                    "Alerta Activa — Esperando Confirmación de Central",
                    "La Central verificará tu bienestar por llamada o app. Tu GPS sigue activo en segundo plano."
                )
            } else {
                updateOngoingNotification(remainingMs)
                maybeTriggerPreWarning(remainingMs)
            }

            sendLocationUpdateAndPollStatusAsync()
            mainHandler.postDelayed(this, TICK_INTERVAL_MS)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        locationManager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        createChannels()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (action == ACTION_STOP) {
            stopMonitoringCompletely()
            return START_NOT_STICKY
        }

        if (action == ACTION_START && intent != null) {
            val checkId = intent.getStringExtra(EXTRA_CHECK_ID).orEmpty()
            val endMs = intent.getLongExtra(EXTRA_END_TIME_MS, 0L)
            val url = intent.getStringExtra(EXTRA_BASE_URL).orEmpty().trimEnd('/')
            val token = intent.getStringExtra(EXTRA_AUTH_TOKEN).orEmpty()
            val uid = intent.getStringExtra(EXTRA_USER_ID).orEmpty()
            val pending = intent.getBooleanExtra(EXTRA_PENDING_CONFIRMATION, false)

            if (checkId.isBlank() || (!pending && endMs <= System.currentTimeMillis()) || url.isBlank()) {
                stopMonitoringCompletely()
                return START_NOT_STICKY
            }

            activeCheckId = checkId
            endTimeMs = endMs
            startTimeMs = System.currentTimeMillis()
            baseUrl = url
            authToken = token
            userId = uid
            preWarnShown = pending
            pendingConfirmation = pending
            expiryAlertShown = pending
            isStopped = false
            persistState()
        } else {
            if (!restoreState() || activeCheckId.isNullOrBlank()) {
                startForegroundCompat(
                    buildOngoingNotification("Monitoreo de Bienestar Activo", "Verificando estado de bienestar...")
                )
                stopMonitoringCompletely()
                return START_NOT_STICKY
            }
            isStopped = false
        }

        val now = System.currentTimeMillis()
        val remainingMs = endTimeMs - now

        if (pendingConfirmation || remainingMs <= 0L || (action == ACTION_CHECK_EXPIRE && remainingMs <= 2000L)) {
            startForegroundCompat(
                buildOngoingNotification(
                    "Alerta Activa — Esperando Confirmación de Central",
                    "Tu alerta de bienestar sigue abierta hasta confirmación de la Central."
                )
            )
            acquireWakeLock(3_600_000L)
            registerLocationUpdates()
            enterPendingConfirmationMode(triggerFinalPing = !pendingConfirmation)
        } else {
            startForegroundCompat(
                buildOngoingNotification("Monitoreo de Bienestar Activo", formatStatusText(max(0L, remainingMs)))
            )
            if (action == ACTION_PRE_WARN) {
                maybeTriggerPreWarning(remainingMs, forceNotify = true)
            }
            acquireWakeLock(remainingMs + 3_600_000L)
            registerLocationUpdates()
            scheduleSystemAlarms()
        }

        mainHandler.removeCallbacks(periodicRunnable)
        mainHandler.post(periodicRunnable)

        return START_STICKY
    }

    private fun startForegroundCompat(notification: Notification) {
        val hasLocationPerm =
            ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val fgType = if (hasLocationPerm) {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION or ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                } else {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                }
                startForeground(NOTIFICATION_ID, notification, fgType)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (sec: SecurityException) {
            Log.w(TAG, "Fallback foreground type por restricción de permiso: ${sec.message}")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        }
    }

    private fun acquireWakeLock(timeoutMs: Long) {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Paladin::WelfareMonitorLock").apply {
                setReferenceCounted(false)
                acquire(timeoutMs.coerceIn(60_000L, 12 * 3600_000L))
            }
        } catch (e: Exception) {
            Log.w(TAG, "No se pudo adquirir WakeLock: ${e.message}")
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {}
        wakeLock = null
    }

    @SuppressLint("MissingPermission")
    private fun registerLocationUpdates() {
        if (isLocationRegistered) return
        val hasPerm =
            ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!hasPerm) return

        val lm = locationManager ?: return
        try {
            if (locationThread == null) {
                locationThread = HandlerThread("PaladinWelfareGps").apply { start() }
            }
            val looper = locationThread?.looper ?: Looper.getMainLooper()

            listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER).forEach { provider ->
                try {
                    if (lm.isProviderEnabled(provider)) {
                        lm.getLastKnownLocation(provider)?.let { cached ->
                            if (isBetterLocation(cached, latestLocation)) {
                                latestLocation = cached
                            }
                        }
                        lm.requestLocationUpdates(provider, 10_000L, 0f, locationListener, looper)
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "Error registrando proveedor $provider: ${e.message}")
                }
            }
            isLocationRegistered = true
        } catch (e: Exception) {
            Log.w(TAG, "Error iniciando GPS nativo de bienestar: ${e.message}")
        }
    }

    private fun unregisterLocationUpdates() {
        if (isLocationRegistered) {
            try {
                locationManager?.removeUpdates(locationListener)
            } catch (_: Exception) {}
            isLocationRegistered = false
        }
        try {
            locationThread?.quitSafely()
        } catch (_: Exception) {}
        locationThread = null
    }

    private fun resolveBestLocation(): Location? {
        val current = latestLocation
        if (current != null && System.currentTimeMillis() - current.time <= 45_000L) {
            return current
        }
        val lm = locationManager ?: return current
        val hasPerm =
            ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!hasPerm) return current

        var best = current
        for (provider in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
            try {
                if (lm.isProviderEnabled(provider)) {
                    val candidate = lm.getLastKnownLocation(provider)
                    if (candidate != null && isBetterLocation(candidate, best)) {
                        best = candidate
                    }
                }
            } catch (_: Exception) {}
        }
        latestLocation = best
        return best
    }

    private fun isBetterLocation(candidate: Location, currentBest: Location?): Boolean {
        if (currentBest == null) return true
        val timeDelta = candidate.time - currentBest.time
        if (timeDelta > 30_000L) return true
        if (timeDelta < -30_000L) return false
        val accuracyDelta = candidate.accuracy - currentBest.accuracy
        return accuracyDelta < 0 || (timeDelta >= 0 && accuracyDelta <= 50f)
    }

    private fun enterPendingConfirmationMode(triggerFinalPing: Boolean) {
        pendingConfirmation = true
        cancelSystemAlarms()
        if (!expiryAlertShown) {
            expiryAlertShown = true
            showAlertNotification(
                title = "Alerta de Bienestar Activa",
                body = "No confirmaste a tiempo. La alerta permanecerá abierta hasta que la Central confirme tu bienestar.",
                withAlarmTone = true
            )
        }
        persistState()
        updateOngoingText(
            "Alerta Activa — Esperando Confirmación de Central",
            "La Central verificará tu bienestar por llamada o app. Tu GPS sigue activo en segundo plano."
        )
        if (triggerFinalPing) {
            sendLocationUpdateAndPollStatusAsync()
        }
    }

    private fun sendLocationUpdateAndPollStatusAsync() {
        val checkId = activeCheckId ?: return
        val url = baseUrl
        if (url.isBlank()) return
        val loc = resolveBestLocation()

        networkExecutor.execute {
            if (isStopped) return@execute
            try {
                if (loc != null) {
                    val payload = JSONObject().apply {
                        put("checkId", checkId)
                        put("location", JSONObject().apply {
                            put("lat", loc.latitude)
                            put("lon", loc.longitude)
                        })
                    }.toString()

                    var resp = postJson("$url/api/welfare/update-location", payload)
                    if (resp.code == 401 && userId.isNotBlank() && refreshCitizenTokenSync()) {
                        resp = postJson("$url/api/welfare/update-location", payload)
                    }

                    if (resp.code == 200 && resp.body.isNotBlank()) {
                        val parsed = JSONObject(resp.body)
                        if (parsed.optBoolean("resolved", false)) {
                            pollServerConfirmationAndCloseIfResolved()
                            return@execute
                        }
                    } else if (resp.code == 404) {
                        pollServerConfirmationAndCloseIfResolved()
                        return@execute
                    }
                }

                // Cuando esperamos confirmación oficial de Central, consultar /status cada ciclo
                if (pendingConfirmation) {
                    pollServerConfirmationAndCloseIfResolved()
                }
            } catch (e: Exception) {
                Log.w(TAG, "Fallo actualizando/verificando estado de bienestar: ${e.message}")
            }
        }
    }

    private fun pollServerConfirmationAndCloseIfResolved() {
        if (baseUrl.isBlank() || userId.isBlank() || isStopped) return
        try {
            val encodedUid = URLEncoder.encode(userId, "UTF-8")
            var resp = getRequest("$baseUrl/api/welfare/status/$encodedUid")
            if (resp.code == 401 && refreshCitizenTokenSync()) {
                resp = getRequest("$baseUrl/api/welfare/status/$encodedUid")
            }
            if (resp.code != 200 || resp.body.isBlank()) return

            val statusJson = JSONObject(resp.body)
            val stillActive = statusJson.optBoolean("isActive", false)
            val stillPending = statusJson.optBoolean("isAlertPendingConfirmation", false)

            if (stillPending && !pendingConfirmation) {
                mainHandler.post { enterPendingConfirmationMode(triggerFinalPing = false) }
                return
            }

            if (!stillActive && !stillPending) {
                val lastConfirmed = statusJson.optJSONObject("lastConfirmed")
                val confirmedMsg = lastConfirmed?.optString("message", "")?.takeIf { it.isNotBlank() }
                    ?: "La Central de Monitoreo confirmó tu bienestar y cerró tu alerta."
                mainHandler.post {
                    if (pendingConfirmation || expiryAlertShown || lastConfirmed != null) {
                        showAlertNotification(
                            title = "Bienestar Confirmado por Central",
                            body = confirmedMsg,
                            withAlarmTone = false
                        )
                    }
                    stopMonitoringCompletely()
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "Error consultando confirmación de Central: ${e.message}")
        }
    }

    private fun getRequest(targetUrl: String): HttpResult {
        val builder = Request.Builder().url(targetUrl).get()
        if (authToken.isNotBlank()) {
            builder.header("Authorization", "Bearer $authToken")
        }
        httpClient.newCall(builder.build()).execute().use { resp ->
            return HttpResult(resp.code, resp.body?.string().orEmpty())
        }
    }

    private fun postJson(targetUrl: String, jsonBody: String): HttpResult {
        val builder = Request.Builder()
            .url(targetUrl)
            .post(jsonBody.toRequestBody("application/json; charset=utf-8".toMediaType()))
        if (authToken.isNotBlank()) {
            builder.header("Authorization", "Bearer $authToken")
        }
        httpClient.newCall(builder.build()).execute().use { resp ->
            return HttpResult(resp.code, resp.body?.string().orEmpty())
        }
    }

    private fun refreshCitizenTokenSync(): Boolean {
        if (baseUrl.isBlank() || userId.isBlank()) return false
        return try {
            val body = JSONObject().put("userId", userId).toString()
            val req = Request.Builder()
                .url("$baseUrl/api/auth/citizen-session")
                .post(body.toRequestBody("application/json; charset=utf-8".toMediaType()))
                .build()
            httpClient.newCall(req).execute().use { resp ->
                if (resp.isSuccessful) {
                    val txt = resp.body?.string().orEmpty()
                    val parsed = JSONObject(txt)
                    val newToken = parsed.optString("token", "")
                    if (newToken.isNotBlank()) {
                        authToken = newToken
                        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                            .edit()
                            .putString(KEY_AUTH_TOKEN, newToken)
                            .apply()
                        return true
                    }
                }
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun maybeTriggerPreWarning(remainingMs: Long, forceNotify: Boolean = false) {
        val totalDuration = max(0L, endTimeMs - startTimeMs)
        val shouldWarn = forceNotify || (!preWarnShown && remainingMs in 1L..60_000L && totalDuration >= 90_000L)
        if (!shouldWarn || preWarnShown) return

        preWarnShown = true
        persistState()
        val secs = max(1L, remainingMs / 1000L)
        showAlertNotification(
            title = "Último minuto de Bienestar",
            body = "Quedan ${secs}s. Si llegaste a salvo, abre Paladín y presiona 'Estoy a Salvo'.",
            withAlarmTone = true
        )
    }

    private fun scheduleSystemAlarms() {
        val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val now = System.currentTimeMillis()
        val totalDuration = max(0L, endTimeMs - startTimeMs)

        if (totalDuration >= 90_000L && !preWarnShown && endTimeMs - 60_000L > now + 5_000L) {
            val warnIntent = buildServicePendingIntent(ACTION_PRE_WARN, REQ_CODE_PRE_WARN)
            setAllowWhileIdleAlarm(am, endTimeMs - 60_000L, warnIntent)
        }

        val expireIntent = buildServicePendingIntent(ACTION_CHECK_EXPIRE, REQ_CODE_EXPIRE)
        setAllowWhileIdleAlarm(am, endTimeMs + 1500L, expireIntent)
    }

    private fun cancelSystemAlarms() {
        val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        am.cancel(buildServicePendingIntent(ACTION_PRE_WARN, REQ_CODE_PRE_WARN))
        am.cancel(buildServicePendingIntent(ACTION_CHECK_EXPIRE, REQ_CODE_EXPIRE))
    }

    private fun setAllowWhileIdleAlarm(am: AlarmManager, triggerAtMs: Long, pi: PendingIntent) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
            }
        } catch (e: Exception) {
            Log.w(TAG, "No se pudo programar alarma de respaldo: ${e.message}")
        }
    }

    private fun buildServicePendingIntent(action: String, requestCode: Int): PendingIntent {
        val i = Intent(this, WelfareMonitorService::class.java).apply { this.action = action }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            PendingIntent.getForegroundService(this, requestCode, i, flags)
        } else {
            PendingIntent.getService(this, requestCode, i, flags)
        }
    }

    private fun buildOpenWelfarePendingIntent(): PendingIntent {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            action = ACTION_OPEN_WELFARE
            putExtra(EXTRA_NAVIGATE_TO, "welfare")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            this,
            REQ_CODE_OPEN,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun buildOngoingNotification(title: String, statusText: String): Notification {
        val openPi = buildOpenWelfarePendingIntent()
        return NotificationCompat.Builder(this, MONITOR_CHANNEL_ID)
            .setSmallIcon(R.mipmap.launcher_icon)
            .setContentTitle(title)
            .setContentText(statusText)
            .setStyle(NotificationCompat.BigTextStyle().bigText(statusText))
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openPi)
            .build()
    }

    private fun updateOngoingNotification(remainingMs: Long) {
        updateOngoingText("Monitoreo de Bienestar Activo", formatStatusText(remainingMs))
    }

    private fun updateOngoingText(title: String, body: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        nm.notify(NOTIFICATION_ID, buildOngoingNotification(title, body))
    }

    private fun showAlertNotification(title: String, body: String, withAlarmTone: Boolean) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val openPi = buildOpenWelfarePendingIntent()
        val builder = NotificationCompat.Builder(this, ALERT_CHANNEL_ID)
            .setSmallIcon(R.mipmap.launcher_icon)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setAutoCancel(true)
            .setContentIntent(openPi)

        if (withAlarmTone) {
            try {
                val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                builder.setSound(soundUri)
            } catch (_: Exception) {}
            triggerBriefVibration()
        }

        nm.notify(ALERT_NOTIFICATION_ID, builder.build())
    }

    private fun triggerBriefVibration() {
        try {
            val pattern = longArrayOf(0, 350, 200, 350)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator?.vibrate(VibrationEffect.createWaveform(pattern, -1))
            } else {
                @Suppress("DEPRECATION")
                val v = getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    v?.vibrate(VibrationEffect.createWaveform(pattern, -1))
                } else {
                    @Suppress("DEPRECATION")
                    v?.vibrate(pattern, -1)
                }
            }
        } catch (_: Exception) {}
    }

    private fun formatStatusText(remainingMs: Long): String {
        val totalSec = max(0L, remainingMs / 1000L)
        val mins = totalSec / 60L
        val secs = totalSec % 60L
        val formatted = String.format("%02d:%02d", mins, secs)
        return "Tiempo restante: $formatted • GPS protegido en segundo plano. Toca para confirmar 'Estoy a Salvo'."
    }

    private fun createChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

        val monitorChannel = NotificationChannel(
            MONITOR_CHANNEL_ID,
            "Monitoreo de Bienestar",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            setSound(null, null)
            enableVibration(false)
            setShowBadge(false)
        }
        nm.createNotificationChannel(monitorChannel)

        val alertChannel = NotificationChannel(
            ALERT_CHANNEL_ID,
            "Avisos de Bienestar",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            enableVibration(true)
        }
        nm.createNotificationChannel(alertChannel)
    }

    private fun persistState() {
        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_ACTIVE, true)
            .putString(KEY_CHECK_ID, activeCheckId)
            .putLong(KEY_END_TIME_MS, endTimeMs)
            .putLong(KEY_START_TIME_MS, startTimeMs)
            .putString(KEY_BASE_URL, baseUrl)
            .putString(KEY_AUTH_TOKEN, authToken)
            .putString(KEY_USER_ID, userId)
            .putBoolean(KEY_PRE_WARN_SHOWN, preWarnShown)
            .putBoolean(KEY_PENDING_CONFIRMATION, pendingConfirmation)
            .putBoolean(KEY_EXPIRY_ALERT_SHOWN, expiryAlertShown)
            .apply()
    }

    private fun restoreState(): Boolean {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_ACTIVE, false)) return false
        activeCheckId = prefs.getString(KEY_CHECK_ID, null)
        endTimeMs = prefs.getLong(KEY_END_TIME_MS, 0L)
        startTimeMs = prefs.getLong(KEY_START_TIME_MS, System.currentTimeMillis())
        baseUrl = prefs.getString(KEY_BASE_URL, "").orEmpty()
        authToken = prefs.getString(KEY_AUTH_TOKEN, "").orEmpty()
        userId = prefs.getString(KEY_USER_ID, "").orEmpty()
        preWarnShown = prefs.getBoolean(KEY_PRE_WARN_SHOWN, false)
        pendingConfirmation = prefs.getBoolean(KEY_PENDING_CONFIRMATION, false)
        expiryAlertShown = prefs.getBoolean(KEY_EXPIRY_ALERT_SHOWN, false)
        return !activeCheckId.isNullOrBlank() && baseUrl.isNotBlank()
    }

    private fun clearPersistedState() {
        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .apply()
    }

    private fun stopMonitoringCompletely() {
        isStopped = true
        stopMonitoringInternal(clearPrefs = true)
    }

    private fun stopMonitoringInternal(clearPrefs: Boolean) {
        mainHandler.removeCallbacks(periodicRunnable)
        cancelSystemAlarms()
        unregisterLocationUpdates()
        releaseWakeLock()
        activeCheckId = null
        pendingConfirmation = false
        expiryAlertShown = false
        if (clearPrefs) clearPersistedState()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    override fun onDestroy() {
        isStopped = true
        mainHandler.removeCallbacks(periodicRunnable)
        unregisterLocationUpdates()
        releaseWakeLock()
        networkExecutor.shutdownNow()
        super.onDestroy()
    }
}
