import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../main.dart';
import '../providers/api_providers.dart';
import '../services/ios_push_service.dart';
import '../services/web_capabilities.dart';
import '../services/websocket_service.dart';
import '../widgets/server_link_dialog.dart';
import 'main_navigation.dart';
import 'stub_reload.dart' if (dart.library.js_interop) 'web_reload.dart';

class DisconnectedView extends ConsumerWidget {
  const DisconnectedView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brandConfig = ref.watch(brandConfigProvider);
    final primaryColor = brandConfig.effectivePrimaryColor;
    final secondaryColor = brandConfig.effectiveSecondaryColor;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: buildSystemUiOverlayStyle(primaryColor),
      child: Scaffold(
        backgroundColor: primaryColor,
        body: SafeArea(
          child: ColoredBox(
            color: Colors.white,
            child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(flex: 2),
              Center(
                child: brandConfig.logoBytes != null
                    ? Image.memory(
                        brandConfig.logoBytes!,
                        height: 120,
                        errorBuilder: (context, error, stackTrace) => Icon(
                          Icons.security,
                          size: 100,
                          color: primaryColor,
                        ),
                      )
                    : Image.asset(
                        'assets/media/paladin.png',
                        height: 120,
                        errorBuilder: (context, error, stackTrace) => Icon(
                          Icons.security,
                          size: 100,
                          color: primaryColor,
                        ),
                      ),
              ),
              const SizedBox(height: 32),
              Icon(
                Icons.check_circle_outline,
                size: 80,
                color: secondaryColor,
              ),
              const SizedBox(height: 24),
              Text(
                'Te has desconectado',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  color: primaryColor,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Tu conexión activa con la central de seguridad ha sido cerrada. El rastreo GPS se detuvo, pero el sistema de notificaciones permanecerá en escucha si otorgaste el permiso.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.blueGrey,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Puedes cerrar esta pestaña manualmente o presionar Salir.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: primaryColor,
                ),
              ),
              const Spacer(flex: 3),
              ElevatedButton.icon(
                onPressed: () {
                  if (kIsWeb) {
                    reloadApp();
                  } else {
                    WebsocketService().ensureConnected(baseUrl);
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute(builder: (_) => const MainNavigation()),
                    );
                  }
                },
                icon: const Icon(Icons.refresh),
                label: const Text(
                  'Volver a conectar',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: brandConfig.buttonColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () async {
                  if (kIsWeb) {
                    if (!WebCapabilities.redirectToUrl('https://www.google.com') &&
                        !WebCapabilities.tryCloseWindow() &&
                        context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Puedes cerrar esta pestaña o ventana manualmente; las notificaciones seguirán en escucha.',
                          ),
                        ),
                      );
                    }
                  } else if (defaultTargetPlatform == TargetPlatform.iOS) {
                    await IosPushService().closeApp();
                  } else {
                    const MethodChannel('com.paladin/app').invokeMethod('closeApp');
                  }
                },
                icon: const Icon(Icons.exit_to_app),
                label: const Text(
                  'Salir',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
              ),
              if (!kIsWeb) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => showServerLinkDialog(context, ref),
                  icon: const Icon(Icons.dns_outlined, size: 17),
                  label: Text(
                    'Servidor: $baseUrl (Cambiar)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
      ),
      ),
    );
  }
}
