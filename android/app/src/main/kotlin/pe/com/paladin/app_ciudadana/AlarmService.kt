package pe.com.paladin.app_ciudadana

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import androidx.core.app.NotificationCompat

class AlarmService : Service() {

    private var mediaPlayer: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    
    // Handler para controlar el tiempo límite
    private val handler = Handler(Looper.getMainLooper())

    companion object {
        const val ACTION_STOP_ALARM = "STOP_ALARM"
        const val ACTION_OPEN_ALERTS = "pe.com.paladin.app_ciudadana.OPEN_ALERTS"
        const val EXTRA_NAVIGATE_TO = "navigate_to"
        const val CHANNEL_ID = "SerenazgoAlarmChannel"
        const val NOTIFICATION_ID = 999
        
        const val PREFS_NAME = "AlertaPrefs"
        const val KEY_ALARM_ACTIVE = "is_alarm_active"
        const val KEY_TITLE = "incident_title"
        const val KEY_BODY = "incident_body"
        
        // REGLA: Duración máxima de 7 segundos
        private const val ALARM_DURATION_MS = 7000L
    }

    override fun onBind(intent: Intent?): IBinder? = null

    // Tarea que se ejecutará a los 7 segundos
    private val stopSoundRunnable = Runnable {
        Log.d("AlarmService", "Tiempo límite de 7s alcanzado. Silenciando alarma.")
        stopSoundAndVibration()
        // NOTA: No llamamos a stopSelf() aquí para que la notificación visual
        // permanezca visible hasta que el usuario la descarte manualmente.
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP_ALARM) {
            stopSelf()
            return START_NOT_STICKY
        }

        val title = intent?.getStringExtra("title") ?: "ALERTA"
        val body = intent?.getStringExtra("body") ?: "Detalle no disponible"
        val severity = intent?.getStringExtra("severity") ?: "info"
        
        Log.d("AlarmService", "Iniciando alarma. Nivel: $severity")

        // 1. Guardar estado (para que el Popup aparezca al abrir la app)
        saveAlarmState(true, title, body)

        // 2. Limpiar temporizadores anteriores si los hubiera
        handler.removeCallbacks(stopSoundRunnable)

        // 3. Iniciar sonido y vibración según severidad
        startAlarmSound(severity)
        startVibration(severity)

        // 4. PROGRAMAR EL APAGADO AUTOMÁTICO EN 7 SEGUNDOS
        handler.postDelayed(stopSoundRunnable, ALARM_DURATION_MS)

        // 5. Mostrar notificación persistente
        val notification = buildFullScreenNotification(title, body)

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            e.printStackTrace()
            stopSelf() 
        }

        return START_STICKY
    }

    private fun saveAlarmState(isActive: Boolean, title: String = "", body: String = "") {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().apply {
            putBoolean(KEY_ALARM_ACTIVE, isActive)
            putString(KEY_TITLE, title)
            putString(KEY_BODY, body)
            apply()
        }
    }

    private fun startAlarmSound(severity: String) {
        try {
            if (mediaPlayer != null) {
                if (mediaPlayer!!.isPlaying) mediaPlayer!!.stop()
                mediaPlayer!!.release()
                mediaPlayer = null
            }

            val soundUri: Uri = when (severity.lowercase()) {
                "critical", "critico", "crítico", "critica", "crítica" -> {
                    // Sonido de sirena personalizado
                    Uri.parse("android.resource://${packageName}/${R.raw.alarm_sound}")
                }
                "warning", "advertencia" -> {
                    RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                }
                else -> { 
                    RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                }
            }
            
            mediaPlayer = MediaPlayer.create(this, soundUri)
            
            val audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            mediaPlayer?.setAudioAttributes(audioAttributes)

            // Loop solo para crítico/advertencia (aunque se cortará a los 7s)
            mediaPlayer?.isLooping = (severity.lowercase() !in listOf("info", "informativo"))
            
            mediaPlayer?.start()
        } catch (e: Exception) {
            e.printStackTrace()
        }
    } 

    private fun startVibration(severity: String) {
        try {
            vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val manager = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
                manager.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }

            val pattern = when (severity.lowercase()) {
                "critical", "critico" -> longArrayOf(0, 1000, 500, 1000, 500) 
                "warning", "advertencia" -> longArrayOf(0, 500, 500, 500, 500)
                else -> longArrayOf(0, 200, 200)
            }

            val repeatIndex = if (severity.lowercase() == "info") -1 else 0
            vibrator?.vibrate(pattern, repeatIndex)

        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun stopSoundAndVibration() {
        try {
            if (mediaPlayer?.isPlaying == true) {
                mediaPlayer?.stop()
            }
            vibrator?.cancel()
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun buildFullScreenNotification(title: String, body: String): Notification {
        createNotificationChannel()
        
        val fullScreenIntent = Intent(this, MainActivity::class.java).apply {
            action = ACTION_OPEN_ALERTS
            putExtra(EXTRA_NAVIGATE_TO, "alerts")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val fullScreenPendingIntent = PendingIntent.getActivity(
            this, 1002, fullScreenIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stopIntent = Intent(this, AlarmService::class.java).apply { action = ACTION_STOP_ALARM }
        val stopPendingIntent = PendingIntent.getService(
            this, 0, stopIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.launcher_icon)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setFullScreenIntent(fullScreenPendingIntent, true) 
            .setContentIntent(fullScreenPendingIntent)
            .addAction(android.R.drawable.ic_media_pause, "DESCARTAR", stopPendingIntent) 
            .setOngoing(true)
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID, "Alertas Ciudadana", NotificationManager.IMPORTANCE_HIGH
            ).apply {
                setSound(null, null) 
                enableVibration(false)
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        handler.removeCallbacks(stopSoundRunnable) // Limpiar el timer si se destruye antes
        saveAlarmState(false)
        stopSoundAndVibration()
        mediaPlayer?.release()
    }
}
