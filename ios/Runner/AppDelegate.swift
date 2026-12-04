import AVFoundation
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
  private var pendingServerLink: String?
  private var isSosSessionActive = false
  private var sosBackgroundTask: UIBackgroundTaskIdentifier = .invalid
  private var sosObserversRegistered = false

  private func extractServerLink(from url: URL?) -> String? {
    guard let url = url, url.scheme?.lowercased() == "paladinciudadana" else { return nil }
    guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
    let raw = comps.queryItems?.first(where: { $0.name == "server" || $0.name == "url" })?.value
    let clean = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return clean.isEmpty ? nil : clean
  }

  private func handleIncomingServerUrl(_ url: URL?, notifyNow: Bool) {
    guard let serverUrl = extractServerLink(from: url) else { return }
    pendingServerLink = serverUrl
    if notifyNow {
      DispatchQueue.main.async { [weak self] in
        self?.iosPushChannel?.invokeMethod("linkServerUrl", arguments: serverUrl)
      }
    }
  }

  private func configureSosAudioSession() {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(
        .playAndRecord,
        mode: .voiceChat,
        options: [.allowBluetooth, .defaultToSpeaker, .mixWithOthers]
      )
      try session.setActive(true, options: [])
    } catch {
      NSLog("[SOS iOS] Error configurando AVAudioSession: %@", error.localizedDescription)
    }
  }

  private func registerSosLifecycleObserversIfNeeded() {
    guard !sosObserversRegistered else { return }
    sosObserversRegistered = true
    let nc = NotificationCenter.default
    nc.addObserver(
      self,
      selector: #selector(handleSosDidEnterBackground),
      name: UIApplication.didEnterBackgroundNotification,
      object: nil
    )
    nc.addObserver(
      self,
      selector: #selector(handleSosDidBecomeActive),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
    nc.addObserver(
      self,
      selector: #selector(handleSosAudioInterruption(_:)),
      name: AVAudioSession.interruptionNotification,
      object: nil
    )
  }

  private func endSosBackgroundTaskIfAny() {
    guard sosBackgroundTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(sosBackgroundTask)
    sosBackgroundTask = .invalid
  }

  @objc private func handleSosDidEnterBackground() {
    guard isSosSessionActive else { return }
    configureSosAudioSession()
    guard sosBackgroundTask == .invalid else { return }
    sosBackgroundTask = UIApplication.shared.beginBackgroundTask(withName: "PaladinSosBackground") { [weak self] in
      self?.endSosBackgroundTaskIfAny()
    }
  }

  @objc private func handleSosDidBecomeActive() {
    endSosBackgroundTaskIfAny()
    guard isSosSessionActive else { return }
    configureSosAudioSession()
    DispatchQueue.main.async { [weak self] in
      self?.iosPushChannel?.invokeMethod("onSosAppBecameActive", arguments: nil)
    }
  }

  @objc private func handleSosAudioInterruption(_ notification: Notification) {
    guard isSosSessionActive else { return }
    guard let info = notification.userInfo,
          let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
    if type == .ended {
      configureSosAudioSession()
      DispatchQueue.main.async { [weak self] in
        self?.iosPushChannel?.invokeMethod("onAudioInterruptionEnded", arguments: nil)
      }
    }
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self

    if let remotePayload = launchOptions?[.remoteNotification] as? [AnyHashable: Any] {
      pendingNavigationTarget = resolveNavigationTarget(from: remotePayload)
    }
    if let launchUrl = launchOptions?[.url] as? URL {
      handleIncomingServerUrl(launchUrl, notifyNow: false)
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey : Any] = [:]
  ) -> Bool {
    if extractServerLink(from: url) != nil {
      handleIncomingServerUrl(url, notifyNow: true)
      return true
    }
    return super.application(app, open: url, options: options)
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
      case "consumePendingServerLink":
        let link = self.pendingServerLink
        self.pendingServerLink = nil
        result(link)
      case "clearPendingNavigation":
        self.pendingNavigationTarget = nil
        result(nil)
      case "getAppVersion":
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? ""
        let buildStr = (info?["CFBundleVersion"] as? String) ?? "0"
        let buildNum = Int(buildStr) ?? 0
        result(["version": version, "buildNumber": buildNum])
      case "startSosSession":
        self.isSosSessionActive = true
        self.registerSosLifecycleObserversIfNeeded()
        self.configureSosAudioSession()
        result(true)
      case "stopSosSession":
        self.isSosSessionActive = false
        self.endSosBackgroundTaskIfAny()
        result(true)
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
