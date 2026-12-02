import UIKit
import Flutter
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    do {
      try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    } catch {
      NSLog("Unable to configure the playback audio session: %@", error.localizedDescription)
    }

    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      let utils = FlutterMethodChannel(
        name: "animestream.app/utils",
        binaryMessenger: controller.binaryMessenger
      )
      utils.setMethodCallHandler { call, result in
        switch call.method {
        case "setAppIcon":
          guard UIApplication.shared.supportsAlternateIcons else {
            result(false)
            return
          }
          let arguments = call.arguments as? [String: Any]
          let name = arguments?["name"] as? String
          UIApplication.shared.setAlternateIconName(name) { error in
            DispatchQueue.main.async { result(error == nil) }
          }
        case "moveToBackground":
          DispatchQueue.main.async {
            UIApplication.shared.perform(NSSelectorFromString("suspend"))
            result(nil)
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
