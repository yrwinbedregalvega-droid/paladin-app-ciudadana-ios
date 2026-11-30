import 'web_capabilities_types.dart';

class WebCapabilities {
  static Future<WebBrowserCapabilities> getCapabilities() async {
    return const WebBrowserCapabilities();
  }

  static Future<WebLocationPermissionOutcome> requestLocationPermission() async {
    return WebLocationPermissionOutcome.granted;
  }

  static Future<WebMediaPermissionOutcome> requestCameraAndMicPermissions() async {
    return const WebMediaPermissionOutcome(cameraGranted: true, microphoneGranted: true);
  }

  static void unlockWebAudio() {}

  static void syncWebTheme({
    required String primaryHex,
    required String appName,
    required bool isLightBar,
  }) {}

  static void setPlatformViewsInteractive(bool interactive) {}

  static bool tryCloseWindow() => false;

  static bool redirectToUrl(String url) => false;
}
