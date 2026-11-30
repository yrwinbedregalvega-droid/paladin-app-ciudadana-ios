import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../repositories/local_storage_repository.dart';

/// Gestiona la sesión JWT anónima persistente para App Ciudadana (`/api/auth/citizen-session`)
/// y adjunta `Authorization: Bearer <JWT>` en todas las llamadas protegidas REST y WebSocket.
class CitizenAuthService {
  static final CitizenAuthService _instance = CitizenAuthService._internal();
  factory CitizenAuthService() => _instance;
  CitizenAuthService._internal();

  String? _cachedToken;
  String? _cachedUserId;
  Future<String?>? _inflightFetch;

  Future<String?> ensureSessionToken(String baseUrl, {bool forceRefresh = false}) async {
    final storage = LocalStorageRepository();
    final userId = await storage.getOrCreateUserId();

    if (!forceRefresh) {
      if (_cachedToken != null && _cachedToken!.isNotEmpty && _cachedUserId == userId) {
        return _cachedToken;
      }
      final stored = storage.getCitizenAuthToken();
      if (stored != null && stored.isNotEmpty) {
        _cachedToken = stored;
        _cachedUserId = userId;
        return stored;
      }
    }

    if (_inflightFetch != null) {
      return _inflightFetch;
    }

    final future = _requestNewToken(baseUrl, userId);
    _inflightFetch = future;
    try {
      return await future;
    } finally {
      if (identical(_inflightFetch, future)) {
        _inflightFetch = null;
      }
    }
  }

  Future<String?> _requestNewToken(String baseUrl, String userId) async {
    try {
      final cleanBase = baseUrl.replaceFirst(RegExp(r'/+$'), '');
      final res = await http
          .post(
            Uri.parse('$cleanBase/api/auth/citizen-session'),
            headers: const {'Content-Type': 'application/json'},
            body: json.encode({'userId': userId}),
          )
          .timeout(const Duration(seconds: 6));

      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        final token = data['token']?.toString();
        if (token != null && token.isNotEmpty) {
          _cachedToken = token;
          _cachedUserId = userId;
          await LocalStorageRepository().saveCitizenAuthToken(token);
          return token;
        }
      } else {
        debugPrint('[CitizenAuth] Sesión denegada HTTP ${res.statusCode}: ${res.body}');
      }
    } catch (e) {
      debugPrint('[CitizenAuth] No se pudo obtener token ciudadano (posible modo offline): $e');
    }
    return null;
  }

  Future<void> invalidateToken() async {
    _cachedToken = null;
    try {
      await LocalStorageRepository().saveCitizenAuthToken(null);
    } catch (_) {}
  }

  Future<Map<String, String>> authorizedHeaders(
    String baseUrl, {
    bool jsonContent = false,
    bool forceRefresh = false,
  }) async {
    final token = await ensureSessionToken(baseUrl, forceRefresh: forceRefresh);
    return <String, String>{
      if (jsonContent) 'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<http.Response> authorizedGet(String baseUrl, String path) async {
    final uri = Uri.parse('${baseUrl.replaceFirst(RegExp(r'/+$'), '')}$path');
    final headers = await authorizedHeaders(baseUrl);
    var res = await http.get(uri, headers: headers);
    if (res.statusCode == 401) {
      await invalidateToken();
      final refreshed = await authorizedHeaders(baseUrl, forceRefresh: true);
      res = await http.get(uri, headers: refreshed);
    }
    return res;
  }

  Future<http.Response> authorizedPost(
    String baseUrl,
    String path,
    Map<String, dynamic> body,
  ) async {
    final uri = Uri.parse('${baseUrl.replaceFirst(RegExp(r'/+$'), '')}$path');
    final headers = await authorizedHeaders(baseUrl, jsonContent: true);
    final encoded = json.encode(body);
    var res = await http.post(uri, headers: headers, body: encoded);
    if (res.statusCode == 401) {
      await invalidateToken();
      final refreshed = await authorizedHeaders(baseUrl, jsonContent: true, forceRefresh: true);
      res = await http.post(uri, headers: refreshed, body: encoded);
    }
    return res;
  }

  Future<http.Response> authorizedPatch(
    String baseUrl,
    String path,
    Map<String, dynamic> body,
  ) async {
    final uri = Uri.parse('${baseUrl.replaceFirst(RegExp(r'/+$'), '')}$path');
    final headers = await authorizedHeaders(baseUrl, jsonContent: true);
    final encoded = json.encode(body);
    var res = await http.patch(uri, headers: headers, body: encoded);
    if (res.statusCode == 401) {
      await invalidateToken();
      final refreshed = await authorizedHeaders(baseUrl, jsonContent: true, forceRefresh: true);
      res = await http.patch(uri, headers: refreshed, body: encoded);
    }
    return res;
  }
}
