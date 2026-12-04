<!-- This directory is Flutter's macOS runner for the Flutter client (#151). -->

# macOS runner

Flutter generated this runner; Koalino changes only its settings:

- `Runner/Configs/AppInfo.xcconfig`: the app is named Koalino, with the bundle identifier
  `io.github.capannone-dev.koalino` (#168; bundle IDs cannot contain the underscore the other
  platforms use). Data from the preview's `com.example.noteTakerUi` folder moves over on first
  start.
- `Runner/*.entitlements`: no App Sandbox, since Koalino is not sold through the Mac App Store and
  must run the owner's Claude Code and Codex tools (#105) and talk to the browser extension's
  host (#125). It declares the microphone and network client and server use (P2P sync).
- `Runner/Info.plist`: the microphone and local-network explanations macOS shows when it asks,
  and the Bonjour service libp2p's mDNS uses (`_p2p._udp`).

The window (#223, `Runner/MainFlutterWindow.swift` and `Runner/AppDelegate.swift`): at least
720×520 points, its frame remembered under the autosave name `KoalinoMainWindow` (a first run
opens centred, at most 1280×820). The red button hides the window and Koalino keeps running, as
macOS apps do; clicking the Dock icon shows it again and ⌘Q quits (Dart asks first while a
recording runs). The `koalino/desktop` channel answers `ready`, `minimize`, `show` and
`setBackgroundColor`, like the other desktop runners. macOS keeps one copy of an app running by
itself.

The Rust core is not built here: `tools/macos/build-macos.sh` builds it, adds it to the finished
`Koalino.app` with the models, signs the bundle ad hoc, and zips it. The Dart side opens the core
from `Contents/Frameworks` (`lib/infrastructure/core_library.dart`) and the models from
`Contents/Resources/models` (`lib/infrastructure/whisper_model.dart`).

`MainFlutterWindow.swift` (#226) also shows Koalino's menu bar item (SF Symbols: a waveform, a red record dot while
recording) with the same menu as the other systems' tray, and holds an IOKit
`PreventUserIdleSystemSleep` assertion while recording.

Since #228 the window answers `systemAccent` with `NSColor.controlAccentColor`, draws its title bar in the window's
background colour (`titlebarAppearsTransparent`, the background being the app's surface), and the Dock icon's menu
offers New recording (`AppDelegate.applicationDockMenu`), labelled through `setLauncherActions`.

Since #230 `setBackgroundColor` sets the window's appearance (Aqua or Dark Aqua) from the surface's luminance.
