// The desktop frame around every screen (#223): standard back keys (Escape, Alt+←, the mouse's
// back button, ⌘[), Quit (Ctrl+Q / ⌘Q), a question before the app quits while recording, and the
// window's background following the theme, and a visible keyboard focus ring (#224).
//
// It sits in `MaterialApp.builder`, above the navigator, so its keys work on every page. Back
// pops the navigator that holds the keyboard focus: a page opened inside a destination closes,
// the main screens stay. Phones get the child unchanged.

import 'dart:async';
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:note_taker_ui/controllers/recording_controller.dart';
import 'package:note_taker_ui/infrastructure/desktop_window_bridge.dart';
import 'package:note_taker_ui/l10n/l10n.dart';
import 'package:note_taker_ui/presentation/app_commands.dart';
import 'package:note_taker_ui/presentation/desktop_platform.dart';
import 'package:note_taker_ui/presentation/focus_ring.dart';

/// Goes back one page in the navigator that has the focus.
final class BackIntent extends Intent {
  /// Creates the intent.
  const BackIntent();
}

/// Escape: closes a dialog or menu, leaves a text field, or goes back a page, in that order.
final class EscapeIntent extends Intent {
  /// Creates the intent.
  const EscapeIntent();
}

/// Quits the app, asking first while recording.
final class QuitIntent extends Intent {
  /// Creates the intent.
  const QuitIntent();
}

/// Whether the keyboard focus is in a text field.
bool _typingInField() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<EditableText>() !=
    null;

/// The navigator of the destination on screen, which the shell sets on computers (#224): pages
/// open inside it, so Back pops it even when the focus is on the rail or nowhere.
GlobalKey<NavigatorState>? contentNavigatorKey;

/// Pops the navigator closest to the focus, or else the destination's own (`contentNavigatorKey`).
///
/// Inputs: `fallback`, the root navigator, used when neither can go back.
/// Outputs: Whether a page was closed. Side effects: Pops a route (which may ask first).
Future<bool> popFocusedNavigator(GlobalKey<NavigatorState> fallback) async {
  final BuildContext? focused = FocusManager.instance.primaryFocus?.context;
  final NavigatorState? nearest =
      focused != null && focused.mounted ? Navigator.maybeOf(focused) : null;
  for (final NavigatorState? navigator in <NavigatorState?>[
    nearest,
    contentNavigatorKey?.currentState,
    fallback.currentState,
  ]) {
    if (navigator != null && navigator.mounted && navigator.canPop()) {
      return navigator.maybePop();
    }
  }
  return false;
}

/// The desktop frame. See the file header.
final class DesktopAppFrame extends StatefulWidget {
  /// Creates the frame around `child`, the app's navigator.
  ///
  /// Inputs: `navigatorKey` names the root navigator (for dialogs and Back when nothing has the
  /// focus); `recordingController`, when given, makes quitting while recording ask first;
  /// `desktopWindow` minimises the window when asked and gets the theme's background colour.
  /// Outputs: The child with the desktop keys. Side effects: Listens for the system asking the
  /// app to quit for as long as it is mounted.
  const DesktopAppFrame({
    required this.navigatorKey,
    required this.child,
    this.recordingController,
    this.desktopWindow = const NoDesktopWindow(),
    super.key,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final RecordingController? recordingController;
  final DesktopWindow desktopWindow;
  final Widget child;

  @override
  State<DesktopAppFrame> createState() => _DesktopAppFrameState();
}

/// The answer to "quit while recording?".
enum _QuitChoice { keepRecording, stopAndQuit }

final class _DesktopAppFrameState extends State<DesktopAppFrame> {
  /// Asks before quitting while recording; desktops only.
  AppLifecycleListener? _lifecycle;

  /// Whether a quit question is on screen, so a second request does not stack another.
  bool _asking = false;

  Color? _sentBackground;

  @override
  void initState() {
    super.initState();
    if (isDesktopPlatform) {
      _lifecycle = AppLifecycleListener(onExitRequested: _onExitRequested);
    }
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Color surface = Theme.of(context).colorScheme.surface;
    if (isDesktopPlatform && surface != _sentBackground) {
      _sentBackground = surface;
      unawaited(widget.desktopWindow.setBackgroundColor(surface));
    }
    // New recording in the Jump List and the Dock menu, in the app's language (#228).
    final Locale? locale = Localizations.maybeLocaleOf(context);
    if (isDesktopPlatform && locale != _sentLauncherLocale) {
      _sentLauncherLocale = locale;
      unawaited(widget.desktopWindow
          .setLauncherActions(<String, String>{'record': l10n.newRecording}));
    }
  }

  /// The language the launcher actions were last sent in.
  Locale? _sentLauncherLocale;

  bool get _recording => switch (widget.recordingController?.state) {
        RecordingUiState.recording ||
        RecordingUiState.paused ||
        RecordingUiState.stopping =>
          true,
        _ => false,
      };

  /// Decides whether the app may quit: at once when not recording; otherwise after asking.
  Future<AppExitResponse> _onExitRequested() async {
    final RecordingController? recording = widget.recordingController;
    final BuildContext? dialogContext = widget.navigatorKey.currentContext;
    if (recording == null || !_recording || dialogContext == null) {
      return AppExitResponse.exit;
    }
    if (_asking) {
      return AppExitResponse.cancel;
    }
    _asking = true;
    final _QuitChoice? choice;
    try {
      choice = await showDialog<_QuitChoice>(
        context: dialogContext,
        builder: (BuildContext context) => AlertDialog(
          key: quitWhileRecordingDialogKey,
          icon: const Icon(Icons.fiber_manual_record),
          title: Text(l10n.koalinoIsRecording),
          content: Text(l10n.quittingStopsTheRecording),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(context).pop(_QuitChoice.stopAndQuit),
              child: Text(l10n.stopAndQuit),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () =>
                  Navigator.of(context).pop(_QuitChoice.keepRecording),
              child: Text(l10n.keepRecording),
            ),
          ],
        ),
      );
    } finally {
      _asking = false;
    }
    switch (choice) {
      case _QuitChoice.keepRecording:
        unawaited(widget.desktopWindow.minimize());
        return AppExitResponse.cancel;
      case _QuitChoice.stopAndQuit:
        return _stopThenQuit(recording);
      case null:
        return AppExitResponse.cancel;
    }
  }

  /// Stops the recording, showing that the transcript is being finished, then lets the app quit.
  Future<AppExitResponse> _stopThenQuit(RecordingController recording) async {
    final NavigatorState? navigator = widget.navigatorKey.currentState;
    if (navigator != null) {
      unawaited(showDialog<void>(
        context: navigator.context,
        barrierDismissible: false,
        builder: (BuildContext context) => PopScope(
          canPop: false,
          child: AlertDialog(
            key: finishingBeforeQuitDialogKey,
            content: Row(
              children: <Widget>[
                const SizedBox.square(
                    dimension: 24, child: CircularProgressIndicator()),
                const SizedBox(width: 16),
                Expanded(child: Text(l10n.finishingTranscription)),
              ],
            ),
          ),
        ),
      ));
    }
    await recording.stopRecording();
    return AppExitResponse.exit;
  }

  /// Escape on a computer: a dialog or menu closes (when it may), a text field on a page loses
  /// the focus, and otherwise the page in front closes. The main screens stay.
  Future<void> _escape() async {
    final BuildContext? focused = FocusManager.instance.primaryFocus?.context;
    final ModalRoute<Object?>? route =
        focused != null && focused.mounted ? ModalRoute.of(focused) : null;
    if (route is PopupRoute<Object?>) {
      if (route.barrierDismissible) {
        await route.navigator?.maybePop();
      }
      return;
    }
    if (_typingInField()) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    await popFocusedNavigator(widget.navigatorKey);
  }

  void _quit() => unawaited(
      ServicesBinding.instance.exitApplication(AppExitType.cancelable));

  @override
  Widget build(BuildContext context) {
    if (!isDesktopPlatform) {
      return widget.child;
    }
    return Listener(
      // The mouse's back button (button 4) goes back, as in browsers and file managers.
      onPointerDown: (PointerDownEvent event) {
        if (event.buttons & kBackMouseButton != 0) {
          unawaited(popFocusedNavigator(widget.navigatorKey));
        }
      },
      child: Shortcuts(
        shortcuts: <ShortcutActivator, Intent>{
          const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true):
              const BackIntent(),
          if (usesCommandKey)
            const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true):
                const BackIntent(),
          AppCommand.quit.activator!: const QuitIntent(),
          // Ctrl+W closes the page in front on Windows and Linux; on macOS ⌘W is the window's.
          if (!usesCommandKey) mod(LogicalKeyboardKey.keyW): const BackIntent(),
          const SingleActivator(LogicalKeyboardKey.escape):
              const EscapeIntent(),
        },
        child: Actions(
          actions: <Type, Action<Intent>>{
            BackIntent: CallbackAction<BackIntent>(
              onInvoke: (_) => popFocusedNavigator(widget.navigatorKey),
            ),
            EscapeIntent:
                CallbackAction<EscapeIntent>(onInvoke: (_) => _escape()),
            QuitIntent: CallbackAction<QuitIntent>(onInvoke: (_) => _quit()),
          },
          // A clear focus ring while the keyboard is in use (#224).
          child: FocusRingOverlay(child: widget.child),
        ),
      ),
    );
  }
}

/// The "quit while recording?" dialog, for tests.
const Key quitWhileRecordingDialogKey =
    ValueKey<String>('quit-while-recording');

/// The dialog shown while the recording is finished before quitting, for tests.
const Key finishingBeforeQuitDialogKey =
    ValueKey<String>('finishing-before-quit');
