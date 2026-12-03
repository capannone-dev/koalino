// Koalino's macOS application delegate: the app stays running when its window is hidden, and
// clicking the Dock icon brings the window back (#223), and the Dock icon's menu offers
// New recording (#228).
import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  /// Hiding the window (the red button) does not quit; ⌘Q does.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  /// A click on the Dock icon shows the hidden window again.
  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
    -> Bool
  {
    if !flag {
      for window in sender.windows {
        if let main = window as? MainFlutterWindow {
          main.showAndActivate()
        }
      }
    }
    return true
  }

  /// The Dock icon's menu: New recording (#228).
  override func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    for window in sender.windows {
      if let main = window as? MainFlutterWindow {
        return main.dockMenu()
      }
    }
    return nil
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
