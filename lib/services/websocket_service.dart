import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../models/models.dart';
import '../repositories/local_storage_repository.dart';
import 'citizen_auth_service.dart';
import 'tactical_resilience_service.dart';

class WebsocketService {
  static final WebsocketService _instance = WebsocketService._internal();
  factory WebsocketService() => _instance;
  WebsocketService._internal();

  WebSocketChannel? _channel;
  Timer? _reconnectTimer;
  String? _userId;
  bool _isManuallyClosed = false;
  bool _isConnected = false;

  // Stream Controllers for events
  final _officialAlertController = StreamController<OfficialAlert>.broadcast();
  Stream<OfficialAlert> get officialAlertStream => _officialAlertController.stream;

  final _systemWarningController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get systemWarningStream => _systemWarningController.stream;

  final _newAlertController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get newAlertStream => _newAlertController.stream;

  final _alertResolvedController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get alertResolvedStream => _alertResolvedController.stream;

  final _welfareExpiredController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get welfareExpiredStream => _welfareExpiredController.stream;

  final _welfareConfirmedSafeController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get welfareConfirmedSafeStream => _welfareConfirmedSafeController.stream;

  final _welfareDispatchApprovedController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get welfareDispatchApprovedStream => _welfareDispatchApprovedController.stream;

  final _configUpdateController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get configUpdateStream => _configUpdateController.stream;

  Future<void> initConnection(String baseUrl) async {
    _userId = await LocalStorageRepository().getOrCreateUserId();
    _isManuallyClosed = false;
    await _connect(baseUrl);
  }

  Future<void> ensureConnected(String baseUrl) async {
    if (_isManuallyClosed || _isConnected) return;
    _userId ??= await LocalStorageRepository().getOrCreateUserId();
    await _connect(baseUrl);
  }

  Future<void> _connect(String baseUrl) async {
    if (_isManuallyClosed) return;

    if (_channel != null) {
      try {
        _channel!.sink.close();
      } catch (_) {}
      _channel = null;
    }

    try {
      final token = await CitizenAuthService().ensureSessionToken(baseUrl);
      if (_isManuallyClosed) return;

      final wsProtocol = baseUrl.startsWith('https') ? 'wss' : 'ws';
      final host = baseUrl.replaceFirst(RegExp(r'http(s)?://'), '');
      final queryParams = <String, String>{
        'type': 'ciudadano',
        'userId': _userId ?? '',
        if (token != null && token.isNotEmpty) 'token': token,
      };
      final wsUrl = Uri.parse('$wsProtocol://$host/ws').replace(queryParameters: queryParams);

      _channel = WebSocketChannel.connect(wsUrl);
      _isConnected = true;

      _channel!.stream.listen(
        (message) {
          debugPrint('WS General Message: $message');
          _handleMessage(message);
        },
        onDone: () {
          _isConnected = false;
          debugPrint('WS General Closed.');
          if (!_isManuallyClosed) {
            _scheduleReconnect(baseUrl);
          }
        },
        onError: (error) {
          _isConnected = false;
          debugPrint('WS General Error: $error');
          if (!_isManuallyClosed) {
            _scheduleReconnect(baseUrl);
          }
        },
      );

      debugPrint('Ciudadano conectado al WS general (auth=${token != null && token.isNotEmpty})');
      TacticalResilienceService().flushOfflineEmergencies(baseUrl);
    } catch (e) {
      _isConnected = false;
      debugPrint('Error connecting to general WS: $e');
      if (!_isManuallyClosed) {
        _scheduleReconnect(baseUrl);
      }
    }
  }

  void _handleMessage(dynamic message) async {
    try {
      final data = json.decode(message);
      final type = data['type'];

      if (type == 'official_alert' && data['payload'] != null) {
        final alert = OfficialAlert.fromJson(data['payload']);
        await LocalStorageRepository().saveOfficialAlert(alert);
        _officialAlertController.add(alert);
      } else if (type == 'system_warning' && data['payload'] != null) {
        _systemWarningController.add(Map<String, dynamic>.from(data['payload']));
      } else if (type == 'new_alert' && data['payload'] != null) {
        _newAlertController.add(Map<String, dynamic>.from(data['payload']));
      } else if (type == 'alert_resolved') {
        _alertResolvedController.add(Map<String, dynamic>.from(data));
      } else if (type == 'welfare_expired' && data['payload'] != null) {
        _welfareExpiredController.add(Map<String, dynamic>.from(data['payload']));
      } else if (type == 'welfare_confirmed_safe' && data['payload'] != null) {
        _welfareConfirmedSafeController.add(Map<String, dynamic>.from(data['payload']));
      } else if (type == 'welfare_dispatch_approved' && data['payload'] != null) {
        _welfareDispatchApprovedController.add(Map<String, dynamic>.from(data['payload']));
      } else if (type == 'config_update' && data['payload'] != null) {
        final payload = Map<String, dynamic>.from(data['payload']);
        await LocalStorageRepository().saveBrandConfigCache(payload);
        _configUpdateController.add(payload);
      }
    } catch (e) {
      debugPrint('Error parsing WS message: $e');
    }
  }

  void _scheduleReconnect(String baseUrl) {
    _reconnectTimer?.cancel();
    final delay = Duration(milliseconds: 4000 + Random().nextInt(4000));
    _reconnectTimer = Timer(delay, () => _connect(baseUrl));
  }

  void closeVoluntarily() {
    _isManuallyClosed = true;
    _isConnected = false;
    _reconnectTimer?.cancel();
    try {
      _channel?.sink.close(1000, "Cierre voluntario");
    } catch (_) {}
    _channel = null;
  }

  void dispose() {
    _reconnectTimer?.cancel();
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    _officialAlertController.close();
    _systemWarningController.close();
    _newAlertController.close();
    _alertResolvedController.close();
    _welfareExpiredController.close();
    _welfareConfirmedSafeController.close();
    _welfareDispatchApprovedController.close();
    _configUpdateController.close();
  }
}
