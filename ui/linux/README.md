<!-- This directory is Flutter-generated Linux runner scaffolding for the Flutter client. -->

# Linux runner

Flutter owns the standard Linux runner and CMake bootstrap files. Flutter presentation code does
not call C++ or Rust types directly.

`CMakeLists.txt` installs `ui/native/linux/libnote_taker_core.so` into the bundle's `lib/`, where
the Dart bridges open it by name. Stage it first with `tools/cross/build-flutter-native.sh linux`
(the release core with whisper.cpp); without it the build warns and the app runs without a core.

`runner/my_application.cc` is Flutter's runner with two additions. It sets the window icon from
`data/koalino.png` next to the executable (installed from `runner/resources/koalino.png`, which
`branding/make-icons.sh` generates; #165). And the window's title bar follows
the desktop's light or dark style. GTK 3 draws the title bar itself on GNOME (Wayland) and ignores
the dark style, so the runner reads `org.freedesktop.appearance` `color-scheme` from the XDG
desktop portal, sets `gtk-application-prefer-dark-theme`, and follows the portal's
`SettingChanged` signal. Without a portal the title bar keeps GTK's default.

## Desktop integration (#223)

`runner/desktop_integration.{h,cc}` adds what a desktop app is expected to do:

- **One Koalino per session.** The application registers `APPLICATION_ID` on D-Bus
  (`G_APPLICATION_HANDLES_COMMAND_LINE`). A second launch — the menu, a dock icon, the desktop
  entry's "New recording" action — raises the running window and hands its arguments over;
  `--record` becomes the `record` command.
- **Window size.** At least 720×520. The size, maximised state and (on X11 only; Wayland does not
  let apps place windows) the position are kept in
  `$XDG_DATA_HOME/io.github.capannone_dev.koalino/window-state.ini` and clamped to the monitor's
  work area. The first run opens at most 1280×820, 90% of the work area, centred.
- **The `koalino/desktop` method channel** (Dart side: `lib/infrastructure/desktop_window_bridge.dart`):
  `ready` returns the commands received before Dart was listening, `minimize`, `show`, and
  `setBackgroundColor` (an ARGB integer, the theme's surface, so a resize never flashes another
  colour). The runner sends `command` with a command name. Unknown methods answer
  "not implemented", which Dart ignores.

`runner/tray_icon.{h,cc}` (#226) is Koalino's tray icon: idle it offers Open Koalino, New recording and Quit; while
recording it shows a red dot with Pause/Resume, Stop recording and Mark this moment. It loads
libayatana-appindicator3 (or libappindicator3) at run time when a StatusNotifierWatcher is on the session bus, and
otherwise uses GTK's XEmbed status icon (XFCE, MATE). `desktop_integration.cc` answers `setTray`, `trayHost` (whether
a tray is shown, for GNOME's extension hint) and `inhibitSleep`, which asks GTK (GNOME's session) and logind
(`Inhibit("sleep", …, "block")`, as `systemd-inhibit`) to keep the computer awake while recording.

The `koalino/desktop` channel also answers `systemAccent` (#228): the XDG portal's `org.freedesktop.appearance
accent-color` (GNOME 47+, KDE), or nothing on desktops without it such as XFCE, where Settings then offers only
Koalino purple. New recording in the launcher is the desktop entry's `new-recording` action
(`tools/packaging/linux/io.github.capannone_dev.koalino.desktop`), which runs `koalino --record`.

Since #230 the title bar's light or dark style follows the app's theme, taken from the surface colour Dart sends with
`setBackgroundColor`; the portal's color-scheme then no longer applies.
