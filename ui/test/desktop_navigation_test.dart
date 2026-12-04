// Defines the desktop navigation and keyboard requirements (#224): pages open beside the rail
// and Back closes them, every command of the table has a key that works, the ≡ menu and the
// tooltips show those keys, the palette finds meetings, the shortcuts sheet lists the table, and
// a focus ring shows while the keyboard is in use.

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:note_taker_ui/presentation/app_commands.dart';
import 'package:note_taker_ui/presentation/desktop_app_frame.dart';
import 'package:note_taker_ui/presentation/focus_ring.dart';
import 'package:note_taker_ui/presentation/home_shell.dart';
import 'package:note_taker_ui/presentation/keyboard_shortcuts.dart';

final GlobalKey<NavigatorState> _root = GlobalKey<NavigatorState>();

/// Pumps the shell on a 1280×800 desktop window inside the desktop frame. Meetings has a button
/// that opens a sub-page through the destination's navigator.
Future<void> _pumpDesktopShell(WidgetTester tester,
    {Future<List<PaletteCommand>> Function(BuildContext, String)?
        search}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    navigatorKey: _root,
    builder: (BuildContext context, Widget? navigator) =>
        DesktopAppFrame(navigatorKey: _root, child: navigator!),
    home: HomeShell(
      recordingScreenBuilder: (BuildContext context) =>
          const Scaffold(body: Text('Recording screen')),
      meetingsScreenBuilder: (BuildContext context) => Scaffold(
        body: Column(children: <Widget>[
          const Text('Meetings screen'),
          TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (BuildContext context) =>
                    Scaffold(appBar: AppBar(), body: const Text('Sub-page')))),
            child: const Text('Open sub-page'),
          ),
        ]),
      ),
      voicesScreenBuilder: (BuildContext context) =>
          const Text('People screen'),
      projectsScreenBuilder: (BuildContext context) =>
          const Text('Projects screen'),
      settingsScreenBuilder: (BuildContext context) =>
          const Text('Settings screen'),
      paletteSearch: search,
    ),
  ));
  await tester.pumpAndSettle();
}

/// Presses `activator`'s keys.
Future<void> _press(WidgetTester tester, SingleActivator activator) async {
  final List<LogicalKeyboardKey> modifiers = <LogicalKeyboardKey>[
    if (activator.control) LogicalKeyboardKey.controlLeft,
    if (activator.meta) LogicalKeyboardKey.metaLeft,
    if (activator.shift) LogicalKeyboardKey.shiftLeft,
    if (activator.alt) LogicalKeyboardKey.altLeft,
  ];
  for (final LogicalKeyboardKey key in modifiers) {
    await tester.sendKeyDownEvent(key);
  }
  await tester.sendKeyEvent(activator.trigger);
  for (final LogicalKeyboardKey key in modifiers.reversed) {
    await tester.sendKeyUpEvent(key);
  }
  await tester.pumpAndSettle();
}

void main() {
  group('pages inside the destination (#224)', () {
    testWidgets('a sub-page opens beside the rail and Escape closes it',
        (WidgetTester tester) async {
      await _pumpDesktopShell(tester);
      await tester.tap(find.text('Open sub-page'));
      await tester.pumpAndSettle();
      expect(find.text('Sub-page'), findsOneWidget);
      expect(find.byType(NavigationRail), findsOneWidget,
          reason: 'the rail stays');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Sub-page'), findsNothing);
      expect(find.text('Meetings screen'), findsOneWidget);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('choosing the destination again closes its pages',
        (WidgetTester tester) async {
      await _pumpDesktopShell(tester);
      await tester.tap(find.text('Open sub-page'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Meetings').last);
      await tester.pumpAndSettle();
      expect(find.text('Sub-page'), findsNothing);
      expect(find.text('Meetings screen'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('the rail stays in a narrow window, without labels',
        (WidgetTester tester) async {
      await _pumpDesktopShell(tester);
      tester.view.physicalSize = const Size(720, 600);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  group('the command table (#224)', () {
    testWidgets('Mod+2, Mod+3, Mod+, and Mod+1 switch destinations',
        (WidgetTester tester) async {
      await _pumpDesktopShell(tester);
      await _press(tester, AppCommand.projects.activator!);
      expect(find.text('Projects screen'), findsOneWidget);
      await _press(tester, AppCommand.people.activator!);
      expect(find.text('People screen'), findsOneWidget);
      await _press(tester, AppCommand.settings.activator!);
      expect(find.text('Settings screen'), findsOneWidget);
      await _press(tester, AppCommand.meetings.activator!);
      expect(find.text('Meetings screen'), findsOneWidget);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('Mod+Shift+R opens the recorder', (WidgetTester tester) async {
      await _pumpDesktopShell(tester);
      await _press(tester, AppCommand.record.activator!);
      expect(find.text('Recording screen'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    test('keys are written the platform way', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(shortcutLabel(AppCommand.record.activator!), 'Ctrl+Shift+R');
      expect(
          withShortcut('Meetings', AppCommand.meetings), 'Meetings (Ctrl+1)');
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      expect(shortcutLabel(AppCommand.record.activator!), '⇧⌘R');
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(withShortcut('Meetings', AppCommand.meetings), 'Meetings');
      debugDefaultTargetPlatformOverride = null;
    });

    test('no two commands share a key', () {
      for (final TargetPlatform platform in <TargetPlatform>[
        TargetPlatform.linux,
        TargetPlatform.macOS,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        final List<String> keys = <String>[
          for (final AppCommand command in AppCommand.values)
            if (command.activator case final SingleActivator activator)
              shortcutLabel(activator),
        ];
        expect(keys.toSet().length, keys.length);
      }
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('the shortcuts sheet lists every command with a key',
        (WidgetTester tester) async {
      await _pumpDesktopShell(tester);
      await _press(tester, AppCommand.shortcuts.activator!);
      for (final AppCommand command in AppCommand.values) {
        if (command == AppCommand.shortcuts) continue;
        expect(find.text(command.label), findsWidgets, reason: command.name);
        expect(find.text(shortcutLabel(command.activator!)), findsOneWidget,
            reason: command.name);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });

  group('menus and tooltips (#224)', () {
    testWidgets('one gear button holds Settings and the app commands',
        (WidgetTester tester) async {
      await _pumpDesktopShell(tester);
      expect(find.byIcon(Icons.menu), findsNothing,
          reason: 'no separate ≡ button under Settings');
      await tester.tap(find.byKey(appMenuButtonKey));
      await tester.pumpAndSettle();
      expect(find.text('Keyboard shortcuts'), findsOneWidget);
      expect(find.text('Quit'), findsOneWidget);
      expect(find.text('Ctrl+Q'), findsOneWidget);
      expect(find.text('Ctrl+,'), findsOneWidget);
      await tester.tap(find.widgetWithText(MenuItemButton, 'Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Settings screen'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('macOS has the menu bar instead of the ≡ menu',
        (WidgetTester tester) async {
      await _pumpDesktopShell(tester);
      expect(find.byKey(appMenuButtonKey), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('rail tooltips name the key', (WidgetTester tester) async {
      await _pumpDesktopShell(tester);
      expect(find.byTooltip('Record (Ctrl+Shift+R)'), findsOneWidget);
      expect(find.byTooltip('Projects (Ctrl+2)'), findsWidgets);
      expect(find.byTooltip('Settings and more'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  testWidgets('the palette finds meetings and opens them (#224)',
      (WidgetTester tester) async {
    final List<String> queries = <String>[];
    await _pumpDesktopShell(tester,
        search: (BuildContext shellContext, String query) async {
      queries.add(query);
      return <PaletteCommand>[
        (
          icon: Icons.event_note_outlined,
          label: 'Budget review',
          shortcut: null,
          run: () => HomeShell.openPage(shellContext,
              (BuildContext context) => const Text('Budget meeting page')),
        ),
      ];
    });
    await _press(tester, AppCommand.palette.activator!);
    await tester.enterText(find.byKey(commandPaletteFieldKey), 'budg');
    await tester.pumpAndSettle();
    expect(queries.last, 'budg');
    await tester.tap(find.text('Budget review'));
    await tester.pumpAndSettle();
    expect(find.text('Budget meeting page'), findsOneWidget);
    expect(find.byType(NavigationRail), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Tab shows a focus ring; a click hides it (#224)',
      (WidgetTester tester) async {
    await _pumpDesktopShell(tester);
    expect(find.byKey(focusRingKey), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(find.byKey(focusRingKey), findsOneWidget);
    await tester.tap(find.text('Meetings screen'));
    await tester.pumpAndSettle();
    expect(find.byKey(focusRingKey), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
