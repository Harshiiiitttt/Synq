import Flutter
import QuickLookThumbnailing
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var linkChannel: FlutterMethodChannel?
  private var initialLink: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let url = launchOptions?[.url] as? URL {
      initialLink = url.absoluteString
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if let channel = linkChannel {
      channel.invokeMethod("openLink", arguments: url.absoluteString)
    } else {
      initialLink = url.absoluteString
    }
    return true
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    let sharing = FlutterMethodChannel(name: "synq/sharing", binaryMessenger: messenger)
    sharing.setMethodCallHandler { call, result in
      if call.method == "fileThumbnail",
         let args = call.arguments as? [String: String],
         let path = args["path"], let ext = args["extension"],
         ext.range(of: "^[a-z0-9]{1,8}$", options: .regularExpression) != nil {
        // Incoming files are stored by ID. Give Quick Look an extension
        // without copying a potentially large file.
        let url = FileManager.default.temporaryDirectory
          .appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
        do {
          try FileManager.default.linkItem(at: URL(fileURLWithPath: path), to: url)
        } catch {
          result(nil)
          return
        }
        let request = QLThumbnailGenerator.Request(
          fileAt: url, size: CGSize(width: 640, height: 640), scale: 1,
          representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { thumbnail, _ in
          try? FileManager.default.removeItem(at: url)
          let bytes = thumbnail?.uiImage.jpegData(compressionQuality: 0.88)
          DispatchQueue.main.async {
            result(bytes.map { FlutterStandardTypedData(bytes: $0) })
          }
        }
      } else if call.method == "shareLink", let link = call.arguments as? String {
        guard var presenter = UIApplication.shared.connectedScenes
          .compactMap({ $0 as? UIWindowScene })
          .flatMap({ $0.windows })
          .first(where: { $0.isKeyWindow })?.rootViewController else {
          result(FlutterError(code: "share_link", message: "No active window", details: nil))
          return
        }
        while let top = presenter.presentedViewController { presenter = top }
        let share = UIActivityViewController(activityItems: [link], applicationActivities: nil)
        if let popover = share.popoverPresentationController {
          let bounds = presenter.view.bounds
          popover.sourceView = presenter.view
          popover.sourceRect = CGRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1)
          popover.permittedArrowDirections = []
        }
        presenter.present(share, animated: true)
        result(nil)
      } else if call.method == "deviceName" {
        result(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")
      } else if call.method == "storageDir" {
        if let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
          try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
          result(dir.path)
        } else {
          result(nil)
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    let links = FlutterMethodChannel(name: "synq/links", binaryMessenger: messenger)
    links.setMethodCallHandler { [weak self] call, result in
      if call.method == "initialLink" {
        result(self?.initialLink)
        self?.initialLink = nil
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    linkChannel = links
  }
}
