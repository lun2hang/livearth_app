import Flutter
import UIKit
import GoogleMaps

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  // 兼容 FlutterSceneDelegate (UIScene) 与依赖 AppDelegate.window 的第三方插件 (如 flutter_stripe PaymentSheet)
  override var window: UIWindow? {
    get {
      if let existing = super.window {
        return existing
      }
      let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      return scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
        ?? scenes.flatMap { $0.windows }.first
    }
    set {
      super.window = newValue
    }
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GMSServices.provideAPIKey("AIzaSyCNMKAegs37qzAcMuXZ0bxQ-rBrsBQicN8")
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}

/// 禁用 FlutterViewController 重复挂载 LaunchScreen 覆盖层：
/// 避免 iOS 从挂起/重启快照恢复时出现「首屏快照 -> LaunchScreen 背景图 -> 首屏」的三段闪烁；
/// 冷启动时由系统原生展示 LaunchScreen，随后通过暖米白底色无缝过渡到首帧。
@objc class MainFlutterViewController: FlutterViewController {
  override func loadDefaultSplashScreenView() -> Bool {
    return false
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    self.splashScreenView = nil
    self.view.backgroundColor = UIColor(
      red: 247.0 / 255.0,
      green: 246.0 / 255.0,
      blue: 242.0 / 255.0,
      alpha: 1.0
    )
  }
}
