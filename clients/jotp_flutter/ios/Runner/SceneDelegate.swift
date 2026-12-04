import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private var toolbar: IphoneToolbar?

  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    guard let window, let flutter = window.rootViewController as? FlutterViewController else {
      return
    }
    window.rootViewController = UINavigationController(rootViewController: flutter)
    toolbar = IphoneToolbar(controller: flutter)
  }
}

private final class IphoneToolbar {
  private weak var controller: FlutterViewController?
  private let channel: FlutterMethodChannel
  private let layoutView = ReservedRegionView()

  init(controller: FlutterViewController) {
    self.controller = controller
    channel = FlutterMethodChannel(name: "jotp/iphone", binaryMessenger: controller.binaryMessenger)
    controller.navigationItem.title = "JOTP"
    controller.navigationItem.largeTitleDisplayMode = .never
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "layout":
        result(self.layoutView.geometry())
      case "toolbar":
        if let state = call.arguments as? [String: Bool] { self.updateToolbar(state) }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    layoutView.onChange = { [weak self] geometry in
      self?.channel.invokeMethod("layoutChanged", arguments: geometry)
    }
    layoutView.frame = controller.view.bounds
    layoutView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    layoutView.isUserInteractionEnabled = false
    layoutView.accessibilityElementsHidden = true
    controller.view.addSubview(layoutView)
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  private func updateToolbar(_ state: [String: Bool]) {
    guard let item = controller?.navigationItem else { return }
    let ready = state["ready"] == true
    let visible = state["visible"] == true
    let enabled = ready && visible && state["busy"] != true
    let back = state["back"] == true

    item.leftBarButtonItem = back
      ? button("账户", icon: "chevron.backward", action: "back", enabled: visible)
      : nil
    var actions = [
      button("添加账户", icon: "plus", action: "add", enabled: enabled),
      button("同步设置", icon: "gearshape", action: "settings", enabled: enabled),
    ]
    if state["connected"] == true {
      actions.append(button("立即同步", icon: "arrow.clockwise", action: "sync", enabled: enabled))
    }
    item.rightBarButtonItems = actions
  }

  private func button(
    _ title: String, icon: String, action: String, enabled: Bool
  ) -> UIBarButtonItem {
    let handler = UIAction(title: title) { [weak self] _ in
      self?.channel.invokeMethod("action", arguments: action)
    }
    let item = UIBarButtonItem(image: UIImage(systemName: icon), primaryAction: handler)
    item.accessibilityLabel = title
    item.isEnabled = enabled
    return item
  }
}

private final class ReservedRegionView: UIView {
  var onChange: (([String: Any]) -> Void)?
  private var published = NSDictionary()

  override func layoutSubviews() {
    super.layoutSubviews()
    publishGeometry()
  }

  override func safeAreaInsetsDidChange() {
    super.safeAreaInsetsDidChange()
    publishGeometry()
  }

  @available(iOS 26.0, *)
  override func updateProperties() {
    super.updateProperties()
    publishGeometry()
  }

  func geometry() -> [String: Any] {
    var regions: [[Double]] = []
    if #available(iOS 27.1, *) {
      regions = reservedRegions(kind: .division).map { region in
        let frame = region.frame
        return [frame.minX, frame.minY, frame.maxX, frame.maxY]
      }
    }
    return [
      "regularWidth": traitCollection.horizontalSizeClass == .regular,
      "divisions": regions,
    ]
  }

  private func publishGeometry() {
    let geometry = geometry()
    let current = NSDictionary(dictionary: geometry)
    guard current != published else { return }
    published = current
    onChange?(geometry)
  }
}
