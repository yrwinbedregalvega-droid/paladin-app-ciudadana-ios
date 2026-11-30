enum WebLocationPermissionOutcome {
  granted,
  grantedWithTimeout,
  denied,
  unsupported,
}

class WebBrowserCapabilities {
  final bool isIos;
  final bool isSafari;
  final bool isStandalone;
  final bool isSecureContext;
  final bool hasGeolocation;
  final bool hasMediaDevices;
  final bool supportsNotification;
  final bool supportsPush;
  final String notificationPermission;

  const WebBrowserCapabilities({
    this.isIos = false,
    this.isSafari = false,
    this.isStandalone = false,
    this.isSecureContext = true,
    this.hasGeolocation = true,
    this.hasMediaDevices = true,
    this.supportsNotification = true,
    this.supportsPush = true,
    this.notificationPermission = 'default',
  });

  bool get isIosBrowserWithoutPush => isIos && !isStandalone && !supportsPush;

  bool get canPromptPushNow => supportsPush && notificationPermission == 'default';
}

class WebMediaPermissionOutcome {
  final bool cameraGranted;
  final bool microphoneGranted;

  const WebMediaPermissionOutcome({
    this.cameraGranted = false,
    this.microphoneGranted = false,
  });
}

bool isTerminalPushStatusResult(String status) {
  return status == 'OK' ||
      status == 'OK_STUB' ||
      status == 'DENIED' ||
      status == 'UNSUPPORTED' ||
      status == 'UNSUPPORTED_IOS_TAB';
}
