import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'citizen_auth_service.dart';

class IosPushService {
  static final IosPushService _instance = IosPushService._internal();
  factory IosPushService() => _instance;
  IosPushService._internal();

  static const MethodChannel _channel = MethodChannel('com.paladin/ios_push');

  final StreamController<String> _navController = StreamController<String>.broadcast();
  Stream<String> get onNavigateTarget => _navController.stream;

  final StreamController<String> _serverLinkController = StreamController<String>.broadcast();
  Stream<String> get onServerLink => _serverLinkController.stream;

  final StreamController<String> _sosResumeController = StreamController<String>.broadcast();
  Stream<String> get onSosResumeSignal => _sosResumeController.stream;

  bool get isIosNative => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  bool _initialized = false;
  String? _lastRegisteredToken;
  String? _activeBaseUrl;

  static bool isValidApnsToken(String? token) {
    if (token == null) return false;
    final trimmed = token.trim();
    return RegExp(r'^[0-9a-fA-F]{64,256}$').hasMatch(trimmed);
  }

  Future<void> initialize(String baseUrl) async {
    if (!isIosNative) return;
    _activeBaseUrl = baseUrl;

    if (!_initialized) {
      _initialized = true;
      _channel.setMethodCallHandler((call) async {
        switch (call.method) {
          case 'onApnsToken':
            final args = call.arguments;
            if (args is Map) {
              final token = args['token']?.toString();
              final env = args['environment']?.toString() ?? 'production';
              final bundleId = args['bundleId']?.toString();
              await _sendTokenToBackend(
                baseUrl: _activeBaseUrl ?? baseUrl,
                token: token,
                environment: env,
                bundleId: bundleId,
              );
            }
            break;
          case 'navigateToAlerts':
            await _clearPendingNavigation();
            _navController.add('alerts');
            break;
          case 'navigateToWelfare':
            await _clearPendingNavigation();
            _navController.add('welfare');
            break;
          case 'linkServerUrl':
            final url = call.arguments?.toString().trim();
            if (url != null && url.isNotEmpty) {
              _serverLinkController.add(url);
            }
            break;
          case 'onSosAppBecameActive':
            _sosResumeController.add('became_active');
            break;
          case 'onAudioInterruptionEnded':
            _sosResumeController.add('audio_interruption_ended');
            break;
        }
      });
    }

    try {
      final token = await _channel.invokeMethod<String>('registerForRemoteNotifications');
      if (isValidApnsToken(token)) {
        await _sendTokenToBackend(
          baseUrl: baseUrl,
          token: token,
          environment: kDebugMode ? 'sandbox' : 'production',
        );
      }
    } catch (e) {
      debugPrint('[APNs] Canal nativo iOS no disponible aún: $e');
    }
  }

  Future<void> _sendTokenToBackend({
    required String baseUrl,
    required String? token,
    required String environment,
    String? bundleId,
  }) async {
    if (!isValidApnsToken(token)) return;
    final normalized = token!.trim().toLowerCase();
    if (_lastRegisteredToken == normalized) return;

    try {
      final res = await CitizenAuthService()
          .authorizedPost(baseUrl, '/api/push/ios/register', {
            'deviceToken': normalized,
            'environment': environment,
            if (bundleId != null && bundleId.isNotEmpty) 'bundleId': bundleId,
          })
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200 || res.statusCode == 201) {
        _lastRegisteredToken = normalized;
        debugPrint('[APNs] Token iOS registrado en servidor ($environment).');
      }
    } catch (e) {
      debugPrint('[APNs] No se pudo enviar token al servidor: $e');
    }
  }

  Future<String?> consumePendingNavigation() async {
    if (!isIosNative) return null;
    try {
      return await _channel.invokeMethod<String>('consumePendingNavigation');
    } catch (_) {
      return null;
    }
  }

  Future<String?> consumePendingServerLink() async {
    if (!isIosNative) return null;
    try {
      final link = await _channel.invokeMethod<String>('consumePendingServerLink');
      final clean = link?.trim();
      return (clean != null && clean.isNotEmpty) ? clean : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _clearPendingNavigation() async {
    if (!isIosNative) return;
    try {
      await _channel.invokeMethod('clearPendingNavigation');
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> getNativeAppVersion() async {
    if (!isIosNative) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
      if (raw != null) {
        return Map<String, dynamic>.from(raw);
      }
    } catch (_) {}
    return null;
  }

  Future<void> startSosSession() async {
    if (!isIosNative) return;
    try {
      await _channel.invokeMethod('startSosSession');
    } catch (_) {}
  }

  Future<void> stopSosSession() async {
    if (!isIosNative) return;
    try {
      await _channel.invokeMethod('stopSosSession');
    } catch (_) {}
  }

  Future<bool> closeApp() async {
    if (!isIosNative) return false;
    try {
      return await _channel.invokeMethod<bool>('closeApp') ?? false;
    } catch (_) {
      return false;
    }
  }
}
