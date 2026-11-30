import 'dart:convert';
import 'dart:js_interop';
import 'web_capabilities_types.dart';

@JS('paladinGetBrowserInfo')
external JSString? _paladinGetBrowserInfo();

@JS('paladinRequestGeolocation')
external JSPromise<JSAny?> _paladinRequestGeolocation();

@JS('paladinRequestCameraAndMic')
external JSPromise<JSAny?> _paladinRequestCameraAndMic();

@JS('paladinUnlockAudio')
external void _paladinUnlockAudio();

@JS('paladinSyncWebTheme')
external void _paladinSyncWebTheme(JSString primaryHex, JSString appName, JSBoolean isLightBar);

@JS('paladinSetPlatformViewsInteractive')
external void _paladinSetPlatformViewsInteractive(JSBoolean interactive);

@JS('paladinTryCloseWindow')
external JSBoolean _paladinTryCloseWindow();

@JS('paladinRedirectToUrl')
external JSBoolean _paladinRedirectToUrl(JSString url);

class WebCapabilities {
  static Future<WebBrowserCapabilities> getCapabilities() async {
    try {
      final rawJs = _paladinGetBrowserInfo();
      if (rawJs != null) {
        final decoded = jsonDecode(rawJs.toDart);
        if (decoded is Map<String, dynamic>) {
          return WebBrowserCapabilities(
            isIos: decoded['isIos'] == true,
            isSafari: decoded['isSafari'] == true,
            isStandalone: decoded['isStandalone'] == true,
            isSecureContext: decoded['isSecureContext'] == true,
            hasGeolocation: decoded['hasGeolocation'] == true,
            hasMediaDevices: decoded['hasMediaDevices'] == true,
            supportsNotification: decoded['supportsNotification'] == true,
            supportsPush: decoded['supportsPush'] == true,
            notificationPermission: (decoded['notificationPermission'] ?? 'unsupported').toString(),
          );
        }
      }
    } catch (_) {}
    return const WebBrowserCapabilities(
      supportsNotification: false,
      supportsPush: false,
      notificationPermission: 'unsupported',
    );
  }

  static Future<WebLocationPermissionOutcome> requestLocationPermission() async {
    try {
      final res = await _paladinRequestGeolocation().toDart;
      if (res != null && res.isA<JSString>()) {
        final decoded = jsonDecode((res as JSString).toDart);
        if (decoded is Map<String, dynamic>) {
          switch (decoded['status']?.toString()) {
            case 'granted':
              return WebLocationPermissionOutcome.granted;
            case 'granted_timeout':
              return WebLocationPermissionOutcome.grantedWithTimeout;
            case 'denied':
              return WebLocationPermissionOutcome.denied;
            case 'unsupported':
              return WebLocationPermissionOutcome.unsupported;
          }
        }
      }
    } catch (_) {}
    return WebLocationPermissionOutcome.denied;
  }

  static Future<WebMediaPermissionOutcome> requestCameraAndMicPermissions() async {
    try {
      final res = await _paladinRequestCameraAndMic().toDart;
      if (res != null && res.isA<JSString>()) {
        final decoded = jsonDecode((res as JSString).toDart);
        if (decoded is Map<String, dynamic>) {
          return WebMediaPermissionOutcome(
            cameraGranted: decoded['camera'] == true,
            microphoneGranted: decoded['microphone'] == true,
          );
        }
      }
    } catch (_) {}
    return const WebMediaPermissionOutcome();
  }

  static void unlockWebAudio() {
    try {
      _paladinUnlockAudio();
    } catch (_) {}
  }

  static void syncWebTheme({
    required String primaryHex,
    required String appName,
    required bool isLightBar,
  }) {
    try {
      _paladinSyncWebTheme(primaryHex.toJS, appName.toJS, isLightBar.toJS);
    } catch (_) {}
  }

  static void setPlatformViewsInteractive(bool interactive) {
    try {
      _paladinSetPlatformViewsInteractive(interactive.toJS);
    } catch (_) {}
  }

  static bool tryCloseWindow() {
    try {
      return _paladinTryCloseWindow().toDart;
    } catch (_) {
      return false;
    }
  }

  static bool redirectToUrl(String url) {
    try {
      return _paladinRedirectToUrl(url.toJS).toDart;
    } catch (_) {
      return false;
    }
  }
}
