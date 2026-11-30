import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers/api_providers.dart';
import 'repositories/local_storage_repository.dart';
import 'services/citizen_auth_service.dart';
import 'services/inactivity_timer_service.dart';
import 'services/push_service.dart';
import 'services/tactical_resilience_service.dart';
import 'services/web_capabilities.dart';
import 'services/websocket_service.dart';
import 'views/startup_controller.dart';

const MethodChannel _appChannel = MethodChannel('com.paladin/app');

/// Construye el estilo uniforme de barra superior e inferior acorde al color institucional activo.
SystemUiOverlayStyle buildSystemUiOverlayStyle(Color barColor) {
  final isLightBar = barColor.computeLuminance() > 0.5;
  return SystemUiOverlayStyle(
    statusBarColor: barColor,
    statusBarIconBrightness: isLightBar ? Brightness.dark : Brightness.light,
    statusBarBrightness: isLightBar ? Brightness.light : Brightness.dark,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarColor: barColor,
    systemNavigationBarIconBrightness: isLightBar ? Brightness.dark : Brightness.light,
    systemNavigationBarDividerColor: barColor,
    systemNavigationBarContrastEnforced: false,
  );
}

Future<void> _bootstrapNetworkServices() async {
  await CitizenAuthService().ensureSessionToken(baseUrl);
  await WebsocketService().initConnection(baseUrl);
  TacticalResilienceService().flushOfflineEmergencies(baseUrl);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await LocalStorageRepository().init();
  final initialBrand = BrandConfig.fromMap(LocalStorageRepository().getBrandConfigCache());
  SystemChrome.setSystemUIOverlayStyle(buildSystemUiOverlayStyle(initialBrand.effectivePrimaryColor));

  // No bloquear runApp con red para evitar retener un splash previo antes del cuadro inicial de Flutter
  unawaited(_bootstrapNetworkServices());
  runApp(const ProviderScope(child: MyApp()));
}

final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> with WidgetsBindingObserver {
  bool _pushInitialized = false;
  bool _pushInFlight = false;
  Color _activePrimaryColor = kDefaultSplashColor;
  int? _lastSyncedBarArgb;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncSystemBars(_activePrimaryColor, force: true);
    }
  }

  void _syncSystemBars(Color barColor, {bool force = false}) {
    final argb = barColor.toARGB32();
    final lightIcons = barColor.computeLuminance() <= 0.5;
    SystemChrome.setSystemUIOverlayStyle(buildSystemUiOverlayStyle(barColor));
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        (force || _lastSyncedBarArgb != argb)) {
      _lastSyncedBarArgb = argb;
      _appChannel.invokeMethod('setSystemBarColor', {
        'color': argb,
        'lightIcons': lightIcons,
      }).catchError((_) {});
    }
  }

  /// Persiste en Android el color del tema efectivo de la App Ciudadana (unificado o per_app)
  /// y el logo institucional, para que el próximo arranque pinte el splash nativo con ellos.
  String? _lastSplashSignature;
  void _syncNativeSplash(BrandConfig brandConfig) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android || !brandConfig.hasServerConfig) return;
    final argb = brandConfig.splashColor.toARGB32();
    final logo = brandConfig.logoBytes;
    final signature = '$argb|${brandConfig.logoBase64?.length ?? 0}|${brandConfig.logoBase64?.hashCode ?? 0}';
    if (signature == _lastSplashSignature) return;
    _lastSplashSignature = signature;
    _appChannel.invokeMethod('setSplashBranding', {
      'color': argb,
      'logo': logo,
    }).catchError((_) {
      _lastSplashSignature = null;
    });
  }

  void _handleInteraction() async {
    InactivityTimerService().resetTimer();
    if (kIsWeb) {
      WebCapabilities.unlockWebAudio();
    }
    if (_pushInitialized || _pushInFlight) return;
    // Esperar a completar onboarding para no consumir gestos táctiles en iOS Safari prematuramente
    if (!LocalStorageRepository().getHasCompletedOnboarding()) return;

    _pushInFlight = true;
    try {
      final result = await PushService.initializeAndSubscribe(baseUrl);
      if (PushService.isTerminalPushStatus(result)) {
        _pushInitialized = true;
      }
    } finally {
      _pushInFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final brandConfig = ref.watch(brandConfigProvider);
    final primaryColor = brandConfig.effectivePrimaryColor;
    final secondaryColor = brandConfig.effectiveSecondaryColor;
    final surfaceColor = brandConfig.effectiveSurfaceColor;
    final isDarkSurface = brandConfig.ciudadanaSurfaceMode == 'dark';

    _activePrimaryColor = primaryColor;
    final overlayStyle = buildSystemUiOverlayStyle(primaryColor);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_lastSyncedBarArgb != primaryColor.toARGB32()) {
        _syncSystemBars(primaryColor);
      }
      _syncNativeSplash(brandConfig);
    });

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Listener(
        onPointerDown: (_) => _handleInteraction(),
        child: MaterialApp(
          scaffoldMessengerKey: rootScaffoldMessengerKey,
          title: '${brandConfig.appName} - App Ciudadana',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: isDarkSurface ? Brightness.dark : Brightness.light,
            colorScheme: ColorScheme.fromSeed(
              brightness: isDarkSurface ? Brightness.dark : Brightness.light,
              seedColor: primaryColor,
              primary: primaryColor,
              secondary: secondaryColor,
              surface: surfaceColor,
            ),
            appBarTheme: AppBarTheme(
              systemOverlayStyle: overlayStyle,
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: brandConfig.effectiveInputBgColor,
            ),
            scaffoldBackgroundColor: surfaceColor,
            useMaterial3: true,
            fontFamily: 'Inter',
            fontFamilyFallback: const ['NotoSans', 'NotoColorEmoji'],
          ),
          home: const StartupController(),
        ),
      ),
    );
  }
}
