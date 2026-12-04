import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../main.dart';
import '../repositories/local_storage_repository.dart';
import '../providers/api_providers.dart';
import '../services/citizen_auth_service.dart';
import '../services/ios_push_service.dart';
import '../services/websocket_service.dart';
import 'main_navigation.dart';
import 'permissions_screen.dart';

class StartupController extends ConsumerStatefulWidget {
  const StartupController({super.key});

  @override
  ConsumerState<StartupController> createState() => _StartupControllerState();
}

class _StartupControllerState extends ConsumerState<StartupController> {
  bool _isLoading = true;
  bool _hasCompletedOnboarding = false;

  @override
  void initState() {
    super.initState();
    _checkStartupState();
  }

  Future<void> _checkStartupState() async {
    final hasCompletedOnboarding = LocalStorageRepository().getHasCompletedOnboarding();
    bool launchedFromAlertNotification = false;

    bool serverChanged = false;
    if (kIsWeb) {
      final qp = Uri.base.queryParameters;
      if (qp['tab'] == 'alerts' || qp['play_siren'] == 'true') {
        launchedFromAlertNotification = true;
      }
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        const platform = MethodChannel('com.paladin/app');
        final navTarget = await platform.invokeMethod<String>('consumePendingNavigation');
        if (navTarget == 'alerts') {
          launchedFromAlertNotification = true;
        }
        final serverLink = await platform.invokeMethod<String>('consumePendingServerLink');
        if (serverLink != null && serverLink.trim().isNotEmpty) {
          final norm = normalizeServerBaseUrl(serverLink);
          if (norm.isNotEmpty) {
            await LocalStorageRepository().setServerBaseUrlOverride(norm);
            serverChanged = true;
          }
        }
      } catch (_) {}
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      final navTarget = await IosPushService().consumePendingNavigation();
      if (navTarget == 'alerts') {
        launchedFromAlertNotification = true;
      }
      final serverLink = await IosPushService().consumePendingServerLink();
      if (serverLink != null && serverLink.trim().isNotEmpty) {
        final norm = normalizeServerBaseUrl(serverLink);
        if (norm.isNotEmpty) {
          await LocalStorageRepository().setServerBaseUrlOverride(norm);
          serverChanged = true;
        }
      }
    }

    if (serverChanged) {
      await CitizenAuthService().invalidateToken();
      await CitizenAuthService().ensureSessionToken(baseUrl);
      if (mounted) {
        await ref.read(brandConfigProvider.notifier).refreshFromServer();
      }
      await WebsocketService().initConnection(baseUrl);
    }

    if (launchedFromAlertNotification && mounted) {
      ref.read(selectedIndexProvider.notifier).state = 1;
      ref.invalidate(officialAlertsListProvider);
    }

    final splashDelayMs = launchedFromAlertNotification
        ? 350
        : (kIsWeb ? 450 : 1850);
    await Future.delayed(Duration(milliseconds: splashDelayMs));

    if (mounted) {
      setState(() {
        _hasCompletedOnboarding = hasCompletedOnboarding;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final brandConfig = ref.watch(brandConfigProvider);

    if (_isLoading) {
      // Mismo color que el splash nativo de Android / web: tema efectivo de la App Ciudadana
      // (respeta si el tema de la Central se aplicó a todas las apps o solo a la Ciudadana).
      final splashBg = brandConfig.splashColor;
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: buildSystemUiOverlayStyle(splashBg),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOut,
          color: splashBg,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: _PaladinTacticalSplash(brandConfig: brandConfig),
          ),
        ),
      );
    }

    if (!_hasCompletedOnboarding) {
      return const PermissionsScreen();
    }

    return const MainNavigation();
  }
}

class _PaladinTacticalSplash extends StatefulWidget {
  final BrandConfig brandConfig;
  const _PaladinTacticalSplash({required this.brandConfig});

  @override
  State<_PaladinTacticalSplash> createState() => _PaladinTacticalSplashState();
}

class _PaladinTacticalSplashState extends State<_PaladinTacticalSplash>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final Animation<double> _entranceScale;
  late final Animation<double> _entranceAlpha;

  late final AnimationController _breathController;
  late final Animation<double> _breathScale;

  late final AnimationController _rippleController;
  late final Animation<double> _rippleProgress;

  late final AnimationController _hudRotationController;

  late final AnimationController _progressController;
  late final Animation<double> _progressFraction;

  @override
  void initState() {
    super.initState();

    // 1. Entrada del escudo y opacidad (650ms / 500ms)
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    // El escudo ya está visible en el splash nativo: arranca a escala/opacidad completas
    // (sin fade-in) para que el primer frame de Flutter sea idéntico al splash del sistema.
    _entranceScale = Tween<double>(begin: 1.0, end: 1.0).animate(
      CurvedAnimation(parent: _entranceController, curve: Curves.fastOutSlowIn),
    );
    _entranceAlpha = Tween<double>(begin: 1.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.0, 0.77, curve: Curves.linearToEaseOut),
      ),
    );

    // 2. Pulso de respiración sutil del escudo (1200ms reverse)
    _breathController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _breathScale = Tween<double>(begin: 1.0, end: 1.04).animate(
      CurvedAnimation(parent: _breathController, curve: Curves.fastOutSlowIn),
    );

    // 3. Onda expansiva de radar táctico (1600ms restart)
    _rippleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
    _rippleProgress = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _rippleController, curve: Curves.linearToEaseOut),
    );

    // 4. Rotación de anillos HUD orbitales (4500ms linear)
    _hudRotationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4500),
    )..repeat();

    // 5. Barrido de luz láser en barra de carga (1650ms)
    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1650),
    );
    _progressFraction = Tween<double>(begin: 0.05, end: 1.0).animate(
      CurvedAnimation(parent: _progressController, curve: Curves.fastOutSlowIn),
    );

    _entranceController.forward();
    _progressController.forward();
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _breathController.dispose();
    _rippleController.dispose();
    _hudRotationController.dispose();
    _progressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        _entranceController,
        _breathController,
        _rippleController,
        _hudRotationController,
        _progressController,
      ]),
      builder: (context, _) {
        final combinedScale = _entranceScale.value * _breathScale.value;

        return Center(
          child: Opacity(
            opacity: _entranceAlpha.value.clamp(0.0, 1.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Contenedor de Radar + Anillos HUD + Escudo Paladín (190x190)
                SizedBox(
                  width: 190,
                  height: 190,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CustomPaint(
                        size: const Size(190, 190),
                        painter: _TacticalRadarPainter(
                          rippleProgress: _rippleProgress.value,
                          hudRotationRadians:
                              _hudRotationController.value * 2 * math.pi,
                        ),
                      ),
                      Transform.scale(
                        scale: combinedScale,
                        child: widget.brandConfig.logoBytes != null
                            ? Image.memory(
                                widget.brandConfig.logoBytes!,
                                width: 108,
                                height: 108,
                              )
                            : const Image(
                                image: AssetImage('assets/media/paladin.png'),
                                width: 108,
                                height: 108,
                              ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                Text(
                  widget.brandConfig.appName.toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 6.0,
                    fontSize: 24,
                  ),
                ),

                const SizedBox(height: 22),

                // Barra de inicialización táctica con barrido láser
                Container(
                  width: 150,
                  height: 3.5,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(50),
                  ),
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: _progressFraction.value.clamp(0.0, 1.0),
                    child: Container(
                      height: 3.5,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(50),
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFF0EA5E9), // BorderCyan
                            Color(0xFF22D3EE), // CyanNeonGlow
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF22D3EE).withValues(alpha: 0.55),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TacticalRadarPainter extends CustomPainter {
  final double rippleProgress;
  final double hudRotationRadians;

  _TacticalRadarPainter({
    required this.rippleProgress,
    required this.hudRotationRadians,
  });

  static const Color _cyanNeon = Color(0xFF06B6D4);
  static const Color _cyanNeonGlow = Color(0xFF22D3EE);
  static const Color _borderCyan = Color(0xFF0EA5E9);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final minDim = size.shortestSide;
    final baseRadius = minDim * 0.30;
    final maxRippleRadius = minDim * 0.49;

    // 1. Halo radial de fondo
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          _cyanNeon.withValues(alpha: 0.24),
          _borderCyan.withValues(alpha: 0.07),
          Colors.transparent,
        ],
        stops: const [0.0, 0.65, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: maxRippleRadius));
    canvas.drawCircle(center, maxRippleRadius, haloPaint);

    // 2. Onda expansiva concéntrica
    final currentRippleRadius =
        baseRadius + (maxRippleRadius - baseRadius) * rippleProgress;
    final rippleAlpha = ((1.0 - rippleProgress).clamp(0.0, 1.0)) * 0.55;
    final ripplePaint = Paint()
      ..color = _cyanNeonGlow.withValues(alpha: rippleAlpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(center, currentRippleRadius, ripplePaint);

    // 3. Anillo táctico interior fijo tenue
    final innerRingPaint = Paint()
      ..color = _borderCyan.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawCircle(center, minDim * 0.36, innerRingPaint);

    // 4. Arcos HUD orbitales giratorios (72° = 0.4 * pi rad)
    final arcDiameter = minDim * 0.76;
    final arcRect = Rect.fromCenter(
      center: center,
      width: arcDiameter,
      height: arcDiameter,
    );
    const sweepAngle = 72.0 * (math.pi / 180.0);

    final arcPaint1 = Paint()
      ..color = _cyanNeonGlow.withValues(alpha: 0.78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(arcRect, hudRotationRadians, sweepAngle, false, arcPaint1);

    final arcPaint2 = Paint()
      ..color = _borderCyan.withValues(alpha: 0.68)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      arcRect,
      hudRotationRadians + math.pi,
      sweepAngle,
      false,
      arcPaint2,
    );
  }

  @override
  bool shouldRepaint(covariant _TacticalRadarPainter oldDelegate) {
    return oldDelegate.rippleProgress != rippleProgress ||
        oldDelegate.hudRotationRadians != hudRotationRadians;
  }
}

