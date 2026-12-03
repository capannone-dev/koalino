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
