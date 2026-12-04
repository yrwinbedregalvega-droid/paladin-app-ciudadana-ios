import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/models.dart';
import '../repositories/local_storage_repository.dart';
import '../services/websocket_service.dart';
import '../services/citizen_auth_service.dart';

const String _configuredBaseUrl = String.fromEnvironment('PALADIN_BASE_URL', defaultValue: '');

String normalizeServerBaseUrl(String raw) {
  final trimmed = raw.trim().replaceFirst(RegExp(r'/+$'), '');
  if (trimmed.isEmpty) return '';
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.host.isNotEmpty) {
      final portPart = uri.hasPort ? ':${uri.port}' : '';
      return '${uri.scheme}://${uri.host}$portPart';
    }
    return trimmed;
  }
  final hostOnly = trimmed.split('/').first;
  final bareHost = hostOnly.split(':').first.toLowerCase();
  final isIpv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(bareHost);
  final isLocal = bareHost == 'localhost' || bareHost == '127.0.0.1' || bareHost == '10.0.2.2';
  return (isIpv4 || isLocal) ? 'http://$hostOnly' : 'https://$hostOnly';
}

String get compiledDefaultBaseUrl {
  if (_configuredBaseUrl.isNotEmpty) {
    return normalizeServerBaseUrl(_configuredBaseUrl);
  }
  if (kIsWeb) {
    final uri = Uri.base;
    if (!kReleaseMode && (uri.host == 'localhost' || uri.host == '127.0.0.1')) {
      return 'http://${uri.host}:3000';
    }
    return uri.origin;
  }
  if (kReleaseMode) {
    return 'https://paladin.com.pe';
  }
  // En emulador Android o dispositivo (Desarrollo)
  return 'http://10.0.2.2:3000';
}

String get baseUrl {
  if (kIsWeb) {
    final qpServer = Uri.base.queryParameters['server'];
    if (qpServer != null && qpServer.trim().isNotEmpty) {
      final norm = normalizeServerBaseUrl(qpServer);
      if (norm.isNotEmpty) return norm;
    }
    return compiledDefaultBaseUrl;
  }
  final overrideUrl = LocalStorageRepository().getServerBaseUrlOverrideSafe();
  if (overrideUrl != null && overrideUrl.isNotEmpty) {
    final norm = normalizeServerBaseUrl(overrideUrl);
    if (norm.isNotEmpty) return norm;
  }
  return compiledDefaultBaseUrl;
}

String _normalizeForFilter(dynamic text) {
  if (text == null) return '';
  return text
      .toString()
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('ñ', 'n');
}

/// Filtra alertas SOS/Pánico, patrones tácticos de IA e incidentes sensibles de violencia
/// (familiar, contra la mujer o infantil/menores) para vista pública ciudadana.
bool isPublicSafeAlert(Map<String, dynamic> alert) {
  final type = _normalizeForFilter(alert['type']);
  final details = _normalizeForFilter(alert['sanitized_details'] ?? alert['details']);
  final combined = '$type $details';

  if (RegExp(r'\bsos\b').hasMatch(type) ||
      type.contains('panico') ||
      type.contains('bienestar') ||
      RegExp(r'\bsos\b').hasMatch(details) ||
      details.contains('boton de panico') ||
      details.contains('solicitud de auxilio inmediato')) {
    return false;
  }

  if (type.contains('patron') ||
      details.startsWith('detectado:') ||
      details.contains('patron detectado')) {
    return false;
  }

  final sensitiveViolenceTargets = RegExp(
    r'(famil|mujer|nino|nina|menor|infantil|domestic|intrafamiliar|genero|hogar|espos|pareja|madre|padre|hijo|hija|abandono)',
  );
  if (type.contains('violencia') && sensitiveViolenceTargets.hasMatch(combined)) {
    return false;
  }

  if (RegExp(r'(maltrato infantil|violencia familiar|violencia contra la mujer|abandono de menor)')
      .hasMatch(combined)) {
    return false;
  }

  return true;
}

// Proveedor para los incidentes públicos
final publicAlertsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  try {
    final response = await http.get(Uri.parse('$baseUrl/api/alerts/public'));
    if (response.statusCode == 200) {
      final List<dynamic> data = json.decode(response.body);
      return data
          .map((item) => Map<String, dynamic>.from(item as Map))
          .where(isPublicSafeAlert)
          .toList();
    } else {
      return [];
    }
  } catch (e) {
    debugPrint("Error fetching alerts: $e");
    return [];
  }
});

// Proveedor para los puntos de calor (Heatmap)
final heatmapProvider = FutureProvider<List<dynamic>>((ref) async {
  try {
    final response = await http.get(Uri.parse('$baseUrl/api/alerts/heatmap'));
    if (response.statusCode == 200) {
      return json.decode(response.body);
    }
    return [];
  } catch (e) {
    debugPrint("Error fetching heatmap: $e");
    return [];
  }
});

// Proveedor para los números de emergencia
final emergencyNumbersProvider = FutureProvider<List<EmergencyNumberItem>>((ref) async {
  try {
    final response = await http.get(Uri.parse('$baseUrl/api/emergency_numbers'));
    if (response.statusCode == 200) {
      final List<dynamic> data = json.decode(response.body);
      return data.map((item) => EmergencyNumberItem.fromJson(item)).toList();
    }
  } catch (e) {
    debugPrint("Error fetching emergency numbers: $e");
  }

  // Fallbacks oficiales
  return [
    EmergencyNumberItem(id: '1', name: 'Policía Nacional del Perú', number: '054-403067'),
    EmergencyNumberItem(id: '2', name: 'Serenazgo Distrito', number: '957803269'),
    EmergencyNumberItem(id: '3', name: 'Urgencia Médica', number: '054-403021'),
    EmergencyNumberItem(id: '4', name: 'Bomberos', number: '951630885'),
  ];
});

String _formatBackendUtcIso(DateTime dt) {
  final u = dt.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  String three(int n) => n.toString().padLeft(3, '0');
  return '${u.year.toString().padLeft(4, '0')}-${two(u.month)}-${two(u.day)}'
      'T${two(u.hour)}:${two(u.minute)}:${two(u.second)}.${three(u.millisecond)}Z';
}

// Proveedor de Alertas Oficiales (combina caché local + fetch del servidor)
final officialAlertsListProvider = FutureProvider<List<OfficialAlert>>((ref) async {
  final localList = await LocalStorageRepository().getOfficialAlerts();
  try {
    final lastTs = localList.isNotEmpty
        ? _formatBackendUtcIso(localList.first.timestamp)
        : '1970-01-01T00:00:00.000Z';
    final response = await http.get(Uri.parse('$baseUrl/api/alerts/official/since/$lastTs'));
    if (response.statusCode == 200) {
      final List<dynamic> data = json.decode(response.body);
      for (var item in data) {
        final alert = OfficialAlert(
          id: item['id'],
          message: item['details'] ?? '',
          severity: OfficialAlert.normalizeSeverity(item['severity'] ?? item['priority']),
          timestamp: DateTime.tryParse(item['created_at'] ?? '') ?? DateTime.now(),
        );
        await LocalStorageRepository().saveOfficialAlert(alert);
      }
      return await LocalStorageRepository().getOfficialAlerts();
    }
  } catch (e) {
    debugPrint("Error sync official alerts: $e");
  }
  return localList;
});

// Proveedor de "Mis Reportes"
final myReportsProvider = FutureProvider.autoDispose.family<List<IncidentReportItem>, String>((ref, userId) async {
  if (userId.isEmpty) return [];
  try {
    final response = await CitizenAuthService().authorizedGet(
      baseUrl,
      '/api/alerts/my-reports/${Uri.encodeComponent(userId)}',
    );
    if (response.statusCode == 200) {
      final List<dynamic> data = json.decode(response.body);
      return data.map((item) => IncidentReportItem.fromJson(item)).toList();
    }
  } catch (e) {
    debugPrint("Error loading my reports: $e");
  }
  return [];
});

Color _parseHexColor(String? hexStr, Color fallback) {
  if (hexStr == null || hexStr.isEmpty) return fallback;
  String cleaned = hexStr.trim().replaceAll('#', '');
  if (cleaned.length == 6) {
    cleaned = 'FF$cleaned';
  }
  final parsed = int.tryParse(cleaned, radix: 16);
  if (parsed == null) return fallback;
  return Color(parsed);
}

Uint8List? _decodeLogoBase64(String? rawLogo) {
  if (rawLogo == null || rawLogo.isEmpty) return null;
  if (!rawLogo.startsWith('data:image')) return null;
  try {
    final commaIdx = rawLogo.indexOf(',');
    if (commaIdx == -1) return null;
    final b64Part = rawLogo.substring(commaIdx + 1);
    return base64Decode(b64Part);
  } catch (e) {
    debugPrint("Error decoding logo_base64: $e");
    return null;
  }
}

String? _firstNonEmptyHex(List<Object?> candidates) {
  for (final item in candidates) {
    final s = item?.toString().trim();
    if (s != null && s.isNotEmpty) return s;
  }
  return null;
}

/// Color de splash y tema primario inicial cuando aún no existe configuración en caché.
/// Coincide con DEFAULT_SYSTEM_CONFIG (#0F2B5C Original de Fábrica), @color/paladin_splash_bg y web/index.html.
const Color kDefaultSplashColor = Color(0xFF0F2B5C);

class BrandConfig {
  final String appName;
  final String institutionName;
  final String jurisdictionName;
  final String unitTerm;
  final String sosButtonText;
  final String colorMode;
  final Color primaryColor;
  final Color secondaryColor;
  final Color buttonColor;
  final Color ciudadanaPrimaryColor;
  final Color ciudadanaSecondaryColor;
  final String ciudadanaSurfaceMode;
  final String ciudadanaInputBgLight;
  final String ciudadanaInputBgDark;
  final String? logoBase64;
  final Uint8List? logoBytes;
  final Map<String, String> customIconDataUrls;
  final Map<String, Uint8List> customIconBytesMap;
  final Map<String, String> customMapIconDataUrls;
  final Map<String, Uint8List> customMapIconBytesMap;
  final double mapCenterLat;
  final double mapCenterLon;

  /// true cuando la configuración proviene del servidor (o de su caché local).
  final bool hasServerConfig;

  const BrandConfig({
    this.appName = 'PALADÍN',
    this.institutionName = 'MUNICIPALIDAD DISTRITAL',
    this.jurisdictionName = 'DISTRITO',
    this.unitTerm = 'Serenazgo',
    this.sosButtonText = 'SOS',
    this.colorMode = 'unified',
    this.primaryColor = kDefaultSplashColor,
    this.secondaryColor = const Color(0xFF6ABE39),
    this.buttonColor = const Color(0xFF2563EB),
    this.ciudadanaPrimaryColor = kDefaultSplashColor,
    this.ciudadanaSecondaryColor = const Color(0xFF6ABE39),
    this.ciudadanaSurfaceMode = 'light',
    this.ciudadanaInputBgLight = '#ffffff',
    this.ciudadanaInputBgDark = '#1e293b',
    this.logoBase64,
    this.logoBytes,
    this.customIconDataUrls = const {},
    this.customIconBytesMap = const {},
    this.customMapIconDataUrls = const {},
    this.customMapIconBytesMap = const {},
    this.mapCenterLat = -17.0885,
    this.mapCenterLon = -71.7586,
    this.hasServerConfig = false,
  });

  Uint8List? customIconBytes(String iconKey) => customIconBytesMap[iconKey];
  Uint8List? customMapIconBytes(String mapIconKey) => customMapIconBytesMap[mapIconKey];

  /// Color del tema que corresponde a la App Ciudadana:
  /// - color_mode 'unified' (tema aplicado a TODAS las apps) -> primary_color
  /// - color_mode 'per_app' (tema aplicado por app desde la Central) -> ciudadana_primary_color
  Color get effectivePrimaryColor =>
      colorMode == 'per_app' ? ciudadanaPrimaryColor : primaryColor;

  /// Fondo del splash (nativo + Flutter): tema efectivo de la App Ciudadana, o el color
  /// por defecto si todavía no se ha recibido ninguna configuración de la Central.
  Color get splashColor => hasServerConfig ? effectivePrimaryColor : kDefaultSplashColor;

  Color get effectiveSecondaryColor =>
      colorMode == 'per_app' ? ciudadanaSecondaryColor : secondaryColor;

  Color get effectiveSurfaceColor =>
      ciudadanaSurfaceMode == 'dark' ? const Color(0xFF0B1120) : const Color(0xFFF8FAFC);

  Color get effectiveInputBgColor {
    final hex = ciudadanaSurfaceMode == 'dark' ? ciudadanaInputBgDark : ciudadanaInputBgLight;
    return _parseHexColor(
      hex,
      ciudadanaSurfaceMode == 'dark' ? const Color(0xFF1E293B) : const Color(0xFFFFFFFF),
    );
  }

  static const Map<String, String> _configKeyToIconKey = {
    'icon_delito': 'incident_delito',
    'icon_violencia': 'incident_violencia',
    'icon_sospechoso': 'incident_sospechoso',
    'icon_transito': 'incident_transito',
    'icon_riesgos': 'incident_riesgos',
    'icon_civico': 'incident_civico',
    'icon_sos': 'incident_sos',
    'icon_patron': 'incident_patron',
  };

  static const Map<String, String> _configKeyToMapIconKey = {
    'map_icon_delito': 'map_icon_delito',
    'map_icon_violencia': 'map_icon_violencia',
    'map_icon_sospechoso': 'map_icon_sospechoso',
    'map_icon_transito': 'map_icon_transito',
    'map_icon_riesgos': 'map_icon_riesgos',
    'map_icon_civico': 'map_icon_civico',
    'map_icon_sos': 'map_icon_sos',
    'map_icon_patron': 'map_icon_patron',
  };

  factory BrandConfig.fromMap(Map<String, dynamic> map) {
    if (map.isEmpty) return const BrandConfig();
    final logoStr = map['logo_base64']?.toString();
    final colorMode = (map['color_mode']?.toString() ?? 'unified').trim().toLowerCase();
    final rawCiudadanaBtn = map['ciudadana_button_color']?.toString();
    final rawGlobalBtn = map['button_color']?.toString();
    final effectiveButtonHex =
        (colorMode == 'per_app' &&
                rawCiudadanaBtn != null &&
                rawCiudadanaBtn.trim().isNotEmpty)
            ? rawCiudadanaBtn
            : rawGlobalBtn;

    final iconUrls = <String, String>{};
    final iconBytes = <String, Uint8List>{};
    _configKeyToIconKey.forEach((cfgKey, iconKey) {
      final raw = map[cfgKey]?.toString();
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = _decodeLogoBase64(raw.trim());
        if (decoded != null) {
          iconUrls[iconKey] = raw.trim();
          iconBytes[iconKey] = decoded;
        }
      }
    });

    final mapIconUrls = <String, String>{};
    final mapIconBytes = <String, Uint8List>{};
    _configKeyToMapIconKey.forEach((cfgKey, mapKey) {
      final raw = map[cfgKey]?.toString();
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = _decodeLogoBase64(raw.trim());
        if (decoded != null) {
          mapIconUrls[mapKey] = raw.trim();
          mapIconBytes[mapKey] = decoded;
        }
      }
    });

    return BrandConfig(
      appName: (map['app_name']?.toString().isNotEmpty == true)
          ? map['app_name'].toString()
          : 'PALADÍN',
      institutionName: (map['institution_name']?.toString().isNotEmpty == true)
          ? map['institution_name'].toString()
          : 'MUNICIPALIDAD DISTRITAL',
      jurisdictionName: (map['jurisdiction_name']?.toString().isNotEmpty == true)
          ? map['jurisdiction_name'].toString()
          : 'DISTRITO',
      unitTerm: (map['unit_term']?.toString().isNotEmpty == true)
          ? map['unit_term'].toString()
          : 'Serenazgo',
      sosButtonText: (map['sos_button_text']?.toString().isNotEmpty == true)
          ? map['sos_button_text'].toString()
          : 'SOS',
      colorMode: colorMode,
      primaryColor: _parseHexColor(
        _firstNonEmptyHex([map['primary_color'], map['ciudadana_primary_color']]),
        kDefaultSplashColor,
      ),
      secondaryColor: _parseHexColor(map['secondary_color']?.toString(), const Color(0xFF6ABE39)),
      buttonColor: _parseHexColor(effectiveButtonHex, const Color(0xFF2563EB)),
      ciudadanaPrimaryColor: _parseHexColor(
        _firstNonEmptyHex([map['ciudadana_primary_color'], map['primary_color']]),
        kDefaultSplashColor,
      ),
      ciudadanaSecondaryColor: _parseHexColor(
        _firstNonEmptyHex([map['ciudadana_secondary_color'], map['secondary_color']]),
        const Color(0xFF6ABE39),
      ),
      ciudadanaSurfaceMode: map['ciudadana_surface_mode']?.toString() ?? 'light',
      ciudadanaInputBgLight: map['ciudadana_input_bg_light']?.toString() ?? '#ffffff',
      ciudadanaInputBgDark: map['ciudadana_input_bg_dark']?.toString() ?? '#1e293b',
      logoBase64: logoStr,
      logoBytes: _decodeLogoBase64(logoStr),
      customIconDataUrls: iconUrls,
      customIconBytesMap: iconBytes,
      customMapIconDataUrls: mapIconUrls,
      customMapIconBytesMap: mapIconBytes,
      mapCenterLat: double.tryParse(map['map_center_lat']?.toString() ?? '') ?? -17.0885,
      mapCenterLon: double.tryParse(map['map_center_lon']?.toString() ?? '') ?? -71.7586,
      hasServerConfig: true,
    );
  }
}

class BrandConfigNotifier extends StateNotifier<BrandConfig> {
  StreamSubscription<Map<String, dynamic>>? _wsSub;

  BrandConfigNotifier({bool skipNetworkInit = false, BrandConfig? initialState})
      : super(
          initialState ??
              (skipNetworkInit
                  ? const BrandConfig()
                  : BrandConfig.fromMap(LocalStorageRepository().getBrandConfigCache())),
        ) {
    if (!skipNetworkInit) {
      _init();
    }
  }

  Future<void> _init() async {
    _wsSub = WebsocketService().configUpdateStream.listen((payload) {
      state = BrandConfig.fromMap(payload);
    });
    await refreshFromServer();
  }

  Future<void> refreshFromServer() async {
    try {
      final response = await http.get(Uri.parse('$baseUrl/api/config'));
      if (response.statusCode == 200) {
        final Map<String, dynamic> data = Map<String, dynamic>.from(json.decode(response.body));
        await LocalStorageRepository().saveBrandConfigCache(data);
        state = BrandConfig.fromMap(data);
      }
    } catch (e) {
      debugPrint("Error fetching system brand config: $e");
    }
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    super.dispose();
  }
}

final brandConfigProvider = StateNotifierProvider<BrandConfigNotifier, BrandConfig>((ref) {
  return BrandConfigNotifier();
});
