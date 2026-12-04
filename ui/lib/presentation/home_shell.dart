// Switches between the app's top-level screens with Material 3 adaptive navigation. Meetings is
// home; Record is a button on every main screen (a floating button on phones, the top of the rail
// on desktops) that opens the recorder as a page, and a recording in progress shows as a bar
// that stops it or reopens the recorder from anywhere (#208).
//
// On computers (#224) the rail is always shown, each destination has its own navigator so pages
// open beside the rail, the app's command table (`app_commands.dart`) gives every command a key,
// and the commands are also in the ≡ menu (Windows, Linux) or the menu bar (macOS).

// ignore: deprecated_member_use
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show AppExitType;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show ServicesBinding;
import 'package:note_taker_ui/infrastructure/desktop_window_bridge.dart';
import 'package:note_taker_ui/presentation/about_tile.dart';
import 'package:note_taker_ui/presentation/app_commands.dart';
import 'package:note_taker_ui/presentation/desktop_app_frame.dart'
    show contentNavigatorKey;
import 'package:note_taker_ui/presentation/desktop_platform.dart';
import 'package:note_taker_ui/presentation/desktop_recorder.dart';
import 'package:note_taker_ui/presentation/keyboard_shortcuts.dart';
import 'package:note_taker_ui/controllers/recording_controller.dart';
import 'package:note_taker_ui/presentation/koalino_logo.dart';
import 'package:note_taker_ui/presentation/meeting_list_screen.dart';
import 'package:note_taker_ui/l10n/l10n.dart';

/// Hosts the Meetings and People (voice gallery) destinations, plus Projects (Issue #85, between
/// them) and Settings (Issue #46) when given their builders, as the app always does. The recorder
/// is not a destination: [openRecorder] opens it as a page (#208).
/// Telemetry (Issue #53) and Devices (Issue #84) are pages of Settings.
///
/// Phones get a bottom `NavigationBar`; windows at least `twoPaneBreakpoint` wide get a
/// `NavigationRail`, with Settings kept at its bottom (#142). Only the selected destination is built, so hidden screens neither poll
/// nor hold stale data (the meeting list reloads each time it is opened).
final class HomeShell extends StatefulWidget {
  /// Creates the shell from one builder per destination.
  ///
  /// Inputs: Builders for the recording, meeting list and voice gallery screens, and optionally
  /// the projects and settings screens, supplied by the composition root (tests pass
  /// placeholders).
  /// `recordingController`, when given, adds the bar shown while a recording runs.
  /// Outputs: The navigation shell, starting on Meetings.
  /// Side effects: None.
  const HomeShell({
    required this.recordingScreenBuilder,
    required this.meetingsScreenBuilder,
    required this.voicesScreenBuilder,
    this.projectsScreenBuilder,
    this.settingsScreenBuilder,
    this.recordingController,
    this.desktopRecorder,
    this.desktopCommands,
    this.paletteSearch,
    super.key,
  });

  /// Finds meetings and projects for the command palette (#224). It gets a context inside the
  /// shell, for [openPage] and [goTo].
  final Future<List<PaletteCommand>> Function(
      BuildContext shellContext, String query)? paletteSearch;

  /// Commands from the desktop runner (#223): `record` opens the recorder (a second launch with
  /// `--record`, the desktop's "New recording" action), and the recording ones act on it.
  final Stream<DesktopCommand>? desktopCommands;

  final WidgetBuilder recordingScreenBuilder;
  final WidgetBuilder meetingsScreenBuilder;
  final WidgetBuilder voicesScreenBuilder;
  final WidgetBuilder? projectsScreenBuilder;
  final WidgetBuilder? settingsScreenBuilder;
  final RecordingController? recordingController;

  /// On computers, the recorder's parts (#226): with them, Record opens a popover and a
  /// recording shows as a strip with a side panel, instead of the recorder page.
  final DesktopRecorderParts? desktopRecorder;

  /// Opens the recorder as a page from any screen inside the shell, such as an empty meeting
  /// list's button (#204, #208).
  ///
  /// Inputs: a `context` below the shell. Outputs: completes when the recorder page closes, or at
  /// once outside a shell. Side effects: pushes a route.
  static Future<void> openRecorder(BuildContext context) =>
      context.findAncestorStateOfType<_HomeShellState>()?._openRecorder() ??
      Future<void>.value();

  /// Opens `builder`'s page: beside the rail in the destination on screen on computers (#224),
  /// over everything on phones.
  ///
  /// Inputs: a `context` below the shell and the page. Outputs: completes when the page closes.
  /// Side effects: pushes a route.
  static Future<void> openPage(BuildContext context, WidgetBuilder builder) {
    final NavigatorState? content = isDesktopPlatform
        ? context
            .findAncestorStateOfType<_HomeShellState>()
            ?._contentNavigator
            .currentState
        : null;
    return (content ?? Navigator.of(context))
        .push(MaterialPageRoute<void>(builder: builder));
  }

  /// Shows the destination `command` names (Meetings, Projects, People or Settings).
  ///
  /// Inputs: a `context` below the shell. Outputs: None. Side effects: switches the screen.
  static void goTo(BuildContext context, AppCommand command) =>
      context.findAncestorStateOfType<_HomeShellState>()?._goTo(command);

  @override
  State<HomeShell> createState() => _HomeShellState();
}

/// Tracks the selected destination.
final class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  /// Whether the recorder page is open, so the recording bar hides behind it.
  bool _recorderOpen = false;

  /// Whether the recording side panel is open (#226).
  bool _panelOpen = false;

  /// The rail's Record button, where the start popover opens.
  final GlobalKey _recordButtonKey = GlobalKey(debugLabel: 'rail record');

  /// The desktop recorder's parts, when the shell uses it.
  DesktopRecorderParts? get _desktopParts =>
      isDesktopPlatform && widget.recordingController != null
          ? widget.desktopRecorder
          : null;

  /// Opens the recorder page and waits until it closes; on computers, the start popover, or
  /// while recording the side panel (#226).
  Future<void> _openRecorder() async {
    if (_desktopParts case final DesktopRecorderParts parts) {
      if (_recording) {
        setState(() => _panelOpen = true);
        return;
      }
      final RenderObject? button =
          _recordButtonKey.currentContext?.findRenderObject();
      final Rect? anchor = button is RenderBox && button.hasSize
          ? button.localToGlobal(Offset.zero) & button.size
          : null;
      await showRecordStartPopover(context,
          controller: widget.recordingController!,
          parts: parts,
          anchor: anchor);
      return;
    }
    if (_recorderOpen) return;
    setState(() => _recorderOpen = true);
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: widget.recordingScreenBuilder));
    if (mounted) setState(() => _recorderOpen = false);
  }

  /// The destinations shown, in display order, each with the builder of its screen.
  List<
          ({
            IconData icon,
            IconData selectedIcon,
            String label,
            WidgetBuilder builder
          })>
      get _destinations => <({
            IconData icon,
            IconData selectedIcon,
            String label,
            WidgetBuilder builder
          })>[
            (
              icon: Icons.event_note_outlined,
              selectedIcon: Icons.event_note,
              label: l10n.meetings,
              builder: widget.meetingsScreenBuilder,
            ),
            if (widget.projectsScreenBuilder case final WidgetBuilder builder)
              (
                icon: Icons.folder_outlined,
                selectedIcon: Icons.folder,
                label: l10n.projects,
                builder: builder,
              ),
            (
              icon: Icons.people_outline,
              selectedIcon: Icons.people,
              label: l10n.people,
              builder: widget.voicesScreenBuilder,
            ),
            if (widget.settingsScreenBuilder case final WidgetBuilder builder)
              (
                icon: Icons.settings_outlined,
                selectedIcon: Icons.settings,
                label: l10n.settings,
                builder: builder,
              ),
          ];

  /// One navigator per destination on computers, so its pages open beside the rail (#224).
  final Map<String, GlobalKey<NavigatorState>> _navigatorKeys =
      <String, GlobalKey<NavigatorState>>{};

  /// The navigator of the destination on screen.
  GlobalKey<NavigatorState> get _contentNavigator {
    final destinations = _destinations;
    final int index = _selectedIndex < destinations.length ? _selectedIndex : 0;
    return _navigatorKeys.putIfAbsent(
        destinations[index].label, GlobalKey<NavigatorState>.new);
  }

  /// Selects destination `index`; choosing the one on screen again closes its pages.
  void _selectDestination(int index) {
    if (index == _selectedIndex) {
      _contentNavigator.currentState
          ?.popUntil((Route<Object?> route) => route.isFirst);
      return;
    }
    setState(() => _selectedIndex = index);
  }

  /// Shows the destination a command names, when the shell has it.
  void _goTo(AppCommand command) {
    final String? label = switch (command) {
      AppCommand.meetings => l10n.meetings,
      AppCommand.projects =>
        widget.projectsScreenBuilder == null ? null : l10n.projects,
      AppCommand.people => l10n.people,
      AppCommand.settings =>
        widget.settingsScreenBuilder == null ? null : l10n.settings,
      _ => null,
    };
    final int index = _destinations.indexWhere((({
              IconData icon,
              IconData selectedIcon,
              String label,
              WidgetBuilder builder
            }) d) =>
        d.label == label);
    if (index >= 0) {
      _selectDestination(index);
    }
  }

  /// What each command of the table does here, or `null` when it cannot run now.
  VoidCallback? _handler(AppCommand command) {
    final RecordingController? recording = widget.recordingController;
    return switch (command) {
      AppCommand.record => _recording ? null : _openRecorder,
      AppCommand.pauseOrResume => recording == null || !_recording
          ? null
          : () => _onDesktopCommand(DesktopCommand.pauseOrResume),
      AppCommand.stopRecording => recording == null || !_recording
          ? null
          : () => unawaited(stopRecordingAsking(context, recording)),
      AppCommand.markMoment => recording == null ||
              !_recording ||
              _desktopParts?.editController == null
          ? null
          : () => _onDesktopCommand(DesktopCommand.mark),
      AppCommand.palette => _openPalette,
      AppCommand.shortcuts => () => showKeyboardShortcuts(context),
      AppCommand.quit => () => unawaited(
          ServicesBinding.instance.exitApplication(AppExitType.cancelable)),
      AppCommand.meetings ||
      AppCommand.projects ||
      AppCommand.people ||
      AppCommand.settings =>
        () => _goTo(command),
    };
  }

  /// Opens the command palette, which also finds meetings and projects (#224).
  void _openPalette() {
    final Future<List<PaletteCommand>> Function(BuildContext, String)? search =
        widget.paletteSearch;
    unawaited(showCommandPalette(context, _paletteCommands(),
        search: search == null
            ? null
            : (String query) => search(_shellContextForPalette, query)));
  }

  /// A context inside the shell, for palette results that open a page.
  BuildContext get _shellContextForPalette =>
      _contentNavigator.currentContext ?? context;

  /// Whether a recording runs or is paused (or is starting or being saved).
  bool get _recording => switch (widget.recordingController?.state) {
        RecordingUiState.recording ||
        RecordingUiState.paused ||
        RecordingUiState.stopping =>
          true,
        _ => false,
      };

  /// The bar shown under the screen while recording and the recorder is closed (#208); on
  /// computers the recording strip (#226).
  List<Widget> _recordingBar() => <Widget>[
        if (widget.recordingController case final RecordingController controller
            when _recording && !_recorderOpen)
          if (_desktopParts case final DesktopRecorderParts parts)
            RecordingStrip(
              controller: controller,
              parts: parts,
              panelOpen: _panelOpen,
              onTogglePanel: () => setState(() => _panelOpen = !_panelOpen),
            )
          else
            RecordingBar(controller: controller, onOpen: _openRecorder),
      ];

  /// The screen, with the recording side panel beside it while it is open (#226).
  Widget _withRecordingPanel(Widget screen) {
    final RecordingController? controller = widget.recordingController;
    final DesktopRecorderParts? parts = _desktopParts;
    if (controller == null || parts == null || !_panelOpen || !_recording) {
      return screen;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(child: screen),
        RecordingSidePanel(
          controller: controller,
          parts: parts,
          onClose: () => setState(() => _panelOpen = false),
        ),
      ],
    );
  }

  StreamSubscription<DesktopCommand>? _commands;

  @override
  void initState() {
    super.initState();
    widget.recordingController?.addListener(_onRecordingChanged);
    _commands = widget.desktopCommands?.listen(_onDesktopCommand);
  }

  /// Carries out a command from the desktop runner.
  void _onDesktopCommand(DesktopCommand command) {
    final RecordingController? recording = widget.recordingController;
    switch (command) {
      case DesktopCommand.record:
        if (!_recording) {
          unawaited(_openRecorder());
        }
      case DesktopCommand.pauseOrResume:
        if (recording?.state == RecordingUiState.recording) {
          unawaited(recording?.pauseRecording());
        } else if (recording?.state == RecordingUiState.paused) {
          unawaited(recording?.resumeRecording());
        }
      case DesktopCommand.stop:
        if (recording != null && _recording) {
          unawaited(recording.stopRecording());
        }
      case DesktopCommand.show:
        break;
      case DesktopCommand.quit:
        unawaited(
            ServicesBinding.instance.exitApplication(AppExitType.cancelable));
      case DesktopCommand.mark:
        if (recording != null && _recording) {
          if (_desktopParts case final DesktopRecorderParts parts) {
            unawaited(markRecordingMoment(context,
                controller: recording, parts: parts));
          }
        }
    }
  }

  @override
  void didUpdateWidget(HomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recordingController != widget.recordingController) {
      oldWidget.recordingController?.removeListener(_onRecordingChanged);
      widget.recordingController?.addListener(_onRecordingChanged);
    }
  }

  @override
  void dispose() {
    widget.recordingController?.removeListener(_onRecordingChanged);
    unawaited(_commands?.cancel());
    if (_navigatorKeys.values.contains(contentNavigatorKey)) {
      contentNavigatorKey = null;
    }
    super.dispose();
  }

  void _onRecordingChanged() => setState(() {
        // A new recording starts with the panel closed.
        if (!_recording) _panelOpen = false;
      });

  /// The commands of the Ctrl/Cmd+K palette (#215): Record, every destination, the shortcuts.
  List<PaletteCommand> _paletteCommands() => <PaletteCommand>[
        (
          icon: Icons.mic,
          label: l10n.startRecording,
          shortcut: 'R',
          run: _openRecorder,
        ),
        for (final (int index, destination) in _destinations.indexed)
          (
            icon: destination.icon,
            label: l10n.goToPlace(destination.label),
            shortcut: null,
            run: () => _selectDestination(index),
          ),
        (
          icon: Icons.keyboard_outlined,
          label: l10n.keyboardShortcuts,
          shortcut: '?',
          run: () => showKeyboardShortcuts(context),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    // Power-user keys on every main screen (#215): the command table's keys (#224; Quit is the
    // desktop frame's, so it also works before the shell), and the single keys.
    final Widget shell = AppShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        for (final AppCommand command in AppCommand.values)
          if (command != AppCommand.quit)
            if (command.activator case final SingleActivator activator)
              if (_handler(command) case final VoidCallback run) activator: run,
        const CharacterActivator('r'): _openRecorder,
        const CharacterActivator('?'): () => showKeyboardShortcuts(context),
      },
      child: _layout(context),
    );
    // macOS shows the commands in the system menu bar (#224); only on a real Mac, since the
    // menu bar talks to the native app.
    if (!Platform.isMacOS) {
      return shell;
    }
    return PlatformMenuBar(menus: _macMenus(), child: shell);
  }

  /// A menu item for `command`, with its key, disabled when it cannot run now.
  PlatformMenuItem _macItem(AppCommand command, {String? label}) =>
      PlatformMenuItem(
        label: label ?? command.label,
        shortcut: command.activator,
        onSelected: _handler(command),
      );

  /// The macOS menu bar: Koalino, File, View, Window and Help.
  List<PlatformMenuItem> _macMenus() => <PlatformMenuItem>[
        PlatformMenu(label: 'Koalino', menus: <PlatformMenuItem>[
          PlatformMenuItemGroup(members: <PlatformMenuItem>[
            PlatformMenuItem(
              label: l10n.about(appName),
              onSelected: () => showAboutKoalino(context),
            ),
          ]),
          if (widget.settingsScreenBuilder != null)
            PlatformMenuItemGroup(members: <PlatformMenuItem>[
              _macItem(AppCommand.settings),
            ]),
          const PlatformMenuItemGroup(members: <PlatformMenuItem>[
            PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.servicesSubmenu),
          ]),
          const PlatformMenuItemGroup(members: <PlatformMenuItem>[
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
            PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.hideOtherApplications),
            PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.showAllApplications),
          ]),
          // Quit goes through Dart, which asks first while recording.
          PlatformMenuItemGroup(members: <PlatformMenuItem>[
            _macItem(AppCommand.quit),
          ]),
        ]),
        PlatformMenu(label: l10n.record, menus: <PlatformMenuItem>[
          _macItem(AppCommand.record),
          _macItem(AppCommand.pauseOrResume),
        ]),
        PlatformMenu(label: l10n.appMenuView, menus: <PlatformMenuItem>[
          PlatformMenuItemGroup(members: <PlatformMenuItem>[
            _macItem(AppCommand.meetings),
            if (widget.projectsScreenBuilder != null)
              _macItem(AppCommand.projects),
            _macItem(AppCommand.people),
          ]),
          PlatformMenuItemGroup(members: <PlatformMenuItem>[
            _macItem(AppCommand.palette),
          ]),
          const PlatformMenuItemGroup(members: <PlatformMenuItem>[
            PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.toggleFullScreen),
          ]),
        ]),
        PlatformMenu(label: l10n.appMenuWindow, menus: const <PlatformMenuItem>[
          PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.minimizeWindow),
          PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.zoomWindow),
          PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.arrangeWindowsInFront),
        ]),
        PlatformMenu(label: l10n.appMenuHelp, menus: <PlatformMenuItem>[
          _macItem(AppCommand.shortcuts),
        ]),
      ];

  /// The gear at the bottom of the rail on Windows and Linux: Settings first, then the palette,
  /// the shortcuts, About and Quit, each with its key (#224). One button instead of a Settings
  /// button over a separate ≡ menu.
  Widget _appMenu({
    required ({
      IconData icon,
      IconData selectedIcon,
      String label,
      WidgetBuilder builder
    }) destination,
    required bool selected,
    required bool showLabel,
    required VoidCallback openSettings,
  }) {
    MenuItemButton item(AppCommand command, {VoidCallback? onPressed}) =>
        MenuItemButton(
          leadingIcon: Icon(command.icon),
          shortcut: command.activator,
          onPressed: onPressed ?? _handler(command),
          child: Text(command.label),
        );
    return MenuAnchor(
      alignmentOffset: const Offset(8, 0),
      menuChildren: <Widget>[
        item(AppCommand.settings, onPressed: openSettings),
        const Divider(height: 8),
        item(AppCommand.palette),
        item(AppCommand.shortcuts),
        MenuItemButton(
          leadingIcon: const Icon(Icons.info_outline),
          onPressed: () => showAboutKoalino(context),
          child: Text(l10n.about(appName)),
        ),
        const Divider(height: 8),
        item(AppCommand.quit),
      ],
      builder: (BuildContext context, MenuController menu, Widget? child) =>
          Tooltip(
        message: l10n.settingsAndMore,
        child: KeyedSubtree(
          key: appMenuButtonKey,
          child: _RailButton(
            destination: destination,
            selected: selected || menu.isOpen,
            showLabel: showLabel,
            onTap: () => menu.isOpen ? menu.close() : menu.open(),
          ),
        ),
      ),
    );
  }

  /// The destination command of the rail entry labelled `label`.
  AppCommand? _destinationCommand(String label) => label == l10n.meetings
      ? AppCommand.meetings
      : label == l10n.projects
          ? AppCommand.projects
          : label == l10n.people
              ? AppCommand.people
              : label == l10n.settings
                  ? AppCommand.settings
                  : null;

  /// `label` with the key of its destination, for the rail's tooltips.
  String _railTooltip(String label) => switch (_destinationCommand(label)) {
        final AppCommand command => withShortcut(label, command),
        null => label,
      };

  /// The phone or desktop layout around the selected screen.
  Widget _layout(BuildContext context) {
    final destinations = _destinations;
    final int selectedIndex =
        _selectedIndex < destinations.length ? _selectedIndex : 0;
    final WidgetBuilder selectedBuilder = destinations[selectedIndex].builder;
    final Widget selectedScreen;
    if (isDesktopPlatform) {
      // Its own navigator: pages open beside the rail, and Back closes them (#224).
      final GlobalKey<NavigatorState> navigatorKey = _contentNavigator;
      contentNavigatorKey = navigatorKey;
      selectedScreen = KeyedSubtree(
        key: ValueKey<String>(destinations[selectedIndex].label),
        child: Navigator(
          key: navigatorKey,
          onGenerateInitialRoutes: (NavigatorState navigator, String name) =>
              <Route<void>>[
            PageRouteBuilder<void>(
              pageBuilder: (BuildContext context, _, __) =>
                  selectedBuilder(context),
              transitionDuration: Duration.zero,
            ),
          ],
        ),
      );
    } else {
      selectedScreen = KeyedSubtree(
        key: ValueKey<String>(destinations[selectedIndex].label),
        child: Builder(builder: selectedBuilder),
      );
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // Computers always keep the rail (#224); it drops its labels in a narrow window.
        final bool compactRail = constraints.maxWidth < twoPaneBreakpoint;
        if (compactRail && !isDesktopPlatform) {
          // Record floats over Meetings and People; Projects has its own New project button
          // there, and the settings need none. While recording, the bar takes its place.
          final String selectedLabel = destinations[selectedIndex].label;
          final bool recordButton = !_recording &&
              (selectedLabel == l10n.meetings || selectedLabel == l10n.people);
          return Scaffold(
            body: Column(
              children: <Widget>[
                Expanded(child: selectedScreen),
                ..._recordingBar(),
              ],
            ),
            floatingActionButton: recordButton
                ? FloatingActionButton.extended(
                    heroTag: 'record',
                    onPressed: _openRecorder,
                    icon: const Icon(Icons.mic),
                    label: Text(l10n.record),
                  )
                : null,
            bottomNavigationBar: NavigationBar(
              selectedIndex: selectedIndex,
              onDestinationSelected: _selectDestination,
              destinations: <Widget>[
                for (final destination in destinations)
                  NavigationDestination(
                    icon: Icon(destination.icon),
                    selectedIcon: Icon(destination.selectedIcon),
                    label: destination.label,
                  ),
              ],
            ),
          );
        }
        // Settings stays at the bottom of the rail, apart from the destinations (#142).
        final bool settingsApart = widget.settingsScreenBuilder != null;
        final int railCount =
            settingsApart ? destinations.length - 1 : destinations.length;
        return Scaffold(
          body: Row(
            children: <Widget>[
              SafeArea(
                child: NavigationRail(
                  selectedIndex:
                      selectedIndex < railCount ? selectedIndex : null,
                  onDestinationSelected: _selectDestination,
                  labelType: compactRail
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  // The logo tops the rail, so the app shows its own icon (#172); Record sits
                  // under it, the first thing on every screen (#208).
                  leading: Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 12),
                    child: Column(
                      children: <Widget>[
                        const KoalinoLogo(size: 40),
                        const SizedBox(height: 16),
                        KeyedSubtree(
                            key: _recordButtonKey,
                            child: FloatingActionButton(
                              key: const ValueKey<String>('rail-record'),
                              heroTag: 'record',
                              tooltip:
                                  withShortcut(l10n.record, AppCommand.record),
                              elevation: 0,
                              onPressed: _openRecorder,
                              child: const Icon(Icons.mic),
                            )),
                        if (!compactRail) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(l10n.record,
                              style: Theme.of(context).textTheme.labelMedium),
                        ],
                      ],
                    ),
                  ),
                  trailingAtBottom: true,
                  trailing: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        // Windows and Linux: one gear button for Settings and the app's
                        // commands, as in VS Code; macOS has them in its menu bar (#224).
                        if (settingsApart &&
                            isDesktopPlatform &&
                            !usesCommandKey)
                          _appMenu(
                            destination: destinations.last,
                            selected: selectedIndex == railCount,
                            showLabel: !compactRail,
                            openSettings: () => _selectDestination(railCount),
                          )
                        else if (settingsApart)
                          Tooltip(
                            message: _railTooltip(destinations.last.label),
                            child: _RailButton(
                              destination: destinations.last,
                              selected: selectedIndex == railCount,
                              showLabel: !compactRail,
                              onTap: () => _selectDestination(railCount),
                            ),
                          ),
                      ],
                    ),
                  ),
                  destinations: <NavigationRailDestination>[
                    for (final destination in destinations.take(railCount))
                      NavigationRailDestination(
                        icon: Tooltip(
                            message: _railTooltip(destination.label),
                            child: Icon(destination.icon)),
                        selectedIcon: Tooltip(
                            message: _railTooltip(destination.label),
                            child: Icon(destination.selectedIcon)),
                        label: Text(destination.label),
                      ),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: <Widget>[
                    Expanded(child: _withRecordingPanel(selectedScreen)),
                    ..._recordingBar(),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A destination drawn like the rail's own, for Settings at the rail's bottom (#142).
final class _RailButton extends StatelessWidget {
  const _RailButton(
      {required this.destination,
      required this.selected,
      required this.onTap,
      this.showLabel = true});

  /// Whether the label shows under the icon (not in a narrow window's compact rail).
  final bool showLabel;

  final ({
    IconData icon,
    IconData selectedIcon,
    String label,
    WidgetBuilder builder
  }) destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color foreground =
        selected ? colors.onSecondaryContainer : colors.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: const ValueKey<String>('rail-settings'),
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 56,
                height: 32,
                decoration: ShapeDecoration(
                  shape: const StadiumBorder(),
                  color: selected ? colors.secondaryContainer : null,
                ),
                child: Icon(
                    selected ? destination.selectedIcon : destination.icon,
                    color: foreground),
              ),
              if (showLabel) ...<Widget>[
                const SizedBox(height: 4),
                Text(destination.label,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: selected ? colors.onSurface : foreground)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The bar shown while a recording runs and the recorder page is closed (#208): what is being
/// recorded, Pause or Resume, Stop, and a tap anywhere else reopens the recorder.
final class RecordingBar extends StatelessWidget {
  /// Inputs: the app's `controller`; `onOpen` opens the recorder page.
  /// Outputs: the bar. Side effects: pauses, resumes or stops the recording when asked.
  const RecordingBar(
      {required this.controller, required this.onOpen, super.key})
      : super();

  final RecordingController controller;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool paused = controller.state == RecordingUiState.paused;
    final bool busy = controller.state == RecordingUiState.stopping;
    final String status = paused ? l10n.pausedNow : l10n.recordingNow;
    return Material(
      key: const ValueKey<String>('recording-bar'),
      color: colors.secondaryContainer,
      child: SafeArea(
        top: false,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
            child: Row(
              children: <Widget>[
                Icon(paused ? Icons.pause_circle : Icons.fiber_manual_record,
                    color: paused ? colors.onSecondaryContainer : colors.error,
                    size: 18),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        controller.activeTitle ?? status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(color: colors.onSecondaryContainer),
                      ),
                      if (controller.activeTitle != null)
                        Text(status,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colors.onSecondaryContainer)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: paused ? l10n.resume : l10n.pause,
                  onPressed: busy
                      ? null
                      : () => paused
                          ? controller.resumeRecording()
                          : controller.pauseRecording(),
                  icon: Icon(paused ? Icons.play_arrow : Icons.pause),
                ),
                IconButton(
                  tooltip: l10n.stop,
                  onPressed: busy ? null : controller.stopRecording,
                  icon: const Icon(Icons.stop),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The ≡ app menu's button on Windows and Linux, for tests.
const Key appMenuButtonKey = ValueKey<String>('app-menu');
