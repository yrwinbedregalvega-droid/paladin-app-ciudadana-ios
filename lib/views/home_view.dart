import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/websocket_service.dart';
import '../services/push_service.dart';
import '../services/web_capabilities.dart';
import '../models/models.dart';
import '../providers/api_providers.dart';
import '../providers/providers.dart';
import 'package:audioplayers/audioplayers.dart';
import 'fake_call_view.dart';
import 'welfare_view.dart';
import 'sos_active_view.dart';

class HomeView extends ConsumerStatefulWidget {
  const HomeView({super.key});

  @override
  ConsumerState<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends ConsumerState<HomeView> with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _animation;
  StreamSubscription? _warningSub;
  StreamSubscription? _officialAlertSubscription;
  StreamSubscription? _pushClickedSubscription;
  final AudioPlayer _audioPlayer = AudioPlayer();

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat(reverse: true);
    _animation = Tween(begin: 1.0, end: 1.08).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );

    _warningSub = WebsocketService().systemWarningStream.listen((warning) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(warning['title'] ?? 'ADVERTENCIA DEL SISTEMA', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
            content: Text(warning['message'] ?? 'Se ha detectado actividad inusual.'),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: ref.read(brandConfigProvider).buttonColor,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Entendido'),
              ),
            ],
          ),
        );
      }
    });

    _officialAlertSubscription = WebsocketService().officialAlertStream.listen((alert) {
      if (alert.severity == 'critical') {
        _playAlertSound();
      }
      _showOfficialAlert(alert);
    });

    _pushClickedSubscription = PushService.onPushClicked.listen((_) {
      _playAlertSound();
      if (mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            backgroundColor: ref.read(brandConfigProvider).effectivePrimaryColor,
            title: const Text('ALERTA CRÍTICA', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            content: const Text('Se ha activado una alarma desde la central.', style: TextStyle(color: Colors.white)),
            actions: [
              ElevatedButton(
                onPressed: () {
                  _stopAlertSound();
                  Navigator.pop(ctx);
                },
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
                child: const Text('SILENCIAR SIRENA', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
      }
    });
  }

  void _playAlertSound() async {
    try {
      await _audioPlayer.setReleaseMode(ReleaseMode.loop);
      await _audioPlayer.play(AssetSource('audio/alarm_sound.mp3'));
    } catch (e) {
      debugPrint("Audio autoplay bloqueado por navegador/dispositivo: $e");
    }
  }

  void _stopAlertSound() async {
    try {
      await _audioPlayer.stop();
    } catch (_) {}
  }

  void _showOfficialAlert(OfficialAlert alert) {
    if (mounted) {
      Color bgColor;
      String titleText;
      Color btnTextColor;

      if (alert.severity == 'critical') {
        bgColor = const Color(0xFFDC2626);
        titleText = '¡ALERTA CRÍTICA!';
        btnTextColor = const Color(0xFFDC2626);
      } else if (alert.severity == 'warning') {
        bgColor = const Color(0xFFF59E0B); // Amber
        titleText = 'Advertencia';
        btnTextColor = const Color(0xFFF59E0B);
      } else {
        final primaryColor = ref.read(brandConfigProvider).effectivePrimaryColor;
        bgColor = primaryColor;
        titleText = 'Alerta Oficial';
        btnTextColor = primaryColor;
      }

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          backgroundColor: bgColor,
          title: Text(
            titleText,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)
          ),
          content: Text(alert.message, style: const TextStyle(color: Colors.white)),
          actions: [
            ElevatedButton(
              onPressed: () {
                _stopAlertSound();
                Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: btnTextColor),
              child: const Text('Entendido', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
    }
  }

  @override
  void dispose() {
    _warningSub?.cancel();
    _officialAlertSubscription?.cancel();
    _pushClickedSubscription?.cancel();
    _animationController.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  void _onSosPressed() {
    if (kIsWeb) {
      WebCapabilities.unlockWebAudio();
    }
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return const _CountdownDialog();
      },
    );
  }

  void _openFakeCall() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const FakeCallView()),
    );
  }

  void _openWelfareModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const WelfareView(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brandConfig = ref.watch(brandConfigProvider);
    final welfareState = ref.watch(welfareProvider);
    final primaryColor = brandConfig.effectivePrimaryColor;
    final isDarkSurface = brandConfig.ciudadanaSurfaceMode == 'dark';
    final headingTextColor = isDarkSurface ? Colors.white : primaryColor;
    final subTextColor = isDarkSurface ? Colors.white70 : Colors.blueGrey;
    final sosText = brandConfig.sosButtonText.isNotEmpty ? brandConfig.sosButtonText : 'SOS';

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: kIsWeb ? 8.0 : 16.0),
          child: Column(
            mainAxisAlignment: kIsWeb ? MainAxisAlignment.start : MainAxisAlignment.spaceAround,
            children: [
              if (kIsWeb) const SizedBox(height: 8),
              // Top SOS Section
              Column(
                children: [
                  Text(
                    '¿Tienes una emergencia?',
                    style: TextStyle(color: subTextColor, fontSize: 18),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Presiona el Botón',
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: headingTextColor,
                    ),
                  ),
                  const SizedBox(height: kIsWeb ? 16 : 36),
                  GestureDetector(
                    onTap: _onSosPressed,
                    child: AnimatedBuilder(
                      animation: _animation,
                      builder: (context, child) {
                        return Transform.scale(
                          scale: _animation.value,
                          child: Container(
                            width: kIsWeb ? 140 : 170,
                            height: kIsWeb ? 140 : 170,
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.red.withValues(alpha: 0.4),
                                  blurRadius: 25 * _animation.value,
                                  spreadRadius: 8 * _animation.value,
                                ),
                              ],
                            ),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12.0),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    sosText,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: sosText.length > 4
                                          ? (kIsWeb ? 24 : 30)
                                          : (kIsWeb ? 36 : 46),
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: kIsWeb ? 16 : 28),
                  Column(
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.gps_fixed_rounded, size: 15, color: Colors.green),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              kIsWeb
                                  ? 'Ubicación GPS lista en navegador'
                                  : (defaultTargetPlatform == TargetPlatform.iOS
                                      ? 'GPS listo para emergencias'
                                      : 'GPS activo en segundo plano'),
                              style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 14),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Transmisión en vivo al presionar el botón',
                        style: TextStyle(color: subTextColor, fontSize: 12),
                      ),
                    ],
                  ),
                ],
              ),
              if (kIsWeb) const SizedBox(height: 16),
              // Bottom Proactive Tools Section
              Container(
                width: double.infinity,
                padding: const EdgeInsets.only(top: kIsWeb ? 16 : 24),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: isDarkSurface ? Colors.white12 : Colors.black12)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Herramientas Proactivas',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: headingTextColor,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _ProactiveButton(
                            icon: welfareState.isAlertPendingConfirmation
                                ? Icons.notification_important_outlined
                                : Icons.timer_outlined,
                            label: welfareState.isActive
                                ? 'Bienestar ${(welfareState.remainingSeconds ~/ 60).toString().padLeft(2, '0')}:${(welfareState.remainingSeconds % 60).toString().padLeft(2, '0')}'
                                : welfareState.isAlertPendingConfirmation
                                    ? (welfareState.selfConfirmedSafe ? 'Esperando Central' : 'Alerta Bienestar')
                                    : 'Bienestar',
                            color: welfareState.isActive
                                ? const Color(0xFF047857)
                                : welfareState.isAlertPendingConfirmation
                                    ? (welfareState.selfConfirmedSafe ? const Color(0xFFB45309) : const Color(0xFFDC2626))
                                    : primaryColor,
                            onTap: _openWelfareModal,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _ProactiveButton(
                            icon: Icons.phone_in_talk_outlined,
                            label: 'Llamada Falsa',
                            color: primaryColor,
                            onTap: _openFakeCall,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (kIsWeb) const Spacer(),
              if (kIsWeb) const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProactiveButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ProactiveButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 20),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.25),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 30),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountdownDialog extends StatefulWidget {
  const _CountdownDialog();

  @override
  State<_CountdownDialog> createState() => _CountdownDialogState();
}

class _CountdownDialogState extends State<_CountdownDialog> {
  int _countdown = 5;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startCountdown();
  }

  void _startCountdown() {
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_countdown > 1) {
        setState(() {
          _countdown--;
        });
      } else {
        timer.cancel();
        Navigator.of(context).pop(); // Close dialog
        Navigator.of(context).push(
          MaterialPageRoute(builder: (context) => const SosActiveView()),
        );
      }
    });
  }

  void _cancel() {
    _timer?.cancel();
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Enviando alerta en...',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: primaryColor),
            ),
            const SizedBox(height: 24),
            Text(
              '$_countdown',
              style: const TextStyle(fontSize: 80, fontWeight: FontWeight.bold, color: Colors.red),
            ),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: _cancel,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.grey.shade300,
                foregroundColor: Colors.black87,
                minimumSize: const Size(double.infinity, 50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('CANCELAR', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
}
