import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../providers/providers.dart';
import '../services/ios_push_service.dart';
import '../services/wakelock_service.dart';

class SosActiveView extends ConsumerStatefulWidget {
  const SosActiveView({super.key});

  @override
  ConsumerState<SosActiveView> createState() => _SosActiveViewState();
}

class _SosActiveViewState extends ConsumerState<SosActiveView> with WidgetsBindingObserver {
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  bool _isRendererInitialized = false;
  MediaStream? _localStream;
  String _facingMode = 'user';
  bool _isSwitchingCamera = false;
  bool _isInBackground = false;
  bool _isRecoveringMedia = false;
  bool _videoTrackEnded = false;
  bool _audioTrackEnded = false;
  bool _wakeLockHeld = false;
  bool _sosStopped = false;
  SosNotifier? _sosNotifier;
  StreamSubscription<String>? _iosResumeSub;

  @override
  void initState() {
    super.initState();
    _sosNotifier = ref.read(sosProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    _acquireWakeLock();
    unawaited(SosNotifier.configureNativeSosAudio());
    // Iniciar el Foreground Service en Android mientras MainActivity está en primer plano
    // para garantizar captura continua de cámara y micrófono si el usuario minimiza la app.
    unawaited(SosNotifier.startNativeSosProtection(hasCamera: true, hasMicrophone: true));
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      _iosResumeSub = IosPushService().onSosResumeSignal.listen((_) {
        unawaited(_recoverMediaOnResume());
      });
    }
    _initRenderer();
  }

  void _acquireWakeLock() {
    if (_wakeLockHeld) return;
    _wakeLockHeld = true;
    unawaited(WakelockService.requestWakeLock());
  }

  void _releaseWakeLock() {
    if (!_wakeLockHeld) return;
    _wakeLockHeld = false;
    unawaited(WakelockService.releaseWakeLock());
  }

  void _bindTrackLifecycleListeners(MediaStream stream) {
    _videoTrackEnded = false;
    _audioTrackEnded = false;
    for (final vTrack in stream.getVideoTracks()) {
      vTrack.enabled = true;
      vTrack.onEnded = () {
        _videoTrackEnded = true;
      };
    }
    for (final aTrack in stream.getAudioTracks()) {
      aTrack.enabled = true;
      aTrack.onEnded = () {
        _audioTrackEnded = true;
      };
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_sosStopped) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (_isInBackground) return;
      _isInBackground = true;
      // Desvincular únicamente el renderer visual de Flutter en móvil; NO detener pistas ni PeerConnection.
      if (!kIsWeb && _isRendererInitialized) {
        _localRenderer.srcObject = null;
      }
    } else if (state == AppLifecycleState.resumed) {
      if (!_isInBackground) return;
      _isInBackground = false;
      unawaited(_recoverMediaOnResume());
    }
  }

  Future<void> _initRenderer() async {
    await _localRenderer.initialize();
    await _startCamera();
  }

  Future<void> _startCamera() async {
    final mediaConstraints = <String, dynamic>{
      'audio': true,
      'video': {
        'facingMode': _facingMode,
        'width': {'ideal': 1280},
        'height': {'ideal': 720},
      }
    };

    try {
      await SosNotifier.configureNativeSosAudio();
      final stream = await navigator.mediaDevices.getUserMedia(mediaConstraints);
      _bindTrackLifecycleListeners(stream);
      _localStream = stream;
      _localRenderer.srcObject = stream;
      if (mounted) {
        setState(() {
          _isRendererInitialized = true;
        });
      }
      await SosNotifier.startNativeSosProtection(
        hasCamera: stream.getVideoTracks().isNotEmpty,
        hasMicrophone: stream.getAudioTracks().isNotEmpty,
      );
      ref.read(sosProvider.notifier).startSos(stream);
    } catch (e) {
      debugPrint("Error abriendo cámara: $e");
      // Intento sin video si la cámara falla
      try {
        final audioStream = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
        _bindTrackLifecycleListeners(audioStream);
        _localStream = audioStream;
        if (mounted) {
          setState(() {
            _isRendererInitialized = true;
          });
        }
        await SosNotifier.startNativeSosProtection(
          hasCamera: false,
          hasMicrophone: audioStream.getAudioTracks().isNotEmpty,
        );
        ref.read(sosProvider.notifier).startSos(audioStream);
      } catch (_) {
        await SosNotifier.startNativeSosProtection(hasCamera: false, hasMicrophone: false);
        ref.read(sosProvider.notifier).startSos(null);
      }
    }
  }

  Future<void> _recoverMediaOnResume() async {
    if (_sosStopped || _isRecoveringMedia) return;
    _isRecoveringMedia = true;
    try {
      final stream = _localStream;
      if (stream != null) {
        for (final track in stream.getTracks()) {
          track.enabled = true;
        }

        // En iOS, AVCaptureSession siempre es interrumpido por el sistema en segundo plano;
        // en Android, solo re-adquirimos si una pista fue terminada por el OEM.
        final bool isIosMobile = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
        if (isIosMobile) {
          await Future.delayed(const Duration(milliseconds: 250));
        }
        if (_sosStopped) return;

        if ((_videoTrackEnded || isIosMobile) && stream.getVideoTracks().isNotEmpty) {
          try {
            final oldVideo = stream.getVideoTracks().first;
            final nextVideoStream = await navigator.mediaDevices.getUserMedia(<String, dynamic>{
              'audio': false,
              'video': {
                'facingMode': _facingMode,
                'width': {'ideal': 1280},
                'height': {'ideal': 720},
              },
            });
            if (nextVideoStream.getVideoTracks().isNotEmpty) {
              final newVideo = nextVideoStream.getVideoTracks().first;
              newVideo.enabled = true;
              newVideo.onEnded = () => _videoTrackEnded = true;
              await stream.removeTrack(oldVideo);
              try {
                oldVideo.stop();
              } catch (_) {}
              await stream.addTrack(newVideo);
              await ref.read(sosProvider.notifier).replaceVideoTrack(newVideo);
              _videoTrackEnded = false;
            }
          } catch (e) {
            debugPrint('[SOS Resume] No se pudo reactivar pista de video: $e');
          }
        }

        if (_audioTrackEnded && stream.getAudioTracks().isNotEmpty) {
          try {
            final oldAudio = stream.getAudioTracks().first;
            final nextAudioStream = await navigator.mediaDevices.getUserMedia(<String, dynamic>{
              'audio': true,
              'video': false,
            });
            if (nextAudioStream.getAudioTracks().isNotEmpty) {
              final newAudio = nextAudioStream.getAudioTracks().first;
              newAudio.enabled = true;
              newAudio.onEnded = () => _audioTrackEnded = true;
              await stream.removeTrack(oldAudio);
              try {
                oldAudio.stop();
              } catch (_) {}
              await stream.addTrack(newAudio);
              await ref.read(sosProvider.notifier).replaceAudioTrack(newAudio);
              _audioTrackEnded = false;
            }
          } catch (e) {
            debugPrint('[SOS Resume] No se pudo reactivar pista de audio: $e');
          }
        }

        ref.read(sosProvider.notifier).updateLocalStream(stream);
        if (!kIsWeb && _isRendererInitialized) {
          _localRenderer.srcObject = stream;
        }
      }

      await ref.read(sosProvider.notifier).onAppResumedDuringSos();
      if (mounted) {
        setState(() {});
      }
    } finally {
      _isRecoveringMedia = false;
    }
  }

  void _switchCamera() async {
    if (_isSwitchingCamera || _localStream == null || _localStream!.getVideoTracks().isEmpty) {
      return;
    }
    final oldTrack = _localStream!.getVideoTracks()[0];
    if (!kIsWeb) {
      try {
        await Helper.switchCamera(oldTrack);
      } catch (e) {
        debugPrint("Error cambiando cámara nativa: $e");
      }
      return;
    }

    _isSwitchingCamera = true;
    final targetFacing = _facingMode == 'user' ? 'environment' : 'user';
    try {
      // Safari iOS / Chrome Android: detener la pista actual antes de abrir la otra cámara evita bloqueo de hardware en WebKit
      oldTrack.stop();
      final nextStream = await navigator.mediaDevices.getUserMedia(<String, dynamic>{
        'audio': false,
        'video': {
          'facingMode': {'ideal': targetFacing},
          'width': {'ideal': 1280},
          'height': {'ideal': 720},
        },
      });
      if (nextStream.getVideoTracks().isEmpty) {
        nextStream.dispose();
        return;
      }
      final newTrack = nextStream.getVideoTracks()[0];
      await _localStream!.removeTrack(oldTrack);
      await _localStream!.addTrack(newTrack);
      await ref.read(sosProvider.notifier).replaceVideoTrack(newTrack);
      _facingMode = targetFacing;
      if (mounted) {
        setState(() {
          _localRenderer.srcObject = _localStream;
        });
      }
    } catch (e) {
      debugPrint("No se pudo alternar cámara en Web ($targetFacing): $e");
    } finally {
      _isSwitchingCamera = false;
    }
  }

  void _endSOS() {
    if (_sosStopped) return;
    _sosStopped = true;
    _releaseWakeLock();
    if (_localStream != null) {
      _localStream!.getTracks().forEach((track) => track.stop());
      _localStream = null;
    }
    _localRenderer.srcObject = null;
    final notifier = _sosNotifier ?? (mounted ? ref.read(sosProvider.notifier) : null);
    notifier?.endSos();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _iosResumeSub?.cancel();
    _releaseWakeLock();
    if (_localStream != null) {
      _localStream!.getTracks().forEach((track) => track.stop());
      _localStream = null;
    }
    _localRenderer.dispose();
    if (!_sosStopped) {
      _sosStopped = true;
      _sosNotifier?.endSos();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sosState = ref.watch(sosProvider);

    ref.listen<SosState>(sosProvider, (previous, next) {
      if (next.isResolved && (previous == null || !previous.isResolved)) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF0F172A),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Row(
              children: [
                Icon(Icons.check_circle, color: Color(0xFF22C55E), size: 28),
                SizedBox(width: 10),
                Text(
                  'Emergencia Finalizada',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                ),
              ],
            ),
            content: Text(
              next.resolvedMessage ?? 'La Central de Monitoreo ha confirmado que la emergencia ha sido atendida.',
              style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 14),
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF22C55E),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _endSOS();
                },
                child: const Text('Aceptar', style: TextStyle(fontWeight: FontWeight.bold)),
              )
            ],
          ),
        );
      }
    });

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (sosState.isResolved) {
          _endSOS();
          return;
        }
        final messenger = ScaffoldMessenger.of(context);
        final moved = await SosNotifier.moveAppToBackground();
        if (!moved && mounted) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text('SOS activo. Usa "FINALIZAR EMERGENCIA" para detener la transmisión.'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      },
      child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: Colors.red.shade900,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.warning, color: Colors.white),
                      SizedBox(width: 8),
                      Text(
                        'EMERGENCIA ACTIVA',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.red,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'En vivo',
                          style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        if (sosState.currentAlertId != null) ...[
                          const SizedBox(width: 4),
                          Text(
                            '#${sosState.currentAlertId}',
                            style: const TextStyle(color: Colors.yellowAccent, fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ]
                      ],
                    ),
                  )
                ],
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  if (_isRendererInitialized)
                    RTCVideoView(
                      _localRenderer,
                      mirror: _facingMode == 'user',
                      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                    )
                  else
                    const Center(
                      child: CircularProgressIndicator(color: Colors.red),
                    ),
                  
                  // Camera switch button overlay
                  Positioned(
                    top: 16,
                    right: 16,
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: IconButton(
                        icon: const Icon(Icons.flip_camera_ios, color: Colors.white),
                        onPressed: _switchCamera,
                      ),
                    ),
                  ),

                  // Status updates overlay
                  Positioned(
                    bottom: 16,
                    left: 16,
                    right: 16,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (sosState.sosStatusUpdates.isEmpty)
                            const Text(
                              'Conectando con la Central de Monitoreo...',
                              style: TextStyle(color: Colors.white, fontSize: 13),
                            )
                          else
                            ...sosState.sosStatusUpdates.map(
                              (update) {
                                final isError = update.startsWith('[ERROR] ') || update.startsWith('❌');
                                final isWarn = update.startsWith('[AVISO] ') || update.startsWith('⚠');
                                final isOk = update.startsWith('[OK] ') || update.startsWith('✓');
                                final cleanText = update
                                    .replaceFirst(RegExp(r'^(\[(ERROR|AVISO|OK)\]\s*|[❌⚠✓]\s*)'), '');
                                final color = isError
                                    ? Colors.redAccent
                                    : isWarn
                                        ? Colors.amberAccent
                                        : isOk
                                            ? Colors.greenAccent
                                            : Colors.white;
                                final IconData? prefixIcon = isError
                                    ? Icons.error_outline
                                    : isWarn
                                        ? Icons.warning_amber_rounded
                                        : isOk
                                            ? Icons.check_circle_outline
                                            : null;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 4.0),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (prefixIcon != null) ...[
                                        Padding(
                                          padding: const EdgeInsets.only(top: 1.5, right: 6.0),
                                          child: Icon(prefixIcon, size: 15, color: color),
                                        ),
                                      ],
                                      Expanded(
                                        child: Text(
                                          cleanText,
                                          style: TextStyle(
                                            color: color,
                                            fontWeight: isOk ? FontWeight.bold : FontWeight.normal,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          if (!kIsWeb && sosState.isOfflineQueued) ...[
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: () => ref.read(sosProvider.notifier).triggerSmsEmergencyFallback(),
                                icon: const Icon(Icons.sms_failed_outlined, size: 18),
                                label: const Text('ENVIAR SOS POR SMS (SIN DATOS)'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.amber.shade700,
                                  foregroundColor: Colors.black,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: ElevatedButton.icon(
                onPressed: _endSOS,
                icon: const Icon(Icons.close),
                label: const Text('FINALIZAR EMERGENCIA'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 60),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(30),
                  ),
                  textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }
}
