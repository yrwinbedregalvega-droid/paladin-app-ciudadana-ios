# PALADÍN — App Ciudadana (Android, iOS y Web PWA)

Aplicación móvil y PWA ciudadana del ecosistema **PALADÍN C5ISR** desarrollada en **Flutter** (versión declarada en `pubspec.yaml`: `3.0.2+4`).

## Capacidades principales

- **Botón SOS con transmisión WebRTC continua en segundo plano:** envía ubicación instantánea y audio/video en directo hacia la Central de Monitoreo, con respaldo automático de grabación forense en servidor. En Android ejecuta un Foreground Service táctico dedicado (`SosForegroundService` con `foregroundServiceType="camera|microphone|location|dataSync"`, `WakeLock` y `WifiLock`), audio `inCommunication`, reconexión automática de señalización/ICE y protección contra cierre accidental (`PopScope` -> minimizar sin detener pistas) para no congelar audio ni video al minimizar o apagar la pantalla; en iOS mantiene audio activo en segundo plano (`AVAudioSession` `playAndRecord` + recuperación automática de cámara al regresar al frente).
- **Reportes vecinales validados en 2 capas:** prefiltro local instantáneo contra spam/groserías (`lib/utils/incident_text_validator.dart`) + verificación semántica y corrección ortográfica vía `POST /api/reports/validate`.
- **Protocolo "Acompáñame" (Verificación de Bienestar):** temporizador resiliente respaldado en servidor (`welfare_checks`) y monitoreo nativo en segundo plano (`WelfareMonitorService`), integrado con verificación telefónica previa en Central.
- **Cartografía satelital HD offline + privacidad vecinal:** MapLibre GL conectado a `arequipa_satelital.pmtiles` y `arequipa_region.pmtiles` (`/mapa-offline/*`), ocultando incidentes sensibles/SOS de la vista pública vecinal.
- **Marca Blanca, íconos unificados y pantalla de permisos dinámica (`/ciudadana/`):** sincroniza colores, logotipo (`logo_base64`) y nombre oficial de la institución (`institution_name`) desde la Central en `PermissionsScreen` (`lib/views/permissions_screen.dart`), en la cabecera principal y en los recursos dinámicos (`/api/ciudadana/manifest.json`, `/api/ciudadana/splash-ios.png`, `/api/ciudadana/icon-maskable-{192,512}.png` y `/api/ciudadana/apple-touch-icon.png` reescritos por Caddy), con íconos APK, PWA e iOS `.ipa` unificados al tamaño visual de App Serenazgo (maestros en `tool/paladin_icon_*.png`), Service Worker personalizado (`web/sw.js` `v5`), Web Push (`web/push_interop.js`) y vista de desconexión controlada (`lib/views/disconnected_view.dart`).
- **Aviso automático de actualización desde la Central:** `AppUpdateService` (`lib/services/app_update_service.dart`) compara la versión compilada en dispositivo (vía canales nativos `getAppVersion` en Android/iOS o constantes sincronizadas en Web) contra `GET /api/ciudadana/version`. Si la Central publica una versión superior, `MainNavigation` muestra diálogo y banner persistente de actualización (suprimidos durante SOS o Bienestar activos): descarga directa del `.apk` vía `/android/paladin-ciudadana-release.apk` en Android, recarga limpia sin caché (`paladinUpdateAndReloadApp`) en PWA e instrucciones de actualización en iOS.
- **Soporte nativo iOS + APNs sin Firebase:** puente Swift/Flutter (`ios/Runner/AppDelegate.swift` + `lib/services/ios_push_service.dart`) hacia `POST /api/push/ios/register`.
- **Vinculación Multi-Servidor y Soporte HTTP/IP Dinámico:** aunque se compila con un servidor por defecto (`PALADIN_BASE_URL`, predeterminado `https://paladin.com.pe` en Release), permite cambiar de Central en caliente sin recompilar desde el diálogo **Vincular Servidor Central** (`lib/widgets/server_link_dialog.dart` en `PermissionsScreen`, `Mi Perfil → Cambiar` y `DisconnectedView`), enlace profundo `paladinciudadana://vincular?server=...` (Android `MainActivity.kt` e iOS `AppDelegate.swift`) o parámetro Web `?server=...`, validando el destino contra `/api/public/instance-info` o `/api/config` y actualizando sesión, WebSocket, Marca Blanca, listener SSE Android (`AlertListenerService`) y registro APNs iOS. Incluye permisos para conexiones HTTP/IP locales (`usesCleartextTraffic="true"` en Android y `NSAppTransportSecurity` en iOS).

## Compilación

> [!IMPORTANT]
> Antes de compilar una nueva versión (`version: X.Y.Z+N` en `pubspec.yaml`), actualiza `kCompiledAppVersion` y `kCompiledAppBuildNumber` en `lib/services/app_update_service.dart` para que coincidan exactamente; `flutter test` valida esa sincronización.

### 1. Android APK
```powershell
cd E:\paladin\app-ciudadana
flutter pub get
flutter build apk --release --target-platform android-arm,android-arm64 --dart-define=PALADIN_BASE_URL=https://paladin.com.pe
```
Salida: `build\app\outputs\flutter-apk\app-release.apk` (copiada por `E:\paladin\compilar-produccion.ps1` hacia `E:\paladin\public\android\paladin-ciudadana-release.apk` —ruta servida por Caddy para descargas y actualizaciones automáticas— y `E:\paladin-produccion\apks\`).

*(Si compilas para otro servidor, reemplaza `PALADIN_BASE_URL=https://tu-dominio` o `http://IP_SERVIDOR`; `android/app/build.gradle.kts` habilita `buildFeatures { resValues = true }` y propaga ese valor hacia `R.string.paladin_default_base_url` usado por `AlertListenerService`.)*

### 2. Web PWA (`/ciudadana/`)
```powershell
cd E:\paladin\app-ciudadana
flutter build web --release --base-href /ciudadana/
```
Copia todo el contenido de `E:\paladin\app-ciudadana\build\web\*` hacia `E:\paladin\public\ciudadana\` (incluido `version.json`, leído por `GET /api/ciudadana/version` para notificar nuevas versiones a las apps instaladas).

### 3. iOS (`.ipa`) y APNs nativo
Consulta [GUIA-COMPILAR-INSTALAR-IOS.md](GUIA-COMPILAR-INSTALAR-IOS.md) para subir los últimos cambios con `E:\paladin\subir-ciudadana-github.ps1` (valida versión, ejecuta `flutter test`, hace `commit`/`push` y consulta el estado en Actions con `-StatusOnly`) y generar el `.ipa` gratis desde Windows con GitHub Actions ([.github/workflows/build-ciudadana-ios-ipa.yml](.github/workflows/build-ciudadana-ios-ipa.yml), con `runner_label` seleccionable: `macos-15-intel` por defecto para evitar saturación en `macOS arm64`, `macos-15` o `macos-latest`), o bien compilar y firmar en Mac con Xcode.

### 4. Regenerar íconos nativos/PWA (si cambia el arte base)
Los íconos maestros generados para igualar el escudo de App Serenazgo están en `tool/` y configurados en `pubspec.yaml` (`flutter_launcher_icons`, `adaptive_icon_foreground_inset: 0`, `background_color_ios: "#020617"`). Si modificas el arte base, vuelve a ejecutar:
```powershell
cd E:\paladin\app-ciudadana
dart run flutter_launcher_icons
```

## Pruebas unitarias
```powershell
cd E:\paladin\app-ciudadana
flutter test
```
