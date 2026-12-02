import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../providers/api_providers.dart';
import 'ios_push_service.dart';

/// Versión compilada en la app (debe coincidir exactamente con `version:` en pubspec.yaml).
const String kCompiledAppVersion = '3.0.2';
const int kCompiledAppBuildNumber = 4;

class AppVersionInfo {
  final String version;
  final int buildNumber;

  const AppVersionInfo({
    required this.version,
    required this.buildNumber,
  });

  String get fullVersion => buildNumber > 0 ? '$version+$buildNumber' : version;

  String get shortLabel => version;
}

class AppUpdateStatus {
  final bool isUpdateAvailable;
  final AppVersionInfo localVersion;
  final AppVersionInfo remoteVersion;
  final bool apkAvailable;
  final String apkDownloadUrl;
  final String pwaUrl;

  const AppUpdateStatus({
    required this.isUpdateAvailable,
    required this.localVersion,
    required this.remoteVersion,
    required this.apkAvailable,
    required this.apkDownloadUrl,
    required this.pwaUrl,
  });
}

class AppUpdateService {
  static const MethodChannel _androidChannel = MethodChannel('com.paladin/app');

  static List<int>? _parseSemverParts(String raw) {
    final clean = raw.trim().split(RegExp(r'[+-]')).first.trim();
    if (clean.isEmpty) return null;
    final segments = clean.split('.');
    final parsed = <int>[];
    var hasNumeric = false;
    for (var i = 0; i < 3; i++) {
      if (i < segments.length) {
        final match = RegExp(r'^\d+').firstMatch(segments[i].trim());
        if (match != null) {
          hasNumeric = true;
          parsed.add(int.parse(match.group(0)!));
        } else {
          parsed.add(0);
        }
      } else {
        parsed.add(0);
      }
    }
    return hasNumeric ? parsed : null;
  }

  /// Determina si la versión remota de la Central es estrictamente superior a la instalada.
  static bool isRemoteNewer({
    required String localVersion,
    required int localBuild,
    required String remoteVersion,
    required int remoteBuild,
  }) {
    final remoteParts = _parseSemverParts(remoteVersion);
    if (remoteParts == null) return false;
    final localParts = _parseSemverParts(localVersion) ?? const [0, 0, 0];

    for (var i = 0; i < 3; i++) {
      if (remoteParts[i] != localParts[i]) {
        return remoteParts[i] > localParts[i];
      }
    }

    if (remoteBuild > 0 && localBuild > 0) {
      return remoteBuild > localBuild;
    }
    return false;
  }

  static Future<AppVersionInfo> getInstalledVersion() async {
    if (!kIsWeb) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        try {
          final map = await _androidChannel.invokeMapMethod<String, dynamic>('getAppVersion');
          if (map != null) {
            final ver = (map['version'] ?? '').toString().trim();
            final build = int.tryParse((map['buildNumber'] ?? '').toString()) ?? 0;
            if (ver.isNotEmpty) {
              return AppVersionInfo(
                version: ver,
                buildNumber: build > 0 ? build : kCompiledAppBuildNumber,
              );
            }
          }
        } catch (_) {}
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        final map = await IosPushService().getNativeAppVersion();
        if (map != null) {
          final ver = (map['version'] ?? '').toString().trim();
          final build = int.tryParse((map['buildNumber'] ?? '').toString()) ?? 0;
          if (ver.isNotEmpty) {
            return AppVersionInfo(
              version: ver,
              buildNumber: build > 0 ? build : kCompiledAppBuildNumber,
            );
          }
        }
      }
    }

    return const AppVersionInfo(
      version: kCompiledAppVersion,
      buildNumber: kCompiledAppBuildNumber,
    );
  }

  static String _resolveAbsoluteUrl(String serverBaseUrl, String pathOrUrl) {
    final clean = pathOrUrl.trim();
    if (clean.startsWith('http://') || clean.startsWith('https://')) {
      return clean;
    }
    final base = serverBaseUrl.replaceFirst(RegExp(r'/+$'), '');
    final rel = clean.startsWith('/') ? clean : '/$clean';
    return '$base$rel';
  }

  static String _appendVersionQuery(String url, AppVersionInfo remote) {
    final separator = url.contains('?') ? '&' : '?';
    return '$url${separator}v=${Uri.encodeQueryComponent('${remote.version}_${remote.buildNumber}')}';
  }

  static Future<AppUpdateStatus?> fetchUpdateStatus(
    String serverBaseUrl, {
    http.Client? client,
    AppVersionInfo? localOverride,
  }) async {
    final cleanBase = serverBaseUrl.replaceFirst(RegExp(r'/+$'), '');
    if (cleanBase.isEmpty) return null;

    final httpClient = client ?? http.Client();
    final ownsClient = client == null;

    try {
      final local = localOverride ?? await getInstalledVersion();
      Map<String, dynamic>? payload;

      try {
        final apiRes = await httpClient
            .get(Uri.parse('$cleanBase/api/ciudadana/version'))
            .timeout(const Duration(seconds: 6));
        if (apiRes.statusCode == 200) {
          final decoded = jsonDecode(apiRes.body);
          if (decoded is Map<String, dynamic>) {
            payload = decoded;
          }
        }
      } catch (_) {}

      if (payload == null) {
        try {
          final fallbackRes = await httpClient
              .get(Uri.parse('$cleanBase/ciudadana/version.json?t=${DateTime.now().millisecondsSinceEpoch}'))
              .timeout(const Duration(seconds: 6));
          if (fallbackRes.statusCode == 200) {
            final decoded = jsonDecode(fallbackRes.body);
            if (decoded is Map<String, dynamic>) {
              payload = decoded;
            }
          }
        } catch (_) {}
      }

      if (payload == null) return null;

      final remoteVer = (payload['version'] ?? '').toString().trim();
      final remoteBuild = int.tryParse(
            (payload['buildNumber'] ?? payload['build_number'] ?? '0').toString(),
          ) ??
          0;
      if (remoteVer.isEmpty) return null;

      final remote = AppVersionInfo(version: remoteVer, buildNumber: remoteBuild);
      final isNewer = isRemoteNewer(
        localVersion: local.version,
        localBuild: local.buildNumber,
        remoteVersion: remote.version,
        remoteBuild: remote.buildNumber,
      );

      final apkAvailable = payload['apkAvailable'] != false;
      final rawApkPath = (payload['apkUrl'] ?? '/android/paladin-ciudadana-release.apk').toString();
      final rawPwaPath = (payload['pwaUrl'] ?? '/ciudadana/').toString();

      final apkDownloadUrl = _appendVersionQuery(
        _resolveAbsoluteUrl(cleanBase, rawApkPath),
        remote,
      );
      final pwaUrl = _resolveAbsoluteUrl(cleanBase, rawPwaPath);

      return AppUpdateStatus(
        isUpdateAvailable: isNewer,
        localVersion: local,
        remoteVersion: remote,
        apkAvailable: apkAvailable,
        apkDownloadUrl: apkDownloadUrl,
        pwaUrl: pwaUrl,
      );
    } catch (e) {
      debugPrint('Error consultando actualización de App Ciudadana: $e');
      return null;
    } finally {
      if (ownsClient) {
        httpClient.close();
      }
    }
  }
}

class AppUpdateNotifier extends StateNotifier<AppUpdateStatus?> {
  static const Duration _checkCooldown = Duration(seconds: 60);
  DateTime? _lastSuccessAt;
  bool _inFlight = false;

  AppUpdateNotifier({
    bool skipNetworkInit = false,
    AppUpdateStatus? initialState,
  }) : super(initialState) {
    if (!skipNetworkInit) {
      unawaited(checkForUpdate(force: true));
    }
  }

  Future<void> checkForUpdate({bool force = false}) async {
    if (_inFlight) return;
    if (!force &&
        _lastSuccessAt != null &&
        DateTime.now().difference(_lastSuccessAt!) < _checkCooldown) {
      return;
    }

    _inFlight = true;
    try {
      final result = await AppUpdateService.fetchUpdateStatus(baseUrl);
      if (result != null) {
        _lastSuccessAt = DateTime.now();
        state = result;
      }
    } finally {
      _inFlight = false;
    }
  }
}

final appUpdateProvider = StateNotifierProvider<AppUpdateNotifier, AppUpdateStatus?>((ref) {
  return AppUpdateNotifier();
});
