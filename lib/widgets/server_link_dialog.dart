import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../providers/api_providers.dart';
import '../repositories/local_storage_repository.dart';
import '../services/citizen_auth_service.dart';
import '../services/ios_push_service.dart';
import '../services/websocket_service.dart';

class ServerLinkResult {
  final bool ok;
  final String serverUrl;
  final String? entityName;
  final String message;

  const ServerLinkResult({
    required this.ok,
    required this.serverUrl,
    this.entityName,
    required this.message,
  });
}

Future<ServerLinkResult> applyServerConnectionOverride(
  WidgetRef ref,
  String rawUrlOrReset,
) async {
  final trimmed = rawUrlOrReset.trim();
  if (trimmed.isEmpty) {
    await LocalStorageRepository().setServerBaseUrlOverride(null);
    final nextBase = baseUrl;
    await CitizenAuthService().invalidateToken();
    await CitizenAuthService().ensureSessionToken(nextBase);
    await ref.read(brandConfigProvider.notifier).refreshFromServer();
    await WebsocketService().initConnection(nextBase);
    ref.invalidate(officialAlertsListProvider);
    ref.invalidate(heatmapProvider);
    ref.invalidate(emergencyNumbersProvider);
    return ServerLinkResult(
      ok: true,
      serverUrl: nextBase,
      message: 'Restablecido al servidor predeterminado ($nextBase).',
    );
  }

  final candidate = normalizeServerBaseUrl(trimmed);
  if (candidate.isEmpty) {
    return const ServerLinkResult(
      ok: false,
      serverUrl: '',
      message: 'Ingresa una URL o IP válida (ej. https://paladin.com.pe o 192.168.1.50).',
    );
  }

  String? entityName;
  bool verified = false;
  try {
    final probeInfo = await http
        .get(Uri.parse('$candidate/api/public/instance-info'))
        .timeout(const Duration(seconds: 6));
    if (probeInfo.statusCode == 200) {
      verified = true;
      final body = json.decode(probeInfo.body);
      if (body is Map && body['branding'] is Map) {
        entityName = body['branding']['institutionName']?.toString();
      }
    }
  } catch (_) {}

  if (!verified) {
    try {
      final probeCfg = await http
          .get(Uri.parse('$candidate/api/config'))
          .timeout(const Duration(seconds: 6));
      if (probeCfg.statusCode == 200) {
        verified = true;
        final body = json.decode(probeCfg.body);
        if (body is Map) {
          entityName = body['institution_name']?.toString();
        }
      }
    } catch (_) {}
  }

  if (!verified) {
    return ServerLinkResult(
      ok: false,
      serverUrl: candidate,
      message: 'No se pudo verificar una Central PALADÍN activa en $candidate.',
    );
  }

  await LocalStorageRepository().setServerBaseUrlOverride(candidate);
  final activeBase = baseUrl;
  await CitizenAuthService().invalidateToken();
  await CitizenAuthService().ensureSessionToken(activeBase);
  await ref.read(brandConfigProvider.notifier).refreshFromServer();
  await WebsocketService().initConnection(activeBase);
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await const MethodChannel('com.paladin/app').invokeMethod(
        'startVigilante',
        {'sseUrl': '$activeBase/ntfy/alertas_paladin/sse'},
      );
    } catch (_) {}
  } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    await IosPushService().initialize(activeBase);
  }
  ref.invalidate(officialAlertsListProvider);
  ref.invalidate(heatmapProvider);
  ref.invalidate(emergencyNumbersProvider);

  final label = (entityName != null && entityName.trim().isNotEmpty)
      ? '${entityName.trim()} ($activeBase)'
      : activeBase;
  return ServerLinkResult(
    ok: true,
    serverUrl: activeBase,
    entityName: entityName,
    message: 'Vinculado correctamente a $label.',
  );
}

Future<void> showServerLinkDialog(BuildContext context, WidgetRef ref) async {
  final controller = TextEditingController(text: baseUrl);
  final primaryColor = ref.read(brandConfigProvider).effectivePrimaryColor;
  final buttonColor = ref.read(brandConfigProvider).buttonColor;
  String? errorText;
  bool busy = false;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        title: Text(
          'Vincular Servidor Central',
          style: TextStyle(fontWeight: FontWeight.bold, color: primaryColor, fontSize: 17),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ingresa el dominio HTTPS o IP del servidor PALADÍN de tu municipalidad/entidad.',
                style: TextStyle(fontSize: 12.5, color: Colors.blueGrey),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enabled: !busy,
                decoration: InputDecoration(
                  labelText: 'URL o IP de la Central',
                  hintText: 'https://paladin.com.pe o 192.168.1.50',
                  border: const OutlineInputBorder(),
                  errorText: errorText,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Predeterminado compilado: $compiledDefaultBaseUrl',
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
        actions: [
          if (LocalStorageRepository().getServerBaseUrlOverrideSafe() != null)
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      setDialogState(() {
                        busy = true;
                        errorText = null;
                      });
                      final res = await applyServerConnectionOverride(ref, '');
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(res.message)),
                        );
                      }
                    },
              child: const Text('Restablecer'),
            ),
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: busy
                ? null
                : () async {
                    setDialogState(() {
                      busy = true;
                      errorText = null;
                    });
                    final res = await applyServerConnectionOverride(ref, controller.text);
                    if (!res.ok) {
                      if (ctx.mounted) {
                        setDialogState(() {
                          busy = false;
                          errorText = res.message;
                        });
                      }
                      return;
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: const Color(0xFF166534),
                          content: Text(res.message),
                        ),
                      );
                    }
                  },
            style: ElevatedButton.styleFrom(
              backgroundColor: buttonColor,
              foregroundColor: Colors.white,
            ),
            child: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text('Probar y Vincular'),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
}
