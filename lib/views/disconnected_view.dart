import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../main.dart';
import '../providers/api_providers.dart';
import '../services/websocket_service.dart';
import 'main_navigation.dart';
import 'stub_reload.dart' if (dart.library.html) 'web_reload.dart';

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
                'Tu conexión con la central de seguridad ha sido cerrada. Ya no estás compartiendo tu ubicación y no recibirás alertas en tiempo real.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.blueGrey,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Puedes cerrar esta pestaña o ventana del navegador de forma segura.',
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
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
      ),
      ),
    );
  }
}
