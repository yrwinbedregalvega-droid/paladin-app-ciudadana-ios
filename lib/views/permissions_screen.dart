import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import '../main.dart';
import '../providers/api_providers.dart';
import '../repositories/local_storage_repository.dart';
import '../services/push_service.dart';
import '../services/web_capabilities.dart';
import '../widgets/server_link_dialog.dart';
import 'main_navigation.dart';

class PermissionsScreen extends ConsumerStatefulWidget {
  const PermissionsScreen({super.key});

  @override
  ConsumerState<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends ConsumerState<PermissionsScreen> {
  bool _isRequesting = false;
  WebBrowserCapabilities? _webCaps;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _loadWebCapabilities();
    }
  }

  Future<void> _loadWebCapabilities() async {
    final caps = await WebCapabilities.getCapabilities();
    if (mounted) {
      setState(() {
        _webCaps = caps;
      });
    }
  }

  Future<void> _completeOnboarding() async {
    await LocalStorageRepository().setHasCompletedOnboarding(true);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const MainNavigation()),
    );
  }

  Future<void> _requestPermissions() async {
    if (_isRequesting) return;
    setState(() {
      _isRequesting = true;
    });

    try {
      if (kIsWeb) {
        await _requestWebPermissions();
      } else {
        await _requestNativePermissions();
      }
    } catch (e) {
      debugPrint('Error solicitando permisos: $e');
      if (kIsWeb) {
        // Nunca dejar bloqueado al ciudadano en navegador por una excepción de API web
        await _completeOnboarding();
      }
    } finally {
      if (mounted) {
        setState(() {
          _isRequesting = false;
        });
      }
    }
  }

  Future<void> _requestWebPermissions() async {
    WebCapabilities.unlockWebAudio();
    final caps = _webCaps ?? await WebCapabilities.getCapabilities();

    // 1. En iOS Safari PWA / Android Chrome, solicitar Push dentro del gesto táctil antes de esperar GPS
    if (caps.supportsPush &&
        (caps.notificationPermission == 'default' || caps.notificationPermission == 'granted')) {
      try {
        await PushService.initializeAndSubscribe(baseUrl);
      } catch (_) {}
    }

    // 2. Solicitar GPS con tolerancia a timeout en interiores y guía específica para Safari / Chrome
    final locationOutcome = await WebCapabilities.requestLocationPermission();
    if (locationOutcome == WebLocationPermissionOutcome.denied) {
      if (!mounted) return;
      final isIos = caps.isIos;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Permiso de Ubicación'),
          content: Text(
            isIos
                ? 'Safari necesita permiso de ubicación para enviar tus coordenadas en una emergencia.\n\n'
                    'En iPhone puedes habilitarlo tocando el ícono "aA" o candado en la barra de Safari > '
                    'Configuración del sitio web > Ubicación > Permitir (y verifica Ajustes > Privacidad > Localización).'
                : 'El navegador necesita permiso de ubicación para enviar tus coordenadas en una emergencia.\n\n'
                    'Puedes habilitarlo tocando el ícono de candado/ajustes junto a la barra de direcciones > Permisos > Ubicación.',
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await _completeOnboarding();
              },
              child: const Text('Continuar sin GPS'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Reintentar'),
            ),
          ],
        ),
      );
      return;
    }

    // 3. Solicitar Cámara y Micrófono combinados en un solo diálogo web (opcional, no bloqueante)
    await WebCapabilities.requestCameraAndMicPermissions();

    await _completeOnboarding();
  }

  Future<void> _requestNativePermissions() async {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await _requestIosNativePermissions();
      return;
    }

    final requiredStatuses = await [
      Permission.location,
      Permission.notification,
    ].request();

    final isLocationGranted = requiredStatuses[Permission.location]?.isGranted ?? false;
    final isNotificationGranted = requiredStatuses[Permission.notification]?.isGranted ?? false;

    if (!isLocationGranted || !isNotificationGranted) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Permisos Requeridos'),
          content: const Text(
            'El GPS y las Notificaciones son obligatorios para que el sistema de seguridad funcione correctamente. '
            'Por favor, concédelos para continuar.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                if (requiredStatuses[Permission.location]?.isPermanentlyDenied == true ||
                    requiredStatuses[Permission.notification]?.isPermanentlyDenied == true) {
                  openAppSettings();
                }
              },
              child: const Text('Entendido'),
            ),
          ],
        ),
      );
      return;
    }

    await [
      Permission.camera,
      Permission.microphone,
    ].request();

    await _completeOnboarding();
  }

  String _resolveOfficialTitle(BrandConfig brand) {
    final official = brand.institutionName.trim();
    return official.isNotEmpty ? official : brand.appName;
  }

  Widget _buildBrandLogo(BrandConfig brand, double height) {
    Widget fallbackLogo() => Image.asset(
          'assets/media/paladin.png',
          height: height,
          fit: BoxFit.contain,
        );

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height, maxWidth: 260),
      child: brand.logoBytes != null
          ? Image.memory(
              brand.logoBytes!,
              height: height,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => fallbackLogo(),
            )
          : fallbackLogo(),
    );
  }

  Future<void> _requestIosNativePermissions() async {
    final locationStatus = await Permission.locationWhenInUse.request();
    if (!locationStatus.isGranted) {
      if (!mounted) return;
      final brandLabel = _resolveOfficialTitle(ref.read(brandConfigProvider));
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Ubicación Requerida'),
          content: Text(
            '$brandLabel necesita permiso de Ubicación para enviar tus coordenadas en una emergencia.\n\n'
            'En tu iPhone ve a Ajustes → App Ciudadana → Ubicación y selecciona "Cuando se use la app".',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                openAppSettings();
              },
              child: const Text('Abrir Ajustes'),
            ),
          ],
        ),
      );
      return;
    }

    // Notificaciones no bloqueantes en iOS para permitir pruebas con cuenta Apple gratuita (sin APNs)
    try {
      await Permission.notification.request();
    } catch (_) {}

    try {
      await [
        Permission.camera,
        Permission.microphone,
      ].request();
    } catch (_) {}

    await _completeOnboarding();
  }

  Widget _buildPermissionItem(
    IconData icon,
    String title,
    String description,
    Color primaryColor, {
    String? badgeLabel,
    Color badgeColor = const Color(0xFFDC2626),
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFf8fafc),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: primaryColor, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: primaryColor,
                      ),
                    ),
                    if (badgeLabel != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          badgeLabel,
                          style: TextStyle(
                            color: badgeColor,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: const TextStyle(
                    color: Colors.blueGrey,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 600;
    final brandConfig = ref.watch(brandConfigProvider);
    final primaryColor = brandConfig.effectivePrimaryColor;
    final logoHeight = isWide ? 60.0 : 80.0;
    final officialTitle = _resolveOfficialTitle(brandConfig);
    final isIosTab = kIsWeb && (_webCaps?.isIosBrowserWithoutPush ?? false);
    final isIosNative = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

    final notificationBadge = !kIsWeb
        ? (isIosNative ? 'Recomendado' : 'Obligatorio')
        : (isIosTab ? 'Al instalar en Inicio' : 'Recomendado');
    final notificationBadgeColor = !kIsWeb
        ? (isIosNative ? const Color(0xFFD97706) : const Color(0xFFDC2626))
        : (isIosTab ? const Color(0xFF0284C7) : const Color(0xFFD97706));

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: buildSystemUiOverlayStyle(primaryColor),
      child: Scaffold(
        backgroundColor: primaryColor,
        body: SafeArea(
          child: ColoredBox(
            color: Colors.white,
            child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 800),
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          SizedBox(height: isWide ? 10 : 20),
                          _buildBrandLogo(brandConfig, logoHeight),
                          SizedBox(height: isWide ? 16 : 24),
                          Text(
                            officialTitle,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: primaryColor,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Para protegerte de forma efectiva, necesitamos acceso a las siguientes funciones de tu dispositivo:',
                            style: TextStyle(
                              fontSize: 15,
                              color: Colors.blueGrey,
                              height: 1.4,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 24),
                          Wrap(
                            spacing: 16,
                            runSpacing: 0,
                            alignment: WrapAlignment.center,
                            children: [
                              SizedBox(
                                width: isWide ? 350 : double.infinity,
                                child: _buildPermissionItem(
                                  Icons.location_on,
                                  'Ubicación (GPS)',
                                  'Para rastreo de seguridad y enviar tu ubicación exacta a las unidades al activar el SOS.',
                                  primaryColor,
                                  badgeLabel: 'Obligatorio',
                                ),
                              ),
                              SizedBox(
                                width: isWide ? 350 : double.infinity,
                                child: _buildPermissionItem(
                                  Icons.notifications_active,
                                  'Notificaciones',
                                  isIosTab
                                      ? 'En iPhone, agrega esta web a la Pantalla de Inicio (Compartir > Añadir a pantalla de inicio) para recibir alertas Push.'
                                      : 'Para recibir alertas y avisos oficiales en tiempo real.',
                                  primaryColor,
                                  badgeLabel: notificationBadge,
                                  badgeColor: notificationBadgeColor,
                                ),
                              ),
                              SizedBox(
                                width: isWide ? 350 : double.infinity,
                                child: _buildPermissionItem(
                                  Icons.camera_alt,
                                  'Cámara',
                                  'Opcional. Para poder capturar y enviar video en vivo durante el SOS.',
                                  primaryColor,
                                ),
                              ),
                              SizedBox(
                                width: isWide ? 350 : double.infinity,
                                child: _buildPermissionItem(
                                  Icons.mic,
                                  'Micrófono',
                                  'Opcional. Para transmitir audio como evidencia durante una alerta SOS.',
                                  primaryColor,
                                ),
                              ),
                            ],
                          ),
                          if (isIosTab) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0F9FF),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFBAE6FD)),
                              ),
                              child: const Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(Icons.ios_share, color: Color(0xFF0284C7), size: 20),
                                  SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Safari en iPhone: puedes usar el botón SOS y el mapa de inmediato. Para activar notificaciones Push en pantalla bloqueada, toca Compartir > Añadir a pantalla de inicio.',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: Color(0xFF0C4A6E),
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 10,
                          offset: const Offset(0, -5),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: ElevatedButton(
                            onPressed: _isRequesting ? null : _requestPermissions,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: ref.watch(brandConfigProvider).buttonColor,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: _isRequesting
                                ? const SizedBox(
                                    height: 24,
                                    width: 24,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text(
                                    'Conceder Permisos y Continuar',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                          ),
                        ),
                        if (!kIsWeb)
                          TextButton(
                            onPressed: _isRequesting ? null : () => showServerLinkDialog(context, ref),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.only(top: 6),
                              minimumSize: const Size(0, 28),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              'Servidor: ${Uri.tryParse(baseUrl)?.host.isNotEmpty == true ? Uri.parse(baseUrl).host : baseUrl}',
                              style: const TextStyle(fontSize: 11.5, color: Colors.blueGrey),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }
}
