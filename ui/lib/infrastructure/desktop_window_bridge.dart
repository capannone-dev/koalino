// The Dart side of the `koalino/desktop` channel (#223): asks the desktop runner (Linux, Windows,
// macOS) to minimise, show or recolour the window, and receives the commands the runner was given,
// such as `--record` from a second launch.
//
// Phones and widget tests use `NoDesktopWindow`, which does nothing and sends no commands.

import 'dart:async';

import 'package:flutter/services.dart';

/// Something the runner asks the app to do.
enum DesktopCommand {
  /// Open the recorder (a `--record` launch or the desktop's "New recording" action).
  record,

  /// Pause a running recording, or resume a paused one.
  pauseOrResume,

  /// Stop the recording.
  stop,

  /// Mark the current moment of the recording.
  mark,

  /// Bring the window back.
  show,

  /// Quit, asking first while recording.
  quit;

  /// The command the runner named `name`, or `null` for one this app does not know.
  ///
  /// Inputs: The runner's name. Outputs: The command or `null`. Side effects: None.
  static DesktopCommand? fromName(String name) {
    for (final DesktopCommand command in values) {
      if (command.name == name) {
        return command;
      }
    }
    return null;
  }
}

/// What the tray icon shows (#226).
enum DesktopTrayState {
  /// No recording: Open Koalino, New recording, Quit.
  idle,

  /// Recording: a red dot; Pause, Stop recording, Mark this moment.
  recording,

  /// Paused: a grey dot; Resume, Stop recording.
  paused,

  /// Being saved: Open Koalino and Quit only.
  stopping,
}

/// The tray icon's state, tooltip and translated menu labels (`open`, `record`, `pause`,
/// `resume`, `stop`, `mark`, `quit`).
typedef DesktopTray = ({
  DesktopTrayState state,
  String tooltip,
  Map<String, String> labels,
});

/// The desktop window, as the presentation layer sees it.
abstract interface class DesktopWindow {
  /// Commands from the runner, from [start] on; those sent before anyone listened arrive when
  /// the first listener subscribes.
  Stream<DesktopCommand> get commands;

  /// Starts listening and replays the commands the runner received before.
  ///
  /// Side effects: Tells the runner Dart is ready.
  Future<void> start();

  /// Minimises the window. Side effects: The window goes to the task bar or dock.
  Future<void> minimize();

  /// Shows, restores and raises the window. Side effects: The window comes to the front.
  Future<void> show();

  /// Paints the window behind the Flutter content in `color` (the theme's surface), so a resize
  /// does not flash another colour. Side effects: Changes the native view's background.
  Future<void> setBackgroundColor(Color color);

  /// Shows Koalino's tray icon as `tray` says (#226).
  ///
  /// Side effects: Creates or updates the icon and its menu; its items arrive as `commands`.
  Future<void> setTray(DesktopTray tray);

  /// Whether the desktop shows the tray icon (#226): `false` on a desktop without a tray, such
  /// as GNOME without the AppIndicator extension; `true` when unknown.
  Future<bool> trayShown();

  /// Keeps the computer from sleeping or idling while `inhibit` (a recording) (#226).
  ///
  /// Side effects: Asks the system; released when called with `false` or when the app quits.
  Future<void> inhibitSleep(bool inhibit);

  /// The desktop's accent colour (#228): Windows' and macOS' accent, or the XDG portal's
  /// `accent-color`. Outputs: `null` when the desktop shares none. Side effects: Asks the runner.
  Future<Color?> systemAccent();

  /// Labels the launcher's actions (#228): `record` is "New recording" in the Windows Jump List
  /// and the macOS Dock menu (Linux lists it in the desktop entry). Side effects: Asks the runner.
  Future<void> setLauncherActions(Map<String, String> labels);
}

/// No window to manage: phones and tests.
final class NoDesktopWindow implements DesktopWindow {
  /// Creates the no-op window.
  const NoDesktopWindow();

  @override
  Stream<DesktopCommand> get commands => const Stream<DesktopCommand>.empty();

  @override
  Future<void> start() async {}

  @override
  Future<void> minimize() async {}

  @override
  Future<void> show() async {}

  @override
  Future<void> setBackgroundColor(Color color) async {}

  @override
  Future<void> setTray(DesktopTray tray) async {}

  @override
  Future<bool> trayShown() async => true;

  @override
  Future<void> inhibitSleep(bool inhibit) async {}

  @override
  Future<Color?> systemAccent() async => null;

  @override
  Future<void> setLauncherActions(Map<String, String> labels) async {}
}

/// The runner's window over the `koalino/desktop` method channel.
final class ChannelDesktopWindow implements DesktopWindow {
  /// Creates the bridge; `channel` defaults to `koalino/desktop` (tests pass their own).
  ChannelDesktopWindow(
      {MethodChannel channel = const MethodChannel(desktopChannelName)})
      : _channel = channel;

  /// The channel's name, shared with the runners.
  static const String desktopChannelName = 'koalino/desktop';

  final MethodChannel _channel;
  late final StreamController<DesktopCommand> _commands =
      StreamController<DesktopCommand>.broadcast(onListen: _flush);

  /// Commands that came while nobody listened yet (the screens wait for the core to open).
  final List<DesktopCommand> _waiting = <DesktopCommand>[];

  void _flush() {
    final List<DesktopCommand> waiting = List<DesktopCommand>.of(_waiting);
    _waiting.clear();
    waiting.forEach(_commands.add);
  }

  @override
  Stream<DesktopCommand> get commands => _commands.stream;

  @override
  Future<void> start() async {
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'command' && call.arguments is String) {
        _emit(call.arguments as String);
      }
      return null;
    });
    final List<Object?>? pending = await _invoke<List<Object?>>('ready', null);
    for (final Object? name in pending ?? const <Object?>[]) {
      if (name is String) {
        _emit(name);
      }
    }
  }

  void _emit(String name) {
    if (DesktopCommand.fromName(name) case final DesktopCommand command) {
      if (_commands.hasListener) {
        _commands.add(command);
      } else {
        _waiting.add(command);
      }
    }
  }

  @override
  Future<void> minimize() => _invoke<void>('minimize', null);

  @override
  Future<void> show() => _invoke<void>('show', null);

  @override
  Future<void> setBackgroundColor(Color color) =>
      _invoke<void>('setBackgroundColor', color.toARGB32());

  @override
  Future<void> setTray(DesktopTray tray) =>
      _invoke<void>('setTray', <String, Object?>{
        'state': tray.state.name,
        'tooltip': tray.tooltip,
        'labels': tray.labels,
      });

  @override
  Future<bool> trayShown() async =>
      await _invoke<bool>('trayHost', null) ?? true;

  @override
  Future<void> inhibitSleep(bool inhibit) =>
      _invoke<void>('inhibitSleep', inhibit);

  @override
  Future<void> setLauncherActions(Map<String, String> labels) =>
      _invoke<void>('setLauncherActions', labels);

  @override
  Future<Color?> systemAccent() async {
    final int? argb = await _invoke<int>('systemAccent', null);
    return argb == null ? null : Color(argb);
  }

  /// Calls `method`; a runner without it (an older build, or none) answers nothing.
  Future<T?> _invoke<T>(String method, Object? arguments) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
