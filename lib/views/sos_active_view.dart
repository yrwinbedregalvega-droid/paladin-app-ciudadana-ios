import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../providers/providers.dart';

class SosActiveView extends ConsumerStatefulWidget {
  const SosActiveView({super.key});

  @override
  ConsumerState<SosActiveView> createState() => _SosActiveViewState();
}

class _SosActiveViewState extends ConsumerState<SosActiveView> {
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  bool _isRendererInitialized = false;
  MediaStream? _localStream;
  String _facingMode = 'user';
  bool _isSwitchingCamera = false;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      WakelockPlus.enable().catchError((_) {});
    }
    _initRenderer();
  }

  Future<void> _initRenderer() async {
    await _localRenderer.initialize();
    _startCamera();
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
      final stream = await navigator.mediaDevices.getUserMedia(mediaConstraints);
      _localStream = stream;
      _localRenderer.srcObject = stream;
      setState(() {
        _isRendererInitialized = true;
      });
      ref.read(sosProvider.notifier).startSos(stream);
    } catch (e) {
      debugPrint("Error abriendo cámara: $e");
      // Intento sin video si la cámara falla
      try {
        final audioStream = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
        _localStream = audioStream;
        setState(() {
          _isRendererInitialized = true;
        });
        ref.read(sosProvider.notifier).startSos(audioStream);
      } catch (_) {
        ref.read(sosProvider.notifier).startSos(null);
      }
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
    if (kIsWeb) {
      WakelockPlus.disable().catchError((_) {});
    }
    if (_localStream != null) {
      _localStream!.getTracks().forEach((track) => track.stop());
      _localStream = null;
    }
    _localRenderer.srcObject = null;
    ref.read(sosProvider.notifier).endSos();
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    if (kIsWeb) {
      WakelockPlus.disable().catchError((_) {});
    }
    if (_localStream != null) {
      _localStream!.getTracks().forEach((track) => track.stop());
    }
    _localRenderer.dispose();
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

    return Scaffold(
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
    );
  }
}
