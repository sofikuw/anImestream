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
      let icons = FlutterMethodChannel(
        name: "animestream.app/utils",
        binaryMessenger: controller.binaryMessenger
      )
      icons.setMethodCallHandler { call, result in
        guard call.method == "setAppIcon" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard UIApplication.shared.supportsAlternateIcons else {
          result(false)
          return
        }
        // nil is the primary icon; AppIconLight is the alternate asset set.
        let arguments = call.arguments as? [String: Any]
        let name = arguments?["name"] as? String
        UIApplication.shared.setAlternateIconName(name) { error in
          DispatchQueue.main.async { result(error == nil) }
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
