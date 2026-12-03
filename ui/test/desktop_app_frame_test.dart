// Defines the desktop frame's requirements (#223): standard back keys close the page in front,
// Escape leaves a text field before it closes a page, and quitting while recording asks first.
// Also covers the `koalino/desktop` channel bridge and the desktop runner's commands reaching the
// shell (a second launch with `--record` opens the recorder).

import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart' show kBackMouseButton, PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:note_taker_ui/controllers/recording_controller.dart';
import 'package:note_taker_ui/infrastructure/desktop_window_bridge.dart';
import 'package:note_taker_ui/presentation/desktop_app_frame.dart';
import 'package:note_taker_ui/presentation/home_shell.dart';

import 'home_shell_test.dart' show recordingInProgress;

/// A window that records what it was asked and sends the commands a test adds.
final class FakeDesktopWindow implements DesktopWindow {
  final StreamController<DesktopCommand> controller =
      StreamController<DesktopCommand>.broadcast();
  int minimized = 0;
  final List<Color> backgrounds = <Color>[];

  @override
  Stream<DesktopCommand> get commands => controller.stream;

  @override
  Future<void> start() async {}

  @override
  Future<void> minimize() async => minimized++;

  @override
  Future<void> show() async {}

  @override
  Future<void> setBackgroundColor(Color color) async => backgrounds.add(color);

  /// What the tray was asked to show, in order (#226).
  final List<DesktopTray> trays = <DesktopTray>[];

  /// The sleep inhibitions asked, in order (#226).
  final List<bool> inhibitions = <bool>[];

  /// What `trayShown` answers.
  bool trayIsShown = true;

  @override
  Future<void> setTray(DesktopTray tray) async => trays.add(tray);

  @override
  Future<bool> trayShown() async => trayIsShown;

  @override
  Future<void> inhibitSleep(bool inhibit) async => inhibitions.add(inhibit);

  /// The accent `systemAccent` answers with.
  Color? accent;

  @override
  Future<Color?> systemAccent() async => accent;

  /// Labels sent with `setLauncherActions`.
  final List<Map<String, String>> launcherActions = <Map<String, String>>[];

  @override
  Future<void> setLauncherActions(Map<String, String> labels) async =>
      launcherActions.add(labels);
}

final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

/// Pumps an app whose home opens a page with a text field, inside the desktop frame.
Future<void> _pumpFramedApp(WidgetTester tester,
    {RecordingController? recording, DesktopWindow? window}) async {
  await tester.pumpWidget(MaterialApp(
    navigatorKey: _navigatorKey,
    builder: (BuildContext context, Widget? navigator) => DesktopAppFrame(
      navigatorKey: _navigatorKey,
      recordingController: recording,
      desktopWindow: window ?? const NoDesktopWindow(),
      child: navigator!,
    ),
    home: Builder(
      builder: (BuildContext context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (BuildContext context) => const Scaffold(
              body: Column(children: <Widget>[
                Text('Page'),
                TextField(key: ValueKey<String>('field')),
              ]),
            ),
          )),
          child: const Text('Open'),
        ),
      ),
    ),
  ));
}

Future<void> _openPage(WidgetTester tester) async {
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  expect(find.text('Page'), findsOneWidget);
}

void main() {
  group('desktop back keys (#223)', () {
    testWidgets('Escape closes the page in front', (WidgetTester tester) async {
      await _pumpFramedApp(tester);
      await _openPage(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Page'), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('Escape in a text field leaves the field first',
        (WidgetTester tester) async {
      await _pumpFramedApp(tester);
      await _openPage(tester);
      await tester.tap(find.byKey(const ValueKey<String>('field')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Page'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Page'), findsNothing);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('Escape closes a dialog at once, even from its text field',
        (WidgetTester tester) async {
      await _pumpFramedApp(tester);
      unawaited(showDialog<void>(
        context: _navigatorKey.currentContext!,
        builder: (BuildContext context) => const AlertDialog(
            content: TextField(autofocus: true), title: Text('Dialog')),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Dialog'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Dialog'), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('Alt+Left goes back', (WidgetTester tester) async {
      await _pumpFramedApp(tester);
      await _openPage(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(find.text('Page'), findsNothing);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets("the mouse's back button goes back",
        (WidgetTester tester) async {
      await _pumpFramedApp(tester);
      await _openPage(tester);
      final TestGesture mouse = await tester.startGesture(
          tester.getCenter(find.text('Page')),
          kind: PointerDeviceKind.mouse,
          buttons: kBackMouseButton);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.text('Page'), findsNothing);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('phones keep their own back handling',
        (WidgetTester tester) async {
      await _pumpFramedApp(tester);
      await _openPage(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Page'), findsOneWidget);
    }, variant: TargetPlatformVariant.mobile());

    testWidgets("the window's background follows the theme",
        (WidgetTester tester) async {
      final FakeDesktopWindow window = FakeDesktopWindow();
      await _pumpFramedApp(tester, window: window);
      expect(window.backgrounds, isNotEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });

  group('quitting while recording (#223)', () {
    testWidgets('quits at once when nothing records',
        (WidgetTester tester) async {
      await _pumpFramedApp(tester);
      expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('Keep recording minimises the window and stays',
        (WidgetTester tester) async {
      final RecordingController recording = await recordingInProgress();
      final FakeDesktopWindow window = FakeDesktopWindow();
      await _pumpFramedApp(tester, recording: recording, window: window);
      final Future<AppExitResponse> answer =
          tester.binding.handleRequestAppExit();
      await tester.pumpAndSettle();
      expect(find.byKey(quitWhileRecordingDialogKey), findsOneWidget);
      await tester.tap(find.text('Keep recording'));
      await tester.pumpAndSettle();
      expect(await answer, AppExitResponse.cancel);
      expect(window.minimized, 1);
      expect(recording.state, RecordingUiState.recording);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Stop and quit stops the recording, then quits',
        (WidgetTester tester) async {
      final RecordingController recording = await recordingInProgress();
      await _pumpFramedApp(tester, recording: recording);
      final Future<AppExitResponse> answer =
          tester.binding.handleRequestAppExit();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop and quit'));
      await tester.pump();
      expect(await answer, AppExitResponse.exit);
      expect(recording.state, isNot(RecordingUiState.recording));
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('Cancel stays and keeps recording',
        (WidgetTester tester) async {
      final RecordingController recording = await recordingInProgress();
      await _pumpFramedApp(tester, recording: recording);
      final Future<AppExitResponse> answer =
          tester.binding.handleRequestAppExit();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await answer, AppExitResponse.cancel);
      expect(recording.state, RecordingUiState.recording);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });

  group('desktop runner commands (#223)', () {
    testWidgets('a second launch with --record opens the recorder',
        (WidgetTester tester) async {
      final FakeDesktopWindow window = FakeDesktopWindow();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: HomeShell(
          recordingScreenBuilder: (BuildContext context) =>
              const Scaffold(body: Text('Recording screen')),
          meetingsScreenBuilder: (BuildContext context) =>
              const Text('Meetings screen'),
          voicesScreenBuilder: (BuildContext context) =>
              const Text('People screen'),
          desktopCommands: window.commands,
        ),
      ));
      window.controller.add(DesktopCommand.record);
      await tester.pumpAndSettle();
      expect(find.text('Recording screen'), findsOneWidget);
    });

    test('the channel bridge replays commands sent before Dart was ready',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const MethodChannel channel =
          MethodChannel(ChannelDesktopWindow.desktopChannelName);
      final List<String> calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        calls.add(call.method);
        return call.method == 'ready'
            ? <Object?>['record', 'not-a-command']
            : null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
      final ChannelDesktopWindow window = ChannelDesktopWindow();
      await window.start();
      // Nobody listened yet: the command waits for the first listener.
      expect(await window.commands.first, DesktopCommand.record);
      await window.minimize();
      await window.setBackgroundColor(const Color(0xFF112233));
      expect(calls, <String>['ready', 'minimize', 'setBackgroundColor']);
    });

    test('an older runner without the channel is not an error', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final ChannelDesktopWindow window =
          ChannelDesktopWindow(channel: const MethodChannel('koalino/missing'));
      await window.start();
      await window.show();
    });
  });
}
