// Koalino's macOS main window (#223): remembers its frame between runs, keeps a minimum size,
// and answers the `koalino/desktop` channel (minimise, show, background colour, and since #226
// the menu bar item and keeping the Mac awake while recording; since #228 the system accent
// colour, a title bar in the app's own colour, and the Dock menu's New recording). The red close
// button hides the window instead of quitting, as macOS apps do; the Dock icon brings it back
// (AppDelegate.swift), and ⌘Q quits after Dart's quit-while-recording check.
import Cocoa
import FlutterMacOS
import IOKit.pwr_mgt

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  /// The `koalino/desktop` channel, for the window's lifetime.
  private var desktopChannel: FlutterMethodChannel?

  /// Koalino's item in the menu bar (#226), created on Dart's first `setTray`.
  private var statusItem: NSStatusItem?

  /// The power assertion keeping the Mac awake while recording (#226), or 0.
  private var sleepAssertion: IOPMAssertionID = 0

  /// The Dock menu's "New recording" label, in the app's language (#228).
  private var newRecordingLabel = "New recording"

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
    // The title bar takes the window's background, which Dart sets to the app's surface (#228),
    // so the bar and the app read as one piece.
    self.titlebarAppearsTransparent = true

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
      case "setTray":
        if let arguments = call.arguments as? [String: Any] {
          self.updateStatusItem(arguments)
        }
        result(nil)
      case "trayHost":
        // The menu bar is always there.
        result(true)
      case "inhibitSleep":
        self.inhibitSleep(call.arguments as? Bool ?? false)
        result(nil)
      case "systemAccent":
        // The accent the owner picked in System Settings → Appearance (#228).
        if let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) {
          let red = Int((accent.redComponent * 255).rounded())
          let green = Int((accent.greenComponent * 255).rounded())
          let blue = Int((accent.blueComponent * 255).rounded())
          result(0xFF00_0000 | (red << 16) | (green << 8) | blue)
        } else {
          result(nil)
        }
      case "setLauncherActions":
        if let labels = call.arguments as? [String: String], let label = labels["record"] {
          self.newRecordingLabel = label
        }
        result(nil)
      case "setBackgroundColor":
        if let argb = call.arguments as? Int {
          let red = CGFloat((argb >> 16) & 0xFF) / 255
          let green = CGFloat((argb >> 8) & 0xFF) / 255
          let blue = CGFloat(argb & 0xFF) / 255
          self.backgroundColor = NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
          // The title bar's controls follow the app's light or dark theme, which the owner may
          // set apart from the Mac's (#230).
          let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
          self.appearance = NSAppearance(named: luminance < 0.5 ? .darkAqua : .aqua)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    desktopChannel = channel
  }

  /// Shows or updates the menu bar item from Dart's `setTray` arguments (#226): the state
  /// ("idle", "recording", "paused" or "stopping"), the tooltip and the menu's labels.
  ///
  /// Side effects: Creates the item on first use and rebuilds its menu.
  private func updateStatusItem(_ arguments: [String: Any]) {
    let state = arguments["state"] as? String ?? "idle"
    let tooltip = arguments["tooltip"] as? String ?? "Koalino"
    let labels = arguments["labels"] as? [String: String] ?? [:]
    let item = statusItem ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    statusItem = item
    if let button = item.button {
      let symbol: String
      switch state {
      case "recording": symbol = "record.circle.fill"
      case "paused": symbol = "pause.circle"
      default: symbol = "waveform"
      }
      if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) {
        // A template image follows the menu bar's colours; the recording dot stays red.
        image.isTemplate = state != "recording"
        button.image = image
        button.contentTintColor = state == "recording" ? .systemRed : nil
        button.title = ""
      } else {
        button.title = state == "recording" ? "●" : "K"
      }
      button.toolTip = tooltip
    }
    let menu = NSMenu()
    func add(_ key: String, _ command: String) {
      let entry = NSMenuItem(
        title: labels[key] ?? key, action: #selector(statusMenuChosen(_:)), keyEquivalent: "")
      entry.target = self
      entry.representedObject = command
      menu.addItem(entry)
    }
    add("open", "show")
    menu.addItem(.separator())
    switch state {
    case "recording":
      add("pause", "pauseOrResume")
      add("stop", "stop")
      add("mark", "mark")
      menu.addItem(.separator())
    case "paused":
      add("resume", "pauseOrResume")
      add("stop", "stop")
      menu.addItem(.separator())
    case "idle":
      add("record", "record")
      menu.addItem(.separator())
    default:
      break
    }
    add("quit", "quit")
    item.menu = menu
  }

  /// Carries out a menu bar item: Open and New recording show the window first.
  /// The Dock icon's menu (#228): New recording, in the app's language.
  ///
  /// Outputs: A menu whose item sends the `record` command. Side effects: None.
  func dockMenu() -> NSMenu {
    let menu = NSMenu()
    let entry = NSMenuItem(
      title: newRecordingLabel, action: #selector(statusMenuChosen(_:)), keyEquivalent: "")
    entry.target = self
    entry.representedObject = "record"
    menu.addItem(entry)
    return menu
  }

  @objc private func statusMenuChosen(_ sender: NSMenuItem) {
    guard let command = sender.representedObject as? String else { return }
    if command == "show" || command == "record" || command == "quit" {
      showAndActivate()
    }
    desktopChannel?.invokeMethod("command", arguments: command)
  }

  /// Keeps the Mac from sleeping while `inhibit` (a recording) (#226).
  ///
  /// Side effects: Creates or releases an IOKit power assertion.
  private func inhibitSleep(_ inhibit: Bool) {
    if inhibit && sleepAssertion == 0 {
      var assertion: IOPMAssertionID = 0
      if IOPMAssertionCreateWithName(
        kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Recording a meeting" as CFString,
        &assertion) == kIOReturnSuccess
      {
        sleepAssertion = assertion
      }
    } else if !inhibit && sleepAssertion != 0 {
      IOPMAssertionRelease(sleepAssertion)
      sleepAssertion = 0
    }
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
