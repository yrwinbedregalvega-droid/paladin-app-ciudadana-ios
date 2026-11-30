import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import '../repositories/local_storage_repository.dart';
import 'citizen_auth_service.dart';

class TacticalResilienceService {
  static final TacticalResilienceService _instance = TacticalResilienceService._internal();
  factory TacticalResilienceService() => _instance;
  TacticalResilienceService._internal();

  static const String protocolPrefix = 'PALADIN_SOS_V1';
  static const String defaultSerenazgoEmergencyNumber = '957803269';

  bool _isFlushing = false;

  /// Generates compact tactical SMS emergency payload compatible with backend `/api/alerts/sms-bridge`.
  /// Format: `PALADIN_SOS_V1|<userId>|<lat>|<lon>|<acc>|<epochSec>|<type>|<details>`
  static String buildStructuredSosSmsPayload({
    required String userId,
    required double lat,
    required double lon,
    double? accuracy,
    String alertType = 'SOS',
    String? details,
    DateTime? timestamp,
  }) {
    final safeUser = userId.replaceAll('|', '_').trim().isEmpty ? 'citizen_anon' : userId.replaceAll('|', '_').trim();
    final safeType = alertType.replaceAll('|', '-').trim().isEmpty ? 'SOS' : alertType.replaceAll('|', '-').trim();
    final accRounded = accuracy != null && accuracy.isFinite ? accuracy.round().toString() : '0';
    final epochSec = ((timestamp ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000).toString();
    final cleanDetails = (details ?? '').replaceAll('|', '/').replaceAll('\n', ' ').trim();
    final base = '$protocolPrefix|$safeUser|${lat.toStringAsFixed(6)}|${lon.toStringAsFixed(6)}|$accRounded|$epochSec|$safeType';
    return cleanDetails.isNotEmpty ? '$base|$cleanDetails' : base;
  }

  /// Builds native `sms:` launcher URI with URL-safe body parameter.
  static Uri buildSmsLaunchUri({
    required String recipientNumber,
    required String bodyText,
  }) {
    final cleanedPhone = recipientNumber.replaceAll(RegExp(r'[^0-9+]'), '');
    final encodedBody = Uri.encodeComponent(bodyText);
    return Uri.parse('sms:$cleanedPhone?body=$encodedBody');
  }

  Future<bool> launchEmergencySmsFallback({
    required String recipientNumber,
    required String structuredPayload,
  }) async {
    if (kIsWeb) return false;
    try {
      final uri = buildSmsLaunchUri(
        recipientNumber: recipientNumber.isNotEmpty ? recipientNumber : defaultSerenazgoEmergencyNumber,
        bodyText: structuredPayload,
      );
      if (await canLaunchUrl(uri)) {
        return await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return await launchUrl(uri);
    } catch (e) {
      debugPrint('[TacticalSMS] Error abriendo SMS nativo: $e');
      return false;
    }
  }

  Future<int> enqueueOfflineAlert(Map<String, dynamic> alertPayload) async {
    await LocalStorageRepository().enqueueOfflineEmergency(alertPayload);
    return await LocalStorageRepository().getOfflineEmergencyCount();
  }

  /// Replays queued offline SOS / incident alerts sequentially using `clientEventUuid` idempotency.
  Future<int> flushOfflineEmergencies(String baseUrl) async {
    if (_isFlushing) return 0;
    _isFlushing = true;
    int sentCount = 0;

    try {
      final storage = LocalStorageRepository();
      final pending = await storage.getOfflineEmergencies();
      if (pending.isEmpty) return 0;

      final remaining = <Map<String, dynamic>>[];
      for (int i = 0; i < pending.length; i++) {
        final item = pending[i];
        try {
          final eventUuid = item['clientEventUuid']?.toString() ?? '';
          final response = await CitizenAuthService()
              .authorizedPost(baseUrl, '/api/alerts', item)
              .timeout(const Duration(seconds: 8));
          if (response.statusCode == 200 || response.statusCode == 201) {
            sentCount++;
            debugPrint('[DIL Ciudadana] Alerta offline sincronizada ($eventUuid): HTTP ${response.statusCode}');
          } else if (response.statusCode >= 400 && response.statusCode < 500 && response.statusCode != 401 && response.statusCode != 408 && response.statusCode != 429) {
            debugPrint('[DIL Ciudadana] Alerta descartada por rechazo servidor ${response.statusCode}: ${response.body}');
          } else {
            remaining.addAll(pending.sublist(i));
            break;
          }
        } catch (e) {
          debugPrint('[DIL Ciudadana] Red aún inestable reintentando luego: $e');
          remaining.addAll(pending.sublist(i));
          break;
        }
      }
      await storage.replaceOfflineEmergencies(remaining);
    } finally {
      _isFlushing = false;
    }
    return sentCount;
  }

  static String encodeQueueJson(List<Map<String, dynamic>> items) => json.encode(items);

  static List<Map<String, dynamic>> decodeQueueJson(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = json.decode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      }
    } catch (_) {}
    return [];
  }
}
