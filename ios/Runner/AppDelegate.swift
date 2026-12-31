import AVFoundation
import AVKit
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var channel: FlutterMethodChannel?
  private var pending: Any?
  private var ready = false
  private var enabled = false
  private var tone: AVAudioPlayer?
  private var callWindow: CallPictureInPicture?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LinyuPush") else { return }
    callWindow = CallPictureInPicture(messenger: registrar.messenger())
    let storage = FlutterMethodChannel(name: "chat.linyu.mobile/storage", binaryMessenger: registrar.messenger())
    storage.setMethodCallHandler { call, result in
      guard call.method == "usage" else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .utility).async {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        func bytes(_ root: URL) -> Int64 {
          guard let files = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys)) else { return 0 }
          var size: Int64 = 0
          for case let file as URL in files {
            if let attrs = try? file.resourceValues(forKeys: keys),
                attrs.isRegularFile == true, attrs.isSymbolicLink != true {
              size += Int64(attrs.fileSize ?? 0)
            }
          }
          return size
        }
        let home = NSHomeDirectory()
        let stats = try? fm.attributesOfFileSystem(forPath: home)
        let usage: [String: Int64] = [
          "total": (stats?[.systemSize] as? NSNumber)?.int64Value ?? 0,
          "free": (stats?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0,
          "resources": bytes(Bundle.main.bundleURL),
          "data": bytes(URL(fileURLWithPath: home))
        ]
        DispatchQueue.main.async { result(usage) }
      }
    }
    let display = FlutterMethodChannel(name: "chat.linyu.mobile/display", binaryMessenger: registrar.messenger())
    display.setMethodCallHandler { call, result in
      guard call.method == "keepScreenOn" else {
        result(FlutterMethodNotImplemented)
        return
      }
      UIApplication.shared.isIdleTimerDisabled = (call.arguments as? Bool) == true
      result(nil)
    }
    let policies = FlutterMethodChannel(name: "chat.linyu.mobile/policies", binaryMessenger: registrar.messenger())
    policies.setMethodCallHandler { call, result in
      guard ["terms", "privacy"].contains(call.method),
            let url = URL(string: "https://linyu.chat/\(call.method)") else {
        result(FlutterMethodNotImplemented)
        return
      }
      UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
    }
    let bridge = FlutterMethodChannel(name: "chat.linyu.mobile/background", binaryMessenger: registrar.messenger())
    channel = bridge
    bridge.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      switch call.method {
      case "tone", "ringback":
        let outgoing = call.method == "ringback"
        let kind = outgoing ? "audio" : (call.arguments as? String)
        let name: String
        switch kind {
        case "video": name = "linyu_video"
        case "audio": name = "linyu_call"
        default: name = "linyu_message"
        }
        if outgoing || kind == "audio" || kind == "video" || self.enabled,
            let url = Bundle.main.url(forResource: name, withExtension: "wav") {
          self.tone?.stop()
          self.tone = try? AVAudioPlayer(contentsOf: url)
          self.tone?.numberOfLoops = kind == "audio" || kind == "video" ? -1 : 0
          self.tone?.play()
        }
        result(nil)
      case "silence":
        self.tone?.stop()
        self.tone = nil
        result(nil)
      case "ready":
        self.ready = true
        result(self.pending)
        self.pending = nil
      case "register":
        self.ready = true
        self.enabled = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
          DispatchQueue.main.async {
            if granted && self.enabled {
              UIApplication.shared.registerForRemoteNotifications()
            } else if !granted {
              self.channel?.invokeMethod("failed", arguments: nil)
            }
          }
        }
        result(nil)
      case "stop":
        self.tone?.stop()
        self.tone = nil
        self.pending = nil
        self.enabled = false
        self.ready = false
        UIApplication.shared.unregisterForRemoteNotifications()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        result(UserDefaults.standard.string(forKey: "linyu.apns.token"))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  override func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
    guard enabled else { return }
    let value = deviceToken.map { String(format: "%02x", $0) }.joined()
    UserDefaults.standard.set(value, forKey: "linyu.apns.token")
    channel?.invokeMethod("token", arguments: value)
  }

  override func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
    channel?.invokeMethod("failed", arguments: nil)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    if let peer = info["peer"] as? String {
      let target: Any
      if let recipient = info["recipient"] as? String {
        target = ["peer": peer, "recipient": recipient]
      } else {
        target = peer
      }
      if ready { channel?.invokeMethod("open", arguments: target) } else { pending = target }
    }
    completionHandler()
  }
}

// iOS controls cross-app video presentation. In-app minimization stays in Flutter.
private final class CallPictureInPicture: NSObject, AVPictureInPictureControllerDelegate {
  private let messenger: FlutterBinaryMessenger
  private let channel: FlutterMethodChannel
  private var controller: AVPictureInPictureController?
  private var renderer: FlutterRTCVideoPlatformViewController?
  private var currentTrack: String?

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    channel = FlutterMethodChannel(name: "chat.linyu.mobile/callWindow", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "configure" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let data = call.arguments as? [String: Any]
      self?.update(track: data?["remote"] as? String)
      result("hidden")
    }
  }

  private func update(track: String?) {
    guard track != currentTrack else { return }
    renderer?.dispose()
    renderer?.view().removeFromSuperview()
    renderer = nil
    currentTrack = nil
    controller?.stopPictureInPicture()
    controller?.delegate = nil
    controller = nil
    guard let track, AVPictureInPictureController.isPictureInPictureSupported(),
          let source = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController?.view,
          let sink = LinyuCallRenderer(messenger, track) else { return }
    let content = AVPictureInPictureVideoCallViewController()
    content.preferredContentSize = CGSize(width: 240, height: 360)
    let view = sink.view()
    view.frame = content.view.bounds
    view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    content.view.addSubview(view)
    let pip = AVPictureInPictureController(contentSource: .init(
      activeVideoCallSourceView: source, contentViewController: content))
    pip.canStartPictureInPictureAutomaticallyFromInline = true
    pip.delegate = self
    controller = pip
    renderer = sink
    currentTrack = track
  }

  func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
      restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
    channel.invokeMethod("restore", arguments: nil)
    completionHandler(true)
  }
}
