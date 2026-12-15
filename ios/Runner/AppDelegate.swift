import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let updaterChannel = FlutterMethodChannel(
      name: "site.pigoc.redmineField/app_updater",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    updaterChannel.setMethodCallHandler { call, result in
      if call.method == "openUrl",
         let args = call.arguments as? [String: Any],
         let urlString = args["url"] as? String,
         let url = URL(string: urlString) {
        DispatchQueue.main.async {
          UIApplication.shared.open(url, options: [:]) { success in
            result(success)
          }
        }
      } else if call.method == "openUrl" {
        result(false)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
