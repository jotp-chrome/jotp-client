import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSToolbarDelegate, NSToolbarItemValidation {
  private static let back = NSToolbarItem.Identifier("back")
  private static let add = NSToolbarItem.Identifier("add")
  private static let sync = NSToolbarItem.Identifier("sync")
  private static let settings = NSToolbarItem.Identifier("settings")
  private var channel: FlutterMethodChannel?
  private var toolbarState: [String: Bool] = [:]

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()

    let toolbar = NSToolbar(identifier: "JOTP")
    toolbar.delegate = self
    toolbar.displayMode = .iconOnly
    toolbarStyle = .unified
    self.toolbar = toolbar
    contentMinSize = NSSize(width: 420, height: 340)

    let channel = FlutterMethodChannel(
      name: "jotp/macos", binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "layout":
        result([String: Any]())
      case "toolbar":
        if let state = call.arguments as? [String: Bool] {
          self?.applyToolbarState(state)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  private var visibleItems: [NSToolbarItem.Identifier] {
    var items: [NSToolbarItem.Identifier] = []
    if toolbarState["back"] == true { items.append(Self.back) }
    items += [.flexibleSpace, Self.add]
    if toolbarState["connected"] == true { items.append(Self.sync) }
    items.append(Self.settings)
    return items
  }

  private func applyToolbarState(_ state: [String: Bool]) {
    toolbarState = state
    guard let toolbar else { return }
    let desired = visibleItems
    if toolbar.items.map(\.itemIdentifier) != desired {
      for index in toolbar.items.indices.reversed() { toolbar.removeItem(at: index) }
      for (index, identifier) in desired.enumerated() {
        toolbar.insertItem(withItemIdentifier: identifier, at: index)
      }
    }
    toolbar.validateVisibleItems()
  }

  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    visibleItems
  }

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [Self.back, .flexibleSpace, Self.add, Self.sync, Self.settings]
  }

  func toolbar(
    _ toolbar: NSToolbar,
    itemForItemIdentifier identifier: NSToolbarItem.Identifier,
    willBeInsertedIntoToolbar flag: Bool
  ) -> NSToolbarItem? {
    let title: String
    let symbol: String
    switch identifier {
    case Self.back: (title, symbol) = ("返回账户", "chevron.backward")
    case Self.add: (title, symbol) = ("添加账户", "plus")
    case Self.sync: (title, symbol) = ("立即同步", "arrow.clockwise")
    case Self.settings: (title, symbol) = ("同步设置", "gearshape")
    default: return nil
    }
    let item = NSToolbarItem(itemIdentifier: identifier)
    item.label = title
    item.paletteLabel = title
    item.toolTip = title
    item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
    item.target = self
    item.action = #selector(toolbarAction(_:))
    return item
  }

  func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
    toolbarState["visible"] == true &&
      (item.itemIdentifier == Self.back ||
        (toolbarState["ready"] == true && toolbarState["busy"] != true))
  }

  @objc private func toolbarAction(_ item: NSToolbarItem) {
    channel?.invokeMethod("action", arguments: item.itemIdentifier.rawValue)
  }
}
