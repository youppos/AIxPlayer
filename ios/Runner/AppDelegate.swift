import AVFoundation
import Flutter
import Photos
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
      case "requestVideoPermission":
        self.handleRequestVideoPermission(result: result)
      case "queryMediaStoreVideos":
        DispatchQueue.global(qos: .userInitiated).async {
          let items = self.queryPhotoLibraryVideos()
          DispatchQueue.main.async {
            result(items)
          }
        }
      case "resolvePhotoAssetUrl":
        let args = call.arguments as? [String: Any]
        let uri = (args?["uri"] as? String) ?? ""
        self.resolvePhotoAssetUrl(uri: uri, result: result)
      case "checkPhotoAssetStatus":
        let args = call.arguments as? [String: Any]
        let uri = (args?["uri"] as? String) ?? ""
        result(self.checkPhotoAssetStatus(uri: uri))
      case "saveVideoToPhotos":
        let args = call.arguments as? [String: Any]
        let tempPath = (args?["tempPath"] as? String) ?? ""
        self.saveVideoToPhotos(tempPath: tempPath, result: result)
      case "setFolderHiddenFromGallery":
        result([
          "ok": false,
          "errorCode": "IOS_GALLERY_LOCK_UNSUPPORTED",
          "message": "iOS 暂不支持通过 .nomedia 隐藏系统相册，请在「设置」开启应用隐私锁 (Face ID)",
        ])
      case "extractLocalThumbnail":
        let args = call.arguments as? [String: Any]
        let videoPath = (args?["videoPath"] as? String) ?? ""
        let outputPath = (args?["outputPath"] as? String) ?? ""
        DispatchQueue.global(qos: .utility).async {
          let ok = self.extractThumbnail(videoPath: videoPath, outputPath: outputPath)
          DispatchQueue.main.async {
            result(ok)
          }
        }
      case "deleteMediaItems":
        let args = call.arguments as? [String: Any]
        let paths = (args?["paths"] as? [String]) ?? []
        self.deletePhotoAssets(paths: paths, result: result)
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

  private func handleRequestVideoPermission(result: @escaping FlutterResult) {
    let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    if current == .authorized || current == .limited {
      result(true)
      return
    }
    if current == .denied || current == .restricted {
      result(false)
      return
    }
    PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
      DispatchQueue.main.async {
        result(status == .authorized || status == .limited)
      }
    }
  }

  private func queryPhotoLibraryVideos() -> [[String: Any]] {
    let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    guard status == .authorized || status == .limited else {
      return []
    }
    let options = PHFetchOptions()
    options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
    let assets = PHAsset.fetchAssets(with: .video, options: options)
    var items: [[String: Any]] = []
    items.reserveCapacity(assets.count)

    assets.enumerateObjects { asset, _, _ in
      let resources = PHAssetResource.assetResources(for: asset)
      let primary = resources.first(where: { $0.type == .video }) ?? resources.first
      let filename = primary?.originalFilename ?? "Video_\(asset.localIdentifier.prefix(8)).mp4"
      let title = (filename as NSString).deletingPathExtension
      let sizeBytes = (primary?.value(forKey: "fileSize") as? Int64) ?? 0
      let durationMs = Int(asset.duration * 1000.0)
      let date = asset.modificationDate ?? asset.creationDate ?? Date()
      let updatedAtMs = Int(date.timeIntervalSince1970 * 1000.0)

      items.append([
        "uri": "phasset://\(asset.localIdentifier)",
        "relativePath": "相册/\(filename)",
        "title": title.isEmpty ? filename : title,
        "sizeBytes": sizeBytes,
        "durationMs": durationMs,
        "updatedAtMs": updatedAtMs,
      ])
    }
    return items
  }

  private func resolvePhotoAssetUrl(uri: String, result: @escaping FlutterResult) {
    let prefix = "phasset://"
    guard uri.hasPrefix(prefix) else {
      result(nil)
      return
    }
    let localId = String(uri.dropFirst(prefix.count))
    guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil).firstObject else {
      result(nil)
      return
    }
    let options = PHVideoRequestOptions()
    options.isNetworkAccessAllowed = true
    options.deliveryMode = .highQualityFormat
    options.version = .current

    PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
      DispatchQueue.main.async {
        if let urlAsset = avAsset as? AVURLAsset {
          result(urlAsset.url.path)
        } else {
          result(nil)
        }
      }
    }
  }

  private func checkPhotoAssetStatus(uri: String) -> String {
    let prefix = "phasset://"
    guard uri.hasPrefix(prefix) else { return "unknown" }
    let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    guard status == .authorized else {
      // Under .limited, .denied, or .notDetermined we cannot conclude deletion.
      return "unknown"
    }
    let localId = String(uri.dropFirst(prefix.count))
    let assets = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil)
    return assets.count > 0 ? "exists" : "missing"
  }

  private func saveVideoToPhotos(tempPath: String, result: @escaping FlutterResult) {
    guard !tempPath.isEmpty, FileManager.default.fileExists(atPath: tempPath) else {
      result([
        "saved": false,
        "readable": false,
        "error": "源文件不存在",
      ])
      return
    }
    let fileUrl = URL(fileURLWithPath: tempPath)

    func performSave(currentStatus: PHAuthorizationStatus) {
      guard currentStatus == .authorized || currentStatus == .limited || currentStatus == .addOnly else {
        DispatchQueue.main.async {
          result([
            "saved": false,
            "readable": false,
            "error": "未授权访问系统相册",
          ])
        }
        return
      }
      var placeholderId: String?
      PHPhotoLibrary.shared().performChanges({
        let req = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileUrl)
        placeholderId = req?.placeholderForCreatedAsset?.localIdentifier
      }) { success, error in
        guard success, let localId = placeholderId, !localId.isEmpty else {
          DispatchQueue.main.async {
            result([
              "saved": false,
              "readable": false,
              "error": error?.localizedDescription ?? "写入系统相册失败",
            ])
          }
          return
        }
        let fullStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard fullStatus == .authorized || fullStatus == .limited else {
          DispatchQueue.main.async {
            result([
              "saved": true,
              "readable": false,
              "uri": "phasset://\(localId)",
            ])
          }
          return
        }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil).firstObject else {
          DispatchQueue.main.async {
            result([
              "saved": true,
              "readable": false,
              "uri": "phasset://\(localId)",
            ])
          }
          return
        }
        let opts = PHVideoRequestOptions()
        opts.isNetworkAccessAllowed = false
        opts.deliveryMode = .fastFormat
        PHImageManager.default().requestAVAsset(forVideo: asset, options: opts) { avAsset, _, _ in
          let readable = (avAsset as? AVURLAsset) != nil
          DispatchQueue.main.async {
            result([
              "saved": true,
              "readable": readable,
              "uri": "phasset://\(localId)",
            ])
          }
        }
      }
    }

    let rwStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    if rwStatus == .notDetermined {
      PHPhotoLibrary.requestAuthorization(for: .readWrite) { newStatus in
        if newStatus == .authorized || newStatus == .limited {
          performSave(currentStatus: newStatus)
        } else {
          let addStatus = PHPhotoLibrary.authorizationStatus(for: .addOnly)
          performSave(currentStatus: addStatus)
        }
      }
      return
    }
    if rwStatus == .authorized || rwStatus == .limited {
      performSave(currentStatus: rwStatus)
      return
    }
    let addStatus = PHPhotoLibrary.authorizationStatus(for: .addOnly)
    if addStatus == .notDetermined {
      PHPhotoLibrary.requestAuthorization(for: .addOnly) { newAddStatus in
        performSave(currentStatus: newAddStatus)
      }
    } else {
      performSave(currentStatus: addStatus)
    }
  }

  private func extractThumbnail(videoPath: String, outputPath: String) -> Bool {
    guard !videoPath.isEmpty, !outputPath.isEmpty else { return false }
    let outUrl = URL(fileURLWithPath: outputPath)
    try? FileManager.default.createDirectory(
      at: outUrl.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )

    let prefix = "phasset://"
    if videoPath.hasPrefix(prefix) {
      let localId = String(videoPath.dropFirst(prefix.count))
      guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil).firstObject else {
        return false
      }
      let semaphore = DispatchSemaphore(value: 0)
      var imageResult: UIImage?
      let options = PHImageRequestOptions()
      options.isSynchronous = false
      options.isNetworkAccessAllowed = true
      options.deliveryMode = .highQualityFormat
      options.resizeMode = .fast

      PHImageManager.default().requestImage(
        for: asset,
        targetSize: CGSize(width: 480, height: 480),
        contentMode: .aspectFill,
        options: options
      ) { image, _ in
        imageResult = image
        semaphore.signal()
      }
      _ = semaphore.wait(timeout: .now() + 8)
      guard let image = imageResult, let data = image.jpegData(compressionQuality: 0.82) else {
        return false
      }
      do {
        try data.write(to: outUrl, options: .atomic)
        return true
      } catch {
        return false
      }
    }

    let videoUrl = videoPath.hasPrefix("file://")
      ? (URL(string: videoPath) ?? URL(fileURLWithPath: videoPath))
      : URL(fileURLWithPath: videoPath)
    let asset = AVURLAsset(url: videoUrl)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 480, height: 480)
    let time = CMTime(seconds: 1.0, preferredTimescale: 600)
    do {
      let cgImage = try generator.copyCGImage(at: time, actualTime: nil)
      let uiImage = UIImage(cgImage: cgImage)
      guard let data = uiImage.jpegData(compressionQuality: 0.82) else { return false }
      try data.write(to: outUrl, options: .atomic)
      return true
    } catch {
      return false
    }
  }

  private func deletePhotoAssets(paths: [String], result: @escaping FlutterResult) {
    let prefix = "phasset://"
    let ids = paths
      .filter { $0.hasPrefix(prefix) }
      .map { String($0.dropFirst(prefix.count)) }
    if ids.isEmpty {
      result(nil)
      return
    }
    let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
    if assets.count == 0 {
      result(true)
      return
    }
    PHPhotoLibrary.shared().performChanges({
      PHAssetChangeRequest.deleteAssets(assets)
    }) { success, _ in
      DispatchQueue.main.async {
        result(success)
      }
    }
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
