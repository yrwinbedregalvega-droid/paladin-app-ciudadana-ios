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
}
