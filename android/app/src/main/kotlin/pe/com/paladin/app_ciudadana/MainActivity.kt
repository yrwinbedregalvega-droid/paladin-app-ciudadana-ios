package pe.com.paladin.app_ciudadana

import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.content.ContextCompat
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import android.graphics.drawable.LayerDrawable
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.WindowInsetsController
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import kotlin.math.min
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.paladin/app"
    private val PREFS_NAME = "paladin_native_prefs"
    private val KEY_SYSTEM_BAR_COLOR = "system_bar_color"
    private val KEY_SYSTEM_BAR_LIGHT_ICONS = "system_bar_light_icons"

    // Splash dinámico: color efectivo del tema de la App Ciudadana (unificado o per_app)
    // y logo institucional, sincronizados desde Flutter con la configuración de la Central.
    private val KEY_SPLASH_COLOR = "splash_bg_color"
    private val SPLASH_LOGO_FILE = "splash_brand_logo.png"
    private val SPLASH_LOGO_DP = 108
    private var methodChannel: MethodChannel? = null
    @Volatile
    private var pendingNavigation: String? = null
    @Volatile
    private var pendingServerLink: String? = null

    private fun extractServerLinkFromIntent(incomingIntent: Intent?): String? {
        val uri = incomingIntent?.data ?: return null
        if (!uri.scheme.equals("paladinciudadana", ignoreCase = true)) return null
        val raw = uri.getQueryParameter("server") ?: uri.getQueryParameter("url") ?: return null
        val clean = raw.trim()
        return clean.takeIf { it.isNotEmpty() }
    }

    private fun handleDeepLinkIntent(incomingIntent: Intent?, notifyFlutterNow: Boolean) {
        val serverUrl = extractServerLinkFromIntent(incomingIntent) ?: return
        incomingIntent?.data = null
        pendingServerLink = serverUrl
        if (notifyFlutterNow) {
            val ch = methodChannel
            if (ch != null) {
                runOnUiThread {
                    ch.invokeMethod("linkServerUrl", serverUrl)
                }
            }
        }
    }

    private fun handleNotificationIntent(incomingIntent: Intent?, notifyFlutterNow: Boolean) {
        if (incomingIntent == null) return
        val navTarget = incomingIntent.getStringExtra(AlarmService.EXTRA_NAVIGATE_TO)
        val isOpenAlerts = incomingIntent.action == AlarmService.ACTION_OPEN_ALERTS || navTarget == "alerts"
        val isOpenWelfare = incomingIntent.action == WelfareMonitorService.ACTION_OPEN_WELFARE || navTarget == "welfare"
        if (!isOpenAlerts && !isOpenWelfare) return

        // Limpiar acción/extra del Intent para no repetir la redirección al rotar la pantalla
        incomingIntent.removeExtra(AlarmService.EXTRA_NAVIGATE_TO)
        incomingIntent.action = null

        if (isOpenAlerts) {
            // Al abrir el comunicado desde la notificación, silenciar y retirar la alarma activa
            try {
                stopService(Intent(this, AlarmService::class.java))
            } catch (_: Exception) {}

            pendingNavigation = "alerts"
            if (notifyFlutterNow) {
                val ch = methodChannel
                if (ch != null) {
                    runOnUiThread {
                        ch.invokeMethod("navigateToAlerts", null)
                    }
                }
            }
            return
        }

        pendingNavigation = "welfare"
        if (notifyFlutterNow) {
            val ch = methodChannel
            if (ch != null) {
                runOnUiThread {
                    ch.invokeMethod("navigateToWelfare", null)
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Pintar de inmediato el fondo de la ventana con el color exacto del tema asignado a App Ciudadana
        // + logo centrado, y sincronizar el tema persistente del SplashScreen del sistema (Android 12+).
        applyBrandedSplashBackground()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            applyOsSplashScreenTheme(resolveSplashColor())
            // Eliminar inmediatamente el splash del sistema al dibujar el primer frame de Flutter
            // para mostrar únicamente la pantalla táctica de Paladín sin doble transición.
            splashScreen.setOnExitAnimationListener { splashScreenView ->
                splashScreenView.remove()
            }
        }
        handleNotificationIntent(intent, notifyFlutterNow = false)
        handleDeepLinkIntent(intent, notifyFlutterNow = false)
        applySystemBarColors()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleNotificationIntent(intent, notifyFlutterNow = true)
        handleDeepLinkIntent(intent, notifyFlutterNow = true)
    }

    override fun onResume() {
        super.onResume()
        applySystemBarColors()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            applySystemBarColors()
        }
    }

    private fun splashLogoFile(): File = File(filesDir, SPLASH_LOGO_FILE)

    private fun resolveSplashColor(): Int {
        val prefs = getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
        val defaultColor = resources.getColor(R.color.paladin_splash_bg, theme)
        return if (prefs.contains(KEY_SPLASH_COLOR)) prefs.getInt(KEY_SPLASH_COLOR, defaultColor) else defaultColor
    }

    private fun buildBrandedSplashDrawable(): Drawable {
        val color = resolveSplashColor()
        val customLogo: Drawable? = try {
            val f = splashLogoFile()
            if (f.exists()) BitmapFactory.decodeFile(f.absolutePath)?.let { BitmapDrawable(resources, it) } else null
        } catch (_: Exception) {
            null
        }
        @Suppress("DEPRECATION")
        val logo: Drawable = customLogo ?: resources.getDrawable(R.drawable.splash_logo, theme)
        val sizePx = (SPLASH_LOGO_DP * resources.displayMetrics.density).roundToInt()
        return LayerDrawable(arrayOf(ColorDrawable(color), logo)).apply {
            setLayerGravity(1, Gravity.CENTER)
            setLayerSize(1, sizePx, sizePx)
        }
    }

    private fun applyBrandedSplashBackground() {
        try {
            window.setBackgroundDrawable(buildBrandedSplashDrawable())
        } catch (e: Exception) {
            Log.e("MainActivity", "Error applying branded splash", e)
        }
    }

    /** Guarda el logo institucional centrado en un lienzo cuadrado (equivale a BoxFit.contain 108x108). */
    private fun saveSplashLogo(bytes: ByteArray?) {
        val target = splashLogoFile()
        if (bytes == null || bytes.isEmpty()) {
            if (target.exists()) target.delete()
            return
        }
        val src = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return
        val sizePx = (SPLASH_LOGO_DP * resources.displayMetrics.density).roundToInt().coerceAtLeast(1)
        val scale = min(sizePx.toFloat() / src.width, sizePx.toFloat() / src.height)
        val w = (src.width * scale).roundToInt().coerceAtLeast(1)
        val h = (src.height * scale).roundToInt().coerceAtLeast(1)
        val out = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val left = (sizePx - w) / 2
        val top = (sizePx - h) / 2
        Canvas(out).drawBitmap(
            src,
            null,
            Rect(left, top, left + w, top + h),
            Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        )
        val tmp = File(filesDir, "$SPLASH_LOGO_FILE.tmp")
        FileOutputStream(tmp).use { out.compress(Bitmap.CompressFormat.PNG, 100, it) }
        if (!tmp.renameTo(target)) {
            tmp.copyTo(target, overwrite = true)
            tmp.delete()
        }
    }

    private data class SplashSwatch(val rgb: Int, val styleRes: Int)

    private val splashSwatches: List<SplashSwatch> by lazy {
        listOf(
            // 7 Presets oficiales de la Central de Monitoreo (coincidencia exacta 1:1)
            SplashSwatch(0x0F2B5C, R.style.SplashTheme_Preset_Original),
            SplashSwatch(0x1B3B2B, R.style.SplashTheme_Preset_Green),
            SplashSwatch(0x3D161C, R.style.SplashTheme_Preset_Red),
            SplashSwatch(0x162C46, R.style.SplashTheme_Preset_Blue),
            SplashSwatch(0x13383C, R.style.SplashTheme_Preset_Turquoise),
            SplashSwatch(0x3F2012, R.style.SplashTheme_Preset_Orange),
            SplashSwatch(0x3B3012, R.style.SplashTheme_Preset_Yellow),
            // Espectro extendido para colores personalizados del selector libre
            SplashSwatch(0x020617, R.style.SplashTheme_Swatch_01),
            SplashSwatch(0x0F172A, R.style.SplashTheme_Swatch_02),
            SplashSwatch(0x1E293B, R.style.SplashTheme_Swatch_03),
            SplashSwatch(0x334155, R.style.SplashTheme_Swatch_04),
            SplashSwatch(0x18181B, R.style.SplashTheme_Swatch_05),
            SplashSwatch(0x450A0A, R.style.SplashTheme_Swatch_06),
            SplashSwatch(0x7F1D1D, R.style.SplashTheme_Swatch_07),
            SplashSwatch(0x991B1B, R.style.SplashTheme_Swatch_08),
            SplashSwatch(0xDC2626, R.style.SplashTheme_Swatch_09),
            SplashSwatch(0x7C2D12, R.style.SplashTheme_Swatch_10),
            SplashSwatch(0xC2410C, R.style.SplashTheme_Swatch_11),
            SplashSwatch(0xEA580C, R.style.SplashTheme_Swatch_12),
            SplashSwatch(0x78350F, R.style.SplashTheme_Swatch_13),
            SplashSwatch(0xB45309, R.style.SplashTheme_Swatch_14),
            SplashSwatch(0xCA8A04, R.style.SplashTheme_Swatch_15),
            SplashSwatch(0x14532D, R.style.SplashTheme_Swatch_16),
            SplashSwatch(0x166534, R.style.SplashTheme_Swatch_17),
            SplashSwatch(0x15803D, R.style.SplashTheme_Swatch_18),
            SplashSwatch(0x064E3B, R.style.SplashTheme_Swatch_19),
            SplashSwatch(0x047857, R.style.SplashTheme_Swatch_20),
            SplashSwatch(0x115E59, R.style.SplashTheme_Swatch_21),
            SplashSwatch(0x0F766E, R.style.SplashTheme_Swatch_22),
            SplashSwatch(0x164E63, R.style.SplashTheme_Swatch_23),
            SplashSwatch(0x0E7490, R.style.SplashTheme_Swatch_24),
            SplashSwatch(0x0C4A6E, R.style.SplashTheme_Swatch_25),
            SplashSwatch(0x0369A1, R.style.SplashTheme_Swatch_26),
            SplashSwatch(0x1E3A8A, R.style.SplashTheme_Swatch_27),
            SplashSwatch(0x1D4ED8, R.style.SplashTheme_Swatch_28),
            SplashSwatch(0x2563EB, R.style.SplashTheme_Swatch_29),
            SplashSwatch(0x312E81, R.style.SplashTheme_Swatch_30),
            SplashSwatch(0x4338CA, R.style.SplashTheme_Swatch_31),
            SplashSwatch(0x4C1D95, R.style.SplashTheme_Swatch_32),
            SplashSwatch(0x6D28D9, R.style.SplashTheme_Swatch_33),
            SplashSwatch(0x701A75, R.style.SplashTheme_Swatch_34),
            SplashSwatch(0x831843, R.style.SplashTheme_Swatch_35),
            SplashSwatch(0xBE123C, R.style.SplashTheme_Swatch_36),
            SplashSwatch(0xF8FAFC, R.style.SplashTheme_Swatch_37)
        )
    }

    /** Distancia perceptual ponderada (redmean) para elegir el tema nativo Android 12+ más cercano. */
    private fun resolveClosestSplashThemeResId(colorInt: Int): Int {
        val tr = (colorInt shr 16) and 0xFF
        val tg = (colorInt shr 8) and 0xFF
        val tb = colorInt and 0xFF
        var bestStyle = R.style.SplashTheme_Preset_Original
        var bestDist = Double.MAX_VALUE
        for (sw in splashSwatches) {
            val sr = (sw.rgb shr 16) and 0xFF
            val sg = (sw.rgb shr 8) and 0xFF
            val sb = sw.rgb and 0xFF
            if (sr == tr && sg == tg && sb == tb) return sw.styleRes
            val rMean = (tr + sr) / 2.0
            val dr = (tr - sr).toDouble()
            val dg = (tg - sg).toDouble()
            val db = (tb - sb).toDouble()
            val dist = (2.0 + rMean / 256.0) * dr * dr + 4.0 * dg * dg + (2.0 + (255.0 - rMean) / 256.0) * db * db
            if (dist < bestDist) {
                bestDist = dist
                bestStyle = sw.styleRes
            }
        }
        return bestStyle
    }

    private fun applyOsSplashScreenTheme(colorInt: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                splashScreen.setSplashScreenTheme(resolveClosestSplashThemeResId(colorInt))
            } catch (e: Exception) {
                Log.w("MainActivity", "Unable to persist OS splash theme", e)
            }
        }
    }

    private fun resolveSystemBarStyle(): Pair<Int, Boolean> {
        val prefs = getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
        val fallbackColor = resolveSplashColor()
        val barColor = if (prefs.contains(KEY_SYSTEM_BAR_COLOR)) {
            prefs.getInt(KEY_SYSTEM_BAR_COLOR, fallbackColor)
        } else {
            fallbackColor
        }
        val lightIcons = prefs.getBoolean(KEY_SYSTEM_BAR_LIGHT_ICONS, true)
        return Pair(barColor, lightIcons)
    }

    private fun applySystemBarColors() {
        try {
            val (barColor, lightIcons) = resolveSystemBarStyle()
            @Suppress("DEPRECATION")
            window.clearFlags(
                WindowManager.LayoutParams.FLAG_TRANSLUCENT_STATUS or
                    WindowManager.LayoutParams.FLAG_TRANSLUCENT_NAVIGATION
            )
            window.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS)
            @Suppress("DEPRECATION")
            window.navigationBarColor = barColor
            @Suppress("DEPRECATION")
            window.statusBarColor = barColor

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                window.isNavigationBarContrastEnforced = false
                window.isStatusBarContrastEnforced = false
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val appearanceFlags = if (lightIcons) {
                    0
                } else {
                    WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS or
                        WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                }
                window.insetsController?.setSystemBarsAppearance(
                    appearanceFlags,
                    WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS or
                        WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                )
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                @Suppress("DEPRECATION")
                var flags = window.decorView.systemUiVisibility
                val mask = View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR or
                    View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
                flags = if (lightIcons) {
                    flags and mask.inv()
                } else {
                    flags or mask
                }
                @Suppress("DEPRECATION")
                window.decorView.systemUiVisibility = flags
            }
        } catch (e: Exception) {
            Log.e("MainActivity", "Error applying system bar colors", e)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        applySystemBarColors()
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumePendingNavigation" -> {
                    val target = pendingNavigation
                    pendingNavigation = null
                    result.success(target)
                }
                "consumePendingServerLink" -> {
                    val link = pendingServerLink
                    pendingServerLink = null
                    result.success(link)
                }
                "getAppVersion" -> {
                    try {
                        val pInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            packageManager.getPackageInfo(
                                packageName,
                                PackageManager.PackageInfoFlags.of(0)
                            )
                        } else {
                            @Suppress("DEPRECATION")
                            packageManager.getPackageInfo(packageName, 0)
                        }
                        val buildNumber = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            pInfo.longVersionCode.toInt()
                        } else {
                            @Suppress("DEPRECATION")
                            pInfo.versionCode
                        }
                        result.success(
                            mapOf(
                                "version" to (pInfo.versionName ?: ""),
                                "buildNumber" to buildNumber
                            )
                        )
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                "clearPendingNavigation" -> {
                    pendingNavigation = null
                    result.success(null)
                }
                "closeApp" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                        finishAndRemoveTask()
                    } else {
                        finishAffinity()
                    }
                    result.success(null)
                }
                "setSystemBarColor" -> {
                    val colorInt = call.argument<Number>("color")?.toInt()
                    val lightIcons = call.argument<Boolean>("lightIcons") ?: true
                    if (colorInt != null) {
                        getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
                            .edit()
                            .putInt(KEY_SYSTEM_BAR_COLOR, colorInt)
                            .putBoolean(KEY_SYSTEM_BAR_LIGHT_ICONS, lightIcons)
                            .apply()
                        runOnUiThread {
                            applySystemBarColors()
                        }
                    }
                    result.success(null)
                }
                "setSplashBranding" -> {
                    val colorInt = call.argument<Number>("color")?.toInt()
                    val logoBytes = call.argument<ByteArray>("logo")
                    if (colorInt != null) {
                        applyOsSplashScreenTheme(colorInt)
                    }
                    Thread {
                        try {
                            if (colorInt != null) {
                                getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
                                    .edit()
                                    .putInt(KEY_SPLASH_COLOR, colorInt)
                                    .commit()
                            }
                            saveSplashLogo(logoBytes)
                            runOnUiThread {
                                applyBrandedSplashBackground()
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            Log.e("MainActivity", "Error saving splash branding", e)
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }.start()
                }
                "startVigilante" -> {
                    try {
                        val sseUrl = call.argument<String>("sseUrl")
                        if (!sseUrl.isNullOrBlank()) {
                            getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
                                .edit()
                                .putString("sse_url", sseUrl)
                                .apply()
                        }
                        val serviceIntent = Intent(this, AlertListenerService::class.java).apply {
                            if (!sseUrl.isNullOrBlank()) putExtra("sse_url", sseUrl)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(serviceIntent)
                        } else {
                            startService(serviceIntent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        Log.e("MainActivity", "Error starting vigilante", e)
                        result.error("ERROR", e.message, null)
                    }
                }
                "startWelfareMonitor" -> {
                    try {
                        val checkId = call.argument<String>("checkId").orEmpty()
                        val endTimeMs = (call.argument<Number>("endTimeMs"))?.toLong() ?: 0L
                        val baseUrl = call.argument<String>("baseUrl").orEmpty()
                        val authToken = call.argument<String>("authToken").orEmpty()
                        val userId = call.argument<String>("userId").orEmpty()
                        val pendingConfirmation = call.argument<Boolean>("pendingConfirmation") ?: false
                        val serviceIntent = Intent(this, WelfareMonitorService::class.java).apply {
                            action = WelfareMonitorService.ACTION_START
                            putExtra(WelfareMonitorService.EXTRA_CHECK_ID, checkId)
                            putExtra(WelfareMonitorService.EXTRA_END_TIME_MS, endTimeMs)
                            putExtra(WelfareMonitorService.EXTRA_BASE_URL, baseUrl)
                            putExtra(WelfareMonitorService.EXTRA_AUTH_TOKEN, authToken)
                            putExtra(WelfareMonitorService.EXTRA_USER_ID, userId)
                            putExtra(WelfareMonitorService.EXTRA_PENDING_CONFIRMATION, pendingConfirmation)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(serviceIntent)
                        } else {
                            startService(serviceIntent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        Log.e("MainActivity", "Error starting welfare monitor", e)
                        result.error("ERROR", e.message, null)
                    }
                }
                "stopWelfareMonitor" -> {
                    try {
                        val stopIntent = Intent(this, WelfareMonitorService::class.java).apply {
                            action = WelfareMonitorService.ACTION_STOP
                        }
                        startService(stopIntent)
                        result.success(true)
                    } catch (e: Exception) {
                        Log.w("MainActivity", "Error stopping welfare monitor: ${e.message}")
                        result.success(false)
                    }
                }
                "startSosForeground" -> {
                    try {
                        val alertId = call.argument<String>("alertId")?.trim().orEmpty()
                        val hasCamera = call.argument<Boolean>("hasCamera") ?: true
                        val hasMicrophone = call.argument<Boolean>("hasMicrophone") ?: true
                        val serviceIntent = Intent(this, SosForegroundService::class.java).apply {
                            action = SosForegroundService.ACTION_START
                            if (alertId.isNotEmpty()) {
                                putExtra(SosForegroundService.EXTRA_ALERT_ID, alertId)
                            }
                            putExtra(SosForegroundService.EXTRA_HAS_CAMERA, hasCamera)
                            putExtra(SosForegroundService.EXTRA_HAS_MICROPHONE, hasMicrophone)
                        }
                        ContextCompat.startForegroundService(this, serviceIntent)
                        result.success(true)
                    } catch (e: Exception) {
                        Log.e("MainActivity", "Error starting SOS foreground service", e)
                        result.success(false)
                    }
                }
                "stopSosForeground" -> {
                    try {
                        val serviceIntent = Intent(this, SosForegroundService::class.java).apply {
                            action = SosForegroundService.ACTION_STOP
                        }
                        startService(serviceIntent)
                        result.success(true)
                    } catch (e: Exception) {
                        Log.w("MainActivity", "Error stopping SOS foreground service: ${e.message}")
                        result.success(false)
                    }
                }
                "moveTaskToBack" -> {
                    val moved = try {
                        moveTaskToBack(true)
                    } catch (_: Exception) {
                        false
                    }
                    result.success(moved)
                }
                else -> result.notImplemented()
            }
        }
    }
}
