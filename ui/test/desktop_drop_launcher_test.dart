// Specifies dropping files on computers and the launcher's New recording (#228): the drop
// highlight says what dropping does, dropped files are attached without the picker, and the
// app sends "New recording" in its own language for the Jump List and the Dock menu.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:note_taker_ui/controllers/meeting_attachments_controller.dart';
import 'package:note_taker_ui/l10n/app_localizations.dart';
import 'package:note_taker_ui/presentation/app_localization_scope.dart';
import 'package:note_taker_ui/presentation/desktop_app_frame.dart';
import 'package:note_taker_ui/presentation/file_drop_zone.dart';

import 'desktop_app_frame_test.dart' show FakeDesktopWindow;
import 'fake_photo_camera.dart';

void main() {
  testWidgets('the drop highlight says what dropping does',
      (WidgetTester tester) async {
    Future<void> pump(bool showing) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: FileDropHighlight(
              showing: showing,
              label: 'Drop to attach to “Weekly sync”',
              child: const Text('Meeting'),
            ),
          ),
        ));
    await pump(false);
    expect(find.byKey(fileDropHighlightKey), findsNothing);
    await pump(true);
    expect(find.byKey(fileDropHighlightKey), findsOneWidget);
    expect(find.text('Drop to attach to “Weekly sync”'), findsOneWidget);
    expect(find.text('Meeting'), findsOneWidget, reason: 'still underneath');
  });

  test('dropped files are attached without the picker', () async {
    final FakeMeetingAttachmentBridge bridge = FakeMeetingAttachmentBridge();
    final FakeFilesPicker picker = FakeFilesPicker();
    final MeetingAttachmentsController controller =
        MeetingAttachmentsController(
            attachmentBridge: bridge, filesPicker: picker);
    final String? message = await controller.attachPaths(
        'meeting-1', <String>['/home/a/slides.pdf', '/home/a/b.jpg']);
    expect(bridge.requests.single.filePaths,
        <String>['/home/a/slides.pdf', '/home/a/b.jpg']);
    expect(message, contains('2'));
    expect(await controller.attachPaths('meeting-1', const <String>[]), isNull);
  });

  testWidgets('New recording is sent in the app language',
      (WidgetTester tester) async {
    final FakeDesktopWindow window = FakeDesktopWindow();
    final GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      locale: const Locale('it'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (BuildContext context, Widget? child) => AppLocalizationScope(
        child: DesktopAppFrame(
            navigatorKey: navigator, desktopWindow: window, child: child!),
      ),
      home: const SizedBox(),
    ));
    await tester.pumpAndSettle();
    expect(window.launcherActions.last,
        <String, String>{'record': 'Nuova registrazione'});
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
