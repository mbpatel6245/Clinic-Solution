import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    hideContentInAppSwitcher()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// iOS photographs the app for the app switcher when it leaves the screen,
  /// and stores that picture. Patient details must not be in it, so a plain
  /// cover is shown until the app returns.
  private var covers: [UIView] = []

  private func hideContentInAppSwitcher() {
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(coverContent),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
    center.addObserver(
      self, selector: #selector(uncoverContent),
      name: UIApplication.willEnterForegroundNotification, object: nil)
  }

  @objc private func coverContent() {
    uncoverContent()
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
    covers = windows.map { window in
      let cover = UIView(frame: window.bounds)
      cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      cover.backgroundColor = .systemBackground
      window.addSubview(cover)
      return cover
    }
  }

  @objc private func uncoverContent() {
    covers.forEach { $0.removeFromSuperview() }
    covers = []
  }
}
