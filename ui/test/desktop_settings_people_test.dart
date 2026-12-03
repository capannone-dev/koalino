// Specifies Settings and People on computers (#227): settings in two panes by category, with a
// search that finds a category by the words of its settings and a one-page category shown in
// place; single unknown voices as table rows where Enter assigns the typed name and the next
// row's name takes the keyboard.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:note_taker_ui/controllers/voice_gallery_controller.dart';
import 'package:note_taker_ui/infrastructure/voice_gallery_bridge.dart';
import 'package:note_taker_ui/presentation/desktop_settings.dart';
import 'package:note_taker_ui/presentation/settings_screen.dart';
import 'package:note_taker_ui/presentation/voice_gallery_screen.dart';

import 'transcription_route_test.dart' show newLogSettingsController;
import 'voice_gallery_screen_test.dart' show FakeVoiceGalleryBridge;

Future<void> _pumpSettings(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: SettingsScreen(
      logSettingsController: newLogSettingsController(),
      devicesScreenBuilder: (BuildContext context) =>
          const Text('Devices page'),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('settings show categories beside their content',
      (WidgetTester tester) async {
    await _pumpSettings(tester);
    expect(find.text('Advanced'), findsNothing,
        reason: 'categories replace Advanced');
    expect(find.byKey(const ValueKey<String>('settings-category-general')),
        findsOneWidget);
    await tester.tap(find.text('Diagnostics'));
    await tester.pumpAndSettle();
    expect(find.text('Log level'), findsOneWidget);
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    expect(find.text('Devices page'), findsOneWidget,
        reason: 'a one-page category shows its page in place');
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('the search finds a category by its settings',
      (WidgetTester tester) async {
    await _pumpSettings(tester);
    await tester.enterText(find.byKey(settingsSearchKey), 'log level');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('settings-category-general')),
        findsNothing);
    expect(find.text('Log level'), findsOneWidget,
        reason: 'the only match is shown at once');
    await tester.enterText(find.byKey(settingsSearchKey), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.text('No setting matches.'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Enter assigns a voice; the next voice takes the keyboard',
      (WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final FakeVoiceGalleryBridge bridge =
        FakeVoiceGalleryBridge(clusters: const <UnknownSpeakerCluster>[
      UnknownSpeakerCluster(
          clusterId: 'cluster-1',
          meetingId: 'meeting-1',
          totalDurationMs: 12500,
          chunkCount: 3,
          meetingTitle: 'Project Sync'),
      UnknownSpeakerCluster(
          clusterId: 'cluster-2',
          meetingId: 'meeting-2',
          totalDurationMs: 9000,
          chunkCount: 2,
          meetingTitle: 'Budget review'),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: VoiceGalleryScreen(
          voiceGalleryController:
              VoiceGalleryController(voiceGalleryBridge: bridge)),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsNothing, reason: 'rows, not cards');
    expect(find.text('Budget review'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey<String>('identity-name-cluster-1')), 'Alice');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(bridge.assignedClusters.first, ('cluster-1', 'Alice'));
    final EditableText next = tester.widget<EditableText>(find.descendant(
        of: find.byKey(const ValueKey<String>('identity-name-cluster-2')),
        matching: find.byType(EditableText)));
    expect(next.focusNode.hasFocus, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  test('a category matches its label or its settings, ignoring case', () {
    final SettingsCategory category = (
      id: 'x',
      icon: Icons.tune,
      label: 'General',
      keywords: <String>['App language'],
      builder: (BuildContext context) => const SizedBox(),
      isPage: false,
    );
    expect(matchesSettingsSearch(category, 'gen'), isTrue);
    expect(matchesSettingsSearch(category, 'language'), isTrue);
    expect(matchesSettingsSearch(category, 'relay'), isFalse);
  });
}
