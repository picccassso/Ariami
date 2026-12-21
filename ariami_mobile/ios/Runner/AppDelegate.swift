import Flutter
import GoogleCast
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
    let messenger = engineBridge.applicationRegistrar.messenger()
    NativeDownloadBridge.shared.register(messenger: messenger)
    let deviceInfoChannel = FlutterMethodChannel(
      name: "ariami/device_info",
      binaryMessenger: messenger
    )
    deviceInfoChannel.setMethodCallHandler { call, result in
      if call.method == "getDeviceName" {
        result(UIDevice.current.name)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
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
    if GCKCastContext.isSharedInstanceInitialized() {
      let sessionManager = GCKCastContext.sharedInstance().sessionManager
      if sessionManager.hasConnectedSession() {
        sessionManager.currentCastSession?.remoteMediaClient?.stop()
        sessionManager.endSessionAndStopCasting(true)
      }
    }
    super.applicationWillTerminate(application)
  }
}
