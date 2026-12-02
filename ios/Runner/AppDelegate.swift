import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var iosPushChannel: FlutterMethodChannel?
  private var cachedApnsToken: String?
  #if DEBUG
  private let cachedApnsEnv: String = "sandbox"
  #else
  private let cachedApnsEnv: String = "production"
  #endif
  private var pendingNavigationTarget: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self

    if let remotePayload = launchOptions?[.remoteNotification] as? [AnyHashable: Any] {
      pendingNavigationTarget = resolveNavigationTarget(from: remotePayload)
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "com.paladin/ios_push",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    self.iosPushChannel = channel

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "registerForRemoteNotifications":
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
          DispatchQueue.main.async {
            UIApplication.shared.registerForRemoteNotifications()
          }
        }
        result(self.cachedApnsToken)
      case "getApnsToken":
        result(self.cachedApnsToken)
      case "consumePendingNavigation":
        let target = self.pendingNavigationTarget
        self.pendingNavigationTarget = nil
        result(target)
      case "clearPendingNavigation":
        self.pendingNavigationTarget = nil
        result(nil)
      case "getAppVersion":
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? ""
        let buildStr = (info?["CFBundleVersion"] as? String) ?? "0"
        let buildNum = Int(buildStr) ?? 0
        result(["version": version, "buildNumber": buildNum])
      case "closeApp":
        result(true)
        DispatchQueue.main.async {
          UIControl().sendAction(#selector(URLSessionTask.suspend), to: UIApplication.shared, for: nil)
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            exit(0)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let tokenHex = deviceToken.map { String(format: "%02x", $0) }.joined()
    cachedApnsToken = tokenHex
    let bundleId = Bundle.main.bundleIdentifier ?? "pe.com.paladin.appCiudadana"
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      self.iosPushChannel?.invokeMethod("onApnsToken", arguments: [
        "token": tokenHex,
        "environment": self.cachedApnsEnv,
        "bundleId": bundleId,
      ])
    }
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    // En compilaciones gratuitas sin APNs entitlement esto es esperado; la app continúa operativa.
    NSLog("[APNs] Registro remoto no disponible: %@", error.localizedDescription)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .sound, .list])
    } else {
      completionHandler([.alert, .sound])
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let userInfo = response.notification.request.content.userInfo
    let target = resolveNavigationTarget(from: userInfo)
    pendingNavigationTarget = target

    DispatchQueue.main.async { [weak self] in
      if target == "welfare" {
        self?.iosPushChannel?.invokeMethod("navigateToWelfare", arguments: nil)
      } else {
        self?.iosPushChannel?.invokeMethod("navigateToAlerts", arguments: nil)
      }
    }
    completionHandler()
  }

  private func resolveNavigationTarget(from userInfo: [AnyHashable: Any]) -> String {
    if let kind = userInfo["kind"] as? String, kind == "welfare_expired" {
      return "welfare"
    }
    if let tab = userInfo["tab"] as? String, tab == "welfare" {
      return "welfare"
    }
    return "alerts"
  }
}
