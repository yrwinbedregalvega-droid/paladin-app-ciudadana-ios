import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../models/models.dart';
import '../repositories/local_storage_repository.dart';
import '../services/websocket_service.dart';
import '../services/citizen_auth_service.dart';
import '../services/ios_push_service.dart';
import '../services/tactical_resilience_service.dart';
import '../services/wakelock_service.dart';
import '../services/inactivity_timer_service.dart';
import '../utils/incident_text_validator.dart';
import 'api_providers.dart';

// ==========================================
// Helper compartido de coordenadas rápidas (Android AOSP LocationManager sin GMS + Web PWA)
// ==========================================
LocationSettings _tacticalLocationSettings(LocationAccuracy accuracy, {Duration? timeLimit}) {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return AndroidSettings(
      accuracy: accuracy,
      forceLocationManager: true,
      timeLimit: timeLimit,
    );
  }
  return LocationSettings(
    accuracy: accuracy,
    timeLimit: timeLimit,
  );
}

Future<Map<String, double>> _resolveInstantCoordinates() async {
  double lat = -17.092;
  double lon = -71.767;
  if (!kIsWeb) {
    try {
      final lastPos = await Geolocator.getLastKnownPosition(
        forceAndroidLocationManager: defaultTargetPlatform == TargetPlatform.android,
      );
      if (lastPos != null) {
        return {'lat': lastPos.latitude, 'lon': lastPos.longitude};
      }
    } catch (_) {}
  }
  try {
    final quickPos = await Geolocator.getCurrentPosition(
      locationSettings: _tacticalLocationSettings(
        LocationAccuracy.medium,
        timeLimit: kIsWeb ? const Duration(milliseconds: 2000) : const Duration(milliseconds: 800),
      ),
    );
    lat = quickPos.latitude;
    lon = quickPos.longitude;
  } catch (_) {}
  return {'lat': lat, 'lon': lon};
}

// ==========================================
// 1. WebRTC & SOS Provider
// ==========================================

class SosState {
  final bool isActive;
  final bool isConnecting;
  final String? currentAlertId;
  final List<String> sosStatusUpdates;
  final bool isResolved;
  final String? resolvedMessage;
  final bool isOfflineQueued;
  final String? offlineSmsPayload;

  SosState({
    this.isActive = false,
    this.isConnecting = false,
    this.currentAlertId,
    this.sosStatusUpdates = const [],
    this.isResolved = false,
    this.resolvedMessage,
    this.isOfflineQueued = false,
    this.offlineSmsPayload,
  });

  SosState copyWith({
    bool? isActive,
    bool? isConnecting,
    String? currentAlertId,
    List<String>? sosStatusUpdates,
    bool? isResolved,
    String? resolvedMessage,
    bool? isOfflineQueued,
    String? offlineSmsPayload,
  }) {
    return SosState(
      isActive: isActive ?? this.isActive,
      isConnecting: isConnecting ?? this.isConnecting,
      currentAlertId: currentAlertId ?? this.currentAlertId,
      sosStatusUpdates: sosStatusUpdates ?? this.sosStatusUpdates,
      isResolved: isResolved ?? this.isResolved,
      resolvedMessage: resolvedMessage ?? this.resolvedMessage,
      isOfflineQueued: isOfflineQueued ?? this.isOfflineQueued,
      offlineSmsPayload: offlineSmsPayload ?? this.offlineSmsPayload,
    );
  }
}

class SosNotifier extends StateNotifier<SosState> {
  SosNotifier() : super(SosState()) {
    WebsocketService().alertResolvedStream.listen((data) {
      if (state.isActive) {
        final alertId = data['alertId']?.toString();
        if (alertId == null || alertId == state.currentAlertId) {
          final msg = data['message']?.toString() ?? 'La emergencia ha sido marcada como RESUELTA por la Central de Monitoreo.';
          state = state.copyWith(
            isResolved: true,
            resolvedMessage: msg,
            sosStatusUpdates: [
              ...state.sosStatusUpdates,
              '[OK] $msg'
            ],
          );
        }
      }
    });
  }

  static const MethodChannel _nativeChannel = MethodChannel('com.paladin/app');

  /// Configura la sesión de audio de comunicación VoIP/táctica para mantener
  /// captura de micrófono y reproducción de altavoz al pasar a segundo plano.
  static Future<void> configureNativeSosAudio() async {
    if (kIsWeb) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await Helper.setAndroidAudioConfiguration(
          AndroidAudioConfiguration(
            manageAudioFocus: true,
            androidAudioMode: AndroidAudioMode.inCommunication,
            androidAudioFocusMode: AndroidAudioFocusMode.gain,
            androidAudioStreamType: AndroidAudioStreamType.voiceCall,
            androidAudioAttributesUsageType: AndroidAudioAttributesUsageType.voiceCommunication,
            androidAudioAttributesContentType: AndroidAudioAttributesContentType.speech,
            forceHandleAudioRouting: true,
          ),
        );
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        await Helper.setAppleAudioConfiguration(
          AppleAudioConfiguration(
            appleAudioCategory: AppleAudioCategory.playAndRecord,
            appleAudioCategoryOptions: {
              AppleAudioCategoryOption.allowBluetooth,
              AppleAudioCategoryOption.defaultToSpeaker,
              AppleAudioCategoryOption.mixWithOthers,
            },
            appleAudioMode: AppleAudioMode.voiceChat,
          ),
        );
      }
    } catch (e) {
      debugPrint('[SOS Audio] No se pudo configurar perfil nativo de audio: $e');
    }
  }

  /// Activa el Foreground Service nativo (cámara|micrófono|ubicación en Android)
  /// o la sesión AVAudioSession/BackgroundTask en iOS mientras el SOS esté activo.
  static Future<void> startNativeSosProtection({
    String? alertId,
    bool hasCamera = true,
    bool hasMicrophone = true,
  }) async {
    if (kIsWeb) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _nativeChannel.invokeMethod('startSosForeground', {
          'alertId': alertId ?? '',
          'hasCamera': hasCamera,
          'hasMicrophone': hasMicrophone,
        });
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        await IosPushService().startSosSession();
      }
    } catch (e) {
      debugPrint('[SOS Foreground] No se pudo iniciar protección en segundo plano: $e');
    }
  }

  static Future<void> stopNativeSosProtection() async {
    if (kIsWeb) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _nativeChannel.invokeMethod('stopSosForeground');
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        await IosPushService().stopSosSession();
      }
    } catch (_) {}
  }

  static Future<bool> moveAppToBackground() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _nativeChannel.invokeMethod<bool>('moveTaskToBack') ?? false;
    } catch (_) {
      return false;
    }
  }

  WebSocketChannel? _signalingChannel;
  StreamSubscription? _signalingSub;
  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  MediaStream? get remoteStream => _remoteStream;
  final List<RTCIceCandidate> _pendingRemoteCandidates = [];
  bool _hasRemoteDescription = false;
  bool _isNegotiatingOffer = false;
  bool _isSosEnding = false;
  bool _isRebuildingPeer = false;
  String? _activeAlertId;
  Map<String, dynamic> _iceConfig = {'iceServers': []};
  Timer? _signalingReconnectTimer;
  Timer? _signalingPingTimer;
  Timer? _iceDisconnectGraceTimer;

  Future<Map<String, double>> _getInstantCoordinates() => _resolveInstantCoordinates();

  /// Obtiene una única lectura satelital de máxima precisión en los primeros segundos
  /// posteriores al reporte, actualiza la escena y congela la ubicación (Location Lock)
  /// para que el marcador no se mueva si el ciudadano luego se retira a su casa.
  Future<void> _refineAndLockSceneLocation(String alertId) async {
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: _tacticalLocationSettings(
          LocationAccuracy.best,
          timeLimit: const Duration(seconds: 8),
        ),
      );
      await CitizenAuthService().authorizedPatch(
        baseUrl,
        '/api/alerts/$alertId/location',
        {
          'lat': pos.latitude,
          'lon': pos.longitude,
          'accuracy': pos.accuracy,
        },
      );
      debugPrint("[GPS Lock] Escena de Alerta #$alertId fijada con alta precisión (${pos.accuracy}m) y bloqueada.");
    } catch (e) {
      debugPrint("[GPS Lock] No se requirió refinamiento adicional para Alerta #$alertId: $e");
    }
  }

  Future<void> startSos(MediaStream? localStream) async {
    _isSosEnding = false;
    _localStream = localStream;
    InactivityTimerService().setSosOrWellnessActive(true, holder: 'sos');
    unawaited(configureNativeSosAudio());
    unawaited(
      startNativeSosProtection(
        hasCamera: localStream == null || localStream.getVideoTracks().isNotEmpty,
        hasMicrophone: localStream == null || localStream.getAudioTracks().isNotEmpty,
      ),
    );
    state = state.copyWith(
      isActive: true,
      isConnecting: true,
      sosStatusUpdates: ['Iniciando protocolo de emergencia SOS...'],
    );

    try {
      final profile = await LocalStorageRepository().getProfile();

      // 1. Disparo instantáneo con última ubicación disponible (< 50ms)
      final coords = await _getInstantCoordinates();
      final double lat = coords['lat']!;
      final double lon = coords['lon']!;
      final clientEventUuid = 'cit_sos_${const Uuid().v4()}';

      state = state.copyWith(
        sosStatusUpdates: [
          ...state.sosStatusUpdates,
          'Transmitiendo alerta inmediata a la Central...'
        ],
      );

      // 2. Enviar alerta POST /api/alerts de inmediato (con clave de idempotencia)
      final alertPayload = {
        'type': 'SOS',
        'details': 'Solicitud de auxilio inmediato (Botón de Pánico SOS). Ciudadano requiere asistencia urgente en su ubicación.',
        'lat': lat,
        'lon': lon,
        'clientEventUuid': clientEventUuid,
        'userInfo': {
          'name': profile.name.isNotEmpty ? profile.name : 'Ciudadano Anónimo',
          'phone': profile.phone,
          'userId': profile.userId,
        }
      };

      final smsFallbackPayload = TacticalResilienceService.buildStructuredSosSmsPayload(
        userId: profile.userId,
        lat: lat,
        lon: lon,
        accuracy: 15,
        alertType: 'SOS',
        details: profile.name.isNotEmpty ? profile.name : null,
      );

      try {
        final response = await CitizenAuthService()
            .authorizedPost(baseUrl, '/api/alerts', alertPayload)
            .timeout(const Duration(seconds: 7));

        if (response.statusCode == 200 || response.statusCode == 201) {
          final alertData = json.decode(response.body);
          final alertId = alertData['id'].toString();

          state = state.copyWith(
            isConnecting: false,
            currentAlertId: alertId,
            isOfflineQueued: false,
            offlineSmsPayload: smsFallbackPayload,
            sosStatusUpdates: [
              ...state.sosStatusUpdates,
              '[OK] Alerta #$alertId recibida por la Central.',
              'Despachando unidades y abriendo video bidireccional...'
            ],
          );

          unawaited(
            startNativeSosProtection(
              alertId: alertId,
              hasCamera: _localStream?.getVideoTracks().isNotEmpty ?? false,
              hasMicrophone: _localStream?.getAudioTracks().isNotEmpty ?? false,
            ),
          );
          _connectWebRtc(alertId, _localStream);
          _refineAndLockSceneLocation(alertId);
          return;
        }
        throw Exception('HTTP ${response.statusCode}');
      } catch (netErr) {
        debugPrint("Fallo enlace IP SOS, activando Store-and-Forward + SMS: $netErr");
        await TacticalResilienceService().enqueueOfflineAlert(alertPayload);
        state = state.copyWith(
          isConnecting: false,
          isOfflineQueued: true,
          offlineSmsPayload: smsFallbackPayload,
          sosStatusUpdates: [
            ...state.sosStatusUpdates,
            '[AVISO] Sin conexión de datos. SOS cifrado en cola de reenvío automático.',
            'Usa el botón SMS Táctico inferior si requieres auxilio inmediato por señal 2G.'
          ],
        );
      }
    } catch (e) {
      debugPrint("Error iniciando SOS: $e");
      state = state.copyWith(
        isConnecting: false,
        sosStatusUpdates: [
          ...state.sosStatusUpdates,
          '[ERROR] Error al contactar central: $e'
        ],
      );
    }
  }

  Future<bool> triggerSmsEmergencyFallback() async {
    String? payload = state.offlineSmsPayload;
    if (payload == null || payload.isEmpty) {
      final profile = await LocalStorageRepository().getProfile();
      final coords = await _getInstantCoordinates();
      payload = TacticalResilienceService.buildStructuredSosSmsPayload(
        userId: profile.userId,
        lat: coords['lat']!,
        lon: coords['lon']!,
        accuracy: 25,
        alertType: 'SOS',
      );
    }
    final contacts = await LocalStorageRepository().getEmergencyContacts();
    final recipient = contacts.isNotEmpty && contacts.first.phone.trim().isNotEmpty
        ? contacts.first.phone
        : TacticalResilienceService.defaultSerenazgoEmergencyNumber;
    return TacticalResilienceService().launchEmergencySmsFallback(
      recipientNumber: recipient,
      structuredPayload: payload,
    );
  }

  void updateLocalStream(MediaStream? stream) {
    _localStream = stream;
  }

  void _connectWebRtc(String alertId, MediaStream? localStream) async {
    if (_isSosEnding) return;
    _activeAlertId = alertId;
    if (localStream != null) {
      _localStream = localStream;
    }
    _hasRemoteDescription = false;
    _isNegotiatingOffer = false;
    _pendingRemoteCandidates.clear();

    try {
      await configureNativeSosAudio();
      Map<String, dynamic> iceConfig = {'iceServers': []};
      try {
        final turnRes = await CitizenAuthService()
            .authorizedGet(baseUrl, '/api/turn_credentials')
            .timeout(const Duration(seconds: 4));
        if (turnRes.statusCode == 200) {
          iceConfig = json.decode(turnRes.body);
        }
      } catch (_) {}
      _iceConfig = iceConfig;

      if (_isSosEnding || !state.isActive) return;

      await _createAndBindPeerConnection(alertId, _iceConfig);
      if (_isSosEnding || !state.isActive) return;

      await _openSignalingChannel(alertId);
    } catch (e) {
      debugPrint("Error configurando WebRTC: $e");
    }
  }

  Future<void> _createAndBindPeerConnection(
    String alertId,
    Map<String, dynamic> iceConfig,
  ) async {
    _iceDisconnectGraceTimer?.cancel();
    _iceDisconnectGraceTimer = null;
    _hasRemoteDescription = false;
    _isNegotiatingOffer = false;
    _pendingRemoteCandidates.clear();

    final previousPc = _peerConnection;
    _peerConnection = null;
    if (previousPc != null) {
      try {
        await previousPc.close();
      } catch (_) {}
    }

    final pc = await createPeerConnection(iceConfig, {
      'mandatory': {
        'OfferToReceiveAudio': true,
        'OfferToReceiveVideo': true,
      },
      'optional': [],
    });
    _peerConnection = pc;

    final stream = _localStream;
    if (stream != null) {
      for (final track in stream.getTracks()) {
        track.enabled = true;
        await pc.addTrack(track, stream);
      }
    }

    pc.onTrack = (RTCTrackEvent event) async {
      debugPrint("[WebRTC Citizen] Track recibido desde Central: ${event.track.kind}");
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams[0];
      }
      if (event.track.kind == 'audio') {
        event.track.enabled = true;
        try {
          await Helper.setSpeakerphoneOn(true);
          debugPrint("[WebRTC Citizen] Altavoz activado exitosamente.");
        } catch (e) {
          debugPrint("Error activando altavoz en celular: $e");
        }
      }
    };

    pc.onIceCandidate = (candidate) {
      if (_isSosEnding) return;
      _sendSignal('central', alertId, {
        'type': 'candidate',
        'candidate': candidate.toMap(),
      });
    };

    pc.onIceConnectionState = (iceState) {
      if (_isSosEnding || _peerConnection != pc) return;
      debugPrint('[WebRTC Citizen] ICE state (#$alertId): $iceState');
      if (iceState == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          iceState == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _iceDisconnectGraceTimer?.cancel();
        _iceDisconnectGraceTimer = null;
      } else if (iceState == RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        _iceDisconnectGraceTimer ??= Timer(const Duration(seconds: 3), () {
          _iceDisconnectGraceTimer = null;
          if (!_isSosEnding && state.isActive && !state.isResolved && _peerConnection == pc) {
            _renegotiateOffer(alertId, iceRestart: true);
          }
        });
      } else if (iceState == RTCIceConnectionState.RTCIceConnectionStateFailed ||
          iceState == RTCIceConnectionState.RTCIceConnectionStateClosed) {
        _iceDisconnectGraceTimer?.cancel();
        _iceDisconnectGraceTimer = null;
        if (!_isSosEnding && state.isActive && !state.isResolved && _peerConnection == pc) {
          unawaited(_rebuildPeerConnection(alertId));
        }
      }
    };

    pc.onConnectionState = (connState) {
      if (_isSosEnding || _peerConnection != pc) return;
      debugPrint('[WebRTC Citizen] PeerConnection state (#$alertId): $connState');
      if (connState == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _iceDisconnectGraceTimer?.cancel();
        _iceDisconnectGraceTimer = null;
      } else if (connState == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          connState == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        if (!_isSosEnding && state.isActive && !state.isResolved && _peerConnection == pc) {
          unawaited(_rebuildPeerConnection(alertId));
        }
      }
    };
  }

  Future<void> _renegotiateOffer(String alertId, {bool iceRestart = false}) async {
    final pc = _peerConnection;
    if (_isSosEnding || pc == null || _isNegotiatingOffer || !state.isActive || state.isResolved) {
      return;
    }
    _isNegotiatingOffer = true;
    try {
      _hasRemoteDescription = false;
      _pendingRemoteCandidates.clear();
      if (iceRestart) {
        try {
          await pc.restartIce();
        } catch (_) {}
      }
      final offer = await pc.createOffer(
        iceRestart ? <String, dynamic>{'iceRestart': true} : <String, dynamic>{},
      );
      await pc.setLocalDescription(offer);
      _sendSignal('central', alertId, {
        'type': 'offer',
        'sdp': offer.toMap(),
      });
    } catch (e) {
      debugPrint('[WebRTC Citizen] Error negociando offer (#$alertId): $e');
    } finally {
      _isNegotiatingOffer = false;
    }
  }

  Future<void> _rebuildPeerConnection(String alertId) async {
    if (_isSosEnding || _isRebuildingPeer || !state.isActive || state.isResolved) return;
    _isRebuildingPeer = true;
    try {
      debugPrint('[WebRTC Citizen] Reconstruyendo PeerConnection SOS #$alertId sin detener pistas...');
      await configureNativeSosAudio();
      await _createAndBindPeerConnection(alertId, _iceConfig);
      await _renegotiateOffer(alertId, iceRestart: false);
    } catch (e) {
      debugPrint('[WebRTC Citizen] Error reconstruyendo PeerConnection (#$alertId): $e');
    } finally {
      _isRebuildingPeer = false;
    }
  }

  Future<void> _openSignalingChannel(String alertId) async {
    if (_isSosEnding || !state.isActive || state.isResolved) return;
    _signalingReconnectTimer?.cancel();
    _signalingReconnectTimer = null;
    _signalingPingTimer?.cancel();
    _signalingPingTimer = null;
    await _signalingSub?.cancel();
    _signalingSub = null;
    try {
      await _signalingChannel?.sink.close();
    } catch (_) {}
    _signalingChannel = null;

    try {
      final token = await CitizenAuthService().ensureSessionToken(baseUrl);
      if (_isSosEnding || !state.isActive || state.isResolved) return;

      final host = baseUrl.replaceFirst(RegExp(r'http(s)?://'), '');
      final wsProtocol = baseUrl.startsWith('https') ? 'wss' : 'ws';
      final wsUrl = Uri.parse('$wsProtocol://$host/ws').replace(
        queryParameters: <String, String>{
          'type': 'ciudadano',
          'alertId': alertId,
          if (token != null && token.isNotEmpty) 'token': token,
        },
      );

      final channel = WebSocketChannel.connect(wsUrl);
      _signalingChannel = channel;

      _signalingPingTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        if (_isSosEnding || _signalingChannel != channel) return;
        try {
          channel.sink.add(json.encode({'type': 'ping', 'alertId': alertId}));
        } catch (_) {
          _scheduleSignalingReconnect(alertId);
        }
      });

      _signalingSub = channel.stream.listen(
        (message) async {
          if (_isSosEnding) return;
          try {
            final data = json.decode(message);
            if (data['type'] == 'sos_status_update') {
              final msg = data['payload']?['message'] ?? 'Actualización recibida';
              state = state.copyWith(
                sosStatusUpdates: [...state.sosStatusUpdates, '[OK] $msg'],
              );
            } else if (data['type'] == 'alert_resolved') {
              final msg = data['message'] ?? 'La emergencia ha sido marcada como RESUELTA por la Central de Monitoreo.';
              state = state.copyWith(
                isResolved: true,
                resolvedMessage: msg,
                sosStatusUpdates: [
                  ...state.sosStatusUpdates,
                  '[OK] $msg'
                ],
              );
            } else if (data['type'] == 'signal' && data['source'] == 'central') {
              final payload = data['payload'];
              if (payload['type'] == 'request_offer') {
                await _renegotiateOffer(alertId, iceRestart: false);
              } else if (payload['type'] == 'answer') {
                final sdp = payload['sdp'];
                await _peerConnection?.setRemoteDescription(
                  RTCSessionDescription(sdp['sdp'], sdp['type']),
                );
                _hasRemoteDescription = true;
                for (final pending in List<RTCIceCandidate>.from(_pendingRemoteCandidates)) {
                  try {
                    await _peerConnection?.addCandidate(pending);
                  } catch (_) {}
                }
                _pendingRemoteCandidates.clear();
              } else if (payload['type'] == 'candidate' && payload['candidate'] != null) {
                final c = payload['candidate'];
                final candidate = RTCIceCandidate(c['candidate'], c['sdpMid'], c['sdpMLineIndex']);
                if (_hasRemoteDescription) {
                  await _peerConnection?.addCandidate(candidate);
                } else {
                  _pendingRemoteCandidates.add(candidate);
                }
              }
            }
          } catch (err) {
            debugPrint("Error procesando señal WS: $err");
          }
        },
        onDone: () {
          if (_signalingChannel == channel) {
            _signalingChannel = null;
          }
          _signalingPingTimer?.cancel();
          _signalingPingTimer = null;
          _scheduleSignalingReconnect(alertId);
        },
        onError: (err) {
          debugPrint('[WebRTC Citizen] Error WS señalización SOS: $err');
          if (_signalingChannel == channel) {
            _signalingChannel = null;
          }
          _signalingPingTimer?.cancel();
          _signalingPingTimer = null;
          _scheduleSignalingReconnect(alertId);
        },
      );
    } catch (e) {
      debugPrint('[WebRTC Citizen] Error abriendo WS señalización SOS: $e');
      _scheduleSignalingReconnect(alertId);
    }
  }

  void _scheduleSignalingReconnect(String alertId) {
    if (_isSosEnding || !state.isActive || state.isResolved) return;
    if (_signalingReconnectTimer?.isActive ?? false) return;
    _signalingReconnectTimer = Timer(const Duration(milliseconds: 2500), () {
      _signalingReconnectTimer = null;
      if (!_isSosEnding && state.isActive && !state.isResolved) {
        _openSignalingChannel(alertId);
      }
    });
  }

  Future<void> onAppResumedDuringSos() async {
    if (_isSosEnding || !state.isActive || state.isResolved) return;
    await configureNativeSosAudio();
    final stream = _localStream;
    if (stream != null) {
      for (final track in stream.getTracks()) {
        track.enabled = true;
      }
    }
    try {
      await Helper.setSpeakerphoneOn(true);
    } catch (_) {}

    final alertId = _activeAlertId ?? state.currentAlertId;
    if (alertId == null || alertId.isEmpty) return;

    if (_signalingChannel == null) {
      await _openSignalingChannel(alertId);
    }

    final pc = _peerConnection;
    if (pc == null) {
      await _rebuildPeerConnection(alertId);
      return;
    }

    try {
      final iceState = await pc.getIceConnectionState();
      final connState = await pc.getConnectionState();
      if (iceState == RTCIceConnectionState.RTCIceConnectionStateFailed ||
          iceState == RTCIceConnectionState.RTCIceConnectionStateClosed ||
          connState == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          connState == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        await _rebuildPeerConnection(alertId);
      } else if (iceState == RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        await _renegotiateOffer(alertId, iceRestart: true);
      }
    } catch (_) {}
  }

  void _sendSignal(String target, String alertId, dynamic payload) {
    if (_signalingChannel != null) {
      _signalingChannel!.sink.add(json.encode({
        'type': 'signal',
        'target': target,
        'alertId': alertId,
        'payload': payload,
      }));
    }
  }

  Future<void> _replaceTrackByKind(String kind, MediaStreamTrack newTrack) async {
    final pc = _peerConnection;
    if (pc == null) return;
    try {
      final senders = await pc.getSenders();
      for (final sender in senders) {
        if (sender.track?.kind == kind) {
          await sender.replaceTrack(newTrack);
          return;
        }
      }
      if (_localStream != null) {
        await pc.addTrack(newTrack, _localStream!);
        final alertId = _activeAlertId ?? state.currentAlertId;
        if (alertId != null) {
          await _renegotiateOffer(alertId, iceRestart: false);
        }
      }
    } catch (e) {
      debugPrint("[WebRTC Citizen] No se pudo reemplazar pista '$kind': $e");
    }
  }

  Future<void> replaceVideoTrack(MediaStreamTrack newTrack) => _replaceTrackByKind('video', newTrack);

  Future<void> replaceAudioTrack(MediaStreamTrack newTrack) => _replaceTrackByKind('audio', newTrack);

  void endSos() {
    _isSosEnding = true;
    _isRebuildingPeer = false;
    _signalingReconnectTimer?.cancel();
    _signalingReconnectTimer = null;
    _signalingPingTimer?.cancel();
    _signalingPingTimer = null;
    _iceDisconnectGraceTimer?.cancel();
    _iceDisconnectGraceTimer = null;
    _signalingSub?.cancel();
    _signalingSub = null;
    _activeAlertId = null;

    _hasRemoteDescription = false;
    _isNegotiatingOffer = false;
    _pendingRemoteCandidates.clear();
    try {
      _signalingChannel?.sink.close();
    } catch (_) {}
    _signalingChannel = null;
    try {
      _peerConnection?.close();
    } catch (_) {}
    _peerConnection = null;

    try {
      Helper.setSpeakerphoneOn(false);
    } catch (_) {}
    _remoteStream?.getTracks().forEach((track) => track.stop());
    _remoteStream = null;
    _localStream?.getTracks().forEach((track) => track.stop());
    _localStream = null;

    unawaited(stopNativeSosProtection());
    InactivityTimerService().setSosOrWellnessActive(false, holder: 'sos');

    if (mounted) {
      state = SosState();
    }
  }

  @override
  void dispose() {
    _isSosEnding = true;
    _signalingReconnectTimer?.cancel();
    _signalingPingTimer?.cancel();
    _iceDisconnectGraceTimer?.cancel();
    _signalingSub?.cancel();
    try {
      _signalingChannel?.sink.close();
    } catch (_) {}
    try {
      _peerConnection?.close();
    } catch (_) {}
    super.dispose();
  }
}

final sosProvider = StateNotifierProvider<SosNotifier, SosState>((ref) {
  return SosNotifier();
});

// ==========================================
// 2. Location Provider
// ==========================================

class LocationState {
  final bool isConnected;
  final double lat;
  final double lng;

  LocationState({
    this.isConnected = true,
    this.lat = -17.092,
    this.lng = -71.767,
  });
}

class LocationRepository extends StateNotifier<LocationState> {
  LocationRepository()
      : super(LocationState(isConnected: true, lat: -17.092, lng: -71.767)) {
    _initLocation();
  }

  void _initLocation() async {
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: _tacticalLocationSettings(
          LocationAccuracy.high,
          timeLimit: const Duration(seconds: 4),
        ),
      );
      state = LocationState(isConnected: true, lat: pos.latitude, lng: pos.longitude);
    } catch (_) {}
  }
}

final locationProvider = StateNotifierProvider<LocationRepository, LocationState>((ref) {
  return LocationRepository();
});

// ==========================================
// 3. Reports Provider (Conectado a /api/alerts)
// ==========================================

class ReportState {
  final Set<String> activeReportIds;
  ReportState({this.activeReportIds = const {}});

  ReportState copyWith({Set<String>? activeReportIds}) {
    return ReportState(
      activeReportIds: activeReportIds ?? this.activeReportIds,
    );
  }
}

class ReportNotifier extends StateNotifier<ReportState> {
  ReportNotifier() : super(ReportState()) {
    WebsocketService().alertResolvedStream.listen((data) {
      final alertId = data['alertId']?.toString();
      if (alertId != null && state.activeReportIds.contains(alertId)) {
        final newIds = Set<String>.from(state.activeReportIds)..remove(alertId);
        state = state.copyWith(activeReportIds: newIds);
        InactivityTimerService().setSosOrWellnessActive(false, holder: 'report');
        WakelockService.releaseWakeLock();
      }
    });
  }

  Future<Map<String, double>> _getInstantReportCoordinates() => _resolveInstantCoordinates();

  /// Valida rapidez, respeto (sin groserías/insultos), coherencia de categoría
  /// y sugiere corrección gramatical/ortográfica antes de enviar a la Central.
  Future<IncidentValidationResult> validateIncidentReport(
    String type,
    String subType,
    String details,
  ) async {
    final trimmed = details.trim();
    final localBlock = IncidentTextValidator.localPreflightBlock(trimmed);
    if (localBlock != null) {
      return localBlock;
    }

    try {
      final response = await CitizenAuthService()
          .authorizedPost(baseUrl, '/api/reports/validate', {
            'category': type,
            'subCategory': subType,
            'text': trimmed,
          })
          .timeout(const Duration(seconds: 7));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return IncidentValidationResult.fromJson(decoded, trimmed);
        }
      }
    } catch (e) {
      debugPrint("Validador IA offline/timeout, usando respaldo local seguro: $e");
    }

    // Fail-open seguro tras haber pasado el preflight local sin groserías ni spam
    return IncidentValidationResult(
      valid: true,
      hasProfanity: false,
      isRelevant: true,
      suggestedCategory: null,
      reason: '',
      originalText: trimmed,
      correctedText: trimmed,
      hasCorrection: false,
      source: 'offline_fallback',
    );
  }

  /// Obtiene una única lectura satelital de máxima precisión segundos después del reporte,
  /// actualiza el punto en el servidor y bloquea la escena (Location Lock) para que
  /// si el ciudadano se marcha a su casa la ubicación del incidente no se desplace.
  Future<void> _refineAndLockReportLocation(String alertId) async {
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: _tacticalLocationSettings(
          LocationAccuracy.best,
          timeLimit: const Duration(seconds: 8),
        ),
      );
      await CitizenAuthService().authorizedPatch(
        baseUrl,
        '/api/alerts/$alertId/location',
        {
          'lat': pos.latitude,
          'lon': pos.longitude,
          'accuracy': pos.accuracy,
        },
      );
      debugPrint("[GPS Lock] Escena de Reporte #$alertId fijada con alta precisión (${pos.accuracy}m) y bloqueada.");
    } catch (e) {
      debugPrint("[GPS Lock] No se requirió refinamiento adicional para Reporte #$alertId: $e");
    }
  }

  Future<Map<String, dynamic>> submitReport(
    String type,
    String subType,
    String details,
  ) async {
    try {
      final profile = await LocalStorageRepository().getProfile();

      // 1. Ubicación instantánea (< 50ms) sin bloquear el envío
      final coords = await _getInstantReportCoordinates();
      final double lat = coords['lat']!;
      final double lon = coords['lon']!;

      // 2. Envío inmediato al Backend (POST /api/alerts) con idempotencia DIL
      final finalDetails = subType.isNotEmpty ? '$subType - $details' : details;
      final clientEventUuid = 'cit_rep_${const Uuid().v4()}';
      final payload = {
        'type': type,
        'details': finalDetails,
        'lat': lat,
        'lon': lon,
        'clientEventUuid': clientEventUuid,
        'userInfo': {
          'name': profile.name.isNotEmpty ? profile.name : 'Ciudadano Anónimo',
          'phone': profile.phone,
          'userId': profile.userId,
        }
      };

      try {
        final response = await CitizenAuthService()
            .authorizedPost(baseUrl, '/api/alerts', payload)
            .timeout(const Duration(seconds: 7));

        if (response.statusCode == 200 || response.statusCode == 201) {
          final resData = json.decode(response.body);
          final alertId = resData['id'].toString();

          final newIds = Set<String>.from(state.activeReportIds)..add(alertId);
          state = state.copyWith(activeReportIds: newIds);
          InactivityTimerService().setSosOrWellnessActive(true, holder: 'report');
          WakelockService.requestWakeLock();

          _refineAndLockReportLocation(alertId);

          return {
            'success': true,
            'message': 'Reporte enviado con éxito.',
            'alertId': alertId
          };
        } else if (response.statusCode >= 400 && response.statusCode < 500 && response.statusCode != 401 && response.statusCode != 408 && response.statusCode != 429) {
          String serverMsg = 'El servidor rechazó el reporte (${response.statusCode}).';
          try {
            final parsedErr = jsonDecode(response.body);
            if (parsedErr is Map<String, dynamic>) {
              final rawErr = (parsedErr['error'] ?? parsedErr['message'] ?? '').toString().trim();
              if (rawErr.isNotEmpty) serverMsg = rawErr;
            }
          } catch (_) {}
          return {
            'success': false,
            'message': serverMsg,
          };
        }
      } catch (netErr) {
        debugPrint("Sin red al enviar reporte; guardando en cola DIL: $netErr");
      }

      await TacticalResilienceService().enqueueOfflineAlert(payload);
      return {
        'success': true,
        'offlineQueued': true,
        'message': 'Sin conexión de datos. Reporte guardado en cola segura y se enviará automáticamente al recuperar señal.',
      };
    } catch (e) {
      debugPrint("Error enviando reporte: $e");
      return {
        'success': false,
        'message': 'Error inesperado: $e',
      };
    }
  }
}

final reportProvider = StateNotifierProvider<ReportNotifier, ReportState>((ref) {
  return ReportNotifier();
});

// ==========================================
// 4. Welfare Check Provider
// ==========================================

class WelfareState {
  final bool isActive;
  final bool isAlertPendingConfirmation;
  final String? checkId;
  final int remainingSeconds;
  final DateTime? endTime;
  final int? pendingAlertId;
  final String? verificationStatus;
  final bool selfConfirmedSafe;
  final int? lastExpiredAlertId;
  final String? lastExpiredMessage;
  final String? confirmedMessage;

  WelfareState({
    this.isActive = false,
    this.isAlertPendingConfirmation = false,
    this.checkId,
    this.remainingSeconds = 0,
    this.endTime,
    this.pendingAlertId,
    this.verificationStatus,
    this.selfConfirmedSafe = false,
    this.lastExpiredAlertId,
    this.lastExpiredMessage,
    this.confirmedMessage,
  });

  WelfareState copyWith({
    bool? isActive,
    bool? isAlertPendingConfirmation,
    String? checkId,
    bool clearCheckId = false,
    int? remainingSeconds,
    DateTime? endTime,
    bool clearEndTime = false,
    int? pendingAlertId,
    bool clearPendingAlert = false,
    String? verificationStatus,
    bool? selfConfirmedSafe,
    int? lastExpiredAlertId,
    String? lastExpiredMessage,
    bool clearLastExpired = false,
    String? confirmedMessage,
    bool clearConfirmedMessage = false,
  }) {
    return WelfareState(
      isActive: isActive ?? this.isActive,
      isAlertPendingConfirmation: isAlertPendingConfirmation ?? this.isAlertPendingConfirmation,
      checkId: clearCheckId ? null : (checkId ?? this.checkId),
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      endTime: clearEndTime ? null : (endTime ?? this.endTime),
      pendingAlertId: clearPendingAlert ? null : (pendingAlertId ?? this.pendingAlertId),
      verificationStatus: clearPendingAlert ? null : (verificationStatus ?? this.verificationStatus),
      selfConfirmedSafe: clearPendingAlert ? false : (selfConfirmedSafe ?? this.selfConfirmedSafe),
      lastExpiredAlertId: clearLastExpired ? null : (lastExpiredAlertId ?? this.lastExpiredAlertId),
      lastExpiredMessage: clearLastExpired ? null : (lastExpiredMessage ?? this.lastExpiredMessage),
      confirmedMessage: clearConfirmedMessage ? null : (confirmedMessage ?? this.confirmedMessage),
    );
  }
}

class WelfareNotifier extends StateNotifier<WelfareState> {
  static const MethodChannel _platformChannel = MethodChannel('com.paladin/app');

  WelfareNotifier() : super(WelfareState()) {
    _welfareExpiredSub = WebsocketService().welfareExpiredStream.listen((payload) {
      final alertIdRaw = payload['alertId'];
      final alertId = alertIdRaw is int ? alertIdRaw : int.tryParse(alertIdRaw?.toString() ?? '');
      final checkId = payload['checkId']?.toString() ?? state.checkId;
      final msg = payload['message']?.toString() ??
          'Tu verificación de bienestar finalizó sin confirmación. Se envió la alerta automática a la Central y permanecerá abierta hasta que confirmen tu bienestar.';
      _enterPendingConfirmation(
        checkId: checkId,
        alertId: alertId,
        verificationStatus: payload['verificationStatus']?.toString() ?? 'PENDING_CALL',
        message: msg,
      );
    });

    _welfareDispatchApprovedSub = WebsocketService().welfareDispatchApprovedStream.listen((payload) {
      final alertIdRaw = payload['alertId'];
      final alertId = alertIdRaw is int ? alertIdRaw : int.tryParse(alertIdRaw?.toString() ?? '');
      final msg = payload['message']?.toString() ??
          'No fue posible contactarte por teléfono. La Central está enviando una unidad a tu última ubicación.';
      if (state.isAlertPendingConfirmation || (alertId != null && alertId == state.pendingAlertId)) {
        state = state.copyWith(
          isAlertPendingConfirmation: true,
          pendingAlertId: alertId ?? state.pendingAlertId,
          verificationStatus: 'DISPATCH_APPROVED',
          lastExpiredAlertId: alertId ?? state.lastExpiredAlertId,
          lastExpiredMessage: msg,
        );
      }
    });

    _welfareConfirmedSafeSub = WebsocketService().welfareConfirmedSafeStream.listen((payload) {
      final alertIdRaw = payload['alertId'];
      final alertId = alertIdRaw is int ? alertIdRaw : int.tryParse(alertIdRaw?.toString() ?? '');
      final msg = payload['message']?.toString() ??
          'La Central confirmó que te encuentras bien y cerró tu alerta de bienestar.';
      _handleCentralSafeConfirmation(alertId: alertId, message: msg);
    });

    _alertResolvedSub = WebsocketService().alertResolvedStream.listen((payload) {
      final resolvedRaw = payload['alertId'];
      final resolvedId = resolvedRaw is int ? resolvedRaw : int.tryParse(resolvedRaw?.toString() ?? '');
      if (state.isAlertPendingConfirmation &&
          state.pendingAlertId != null &&
          resolvedId != null &&
          resolvedId == state.pendingAlertId) {
        _handleCentralSafeConfirmation(
          alertId: resolvedId,
          message: payload['message']?.toString() ??
              'La Central de Monitoreo confirmó tu bienestar y cerró la alerta #$resolvedId.',
        );
      }
    });

    syncWithServer();
  }

  Timer? _countdownTimer;
  Timer? _gpsUpdateTimer;
  Timer? _pendingSyncTimer;
  Timer? _postExpiryVerifyTimer;
  StreamSubscription<Map<String, dynamic>>? _welfareExpiredSub;
  StreamSubscription<Map<String, dynamic>>? _welfareConfirmedSafeSub;
  StreamSubscription<Map<String, dynamic>>? _welfareDispatchApprovedSub;
  StreamSubscription<Map<String, dynamic>>? _alertResolvedSub;
  bool _nativeMonitorRunning = false;
  bool _isSyncing = false;

  void _releaseWelfareLocks() {
    WakelockService.releaseWakeLock();
    InactivityTimerService().setSosOrWellnessActive(false, holder: 'welfare');
  }

  void _acquireWelfareLocks() {
    WakelockService.requestWakeLock();
    InactivityTimerService().setSosOrWellnessActive(true, holder: 'welfare');
  }

  Future<void> _startNativeWelfareMonitor({
    required String checkId,
    required DateTime endTime,
    required String userId,
    bool pendingConfirmation = false,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      _nativeMonitorRunning = false;
      return;
    }
    try {
      final token = await CitizenAuthService().ensureSessionToken(baseUrl);
      await _platformChannel.invokeMethod('startWelfareMonitor', {
        'checkId': checkId,
        'endTimeMs': endTime.millisecondsSinceEpoch,
        'baseUrl': baseUrl,
        'authToken': token ?? '',
        'userId': userId,
        'pendingConfirmation': pendingConfirmation,
      });
      _nativeMonitorRunning = true;
    } catch (e) {
      debugPrint('[Bienestar] Fallback timer Dart (servicio nativo no disponible): $e');
      _nativeMonitorRunning = false;
    }
  }

  Future<void> _stopNativeWelfareMonitor() async {
    _nativeMonitorRunning = false;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _platformChannel.invokeMethod('stopWelfareMonitor');
    } catch (_) {}
  }

  void _ensurePendingPollingLoops() {
    _acquireWelfareLocks();
    _pendingSyncTimer?.cancel();
    _pendingSyncTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      syncWithServer();
    });

    _gpsUpdateTimer?.cancel();
    _gpsUpdateTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_nativeMonitorRunning) {
        _sendLocationUpdate();
      }
    });
  }

  void _enterPendingConfirmation({
    String? checkId,
    int? alertId,
    String verificationStatus = 'PENDING_CALL',
    bool? selfConfirmedSafe,
    required String message,
  }) {
    _countdownTimer?.cancel();
    _postExpiryVerifyTimer?.cancel();

    final effectiveCheckId = checkId ?? state.checkId;
    final effectiveAlertId = alertId ?? state.pendingAlertId ?? state.lastExpiredAlertId;
    final effectiveSelfConfirmed = selfConfirmedSafe ?? state.selfConfirmedSafe;

    if (effectiveCheckId != null) {
      LocalStorageRepository().saveActiveWelfareState(
        effectiveCheckId,
        DateTime.now().millisecondsSinceEpoch,
        isAlertPendingConfirmation: true,
        pendingAlertId: effectiveAlertId,
        selfConfirmedSafe: effectiveSelfConfirmed,
      );
    }

    state = WelfareState(
      isActive: false,
      isAlertPendingConfirmation: true,
      checkId: effectiveCheckId,
      remainingSeconds: 0,
      endTime: null,
      pendingAlertId: effectiveAlertId,
      verificationStatus: verificationStatus,
      selfConfirmedSafe: effectiveSelfConfirmed,
      lastExpiredAlertId: effectiveAlertId,
      lastExpiredMessage: message,
      confirmedMessage: null,
    );

    _ensurePendingPollingLoops();
  }

  void _handleCentralSafeConfirmation({int? alertId, required String message}) {
    _countdownTimer?.cancel();
    _gpsUpdateTimer?.cancel();
    _pendingSyncTimer?.cancel();
    _postExpiryVerifyTimer?.cancel();
    LocalStorageRepository().clearActiveWelfareState();
    _stopNativeWelfareMonitor();
    _releaseWelfareLocks();

    state = WelfareState(
      isActive: false,
      isAlertPendingConfirmation: false,
      checkId: null,
      remainingSeconds: 0,
      endTime: null,
      pendingAlertId: null,
      verificationStatus: 'CONFIRMED_SAFE',
      selfConfirmedSafe: false,
      lastExpiredAlertId: null,
      lastExpiredMessage: null,
      confirmedMessage: message,
    );
  }

  /// Sincroniza el contador y el estado real con el servidor (al iniciar, encender pantalla o esperar confirmación).
  Future<void> syncWithServer() async {
    if (_isSyncing) return;
    _isSyncing = true;
    try {
      // 1. Restauración instantánea desde caché local antes de esperar respuesta de red
      final cached = LocalStorageRepository().getActiveWelfareState();
      if (state.isActive && state.endTime != null) {
        final localDiff = state.endTime!.difference(DateTime.now()).inSeconds;
        if (localDiff > 0) {
          state = state.copyWith(remainingSeconds: localDiff);
        }
      } else if (!state.isActive && !state.isAlertPendingConfirmation && cached != null) {
        final cachedId = cached['checkId']?.toString();
        final cachedPending = cached['isAlertPendingConfirmation'] == true;
        final cachedEndMs = (cached['endTimeMs'] as num?)?.toInt();
        final cachedAlertId = (cached['pendingAlertId'] as num?)?.toInt();
        final cachedSelfConfirmed = cached['selfConfirmedSafe'] == true;
        if (cachedPending && cachedId != null) {
          _enterPendingConfirmation(
            checkId: cachedId,
            alertId: cachedAlertId,
            selfConfirmedSafe: cachedSelfConfirmed,
            message: cachedAlertId != null
                ? 'Alerta de bienestar #$cachedAlertId activa. Esperando confirmación oficial de la Central.'
                : 'Alerta de bienestar activa. Esperando confirmación oficial de la Central.',
          );
        } else if (cachedId != null && cachedEndMs != null) {
          final cachedEnd = DateTime.fromMillisecondsSinceEpoch(cachedEndMs);
          final diff = cachedEnd.difference(DateTime.now()).inSeconds;
          if (diff > 0) {
            state = state.copyWith(
              isActive: true,
              isAlertPendingConfirmation: false,
              checkId: cachedId,
              remainingSeconds: diff,
              endTime: cachedEnd,
              clearLastExpired: true,
              clearConfirmedMessage: true,
            );
            _startTimerLoop(cachedEnd);
            _acquireWelfareLocks();
          }
        }
      }

      final profile = await LocalStorageRepository().getProfile();
      final res = await CitizenAuthService()
          .authorizedGet(baseUrl, '/api/welfare/status/${Uri.encodeComponent(profile.userId)}')
          .timeout(const Duration(seconds: 6));

      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        if (data['isActive'] == true && (data['remainingSeconds'] ?? 0) > 0) {
          final serverNowMs = (data['serverNowMs'] as num?)?.toInt();
          final serverEndMs = (data['endTimeMs'] as num?)?.toInt();
          final Duration remainingDuration;
          if (serverNowMs != null && serverEndMs != null && serverEndMs > serverNowMs) {
            remainingDuration = Duration(milliseconds: serverEndMs - serverNowMs);
          } else {
            remainingDuration = Duration(seconds: (data['remainingSeconds'] as num).toInt());
          }
          final computedEnd = DateTime.now().add(remainingDuration);
          final activeId = data['checkId'].toString();

          await LocalStorageRepository().saveActiveWelfareState(
            activeId,
            computedEnd.millisecondsSinceEpoch,
          );
          await _startNativeWelfareMonitor(
            checkId: activeId,
            endTime: computedEnd,
            userId: profile.userId,
          );

          _pendingSyncTimer?.cancel();
          state = WelfareState(
            isActive: true,
            isAlertPendingConfirmation: false,
            checkId: activeId,
            remainingSeconds: remainingDuration.inSeconds.clamp(1, 86400),
            endTime: computedEnd,
          );
          _startTimerLoop(computedEnd);
          _acquireWelfareLocks();
        } else if (data['isAlertPendingConfirmation'] == true) {
          final alertIdRaw = data['alertId'];
          final alertId = alertIdRaw is int ? alertIdRaw : int.tryParse(alertIdRaw?.toString() ?? '');
          final checkId = data['checkId']?.toString() ?? state.checkId;
          final verStatus = data['verificationStatus']?.toString() ?? 'PENDING_CALL';
          final selfSafe = data['selfConfirmedSafe'] == true;

          final msg = verStatus == 'DISPATCH_APPROVED'
              ? 'La Central no pudo comunicarse contigo y ha ordenado el envío de una unidad a tu última ubicación (Alerta #${alertId ?? ""}).'
              : selfSafe
                  ? 'Ya enviaste tu confirmación en la app. Esperando validación y cierre definitivo de la Central (#${alertId ?? ""}).'
                  : 'Alerta de Bienestar #${alertId ?? ""} abierta en Central. La alerta no se cerrará hasta que el operador confirme tu bienestar.';

          if (checkId != null && !kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
            unawaited(_startNativeWelfareMonitor(
              checkId: checkId,
              endTime: DateTime.now(),
              userId: profile.userId,
              pendingConfirmation: true,
            ));
          }

          _enterPendingConfirmation(
            checkId: checkId,
            alertId: alertId,
            verificationStatus: verStatus,
            selfConfirmedSafe: selfSafe,
            message: msg,
          );
        } else if (data['lastConfirmed'] is Map) {
          final lc = Map<String, dynamic>.from(data['lastConfirmed']);
          final lcAlertRaw = lc['alertId'];
          final lcAlertId = lcAlertRaw is int ? lcAlertRaw : int.tryParse(lcAlertRaw?.toString() ?? '');
          final lcMsg = lc['message']?.toString() ??
              'La Central confirmó que te encuentras bien y cerró tu alerta de bienestar.';
          if (state.isAlertPendingConfirmation || state.isActive || cached != null) {
            _handleCentralSafeConfirmation(alertId: lcAlertId, message: lcMsg);
          }
        } else {
          final lastExpired = data['lastExpired'];
          if (lastExpired is Map && !state.isAlertPendingConfirmation) {
            final alertIdRaw = lastExpired['alertId'];
            final alertId = alertIdRaw is int ? alertIdRaw : int.tryParse(alertIdRaw?.toString() ?? '');
            _enterPendingConfirmation(
              checkId: lastExpired['checkId']?.toString() ?? state.checkId,
              alertId: alertId,
              message: alertId != null
                  ? 'Tiempo de bienestar vencido. Alerta #$alertId abierta en la Central esperando confirmación.'
                  : 'Tiempo de bienestar vencido. Alerta enviada a la Central esperando confirmación.',
            );
          } else if (state.isAlertPendingConfirmation) {
            // Alerta anterior ya no está pendiente en el servidor -> Central confirmó y cerró
            _handleCentralSafeConfirmation(
              alertId: state.pendingAlertId,
              message: 'La Central confirmó tu bienestar y cerró la alerta.',
            );
          } else if (state.isActive || cached != null) {
            _countdownTimer?.cancel();
            _gpsUpdateTimer?.cancel();
            _pendingSyncTimer?.cancel();
            await LocalStorageRepository().clearActiveWelfareState();
            await _stopNativeWelfareMonitor();
            _releaseWelfareLocks();
            state = WelfareState(isActive: false, checkId: null, remainingSeconds: 0);
          }
        }
      }
    } catch (e) {
      debugPrint('[Bienestar] Error sincronizando con servidor: $e');
    } finally {
      _isSyncing = false;
    }
  }

  /// Permite al ciudadano presionar "Estoy a Salvo" después de haberse enviado la alerta.
  /// No cierra la alerta localmente hasta que la Central envíe la confirmación final.
  Future<bool> reportSafeToCentral() async {
    try {
      final profile = await LocalStorageRepository().getProfile();
      final res = await CitizenAuthService()
          .authorizedPost(
            baseUrl,
            '/api/welfare/confirm-safe',
            {
              'userId': profile.userId,
              if (state.checkId != null) 'checkId': state.checkId,
              if (state.pendingAlertId != null) 'alertId': state.pendingAlertId,
            },
          )
          .timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        if (data['alreadyResolved'] == true) {
          _handleCentralSafeConfirmation(
            alertId: state.pendingAlertId,
            message: 'La Central ya confirmó que te encuentras bien y cerró tu alerta.',
          );
          return true;
        }
        final alertIdRaw = data['alertId'];
        final alertId = alertIdRaw is int ? alertIdRaw : int.tryParse(alertIdRaw?.toString() ?? '');
        _enterPendingConfirmation(
          checkId: data['checkId']?.toString() ?? state.checkId,
          alertId: alertId ?? state.pendingAlertId,
          verificationStatus: state.verificationStatus ?? 'PENDING_CALL',
          selfConfirmedSafe: true,
          message:
              'Confirmación enviada a la Central (#${alertId ?? state.pendingAlertId ?? ""}). Esta alerta permanecerá abierta hasta que el operador valide y confirme el cierre.',
        );
        return true;
      }
    } catch (e) {
      debugPrint('[Bienestar] Error enviando confirmación Estoy a Salvo: $e');
    }
    return false;
  }

  Future<void> _refineInitialWelfareLocation(String checkId) async {
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: _tacticalLocationSettings(
          LocationAccuracy.best,
          timeLimit: const Duration(seconds: 6),
        ),
      );
      if (state.checkId != checkId) return;
      await CitizenAuthService()
          .authorizedPost(
            baseUrl,
            '/api/welfare/update-location',
            {
              'checkId': checkId,
              'location': {'lat': pos.latitude, 'lon': pos.longitude},
            },
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  Future<bool> startWelfareCheck(int minutes, String name, String phone) async {
    try {
      var profile = await LocalStorageRepository().getProfile();
      if (profile.name != name || profile.phone != phone) {
        await LocalStorageRepository().saveProfile(name, phone);
        profile = await LocalStorageRepository().getProfile();
      }

      // Coordenadas instantáneas (< 50ms) para registrar en el servidor antes de que el usuario apague la pantalla
      final coords = await _resolveInstantCoordinates();
      final double lat = coords['lat']!;
      final double lon = coords['lon']!;

      final res = await CitizenAuthService()
          .authorizedPost(
            baseUrl,
            '/api/welfare/start',
            {
              'userId': profile.userId,
              'durationMinutes': minutes,
              'userInfo': {'name': name, 'phone': phone},
              'location': {'lat': lat, 'lon': lon},
            },
          )
          .timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        final checkId = data['checkId'].toString();
        final serverNowMs = (data['serverNowMs'] as num?)?.toInt();
        final serverEndMs = (data['endTimeMs'] as num?)?.toInt();
        final Duration remainingDuration =
            (serverNowMs != null && serverEndMs != null && serverEndMs > serverNowMs)
                ? Duration(milliseconds: serverEndMs - serverNowMs)
                : Duration(minutes: minutes);

        final localEndTime = DateTime.now().add(remainingDuration);
        final totalSeconds = remainingDuration.inSeconds.clamp(1, 86400);

        await LocalStorageRepository().saveActiveWelfareState(
          checkId,
          localEndTime.millisecondsSinceEpoch,
        );
        await _startNativeWelfareMonitor(
          checkId: checkId,
          endTime: localEndTime,
          userId: profile.userId,
        );

        _pendingSyncTimer?.cancel();
        state = WelfareState(
          isActive: true,
          isAlertPendingConfirmation: false,
          checkId: checkId,
          remainingSeconds: totalSeconds,
          endTime: localEndTime,
        );

        _startTimerLoop(localEndTime);
        _acquireWelfareLocks();
        unawaited(_refineInitialWelfareLocation(checkId));
        return true;
      }
    } catch (e) {
      debugPrint("Error starting welfare check: $e");
    }
    return false;
  }

  void _startTimerLoop(DateTime endTime) {
    _countdownTimer?.cancel();
    _gpsUpdateTimer?.cancel();
    _postExpiryVerifyTimer?.cancel();

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      final diff = endTime.difference(DateTime.now()).inSeconds;
      if (diff <= 0) {
        t.cancel();
        // Transicionar a espera de confirmación de la Central SIN cerrar ni liberar bloqueos
        _enterPendingConfirmation(
          checkId: state.checkId,
          alertId: state.pendingAlertId,
          message:
              'Tiempo de bienestar finalizado. Se envió la alerta a la Central y permanecerá abierta hasta que confirmen que te encuentras bien.',
        );
        _postExpiryVerifyTimer?.cancel();
        _postExpiryVerifyTimer = Timer(const Duration(seconds: 3), () {
          syncWithServer();
        });
      } else {
        state = state.copyWith(remainingSeconds: diff, endTime: endTime);
      }
    });

    // En Web o fallback sin servicio nativo, el timer Dart envía actualizaciones periódicas
    _gpsUpdateTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_nativeMonitorRunning) {
        _sendLocationUpdate();
      }
    });
  }

  void _sendLocationUpdate() async {
    if (state.checkId == null) return;
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: _tacticalLocationSettings(
          LocationAccuracy.high,
          timeLimit: const Duration(seconds: 4),
        ),
      );
      final res = await CitizenAuthService()
          .authorizedPost(
            baseUrl,
            '/api/welfare/update-location',
            {
              'checkId': state.checkId,
              'location': {'lat': pos.latitude, 'lon': pos.longitude},
            },
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final body = json.decode(res.body);
        if (body is Map && body['resolved'] == true) {
          unawaited(syncWithServer());
        }
      }
    } catch (_) {}
  }

  void dismissExpiredNotice() {
    if (!state.isActive &&
        !state.isAlertPendingConfirmation &&
        (state.lastExpiredMessage != null || state.lastExpiredAlertId != null || state.confirmedMessage != null)) {
      state = state.copyWith(clearLastExpired: true, clearConfirmedMessage: true);
    }
  }

  Future<void> cancelWelfareCheck() async {
    // Si la alerta ya disparó a Central, NO cerrar localmente: enviar "Estoy a Salvo" y esperar confirmación de Central
    if (state.isAlertPendingConfirmation) {
      await reportSafeToCentral();
      return;
    }

    final activeId = state.checkId;
    if (activeId != null) {
      try {
        await CitizenAuthService()
            .authorizedPost(
              baseUrl,
              '/api/welfare/cancel',
              {'checkId': activeId},
            )
            .timeout(const Duration(seconds: 7));
      } catch (_) {}
    }
    _countdownTimer?.cancel();
    _gpsUpdateTimer?.cancel();
    _pendingSyncTimer?.cancel();
    _postExpiryVerifyTimer?.cancel();
    await LocalStorageRepository().clearActiveWelfareState();
    await _stopNativeWelfareMonitor();
    _releaseWelfareLocks();
    state = WelfareState(isActive: false, isAlertPendingConfirmation: false, checkId: null, remainingSeconds: 0);
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _gpsUpdateTimer?.cancel();
    _pendingSyncTimer?.cancel();
    _postExpiryVerifyTimer?.cancel();
    _welfareExpiredSub?.cancel();
    _welfareConfirmedSafeSub?.cancel();
    _welfareDispatchApprovedSub?.cancel();
    _alertResolvedSub?.cancel();
    super.dispose();
  }
}

final welfareProvider = StateNotifierProvider<WelfareNotifier, WelfareState>((ref) {
  return WelfareNotifier();
});

// ==========================================
// 5. Profile & Contacts Provider
// ==========================================

class ProfileState {
  final CitizenProfile profile;
  final List<EmergencyContact> contacts;

  ProfileState({
    required this.profile,
    this.contacts = const [],
  });

  ProfileState copyWith({
    CitizenProfile? profile,
    List<EmergencyContact>? contacts,
  }) {
    return ProfileState(
      profile: profile ?? this.profile,
      contacts: contacts ?? this.contacts,
    );
  }
}

class ProfileNotifier extends StateNotifier<ProfileState> {
  ProfileNotifier()
      : super(ProfileState(profile: CitizenProfile(userId: '', name: '', phone: ''))) {
    loadData();
  }

  Future<void> loadData() async {
    final p = await LocalStorageRepository().getProfile();
    final c = await LocalStorageRepository().getEmergencyContacts();
    state = ProfileState(profile: p, contacts: c);
  }

  Future<void> updateProfile(String name, String phone) async {
    await LocalStorageRepository().saveProfile(name, phone);
    await loadData();
  }

  Future<void> addContact(String name, String phone) async {
    await LocalStorageRepository().addEmergencyContact(name, phone);
    await loadData();
  }

  Future<void> deleteContact(int index) async {
    await LocalStorageRepository().deleteEmergencyContact(index);
    await loadData();
  }
}

final profileProvider = StateNotifierProvider<ProfileNotifier, ProfileState>((ref) {
  return ProfileNotifier();
});
