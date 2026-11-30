import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../main.dart';
import '../services/websocket_service.dart';
import '../services/inactivity_timer_service.dart';
import '../services/ios_push_service.dart';
import '../services/push_service.dart';
import '../services/web_capabilities.dart';
import '../providers/api_providers.dart';
import '../providers/providers.dart';
import 'home_view.dart';
import 'alerts_view.dart';
import 'map_view.dart';
import 'report_view.dart';
import 'services_view.dart';
import 'profile_view.dart';
import 'welfare_view.dart';
import 'disconnected_view.dart';
import 'package:flutter/foundation.dart';

final selectedIndexProvider = StateProvider<int>((ref) => 0);

class MainNavigation extends ConsumerStatefulWidget {
  const MainNavigation({super.key});

  @override
  ConsumerState<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends ConsumerState<MainNavigation> with WidgetsBindingObserver {
  static const MethodChannel _platformChannel = MethodChannel('com.paladin/app');
  bool get _isAndroidNative => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _isIosNative => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  StreamSubscription? _resolvedSub;
  StreamSubscription? _officialAlertSub;
  StreamSubscription? _welfareExpiredSub;
  StreamSubscription? _welfareConfirmedSafeSub;
  StreamSubscription? _welfareDispatchApprovedSub;
  StreamSubscription? _pushClickSub;
  StreamSubscription<String>? _iosNavSub;

  void _openAlertsSection() {
    if (!mounted) return;
    setState(() {
      _visitedPages.add(1);
    });
    Navigator.of(context).popUntil((route) => route.isFirst);
    ref.read(selectedIndexProvider.notifier).state = 1;
    ref.invalidate(officialAlertsListProvider);
  }

  void _openWelfareSection() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    ref.read(selectedIndexProvider.notifier).state = 0;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const WelfareView(),
    );
  }

  Future<void> _consumeNativeNotificationNavigation() async {
    if (_isAndroidNative) {
      try {
        final target = await _platformChannel.invokeMethod<String>('consumePendingNavigation');
        if (target == 'alerts') {
          _openAlertsSection();
        } else if (target == 'welfare') {
          _openWelfareSection();
        }
      } catch (_) {}
    } else if (_isIosNative) {
      final target = await IosPushService().consumePendingNavigation();
      if (target == 'alerts') {
        _openAlertsSection();
      } else if (target == 'welfare') {
        _openWelfareSection();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _consumeNativeNotificationNavigation();
      WebsocketService().ensureConnected(baseUrl);
      ref.read(welfareProvider.notifier).syncWithServer();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    if (_isAndroidNative) {
      _platformChannel.setMethodCallHandler((call) async {
        if (call.method == 'navigateToAlerts') {
          try {
            await _platformChannel.invokeMethod('clearPendingNavigation');
          } catch (_) {}
          _openAlertsSection();
        } else if (call.method == 'navigateToWelfare') {
          try {
            await _platformChannel.invokeMethod('clearPendingNavigation');
          } catch (_) {}
          _openWelfareSection();
        }
      });
    } else if (kIsWeb) {
      final qp = Uri.base.queryParameters;
      if (qp['tab'] == 'alerts' || qp['play_siren'] == 'true') {
        WidgetsBinding.instance.addPostFrameCallback((_) => _openAlertsSection());
      }
    }

    _pushClickSub = PushService.onPushClicked.listen((_) {
      _openAlertsSection();
    });

    if (_isIosNative) {
      _iosNavSub = IosPushService().onNavigateTarget.listen((target) {
        if (target == 'welfare') {
          _openWelfareSection();
        } else {
          _openAlertsSection();
        }
      });
    }

    InactivityTimerService().onTimeout = () {
      _exitToDisconnectedView(showRestSnackBar: false);
    };

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isAndroidNative) {
        _platformChannel.invokeMethod('startVigilante', {'sseUrl': '$baseUrl/ntfy/alertas_paladin/sse'});
        _consumeNativeNotificationNavigation();
      } else if (_isIosNative) {
        _consumeNativeNotificationNavigation();
      }
    });

    _resolvedSub = WebsocketService().alertResolvedStream.listen((data) {
      if (!mounted) return;
      final alertId = data['alertId']?.toString() ?? '';
      final msg = data['message']?.toString() ?? 'La Central de Monitoreo ha finalizado el incidente.';
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF166534),
          duration: const Duration(seconds: 5),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: Color(0xFF4ADE80), size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      alertId.isNotEmpty ? 'Incidente #$alertId Resuelto' : 'Emergencia Resuelta',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 13),
                    ),
                    Text(
                      msg,
                      style: const TextStyle(color: Color(0xFFDCFCE7), fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    });

    _officialAlertSub = WebsocketService().officialAlertStream.listen((alert) {
      if (!mounted) return;
      ref.invalidate(officialAlertsListProvider);
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: alert.severity == 'critical' 
              ? const Color(0xFFDC2626) 
              : const Color(0xFFEA580C),
          duration: const Duration(seconds: 8),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          action: SnackBarAction(
            label: 'VER',
            textColor: Colors.white,
            onPressed: _openAlertsSection,
          ),
          content: Row(
            children: [
              const Icon(Icons.campaign, color: Colors.white, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'ALERTA OFICIAL',
                      style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 13),
                    ),
                    Text(
                      alert.message,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    });

    _welfareExpiredSub = WebsocketService().welfareExpiredStream.listen((payload) {
      if (!mounted) return;
      final msg = payload['message']?.toString() ??
          'Tu tiempo de bienestar venció y se envió la alerta automática a la Central.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          duration: const Duration(seconds: 7),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          action: SnackBarAction(
            label: 'VER',
            textColor: Colors.white,
            onPressed: _openWelfareSection,
          ),
          content: Row(
            children: [
              const Icon(Icons.shield_outlined, color: Colors.white, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  msg,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
      );
    });

    _welfareConfirmedSafeSub = WebsocketService().welfareConfirmedSafeStream.listen((payload) {
      if (!mounted) return;
      final msg = payload['message']?.toString() ??
          'La Central confirmó que te encuentras bien y cerró tu alerta de bienestar.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF047857),
          duration: const Duration(seconds: 7),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          content: Row(
            children: [
              const Icon(Icons.verified_user, color: Colors.white, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  msg,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
      );
    });

    _welfareDispatchApprovedSub = WebsocketService().welfareDispatchApprovedStream.listen((payload) {
      if (!mounted) return;
      final msg = payload['message']?.toString() ??
          'No fue posible contactarte por teléfono. La Central está enviando una unidad a tu última ubicación.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFD97706),
          duration: const Duration(seconds: 7),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          content: Row(
            children: [
              const Icon(Icons.local_police_outlined, color: Colors.white, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  msg,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_isAndroidNative) {
      _platformChannel.setMethodCallHandler(null);
    }
    _resolvedSub?.cancel();
    _officialAlertSub?.cancel();
    _welfareExpiredSub?.cancel();
    _welfareConfirmedSafeSub?.cancel();
    _welfareDispatchApprovedSub?.cancel();
    _pushClickSub?.cancel();
    _iosNavSub?.cancel();
    super.dispose();
  }

  static const String _webExitRedirectUrl = 'https://www.google.com';

  Future<void> _exitToDisconnectedView({bool showRestSnackBar = true, bool isManualExit = false}) async {
    if (!mounted) return;
    InactivityTimerService().dispose();
    WebsocketService().closeVoluntarily();
    if (_isAndroidNative) {
      if (showRestSnackBar) {
        rootScaffoldMessengerKey.currentState?.showSnackBar(
          const SnackBar(content: Text('Aplicación puesta en reposo.')),
        );
      }
      // Cierra la interfaz gráfica por completo usando código nativo Android (ntfy sigue activo)
      await _platformChannel.invokeMethod('closeApp');
      return;
    }
    if (_isIosNative) {
      if (showRestSnackBar) {
        rootScaffoldMessengerKey.currentState?.showSnackBar(
          const SnackBar(content: Text('Aplicación puesta en reposo.')),
        );
      }
      final closed = await IosPushService().closeApp();
      if (closed || !mounted) return;
    } else if (kIsWeb) {
      if (isManualExit && WebCapabilities.redirectToUrl(_webExitRedirectUrl)) {
        return;
      }
      if (WebCapabilities.tryCloseWindow() || !mounted) return;
    }
    if (!mounted) return;
    if (showRestSnackBar) {
      rootScaffoldMessengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text('Aplicación puesta en reposo.')),
      );
    }
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const DisconnectedView()),
      (route) => false,
    );
  }

  void _showExitConfirmation(BuildContext context, Color primaryColor) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('¿Cerrar Aplicación?', style: TextStyle(fontWeight: FontWeight.bold, color: primaryColor)),
        content: const Text(
          'Al salir, se detendrá el rastreo GPS activo. El sistema de notificaciones permanecerá en escucha si otorgaste el permiso.',
          style: TextStyle(color: Colors.blueGrey),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            onPressed: () => _exitToDisconnectedView(showRestSnackBar: true, isManualExit: true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: const Text('Sí, Salir'),
          ),
        ],
      ),
    );
  }

  final Set<int> _visitedPages = {0};

  @override
  Widget build(BuildContext context) {
    final selectedIndex = ref.watch(selectedIndexProvider);
    final brandConfig = ref.watch(brandConfigProvider);
    final primaryColor = brandConfig.effectivePrimaryColor;
    final secondaryColor = brandConfig.effectiveSecondaryColor;
    _visitedPages.add(selectedIndex);

    final List<Widget> pages = [
      const HomeView(),
      _visitedPages.contains(1) ? const AlertsView() : const SizedBox.shrink(),
      (kIsWeb ? selectedIndex == 2 : _visitedPages.contains(2)) ? const MapView() : const SizedBox.shrink(),
      _visitedPages.contains(3) ? const ReportView() : const SizedBox.shrink(),
      _visitedPages.contains(4) ? const ServicesView() : const SizedBox.shrink(),
    ];

    return Scaffold(
      appBar: AppBar(
        systemOverlayStyle: buildSystemUiOverlayStyle(primaryColor),
        backgroundColor: primaryColor,
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: 0.4),
        title: Row(
          children: [
            brandConfig.logoBytes != null
                ? Image.memory(
                    brandConfig.logoBytes!,
                    height: 36,
                    errorBuilder: (_, __, ___) => Text(
                      brandConfig.appName,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1.5, fontSize: 20),
                    ),
                  )
                : Image.asset(
                    'assets/media/paladin.png',
                    height: 36,
                    errorBuilder: (_, __, ___) => Text(
                      brandConfig.appName,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1.5, fontSize: 20),
                    ),
                  ),
            if (brandConfig.logoBytes != null) ...[
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  brandConfig.appName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1.2, fontSize: 16),
                ),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.power_settings_new, color: Colors.amber),
            tooltip: 'Cerrar App',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => _showExitConfirmation(context, primaryColor),
          ),
          IconButton(
            icon: const Icon(Icons.account_circle, color: Colors.white, size: 28),
            tooltip: 'Mi Perfil',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () {
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (context) => const ProfileView(),
              );
            },
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: IndexedStack(
        index: selectedIndex,
        children: pages,
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: primaryColor,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 10,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: BottomNavigationBar(
          currentIndex: selectedIndex,
          onTap: (index) => ref.read(selectedIndexProvider.notifier).state = index,
          type: BottomNavigationBarType.fixed,
          backgroundColor: primaryColor,
          selectedItemColor: secondaryColor,
          unselectedItemColor: Colors.white70,
          selectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 12),
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.radio_button_checked), label: 'SOS'),
            BottomNavigationBarItem(icon: Icon(Icons.notifications_outlined), label: 'Alertas'),
            BottomNavigationBarItem(icon: Icon(Icons.map_outlined), label: 'Mapa'),
            BottomNavigationBarItem(icon: Icon(Icons.report_gmailerrorred_outlined), label: 'Reportar'),
            BottomNavigationBarItem(icon: Icon(Icons.shield_outlined), label: 'Servicios'),
          ],
        ),
      ),
    );
  }
}
