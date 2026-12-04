import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app_ciudadana/main.dart';
import 'package:app_ciudadana/providers/api_providers.dart';
import 'package:app_ciudadana/providers/providers.dart';
import 'package:app_ciudadana/repositories/local_storage_repository.dart';
import 'package:app_ciudadana/services/app_update_service.dart';
import 'package:app_ciudadana/services/inactivity_timer_service.dart';
import 'package:app_ciudadana/services/ios_push_service.dart';
import 'package:app_ciudadana/services/push_service.dart';
import 'package:app_ciudadana/services/tactical_resilience_service.dart';
import 'package:app_ciudadana/services/web_capabilities.dart';
import 'package:app_ciudadana/utils/incident_visuals.dart';
import 'package:app_ciudadana/views/disconnected_view.dart';
import 'package:app_ciudadana/views/main_navigation.dart';
import 'package:app_ciudadana/views/permissions_screen.dart';
import 'package:app_ciudadana/views/startup_controller.dart';

class _ActiveSosNotifier extends SosNotifier {
  _ActiveSosNotifier() {
    state = SosState(isActive: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final Map<String, String> mockSecureStore = <String, String>{};
  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (MethodCall call) async {
        final args = call.arguments is Map ? Map<String, dynamic>.from(call.arguments as Map) : <String, dynamic>{};
        final key = args['key']?.toString();
        switch (call.method) {
          case 'read':
            return key != null ? mockSecureStore[key] : null;
          case 'write':
            if (key != null) {
              mockSecureStore[key] = args['value']?.toString() ?? '';
            }
            return null;
          case 'delete':
            if (key != null) mockSecureStore.remove(key);
            return null;
          case 'deleteAll':
            mockSecureStore.clear();
            return null;
          case 'readAll':
            return Map<String, String>.from(mockSecureStore);
          default:
            return null;
        }
      },
    );
  });

  test('buildSystemUiOverlayStyle adapts bar color and icon brightness dynamically', () {
    const darkBrand = Color(0xFF1B3B2B);
    final darkStyle = buildSystemUiOverlayStyle(darkBrand);
    expect(darkStyle.statusBarColor, darkBrand);
    expect(darkStyle.systemNavigationBarColor, darkBrand);
    expect(darkStyle.systemNavigationBarDividerColor, darkBrand);
    expect(darkStyle.statusBarIconBrightness, Brightness.light);
    expect(darkStyle.systemNavigationBarIconBrightness, Brightness.light);

    const lightBrand = Color(0xFFF8FAFC);
    final lightStyle = buildSystemUiOverlayStyle(lightBrand);
    expect(lightStyle.statusBarColor, lightBrand);
    expect(lightStyle.statusBarIconBrightness, Brightness.dark);
    expect(lightStyle.systemNavigationBarIconBrightness, Brightness.dark);
  });

  test('BrandConfig applies Central theme scope accurately (default, unified, and per_app)', () {
    const defaultCfg = BrandConfig();
    expect(defaultCfg.effectivePrimaryColor, kDefaultSplashColor);
    expect(defaultCfg.splashColor, kDefaultSplashColor);

    final serverCfg = BrandConfig.fromMap({
      'app_name': 'Paladín C5ISR',
      'primary_color': '#1B3B2B',
      'ciudadana_primary_color': '#2E4F3E',
      'color_mode': 'per_app',
    });
    expect(serverCfg.effectivePrimaryColor, const Color(0xFF2E4F3E));
    expect(serverCfg.splashColor, const Color(0xFF2E4F3E));

    // Si ciudadana_primary_color viene vacío en modo per_app, hereda primary_color sin caer en verde fijo
    final emptyPerAppCfg = BrandConfig.fromMap({
      'primary_color': '#3D161C',
      'ciudadana_primary_color': '',
      'color_mode': 'per_app',
    });
    expect(emptyPerAppCfg.effectivePrimaryColor, const Color(0xFF3D161C));
    expect(emptyPerAppCfg.splashColor, const Color(0xFF3D161C));
  });

  test('splashColor follows the theme scope chosen in the Central (unified vs per_app)', () {
    // Sin configuración recibida: color por defecto compartido con Android/web.
    expect(const BrandConfig().splashColor, kDefaultSplashColor);

    // Tema aplicado a TODAS las apps -> primary_color (aunque ciudadana tenga un valor viejo).
    final unified = BrandConfig.fromMap({
      'color_mode': 'unified',
      'primary_color': '#14532D',
      'ciudadana_primary_color': '#7F1D1D',
    });
    expect(unified.splashColor, const Color(0xFF14532D));

    // Tema aplicado solo a la Central/Serenazgo -> la Ciudadana conserva su color propio.
    final perApp = BrandConfig.fromMap({
      'color_mode': 'per_app',
      'primary_color': '#14532D',
      'ciudadana_primary_color': '#7F1D1D',
    });
    expect(perApp.splashColor, const Color(0xFF7F1D1D));
  });
  test('buildStructuredSosSmsPayload encodes PALADIN_SOS_V1 coordinates cleanly', () {
    final payload = TacticalResilienceService.buildStructuredSosSmsPayload(
      userId: 'citizen_abc|123',
      lat: -17.0915234,
      lon: -71.7701421,
      accuracy: 12.6,
      alertType: 'SOS',
      details: 'Zona sin 4G',
      timestamp: DateTime.fromMillisecondsSinceEpoch(1763640000 * 1000, isUtc: true),
    );

    expect(
      payload,
      'PALADIN_SOS_V1|citizen_abc_123|-17.091523|-71.770142|13|1763640000|SOS|Zona sin 4G',
    );
  });

  test('buildSmsLaunchUri sanitizes recipient phone and encodes body', () {
    final uri = TacticalResilienceService.buildSmsLaunchUri(
      recipientNumber: '(054) 957-803-269',
      bodyText: 'PALADIN_SOS_V1|u1|-17.09|-71.77|10|1763640000|SOS',
    );

    expect(uri.scheme, 'sms');
    expect(uri.path, '054957803269');
    expect(uri.queryParameters['body'], 'PALADIN_SOS_V1|u1|-17.09|-71.77|10|1763640000|SOS');
  });

  test('encodeQueueJson and decodeQueueJson preserve offline emergency items', () {
    final raw = TacticalResilienceService.encodeQueueJson([
      {'type': 'SOS', 'clientEventUuid': 'cit_sos_001', 'lat': -17.09, 'lon': -71.77},
    ]);
    final decoded = TacticalResilienceService.decodeQueueJson(raw);
    expect(decoded.length, 1);
    expect(decoded.first['clientEventUuid'], 'cit_sos_001');
  });

  test('WelfareState copyWith resets checkId and lastExpired fields deterministically', () {
    final active = WelfareState(
      isActive: true,
      checkId: 'welfare:u1_123',
      remainingSeconds: 600,
      endTime: DateTime(2026, 11, 26, 10, 0),
    );
    final updated = active.copyWith(remainingSeconds: 550);
    expect(updated.isActive, isTrue);
    expect(updated.checkId, 'welfare:u1_123');
    expect(updated.remainingSeconds, 550);

    final pending = updated.copyWith(
      isActive: false,
      isAlertPendingConfirmation: true,
      pendingAlertId: 108,
      verificationStatus: 'PENDING_CALL',
      selfConfirmedSafe: true,
      remainingSeconds: 0,
      lastExpiredAlertId: 108,
      lastExpiredMessage: 'Alerta #108 abierta esperando Central',
    );
    expect(pending.isActive, isFalse);
    expect(pending.isAlertPendingConfirmation, isTrue);
    expect(pending.checkId, 'welfare:u1_123');
    expect(pending.pendingAlertId, 108);
    expect(pending.selfConfirmedSafe, isTrue);
    expect(pending.lastExpiredAlertId, 108);

    final confirmed = pending.copyWith(
      isAlertPendingConfirmation: false,
      clearCheckId: true,
      clearEndTime: true,
      clearPendingAlert: true,
      clearLastExpired: true,
      confirmedMessage: 'Central confirmó bienestar y cerró la alerta #108',
    );
    expect(confirmed.isAlertPendingConfirmation, isFalse);
    expect(confirmed.checkId, isNull);
    expect(confirmed.endTime, isNull);
    expect(confirmed.pendingAlertId, isNull);
    expect(confirmed.selfConfirmedSafe, isFalse);
    expect(confirmed.confirmedMessage, 'Central confirmó bienestar y cerró la alerta #108');

    final cleared = confirmed.copyWith(clearConfirmedMessage: true);
    expect(cleared.confirmedMessage, isNull);
  });

  test('InactivityTimerService named holders are idempotent across resume syncs', () {
    final timer = InactivityTimerService();
    timer.setSosOrWellnessActive(true, holder: 'welfare');
    timer.setSosOrWellnessActive(true, holder: 'welfare');
    timer.setSosOrWellnessActive(true, holder: 'sos');
    timer.setSosOrWellnessActive(false, holder: 'welfare');
    timer.setSosOrWellnessActive(false, holder: 'sos');
    timer.dispose();
  });

  test('getIncidentVisuals resolves SOS and Patron icons cleanly', () {
    final sos = getIncidentVisuals('SOS');
    expect(sos.iconKey, 'incident_sos');
    expect(sos.assetPath, 'assets/media/incident_sos.png');

    final patron = getIncidentVisuals('Patrón Detectado');
    expect(patron.iconKey, 'incident_patron');
    expect(patron.assetPath, 'assets/media/incident_patro.png');

    expect(kAllIncidentVisuals.any((v) => v.iconKey == 'incident_sos'), isTrue);
    expect(kAllIncidentVisuals.any((v) => v.iconKey == 'incident_patron'), isTrue);
  });

  test('WebBrowserCapabilities identifies iOS Safari tab vs PWA standalone and Android Web accurately', () {
    const iosSafariTab = WebBrowserCapabilities(
      isIos: true,
      isSafari: true,
      isStandalone: false,
      isSecureContext: true,
      supportsNotification: false,
      supportsPush: false,
      notificationPermission: 'unsupported',
    );
    expect(iosSafariTab.isIosBrowserWithoutPush, isTrue);
    expect(iosSafariTab.canPromptPushNow, isFalse);

    const iosStandalonePwa = WebBrowserCapabilities(
      isIos: true,
      isSafari: true,
      isStandalone: true,
      isSecureContext: true,
      supportsNotification: true,
      supportsPush: true,
      notificationPermission: 'default',
    );
    expect(iosStandalonePwa.isIosBrowserWithoutPush, isFalse);
    expect(iosStandalonePwa.canPromptPushNow, isTrue);

    const androidChromeTab = WebBrowserCapabilities(
      isIos: false,
      isSafari: false,
      isStandalone: false,
      isSecureContext: true,
      supportsNotification: true,
      supportsPush: true,
      notificationPermission: 'default',
    );
    expect(androidChromeTab.isIosBrowserWithoutPush, isFalse);
    expect(androidChromeTab.canPromptPushNow, isTrue);
  });

  test('PushService.isTerminalPushStatus stops re-prompting on terminal statuses', () {
    expect(PushService.isTerminalPushStatus('OK'), isTrue);
    expect(PushService.isTerminalPushStatus('DENIED'), isTrue);
    expect(PushService.isTerminalPushStatus('UNSUPPORTED_IOS_TAB'), isTrue);
    expect(PushService.isTerminalPushStatus('UNSUPPORTED'), isTrue);
    expect(PushService.isTerminalPushStatus('ERROR: timeout'), isFalse);
  });

  test('colorToCssHex formats ARGB colors into uppercase 6-digit hex strings', () {
    expect(colorToCssHex(const Color(0xFF0F2B5C)), '#0F2B5C');
    expect(colorToCssHex(const Color(0xFF000A05)), '#000A05');
    expect(colorToCssHex(const Color(0x801B3B2B)), '#1B3B2B');
  });

  testWidgets('StartupController renders tactical splash branding during startup', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'hasCompletedOnboarding': true});
    await LocalStorageRepository().init();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          brandConfigProvider.overrideWith((ref) => BrandConfigNotifier(skipNetworkInit: true)),
        ],
        child: const MaterialApp(home: StartupController()),
      ),
    );
    await tester.pump();

    expect(find.text('PALADÍN'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    InactivityTimerService().dispose();
  });

  testWidgets(
    'MainNavigation exit confirmation transitions cleanly to DisconnectedView',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({'hasCompletedOnboarding': true});
      await LocalStorageRepository().init();
      const iosPushChannel = MethodChannel('com.paladin/ios_push');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(iosPushChannel, (call) async {
        if (call.method == 'closeApp') return false;
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(iosPushChannel, null);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            brandConfigProvider.overrideWith((ref) => BrandConfigNotifier(skipNetworkInit: true)),
          ],
          child: MaterialApp(
            scaffoldMessengerKey: rootScaffoldMessengerKey,
            home: const MainNavigation(),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byIcon(Icons.power_settings_new));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('¿Cerrar Aplicación?'), findsOneWidget);
      expect(find.text('Sí, Salir'), findsOneWidget);

      await tester.tap(find.text('Sí, Salir'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.byType(DisconnectedView), findsOneWidget);
      expect(find.text('Te has desconectado'), findsOneWidget);
      expect(find.text('Volver a conectar'), findsOneWidget);
      expect(find.text('Salir'), findsOneWidget);
    },
  );

  test('IosPushService.isValidApnsToken accepts 64+ hex tokens and rejects invalid formats', () {
    expect(IosPushService.isValidApnsToken('a1b2c3d4' * 8), isTrue);
    expect(IosPushService.isValidApnsToken('F' * 64), isTrue);
    expect(IosPushService.isValidApnsToken('too-short'), isFalse);
    expect(IosPushService.isValidApnsToken('z' * 64), isFalse);
    expect(IosPushService.isValidApnsToken(null), isFalse);
  });

  testWidgets('PermissionsScreen renders dynamic white-label logo and institution name', (WidgetTester tester) async {
    // Valid 1x1 transparent PNG
    const sampleLogoDataUrl =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
    final customBrand = BrandConfig.fromMap({
      'app_name': 'Alerta Miraflores',
      'institution_name': 'MUNICIPALIDAD DISTRITAL DE MIRAFLORES',
      'logo_base64': sampleLogoDataUrl,
      'primary_color': '#14532D',
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          brandConfigProvider.overrideWith(
            (ref) => BrandConfigNotifier(skipNetworkInit: true, initialState: customBrand),
          ),
        ],
        child: const MaterialApp(home: PermissionsScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('MUNICIPALIDAD DISTRITAL DE MIRAFLORES'), findsOneWidget);
    expect(find.text('Bienvenido a Paladín'), findsNothing);
    final memoryImages = tester.widgetList<Image>(find.byType(Image)).where((img) => img.image is MemoryImage);
    expect(memoryImages.length, 1);
    expect((memoryImages.first.image as MemoryImage).bytes, base64Decode(sampleLogoDataUrl.split(',').last));
  });

  testWidgets('PermissionsScreen falls back to static asset when no custom logo is configured', (WidgetTester tester) async {
    final defaultBrand = BrandConfig.fromMap({
      'app_name': 'Paladín v1.0',
      'institution_name': 'CORPORACIÓN SECURITAS S.A.',
      'logo_base64': '',
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          brandConfigProvider.overrideWith(
            (ref) => BrandConfigNotifier(skipNetworkInit: true, initialState: defaultBrand),
          ),
        ],
        child: const MaterialApp(home: PermissionsScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('CORPORACIÓN SECURITAS S.A.'), findsOneWidget);
    expect(find.text('Bienvenido a Paladín'), findsNothing);
    final assetImages = tester.widgetList<Image>(find.byType(Image)).where((img) => img.image is AssetImage);
    expect(assetImages.length, 1);
    expect((assetImages.first.image as AssetImage).assetName, 'assets/media/paladin.png');
  });

  test('kCompiledAppVersion and kCompiledAppBuildNumber match pubspec.yaml version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+([0-9]+))?', multiLine: true)
        .firstMatch(pubspec);
    expect(match, isNotNull);
    final pubVer = match!.group(1)!;
    final pubBuild = int.parse(match.group(2) ?? '0');
    expect('$kCompiledAppVersion+$kCompiledAppBuildNumber', '$pubVer+$pubBuild');
  });

  test('AppUpdateService.isRemoteNewer compares semver and build numbers accurately', () {
    expect(
      AppUpdateService.isRemoteNewer(
        localVersion: '3.0.2',
        localBuild: 4,
        remoteVersion: '3.0.3',
        remoteBuild: 1,
      ),
      isTrue,
    );
    expect(
      AppUpdateService.isRemoteNewer(
        localVersion: '3.0.2',
        localBuild: 4,
        remoteVersion: '3.1.0',
        remoteBuild: 1,
      ),
      isTrue,
    );
    expect(
      AppUpdateService.isRemoteNewer(
        localVersion: '3.0.2',
        localBuild: 4,
        remoteVersion: '3.0.2',
        remoteBuild: 5,
      ),
      isTrue,
    );
    expect(
      AppUpdateService.isRemoteNewer(
        localVersion: '3.0.2',
        localBuild: 4,
        remoteVersion: '3.0.2',
        remoteBuild: 4,
      ),
      isFalse,
    );
    expect(
      AppUpdateService.isRemoteNewer(
        localVersion: '3.1.0',
        localBuild: 5,
        remoteVersion: '3.0.2',
        remoteBuild: 9,
      ),
      isFalse,
    );
  });

  test('AppUpdateService.fetchUpdateStatus falls back to version.json when API endpoint is unavailable', () async {
    final mockClient = MockClient((request) async {
      if (request.url.path == '/api/ciudadana/version') {
        return http.Response('Not found', 404);
      }
      if (request.url.path == '/ciudadana/version.json') {
        return http.Response(
          jsonEncode({'version': '3.1.0', 'build_number': '7'}),
          200,
        );
      }
      return http.Response('', 500);
    });

    final status = await AppUpdateService.fetchUpdateStatus(
      'https://ia.paladin.com.pe',
      client: mockClient,
      localOverride: const AppVersionInfo(version: '3.0.2', buildNumber: 4),
    );

    expect(status, isNotNull);
    expect(status!.isUpdateAvailable, isTrue);
    expect(status.remoteVersion.fullVersion, '3.1.0+7');
    expect(
      status.apkDownloadUrl,
      'https://ia.paladin.com.pe/android/paladin-ciudadana-release.apk?v=3.1.0_7',
    );
  });

  testWidgets('MainNavigation prompts update dialog and keeps banner after "Más tarde", but suppresses modal during SOS', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({'hasCompletedOnboarding': true});
    await LocalStorageRepository().init();

    const availableUpdate = AppUpdateStatus(
      isUpdateAvailable: true,
      localVersion: AppVersionInfo(version: '3.0.2', buildNumber: 4),
      remoteVersion: AppVersionInfo(version: '3.1.0', buildNumber: 5),
      apkAvailable: true,
      apkDownloadUrl: 'https://ia.paladin.com.pe/android/paladin-ciudadana-release.apk?v=3.1.0_5',
      pwaUrl: 'https://ia.paladin.com.pe/ciudadana/',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          brandConfigProvider.overrideWith((ref) => BrandConfigNotifier(skipNetworkInit: true)),
          appUpdateProvider.overrideWith(
            (ref) => AppUpdateNotifier(skipNetworkInit: true, initialState: availableUpdate),
          ),
        ],
        child: MaterialApp(
          scaffoldMessengerKey: rootScaffoldMessengerKey,
          home: const MainNavigation(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Actualización Disponible'), findsOneWidget);
    expect(find.text('Tu versión: v3.0.2+4'), findsOneWidget);
    expect(find.text('Versión en Central: v3.1.0+5'), findsOneWidget);
    expect(find.text('Nueva versión disponible (v3.1.0)'), findsOneWidget);

    await tester.tap(find.text('Más tarde'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Actualización Disponible'), findsNothing);
    expect(find.text('Nueva versión disponible (v3.1.0)'), findsOneWidget);
  });

  testWidgets('MainNavigation suppresses update modal during active SOS', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({'hasCompletedOnboarding': true});
    await LocalStorageRepository().init();

    const availableUpdate = AppUpdateStatus(
      isUpdateAvailable: true,
      localVersion: AppVersionInfo(version: '3.0.2', buildNumber: 4),
      remoteVersion: AppVersionInfo(version: '3.1.0', buildNumber: 5),
      apkAvailable: true,
      apkDownloadUrl: 'https://ia.paladin.com.pe/android/paladin-ciudadana-release.apk?v=3.1.0_5',
      pwaUrl: 'https://ia.paladin.com.pe/ciudadana/',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          brandConfigProvider.overrideWith((ref) => BrandConfigNotifier(skipNetworkInit: true)),
          sosProvider.overrideWith((ref) => _ActiveSosNotifier()),
          appUpdateProvider.overrideWith(
            (ref) => AppUpdateNotifier(skipNetworkInit: true, initialState: availableUpdate),
          ),
        ],
        child: MaterialApp(
          scaffoldMessengerKey: rootScaffoldMessengerKey,
          home: const MainNavigation(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Actualización Disponible'), findsNothing);
    expect(find.text('Nueva versión disponible (v3.1.0)'), findsOneWidget);
  });

  test('normalizeServerBaseUrl and runtime override handle HTTPS domains and HTTP IPs', () async {
    expect(normalizeServerBaseUrl('paladin.com.pe'), 'https://paladin.com.pe');
    expect(normalizeServerBaseUrl('https://paladin.com.pe/central/'), 'https://paladin.com.pe');
    expect(normalizeServerBaseUrl('200.48.10.20'), 'http://200.48.10.20');
    expect(normalizeServerBaseUrl('http://192.168.1.50:8080/'), 'http://192.168.1.50:8080');
    expect(normalizeServerBaseUrl('https://192.168.1.50:8443/'), 'https://192.168.1.50:8443');

    SharedPreferences.setMockInitialValues({});
    await LocalStorageRepository().init();
    await LocalStorageRepository().setServerBaseUrlOverride('http://192.168.1.99');
    expect(baseUrl, 'http://192.168.1.99');

    await LocalStorageRepository().setServerBaseUrlOverride(null);
    expect(LocalStorageRepository().getServerBaseUrlOverrideSafe(), isNull);
  });

  test('SOS foreground protection and iOS audio session channels invoke native guards cleanly', () async {
    final List<MethodCall> androidCalls = <MethodCall>[];
    final List<MethodCall> iosCalls = <MethodCall>[];
    final List<MethodCall> webrtcCalls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    messenger.setMockMethodCallHandler(const MethodChannel('com.paladin/app'), (call) async {
      androidCalls.add(call);
      if (call.method == 'moveTaskToBack') return true;
      return true;
    });
    messenger.setMockMethodCallHandler(const MethodChannel('com.paladin/ios_push'), (call) async {
      iosCalls.add(call);
      return true;
    });
    messenger.setMockMethodCallHandler(const MethodChannel('FlutterWebRTC.Method'), (call) async {
      webrtcCalls.add(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(const MethodChannel('com.paladin/app'), null);
      messenger.setMockMethodCallHandler(const MethodChannel('com.paladin/ios_push'), null);
      messenger.setMockMethodCallHandler(const MethodChannel('FlutterWebRTC.Method'), null);
      debugDefaultTargetPlatformOverride = null;
    });

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await SosNotifier.configureNativeSosAudio();
    await SosNotifier.startNativeSosProtection(
      alertId: '777',
      hasCamera: true,
      hasMicrophone: true,
    );
    final moved = await SosNotifier.moveAppToBackground();
    await SosNotifier.stopNativeSosProtection();

    expect(moved, isTrue);
    if (Platform.isAndroid) {
      expect(webrtcCalls.any((c) => c.method == 'setAndroidAudioConfiguration'), isTrue);
    }
    expect(
      androidCalls.map((c) => c.method),
      containsAllInOrder(<String>['startSosForeground', 'moveTaskToBack', 'stopSosForeground']),
    );
    final startArgs = Map<String, dynamic>.from(androidCalls.first.arguments as Map);
    expect(startArgs['alertId'], '777');
    expect(startArgs['hasCamera'], isTrue);
    expect(startArgs['hasMicrophone'], isTrue);

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await SosNotifier.configureNativeSosAudio();
    await SosNotifier.startNativeSosProtection(alertId: '777', hasCamera: true, hasMicrophone: true);
    await SosNotifier.stopNativeSosProtection();

    expect(
      iosCalls.map((c) => c.method),
      containsAllInOrder(<String>['startSosSession', 'stopSosSession']),
    );
  });
}
