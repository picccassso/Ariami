import Flutter
import GoogleCast
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      NativeDownloadBridge.shared.register(messenger: controller.binaryMessenger)
      let deviceInfoChannel = FlutterMethodChannel(
        name: "ariami/device_info",
        binaryMessenger: controller.binaryMessenger
      )
      deviceInfoChannel.setMethodCallHandler { call, result in
        if call.method == "getDeviceName" {
          result(UIDevice.current.name)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ application: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    NativeDownloadBridge.shared.handleEventsForBackgroundURLSession(
      identifier: identifier,
      completionHandler: completionHandler
    )
  }

  override func applicationWillTerminate(_ application: UIApplication) {
    let sessionManager = GCKCastContext.sharedInstance().sessionManager
    if sessionManager.hasConnectedSession() {
      sessionManager.currentCastSession?.remoteMediaClient?.stop()
      sessionManager.endSessionAndStopCasting(true)
    }
    super.applicationWillTerminate(application)
  }
}
