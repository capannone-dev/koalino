<!-- This directory is Flutter-generated Windows runner scaffolding for the Flutter client. -->

# Windows runner

Flutter owns the standard Windows runner and CMake bootstrap files. All application behavior
remains behind the Dart bridge interface.

## Building

Flutter cannot cross-compile a Windows app, so the runner is built on Windows; the Rust core is
cross-built on Linux.

1. On Linux: `tools/cross/build-flutter-native.sh windows` stages
   `ui/native/windows/note_taker_core.dll` (x86_64-pc-windows-gnu, release, whisper.cpp
   included). It imports only Windows system DLLs and the UCRT, so it needs no MinGW runtime.
2. Copy `ui/` to the Windows machine (for the test VM: `vm-deploy --vm win11 ui`).
3. On Windows, with Visual Studio 2022 Build Tools (workload
   `Microsoft.VisualStudio.Workload.VCTools`), Git, and Flutter 3.47.8:
   `flutter build windows --release`. `CMakeLists.txt` installs the staged DLL beside
   `note_taker_ui.exe` in `build\windows\x64\runner\Release\`; without it CMake warns and
   every native call fails.

The database key is kept in Windows Credential Manager (generic credential
`note-taker:encryption-key`).

## Desktop integration (#223)

`runner/desktop_integration.{h,cpp}`:

- **One Koalino per session.** A session-local mutex (`Local\io.github.capannone_dev.koalino.instance`).
  A second launch finds the running window (class `FLUTTER_RUNNER_WIN32_WINDOW`, title
  `Koalino`), sends its arguments in a `WM_COPYDATA` message, and exits; `--record` becomes the
  `record` command, and the running window comes to the front.
- **Window size.** At least 720×520 (scaled for DPI, `WM_GETMINMAXINFO`). The placement is saved
  with `GetWindowPlacement` in `HKCU\Software\Koalino\WindowPlacement` on close and restored only
  if it still touches a monitor; otherwise the window opens centred, at most 1280×820 and 90% of
  the work area.
- **The `koalino/desktop` method channel**, as on Linux: `ready`, `minimize`, `show`, and
  `setBackgroundColor` (accepted and ignored: the Flutter view covers the client area).

## Background-control integration guide

Do not add C# or platform-specific service code to the Rust core. A Windows runner, tray host, or
future lock-screen/media-control integration must load the same Rust DLL and invoke the documented
no-argument FFI lifecycle commands (`start`, `pause`, `stop`, interruption notification, and state
query). Query `note_taker_get_current_state()` after every command, serialize visual updates on the
runner’s UI dispatcher, and never retain native pointers across callbacks. The Rust runtime mutex
serializes concurrent runner and UI calls; an Interrupted state is recoverable only through Start.

Since #228 the channel answers `systemAccent` from `HKCU\Software\Microsoft\Windows\DWM\AccentColor`, colours the
Windows 11 title bar with the app's surface (`DWMWA_CAPTION_COLOR` on `setBackgroundColor`), and puts New recording
(`--record`) in the taskbar icon's Jump List on `setLauncherActions`, labelled in the app's language. Mica was left
out: it needs a transparent Flutter view, which the Windows embedder does not offer.

Since #230 `setBackgroundColor` also sets `DWMWA_USE_IMMERSIVE_DARK_MODE` from the surface's luminance, and
`FlutterWindow` re-applies it after Windows' own colour change, so the app's Light or Dark choice wins.
