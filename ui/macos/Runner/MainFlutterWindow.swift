// Koalino's macOS main window (#223): remembers its frame between runs, keeps a minimum size,
// and answers the `koalino/desktop` channel (minimise, show, background colour). The red close
// button hides the window instead of quitting, as macOS apps do; the Dock icon brings it back
// (AppDelegate.swift), and ⌘Q quits after Dart's quit-while-recording check.
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  /// The `koalino/desktop` channel, for the window's lifetime.
  private var desktopChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    // Minimum and default size in points, matching the Linux and Windows runners.
    self.contentMinSize = NSSize(width: 720, height: 520)
    // Restores last run's frame; on a first run, a comfortable size in the middle.
    if !self.setFrameUsingName("KoalinoMainWindow") {
      if let visible = self.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
        let width = min(1280, visible.width * 0.9)
        let height = min(820, visible.height * 0.9)
        self.setFrame(
          NSRect(
            x: visible.midX - width / 2, y: visible.midY - height / 2, width: width,
            height: height), display: true)
      }
    }
    self.setFrameAutosaveName("KoalinoMainWindow")
    self.delegate = self

    RegisterGeneratedPlugins(registry: flutterViewController)
    registerDesktopChannel(flutterViewController)

    super.awakeFromNib()
  }

  /// Sets up the `koalino/desktop` channel (see lib/infrastructure/desktop_window_bridge.dart).
  ///
  /// Side effects: Answers Dart's calls for as long as the window exists.
  private func registerDesktopChannel(_ controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "koalino/desktop", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "ready":
        // macOS passes no launch commands yet; the Dock menu will (#226).
        result([String]())
      case "minimize":
        self.miniaturize(nil)
        result(nil)
      case "show":
        self.showAndActivate()
        result(nil)
      case "setBackgroundColor":
        if let argb = call.arguments as? Int {
          self.backgroundColor = NSColor(
            srgbRed: CGFloat((argb >> 16) & 0xFF) / 255,
            green: CGFloat((argb >> 8) & 0xFF) / 255,
            blue: CGFloat(argb & 0xFF) / 255,
            alpha: 1)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    desktopChannel = channel
  }

  /// Brings the window back and makes Koalino the active app.
  func showAndActivate() {
    if self.isMiniaturized {
      self.deminiaturize(nil)
    }
    self.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  /// The red button hides the window; Koalino keeps running (and recording) in the Dock.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    self.orderOut(nil)
    return false
  }
}
