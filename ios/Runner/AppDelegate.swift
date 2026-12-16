import Flutter
import UIKit
import Fnp2p

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var p2pChannel: FlutterMethodChannel?
  private let p2pStarts = DispatchQueue(label: "com.feiniu.music.p2p.start")
  private var p2pGeneration = 0
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(name: "com.feiniu.music/p2p", binaryMessenger: controller.binaryMessenger)
      p2pChannel = channel
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else { result(FlutterError(code: "P2P_STOPPED", message: "App stopped", details: nil)); return }
        switch call.method {
        case "isSupported": result(true)
        case "start":
          guard let args = call.arguments as? [String: Any], let fnId = args["fnId"] as? String else {
            result(FlutterError(code: "P2P_ARGUMENT", message: "FNID is required", details: nil)); return
          }
          self.p2pGeneration += 1
          let generation = self.p2pGeneration
          self.p2pStarts.async {
            let active = DispatchQueue.main.sync { generation == self.p2pGeneration }
            guard active else { DispatchQueue.main.async { result(FlutterError(code: "P2P_CANCELLED", message: "P2P cancelled", details: nil)) }; return }
            let allowLanAccess = (args["allowLanAccess"] as? Bool) ?? false
            let listenAddress = allowLanAccess ? "0.0.0.0" : "127.0.0.1"
            let value = FnP2pMobileStartWithListenAddress(fnId, listenAddress)
            DispatchQueue.main.async {
              if generation == self.p2pGeneration { result(value) }
              else { result(FlutterError(code: "P2P_CANCELLED", message: "P2P cancelled", details: nil)) }
            }
          }
        case "status":
          DispatchQueue.global().async { let value = FnP2pMobileStatus(); DispatchQueue.main.async { result(value) } }
        case "stop":
          self.p2pGeneration += 1
          DispatchQueue.global().async { FnP2pMobileStop(); DispatchQueue.main.async { result(nil) } }
        default: result(FlutterMethodNotImplemented)
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
