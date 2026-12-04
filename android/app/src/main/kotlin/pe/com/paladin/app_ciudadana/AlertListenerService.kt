package pe.com.paladin.app_ciudadana

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.content.pm.ServiceInfo
import android.util.Log
import androidx.core.app.NotificationCompat
import okhttp3.*
import okhttp3.sse.EventSource
import okhttp3.sse.EventSourceListener
import okhttp3.sse.EventSources
import org.json.JSONObject
import java.util.concurrent.TimeUnit
import kotlin.math.min

class AlertListenerService : Service() {

    // Cliente OkHttp súper optimizado para conexiones largas (SSE)
    private val client = OkHttpClient.Builder()
        .readTimeout(0, TimeUnit.MILLISECONDS) // La conexión nunca caduca por inactividad
        .retryOnConnectionFailure(true)
        .build()

    private var eventSource: EventSource? = null
    
    private var currentSseUrl: String = ""

    // Variables para el Retroceso Exponencial (Ahorro inteligente de batería)
    private var retryDelay = 5000L // Inicia en 5 segundos
    private val MAX_DELAY = 300000L // Escala hasta un máximo de 5 minutos

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val defaultBase = getString(R.string.paladin_default_base_url).trim().trimEnd('/')
            .ifBlank { "https://paladin.com.pe" }
        val fallbackSse = "$defaultBase/ntfy/alertas_paladin/sse"
        val extraUrl = intent?.getStringExtra("sse_url")
        val nextUrl = if (!extraUrl.isNullOrBlank()) {
            extraUrl.trim()
        } else {
            val saved = getSharedPreferences("paladin_native_prefs", MODE_PRIVATE)
                .getString("sse_url", null)
            if (!saved.isNullOrBlank()) saved.trim() else fallbackSse
        }
        val urlChanged = currentSseUrl.isNotBlank() && currentSseUrl != nextUrl
        currentSseUrl = nextUrl
        if (urlChanged) {
            try {
                eventSource?.cancel()
            } catch (_: Exception) {}
            eventSource = null
            retryDelay = 5000L
        }
        // 1. Iniciar como Foreground Service (Canal silencioso)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(998, buildPersistentNotification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(998, buildPersistentNotification())
            }
        } catch (e: Exception) {
            Log.e("AlertListenerService", "Failed to start foreground", e)
        }
        
        // 2. Conectar al servidor Ntfy
        if (eventSource == null) {
            connectSSE()
        }
        
        return START_STICKY
    }

    private fun connectSSE() {
        val request = Request.Builder()
            .url(currentSseUrl)
            .header("Accept", "text/event-stream")
            .build()

        val listener = object : EventSourceListener() {
            override fun onOpen(eventSource: EventSource, response: Response) {
                Log.d("AlertListener", "✅ Conectado al servidor Ntfy eficientemente (SSE).")
                retryDelay = 5000L // Conexión exitosa, reiniciamos el delay
            }

            override fun onEvent(eventSource: EventSource, id: String?, type: String?, data: String) {
                Log.d("AlertListener", "Evento Ntfy recibido: $data")
                try {
                    // Ntfy envuelve nuestro payload en su propio JSON.
                    // El campo 'message' de ntfy contiene nuestro JSON crudo del Backend
                    val ntfyJson = JSONObject(data)
                    
                    if (ntfyJson.optString("event") == "message") {
                        val rawMessage = ntfyJson.getString("message")
                        val payloadJson = JSONObject(rawMessage)

                        // Intentar procesar cualquier tipo de alerta que tenga 'payload'
                        if (payloadJson.has("payload")) {
                            val payload = payloadJson.getJSONObject("payload")
                            val type = payloadJson.optString("type", "alert")
                            
                            val title = payload.optString("title", if (type == "official_alert") "Alerta Oficial" else "Alerta Comunitaria")
                            val body = payload.optString("message", "Alerta recibida")
                            val severity = payload.optString("severity", "info")

                            triggerNativeAlarm(title, body, severity)
                        } else {
                            // Si el payload viene directo (sin envoltorio 'payload')
                            val type = payloadJson.optString("type", "alert")
                            val title = payloadJson.optString("title", if (type == "official_alert") "Alerta Oficial" else "Alerta Comunitaria")
                            val body = payloadJson.optString("message", "Alerta recibida")
                            val severity = payloadJson.optString("severity", "info")
                            
                            if (payloadJson.has("title") || payloadJson.has("message")) {
                                triggerNativeAlarm(title, body, severity)
                            }
                        }
                    }
                } catch (e: Exception) {
                    Log.e("AlertListener", "Error parseando evento SSE de Ntfy", e)
                }
            }

            override fun onClosed(eventSource: EventSource) {
                Log.d("AlertListener", "Conexión SSE cerrada por el servidor. Reconectando...")
                scheduleReconnect()
            }

            override fun onFailure(eventSource: EventSource, t: Throwable?, response: Response?) {
                Log.e("AlertListener", "Fallo en conexión SSE (Posible pérdida de señal): ${t?.message}")
                scheduleReconnect()
            }
        }

        // Iniciar la escucha asíncrona usando la factoría SSE
        eventSource = EventSources.createFactory(client).newEventSource(request, listener)
    }

    private fun scheduleReconnect() {
        eventSource?.cancel()
        Log.d("AlertListener", "Reintentando conexión en ${retryDelay / 1000} segundos (Modo Ahorro de Batería)")
        
        Thread.sleep(retryDelay)
        
        // Aumentar el tiempo de espera exponencialmente hasta el máximo (5 minutos)
        retryDelay = min(retryDelay * 2, MAX_DELAY)
        
        connectSSE()
    }

    private fun triggerNativeAlarm(title: String, body: String, severity: String) {
        val intent = Intent(this, AlarmService::class.java).apply {
            putExtra("title", title)
            putExtra("body", body)
            putExtra("severity", severity) // Pasamos severidad
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun buildPersistentNotification(): Notification {
        val channelId = "Escudo_Protector_V2" 
        
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId, 
                "Escudo de Seguridad Ciudadana", 
                NotificationManager.IMPORTANCE_MIN // Nivel 1: Sin sonido, sin ícono en la barra
            ).apply {
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_SECRET
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }

        return NotificationCompat.Builder(this, channelId)
            .setContentTitle("Paladín Alerta")
            .setContentText("¡Todo listo! Te avisaremos cuando haya novedades importantes.")
            .setSmallIcon(R.mipmap.launcher_icon) 
            .setPriority(NotificationCompat.PRIORITY_MIN) // Para versiones antiguas de Android
            .setOngoing(true)
            .build()
    }

    override fun onDestroy() {
        super.onDestroy()
        eventSource?.cancel() // Cerramos la conexión elegantemente si el OS destruye el servicio
    }
}
