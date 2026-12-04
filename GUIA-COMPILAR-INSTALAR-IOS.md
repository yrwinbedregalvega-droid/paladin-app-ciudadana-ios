# Guía de Compilación e Instalación de App Ciudadana en iPhone (iOS / .ipa)

Esta guía explica cómo obtener e instalar **App Ciudadana** en un iPhone a **costo \$0** usando tu computadora Windows (mediante GitHub Actions + Sideloadly / AltServer) y cómo prepararla para una **Mac con Xcode** o para la publicación final de una **Municipalidad en App Store**.

---

## Opción 1: Generar el `.ipa` GRATIS desde Windows (GitHub Actions en macOS)

No necesitas tener una Mac propia para compilar el `.ipa`:

1. Sube los últimos cambios de `app-ciudadana` a **GitHub** (el workflow compila desde el código en el repositorio, no recibe un `.ipa` desde tu PC):
   * Desde Windows puedes automatizar verificación de versión, `flutter test`, `commit`, `push` y consulta de estado en Actions ejecutando:
     ```powershell
     cd E:\paladin
     .\subir-ciudadana-github.ps1 -OpenActions -Watch
     ```
     *(Usa `.\subir-ciudadana-github.ps1 -StatusOnly` en cualquier momento para verificar si hay cambios locales sin subir o revisar las últimas ejecuciones en GitHub Actions; con `gh` autenticado o `$env:GITHUB_TOKEN` también acepta `-TriggerWorkflow` para lanzar el workflow sin abrir el navegador).*
2. En GitHub entra a la pestaña **Actions → Build App Ciudadana iOS (.ipa)**.
3. Haz clic en **Run workflow**:
   * En **`paladin_base_url`** deja `https://paladin.com.pe` (o coloca el dominio HTTPS / IP de tu servidor).
   * En **`enable_apns`** déjalo **desmarcado (`false`)** si vas a instalar gratis con **Sideloadly / AltServer** (Apple ID gratuito). Solo márcalo en **`true`** al generar la versión oficial firmada con **Apple Developer de una Municipalidad** para habilitar notificaciones *Push* en segundo plano y con la app cerrada.
   * En **`runner_label`** deja **`macos-15-intel`** (predeterminado) para evitar colas o cancelaciones por saturación en los runners `macOS arm64` (`macos-latest` / `macos-15` siguen disponibles en la lista si prefieres compilar en Apple Silicon).
4. Espera unos minutos a que finalice el flujo en el runner macOS elegido.
5. Al terminar, entra a la ejecución, descarga el artefacto **`paladin-ciudadana-unsigned-ipa`** (contiene `paladin-ciudadana-unsigned.ipa`) y colócalo en `E:\paladin\public\ios\` si deseas exportarlo junto con `E:\paladin\compilar-produccion.ps1`.

---

## Opción 2: Instalar `paladin-ciudadana-unsigned.ipa` en tu iPhone desde Windows (\$0)

Apple permite firmar e instalar aplicaciones propias usando un **Apple ID gratuito** (sin pagar los \$99 USD anuales) para pruebas y demostraciones:

### Requisitos previos en tu iPhone
1. Conecta el iPhone por cable USB a tu PC Windows y pulsa **Confiar** si te lo pide.
2. Activa **Ajustes → Privacidad y seguridad → Modo de desarrollador** en el iPhone (requiere reiniciar el equipo; si no aparece la opción al inicio, aparecerá tras el primer intento de instalación con Sideloadly/AltServer).

### Instalación con Sideloadly (recomendado para demos rápidas)
1. Instala **iTunes** (versión directa de Apple Web, no Microsoft Store) e **iCloud** si Sideloadly los solicita en Windows.
2. Descarga e instala **Sideloadly** en Windows.
3. Arrastra el archivo `paladin-ciudadana-unsigned.ipa` dentro de Sideloadly.
4. Ingresa tu **Apple ID gratuito** y presiona **Start** (si te pide código de verificación de 2 factores, ingrésalo).
5. En el iPhone entra a **Ajustes → General → VPN y gestión de dispositivos**, selecciona tu correo de Apple ID y pulsa **Confiar en ...**.
6. Abre **App Ciudadana** y concede el permiso de **Ubicación** (y Cámara/Micrófono opcionales).

> **Alternativa con renovación automática (AltServer / AltStore):**
> Si quieres que el certificado de 7 días se renueve solo por Wi-Fi mientras tu PC está encendida, instala **AltServer** en Windows, instala AltStore en tu iPhone e importa el `.ipa` desde la app AltStore.

### Limitaciones de Apple con cuenta gratuita (*Personal Team*)
* **Duración de 7 días:** pasado ese plazo, iOS deja de abrir la app hasta volver a firmarla/refrescarla.
* **Sin Push nativo (APNs):** Apple bloquea las notificaciones *Push* en segundo plano en perfiles gratuitos. El botón SOS, GPS en vivo, mapa MapLibre, transmisión WebRTC de video/audio, reportes y alertas en vivo mientras la app está abierta funcionan con normalidad.
* **Demos sin cables:** para mostrar la app a clientes en cualquier iPhone sin caducidad ni cables, también puedes abrir `https://paladin.com.pe/ciudadana/` en Safari y tocar **Compartir → Añadir a pantalla de inicio** (PWA), la cual recibe automáticamente el ícono dinámico `apple-touch-icon.png` configurado en Marca Blanca.
* **Cambiar de servidor sin recompilar el `.ipa`:** si instalas el `.ipa` compilado con una URL por defecto distinta a la de otro servidor/municipalidad, puedes re-vincularlo directamente en el iPhone mediante:
  * El enlace profundo `paladinciudadana://vincular?server=https://servidor-cliente.gob.pe` (o `http://IP_SERVIDOR`).
  * Manualmente dentro de la app desde **Mi Perfil → Cambiar**, desde la pantalla inicial de permisos (`Servidor: ...`) o desde la pantalla de desconexión (`Servidor: ... (Cambiar)`).
* **Íconos y avisos de actualización:** tanto el `.ipa` nativo (`AppIcon.appiconset` sobre `#020617`) como la PWA mantienen el tamaño visual unificado con **App Serenazgo**. Si la Central publica una versión superior (`GET /api/ciudadana/version`), la app mostrará un aviso para reinstalar el `.ipa` actualizado (o recargar la PWA en Safari). Si colocas el `.ipa` en `E:\paladin\public\ios\`, Caddy también lo expone en `/ios/<archivo>.ipa`.

---

## Opción 3: Compilar y firmar desde una Mac con Xcode

Si dispones de una Mac física con **Xcode** y **CocoaPods**:

```bash
cd app-ciudadana
flutter pub get
cd ios && pod install --repo-update && cd ..
```

* **Prueba gratuita en tu iPhone por USB:**
  1. Abre `ios/Runner.xcworkspace` en Xcode.
  2. En *Signing & Capabilities* selecciona tu **Apple ID** (*Personal Team*) y un *Bundle Identifier* único (ej. `pe.com.paladin.appCiudadana`).
  3. Ejecuta:
     ```bash
     flutter run --release --dart-define=PALADIN_BASE_URL=https://paladin.com.pe
     ```
* **Publicación oficial para una Municipalidad (App Store):**
  1. La Municipalidad debe contar con cuenta **Apple Developer Program** como **Organización** (con código D-U-N-S gratuito; las entidades gubernamentales con apps gratuitas pueden solicitar la exoneración anual *Apple Developer Program Membership Fee Waiver* si Apple la habilita para su entidad).
  2. El soporte nativo **APNs** ya está implementado tanto en la app como en el backend (`backend/apns_push.js`) sin depender de Firebase:
     * En **Xcode** activa `Signing & Capabilities → + Capability → Push Notifications` y `Background Modes → Remote notifications` (o ejecuta el workflow de GitHub Actions con **`enable_apns = true`** antes de firmar y subir a App Store Connect).
     * En el servidor **Paladín**, copia la llave `.p8` de Apple Developer de la Municipalidad y configura en `.env` (puedes montar el archivo con `APNS_KEY_PATH` o pasar su contenido PEM/Base64 en `APNS_PRIVATE_KEY_P8`):
       ```env
       APNS_KEY_ID=TU_KEY_ID
       APNS_TEAM_ID=TU_TEAM_ID
       APNS_BUNDLE_ID=pe.com.paladin.appCiudadana
       APNS_KEY_PATH=/etc/paladin/AuthKey_TU_KEY_ID.p8
       # Alternativa sin montar archivo .p8:
       APNS_PRIVATE_KEY_P8=
       APNS_USE_SANDBOX=false
       ```
       Mientras esas variables estén vacías, el módulo APNs del servidor (`backend/apns_push.js` + `POST /api/push/ios/register`) queda en espera sin afectar Android (`ntfy`), la PWA Web ni la Central.
  3. Genera el `.ipa` oficial firmado (asegúrate de tener sincronizada la versión entre `pubspec.yaml` y `lib/services/app_update_service.dart`):
     ```bash
     flutter build ipa --release --dart-define=PALADIN_BASE_URL=https://paladin.com.pe
     ```
