import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/models.dart';

class LocalStorageRepository {
  static final LocalStorageRepository _instance = LocalStorageRepository._internal();
  factory LocalStorageRepository() => _instance;
  LocalStorageRepository._internal();

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: true),
  );

  static const String _keyUserId = 'citizenUserId';
  static const String _keyName = 'citizenName';
  static const String _keyPhone = 'citizenPhone';
  static const String _keyContacts = 'emergencyContacts';
  static const String _keyToken = 'citizenAuthToken';
  static const String _keyOfflineQueue = 'dilOfflineEmergencyQueue';
  static const String _keyServerBaseUrlOverride = 'serverBaseUrlOverride';

  SharedPreferences? _prefs;
  String? _cachedCitizenAuthToken;
  String? _cachedUserId;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    await _migratePlaintextSecretsToKeystore();
    _cachedCitizenAuthToken = await _readSecure(_keyToken);
    _cachedUserId = await _readSecure(_keyUserId);
  }

  Future<String?> _readSecure(String key) async {
    try {
      return await _secureStorage.read(key: key);
    } catch (e) {
      debugPrint('[Vault] Fallback lectura segura ($key): $e');
      return _prefs?.getString(key);
    }
  }

  Future<void> _writeSecure(String key, String? value) async {
    try {
      if (value == null || value.isEmpty) {
        await _secureStorage.delete(key: key);
      } else {
        await _secureStorage.write(key: key, value: value);
      }
      await _prefs?.remove(key);
    } catch (e) {
      debugPrint('[Vault] Fallback escritura ($key): $e');
      if (_prefs != null) {
        if (value == null || value.isEmpty) {
          await _prefs!.remove(key);
        } else {
          await _prefs!.setString(key, value);
        }
      }
    }
  }

  Future<void> _migratePlaintextSecretsToKeystore() async {
    if (_prefs == null) return;
    for (final k in const [_keyUserId, _keyName, _keyPhone, _keyContacts, _keyToken]) {
      final legacy = _prefs!.getString(k);
      if (legacy != null && legacy.isNotEmpty) {
        final existing = await _readSecure(k);
        if (existing == null || existing.isEmpty) {
          await _writeSecure(k, legacy);
        }
        await _prefs!.remove(k);
      }
    }
  }

  void _ensureInitialized() {
    if (_prefs == null) {
      throw Exception("LocalStorageRepository not initialized. Call init() first.");
    }
  }

  // --- Onboarding Management ---

  bool getHasCompletedOnboarding() {
    _ensureInitialized();
    return _prefs!.getBool('hasCompletedOnboarding') ?? false;
  }

  Future<void> setHasCompletedOnboarding(bool value) async {
    _ensureInitialized();
    await _prefs!.setBool('hasCompletedOnboarding', value);
  }

  // --- Profile & User ID Management (Cifrado en Android Keystore / WebCrypto) ---

  Future<String> getOrCreateUserId() async {
    _ensureInitialized();
    String? userId = _cachedUserId ?? await _readSecure(_keyUserId);
    if (userId == null || userId.isEmpty) {
      userId = 'citizen_${DateTime.now().millisecondsSinceEpoch}_${const Uuid().v4().substring(0, 8)}';
      await _writeSecure(_keyUserId, userId);
    }
    _cachedUserId = userId;
    return userId;
  }

  Future<void> saveProfile(String name, String phone) async {
    _ensureInitialized();
    await _writeSecure(_keyName, name);
    await _writeSecure(_keyPhone, phone);
  }

  Future<CitizenProfile> getProfile() async {
    _ensureInitialized();
    final userId = await getOrCreateUserId();
    final name = (await _readSecure(_keyName)) ?? '';
    final phone = (await _readSecure(_keyPhone)) ?? '';
    return CitizenProfile(userId: userId, name: name, phone: phone);
  }

  // --- Emergency Contacts CRUD (Cifrado) ---

  Future<List<EmergencyContact>> getEmergencyContacts() async {
    _ensureInitialized();
    final raw = await _readSecure(_keyContacts);
    if (raw == null || raw.isEmpty) return [];
    try {
      final List list = json.decode(raw);
      return list.map((item) => EmergencyContact.fromJson(item)).toList();
    } catch (e) {
      debugPrint("Error parsing emergencyContacts: $e");
      return [];
    }
  }

  Future<void> saveEmergencyContacts(List<EmergencyContact> contacts) async {
    _ensureInitialized();
    final encoded = json.encode(contacts.map((c) => c.toJson()).toList());
    await _writeSecure(_keyContacts, encoded);
  }

  Future<void> addEmergencyContact(String name, String phone) async {
    final list = await getEmergencyContacts();
    list.add(EmergencyContact(name: name, phone: phone));
    await saveEmergencyContacts(list);
  }

  Future<void> deleteEmergencyContact(int index) async {
    final list = await getEmergencyContacts();
    if (index >= 0 && index < list.length) {
      list.removeAt(index);
      await saveEmergencyContacts(list);
    }
  }

  // --- Official Alerts Cache ---

  Future<List<OfficialAlert>> getOfficialAlerts() async {
    _ensureInitialized();
    final raw = _prefs!.getString('officialAlertsCache');
    if (raw == null || raw.isEmpty) return [];
    try {
      final List list = json.decode(raw);
      return list.map((item) => OfficialAlert.fromJson(item)).toList();
    } catch (e) {
      return [];
    }
  }

  Future<void> saveOfficialAlert(OfficialAlert alert) async {
    _ensureInitialized();
    final list = await getOfficialAlerts();
    // Prepend without duplicates
    list.removeWhere((a) => a.id.toString() == alert.id.toString());
    list.insert(0, alert);
    if (list.length > 50) list.removeLast(); // Keep latest 50
    final encoded = json.encode(list.map((a) => a.toJson()).toList());
    await _prefs!.setString('officialAlertsCache', encoded);
  }

  // --- Brand / Institutional Config Cache ---

  Map<String, dynamic> getBrandConfigCache() {
    if (_prefs == null) return {};
    final raw = _prefs!.getString('brandConfigCache');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = json.decode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (e) {
      debugPrint("Error parsing brandConfigCache: $e");
    }
    return {};
  }

  Future<void> saveBrandConfigCache(Map<String, dynamic> config) async {
    if (_prefs == null) return;
    try {
      await _prefs!.setString('brandConfigCache', json.encode(config));
    } catch (e) {
      debugPrint("Error saving brandConfigCache: $e");
    }
  }

  // --- Citizen Session JWT Cache (Cifrado en Keystore) ---

  String? getCitizenAuthToken() {
    if (_cachedCitizenAuthToken != null && _cachedCitizenAuthToken!.isNotEmpty) {
      return _cachedCitizenAuthToken;
    }
    return null;
  }

  Future<void> saveCitizenAuthToken(String? token) async {
    _ensureInitialized();
    _cachedCitizenAuthToken = (token != null && token.isNotEmpty) ? token : null;
    await _writeSecure(_keyToken, token);
  }

  // --- Offline DIL Emergency Queue ---

  Future<List<Map<String, dynamic>>> getOfflineEmergencies() async {
    _ensureInitialized();
    final raw = await _readSecure(_keyOfflineQueue);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = json.decode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      }
    } catch (e) {
      debugPrint('Error leyendo cola offline ciudadana: $e');
    }
    return [];
  }

  Future<void> replaceOfflineEmergencies(List<Map<String, dynamic>> items) async {
    _ensureInitialized();
    if (items.isEmpty) {
      await _writeSecure(_keyOfflineQueue, null);
    } else {
      await _writeSecure(_keyOfflineQueue, json.encode(items));
    }
  }

  Future<void> enqueueOfflineEmergency(Map<String, dynamic> alertPayload) async {
    final current = await getOfflineEmergencies();
    final uuid = alertPayload['clientEventUuid']?.toString();
    if (uuid != null && current.any((item) => item['clientEventUuid']?.toString() == uuid)) {
      return;
    }
    current.add(alertPayload);
    if (current.length > 30) {
      current.removeAt(0);
    }
    await replaceOfflineEmergencies(current);
  }

  Future<int> getOfflineEmergencyCount() async {
    final list = await getOfflineEmergencies();
    return list.length;
  }

  // --- Active Welfare Session Cache (para recuperación instantánea sin desfase) ---

  Future<void> saveActiveWelfareState(
    String checkId,
    int endTimeMs, {
    bool isAlertPendingConfirmation = false,
    int? pendingAlertId,
    bool selfConfirmedSafe = false,
  }) async {
    if (_prefs == null) return;
    try {
      await _prefs!.setString(
        'activeWelfareCache',
        json.encode({
          'checkId': checkId,
          'endTimeMs': endTimeMs,
          'isAlertPendingConfirmation': isAlertPendingConfirmation,
          if (pendingAlertId != null) 'pendingAlertId': pendingAlertId,
          'selfConfirmedSafe': selfConfirmedSafe,
        }),
      );
    } catch (_) {}
  }

  Map<String, dynamic>? getActiveWelfareState() {
    if (_prefs == null) return null;
    final raw = _prefs!.getString('activeWelfareCache');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = json.decode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<void> clearActiveWelfareState() async {
    if (_prefs == null) return;
    try {
      await _prefs!.remove('activeWelfareCache');
    } catch (_) {}
  }

  // --- Runtime Server URL Override (para vincular paquetes genéricos/IPA o cambiar de Central) ---

  String? getServerBaseUrlOverrideSafe() {
    try {
      final raw = _prefs?.getString(_keyServerBaseUrlOverride)?.trim();
      return (raw != null && raw.isNotEmpty) ? raw : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> setServerBaseUrlOverride(String? url) async {
    if (_prefs == null) return;
    final clean = url?.trim().replaceFirst(RegExp(r'/+$'), '');
    if (clean == null || clean.isEmpty) {
      await _prefs!.remove(_keyServerBaseUrlOverride);
    } else {
      await _prefs!.setString(_keyServerBaseUrlOverride, clean);
    }
  }
}
