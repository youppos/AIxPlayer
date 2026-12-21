import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var localMediaChannel: FlutterMethodChannel?
  private var privacyChannel: FlutterMethodChannel?
  private var initialBrightness: CGFloat?
  private var secureScreenEnabled = false
  private var privacyOverlayView: UIVisualEffectView?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleWillResignActive),
      name: UIApplication.willResignActiveNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleDidBecomeActive),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    let mediaChannel = FlutterMethodChannel(
      name: "dev.aixplayer.app/local_media",
      binaryMessenger: messenger
    )
    mediaChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "getScreenBrightness":
        DispatchQueue.main.async {
          result(Double(UIScreen.main.brightness))
        }
      case "setScreenBrightness":
        let args = call.arguments as? [String: Any]
        let brightness = (args?["brightness"] as? NSNumber)?.doubleValue ?? -1.0
        DispatchQueue.main.async {
          if self.initialBrightness == nil {
            self.initialBrightness = UIScreen.main.brightness
          }
          if brightness < 0 {
            if let restored = self.initialBrightness {
              UIScreen.main.brightness = restored
            }
          } else {
            let clamped = max(0.0, min(1.0, brightness))
            UIScreen.main.brightness = CGFloat(clamped)
          }
          result(true)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.localMediaChannel = mediaChannel

    let privChannel = FlutterMethodChannel(
      name: "dev.aixplayer.app/privacy",
      binaryMessenger: messenger
    )
    privChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "setSecureScreen":
        let args = call.arguments as? [String: Any]
        self.secureScreenEnabled = (args?["enabled"] as? Bool) ?? false
        if !self.secureScreenEnabled {
          DispatchQueue.main.async {
            self.removePrivacyOverlay()
          }
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.privacyChannel = privChannel
  }

  @objc private func handleWillResignActive() {
    guard secureScreenEnabled else { return }
    DispatchQueue.main.async {
      self.showPrivacyOverlay()
    }
  }

  @objc private func handleDidBecomeActive() {
    DispatchQueue.main.async {
      self.removePrivacyOverlay()
    }
  }

  private func activeKeyWindow() -> UIWindow? {
    return UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
  }

  private func showPrivacyOverlay() {
    guard privacyOverlayView == nil, let window = activeKeyWindow() else { return }
    let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterialDark))
    blur.frame = window.bounds
    blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(blur)
    privacyOverlayView = blur
  }

  private func removePrivacyOverlay() {
    privacyOverlayView?.removeFromSuperview()
    privacyOverlayView = nil
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }
}
