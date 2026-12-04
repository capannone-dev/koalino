// The meeting list on computers (#225): a header with an instant title filter (Enter searches the
// transcripts), New meeting and a ⋯ menu; compact rows grouped by date (Today, Yesterday, …);
// and the keys and clicks of a desktop list. ↑ ↓ Home End PgUp PgDn move the selection and the
// meeting beside the list follows; Ctrl/⌘-click and Shift-click choose several meetings;
// Ctrl/⌘+A chooses all; Delete asks, then deletes; F2 renames; F5 reloads.
//
// Phones keep the touch list in `meeting_list_screen.dart`. The row's context menu and its
// actions stay there too: this pane asks `rowWrapper` to add them around each row.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:note_taker_ui/controllers/meeting_list_controller.dart';
import 'package:note_taker_ui/infrastructure/meeting_bridge.dart';
import 'package:note_taker_ui/l10n/l10n.dart';
import 'package:note_taker_ui/presentation/app_commands.dart';
import 'package:note_taker_ui/presentation/desktop_platform.dart';
import 'package:note_taker_ui/presentation/home_shell.dart';
import 'package:note_taker_ui/presentation/meeting_groups.dart';
import 'package:note_taker_ui/presentation/meeting_time.dart';

/// Height of a meeting row, and of a date header, in logical pixels.
const double desktopMeetingRowHeight = 56;
const double _groupHeaderHeight = 32;

/// The filter field, for tests.
const Key meetingFilterFieldKey = ValueKey<String>('meeting-filter');

/// The list's keyboard focus, for tests.
const Key desktopMeetingListKey = ValueKey<String>('desktop-meeting-list');

/// Adds the row's context menu (right-click, ⋯, Shift+F10) and screen-reader actions around a
/// row. `showMenu` is given to the row's hover ⋯ button.
typedef MeetingRowWrapper = Widget Function(
    BuildContext context, MeetingSummary meeting, Widget row);

/// The desktop meeting list pane. See the file header.
final class DesktopMeetingPane extends StatefulWidget {
  /// Creates the pane.
  ///
  /// Inputs: the shared meeting `controller`; the batch `selection` and its callbacks; `onOpen`
  /// shows a meeting (beside the list, or as a page in a narrow window); `twoPane` says whether
  /// the meeting shows beside the list (then the newest is chosen at once); `rowWrapper` adds
  /// each row's menu; `onDelete` and `onRename` act on the meeting under the cursor;
  /// `onNewMeeting`, `onSearchTranscripts` and `menuItems` fill the header.
  /// Outputs: The pane. Side effects: Selects meetings through the controller.
  const DesktopMeetingPane({
    required this.controller,
    required this.selection,
    required this.onToggleSelected,
    required this.onSelectAll,
    required this.onSelectRange,
    required this.onOpen,
    required this.twoPane,
    required this.rowWrapper,
    required this.onDelete,
    required this.onRename,
    required this.filterFocus,
    this.onNewMeeting,
    this.onSearchTranscripts,
    this.menuItems = const <Widget>[],
    super.key,
  });

  final MeetingListController controller;
  final Set<String> selection;
  final ValueChanged<MeetingSummary> onToggleSelected;
  final ValueChanged<List<String>> onSelectAll;
  final ValueChanged<List<String>> onSelectRange;
  final ValueChanged<MeetingSummary> onOpen;
  final bool twoPane;
  final MeetingRowWrapper rowWrapper;
  final Future<void> Function(MeetingSummary meeting) onDelete;
  final Future<void> Function(MeetingSummary meeting) onRename;

  /// The filter's focus, so Ctrl/⌘+F and `/` can move there from anywhere on the screen.
  final FocusNode filterFocus;
  final VoidCallback? onNewMeeting;
  final ValueChanged<String>? onSearchTranscripts;
  final List<Widget> menuItems;

  @override
  State<DesktopMeetingPane> createState() => _DesktopMeetingPaneState();
}

final class _DesktopMeetingPaneState extends State<DesktopMeetingPane> {
  final TextEditingController _filter = TextEditingController();
  final FocusNode _listFocus = FocusNode(debugLabel: 'meeting list');
  final ScrollController _scroll = ScrollController();

  /// Whether the newest meeting was already chosen for the owner, once per pane.
  bool _autoSelected = false;

  @override
  void initState() {
    super.initState();
    _filter.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _filter.dispose();
    _listFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The meetings shown, newest first, whose titles contain the filter's text.
  List<MeetingSummary> get _visible {
    final String needle = _filter.text.trim().toLowerCase();
    return <MeetingSummary>[
      for (final MeetingSummary meeting in widget.controller.meetings.reversed)
        if (needle.isEmpty || meeting.title.toLowerCase().contains(needle))
          meeting,
    ];
  }

  /// Moves the selection `step` meetings (negative: up), or to an end when `toEnd` is set.
  void _move(List<MeetingSummary> visible, int step, {bool? toEnd}) {
    if (visible.isEmpty) {
      return;
    }
    final int current = visible.indexWhere((MeetingSummary meeting) =>
        meeting.meetingId == widget.controller.selectedMeetingId);
    final int target = switch (toEnd) {
      true => visible.length - 1,
      false => 0,
      null =>
        current < 0 ? 0 : (current + step).clamp(0, visible.length - 1).toInt(),
    };
    unawaited(widget.controller.selectMeeting(visible[target].meetingId));
    _ensureVisible(visible, target);
  }

  /// Scrolls so the row at `index` of `visible` is in view.
  void _ensureVisible(List<MeetingSummary> visible, int index) {
    if (!_scroll.hasClients) {
      return;
    }
    final List<MeetingGroup> groups = _groups(visible);
    double top = 0;
    int seen = 0;
    for (final MeetingGroup group in groups) {
      top += _groupHeaderHeight;
      if (index < seen + group.meetings.length) {
        top += (index - seen) * desktopMeetingRowHeight;
        break;
      }
      top += group.meetings.length * desktopMeetingRowHeight;
      seen += group.meetings.length;
    }
    final ScrollPosition position = _scroll.position;
    final double bottom = top + desktopMeetingRowHeight;
    if (top - _groupHeaderHeight < position.pixels) {
      _scroll.jumpTo((top - _groupHeaderHeight)
          .clamp(position.minScrollExtent, position.maxScrollExtent));
    } else if (bottom > position.pixels + position.viewportDimension) {
      _scroll.jumpTo((bottom - position.viewportDimension)
          .clamp(position.minScrollExtent, position.maxScrollExtent));
    }
  }

  List<MeetingGroup> _groups(List<MeetingSummary> visible) =>
      groupMeetingsByPeriod(visible, DateTime.now(),
          firstDayOfWeekIndex:
              MaterialLocalizations.of(context).firstDayOfWeekIndex);

  /// The meeting under the cursor, if it is shown.
  MeetingSummary? _cursor(List<MeetingSummary> visible) {
    for (final MeetingSummary meeting in visible) {
      if (meeting.meetingId == widget.controller.selectedMeetingId) {
        return meeting;
      }
    }
    return null;
  }

  KeyEventResult _onListKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final List<MeetingSummary> visible = _visible;
    final LogicalKeyboardKey key = event.logicalKey;
    final HardwareKeyboard keyboard = HardwareKeyboard.instance;
    final bool mod =
        usesCommandKey ? keyboard.isMetaPressed : keyboard.isControlPressed;
    final int page = (_scroll.hasClients
            ? _scroll.position.viewportDimension ~/ desktopMeetingRowHeight
            : 8)
        .clamp(1, 50);
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(visible, 1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _move(visible, -1);
    } else if (key == LogicalKeyboardKey.pageDown) {
      _move(visible, page);
    } else if (key == LogicalKeyboardKey.pageUp) {
      _move(visible, -page);
    } else if (key == LogicalKeyboardKey.home) {
      _move(visible, 0, toEnd: false);
    } else if (key == LogicalKeyboardKey.end) {
      _move(visible, 0, toEnd: true);
    } else if (mod && key == LogicalKeyboardKey.keyA) {
      widget.onSelectAll(<String>[
        for (final MeetingSummary meeting in visible) meeting.meetingId
      ]);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      final MeetingSummary? meeting = _cursor(visible);
      if (meeting == null) {
        return KeyEventResult.ignored;
      }
      if (widget.twoPane) {
        // Into the meeting beside the list.
        node.nextFocus();
      } else {
        widget.onOpen(meeting);
      }
    } else if (key == LogicalKeyboardKey.f2 ||
        (usesCommandKey && key == LogicalKeyboardKey.enter)) {
      if (_cursor(visible) case final MeetingSummary meeting) {
        unawaited(widget.onRename(meeting));
      }
    } else if (key == LogicalKeyboardKey.delete ||
        (key == LogicalKeyboardKey.backspace &&
            (!usesCommandKey || keyboard.isMetaPressed))) {
      if (_cursor(visible) case final MeetingSummary meeting) {
        unawaited(widget.onDelete(meeting));
      }
    } else if (key == LogicalKeyboardKey.f5) {
      unawaited(widget.controller.loadMeetings());
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// A click: Ctrl/⌘ adds or removes the meeting from the selection, Shift chooses the range
  /// from the meeting shown, otherwise the meeting opens.
  void _onRowTap(List<MeetingSummary> visible, MeetingSummary meeting) {
    _listFocus.requestFocus();
    final HardwareKeyboard keyboard = HardwareKeyboard.instance;
    final bool mod =
        usesCommandKey ? keyboard.isMetaPressed : keyboard.isControlPressed;
    if (mod) {
      widget.onToggleSelected(meeting);
      return;
    }
    if (keyboard.isShiftPressed) {
      final int from = visible.indexWhere((MeetingSummary m) =>
          m.meetingId == widget.controller.selectedMeetingId);
      final int to = visible.indexOf(meeting);
      if (from >= 0 && to >= 0) {
        final int start = from < to ? from : to;
        final int end = from < to ? to : from;
        widget.onSelectRange(<String>[
          for (int index = start; index <= end; index++)
            visible[index].meetingId,
        ]);
        return;
      }
    }
    if (widget.selection.isNotEmpty) {
      widget.onToggleSelected(meeting);
      return;
    }
    widget.onOpen(meeting);
  }

  /// Chooses the newest meeting when the list first shows beside an empty detail.
  void _autoSelect(List<MeetingSummary> visible) {
    if (_autoSelected ||
        !widget.twoPane ||
        visible.isEmpty ||
        widget.controller.selectedMeetingId != null) {
      return;
    }
    _autoSelected = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.controller.selectedMeetingId == null) {
        unawaited(widget.controller.selectMeeting(visible.first.meetingId));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _header(context),
        Expanded(
          child: AnimatedBuilder(
            animation: widget.controller,
            builder: (BuildContext context, Widget? child) => _body(context),
          ),
        ),
      ],
    );
  }

  /// The filter, New meeting and the ⋯ menu.
  Widget _header(BuildContext context) {
    final ValueChanged<String>? search = widget.onSearchTranscripts;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: CallbackShortcuts(
              bindings: <ShortcutActivator, VoidCallback>{
                // Escape clears the filter, then leaves it; ↓ goes into the list.
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  if (_filter.text.isNotEmpty) {
                    _filter.clear();
                  } else {
                    _listFocus.requestFocus();
                  }
                },
                const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                    _listFocus.requestFocus(),
              },
              child: TextField(
                key: meetingFilterFieldKey,
                controller: _filter,
                focusNode: widget.filterFocus,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search, size: 20),
                  hintText: '${l10n.filterMeetings} '
                      '(${shortcutLabel(mod(LogicalKeyboardKey.keyF))})',
                  border: const OutlineInputBorder(),
                  suffixIcon: _filter.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: l10n.clearFilter,
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: _filter.clear,
                        ),
                ),
                onSubmitted: search == null
                    ? null
                    : (String query) {
                        if (query.trim().isNotEmpty) {
                          search(query.trim());
                        }
                      },
              ),
            ),
          ),
          if (widget.onNewMeeting case final VoidCallback newMeeting)
            IconButton(
              key: const ValueKey<String>('new-meeting'),
              tooltip: l10n.newMeeting,
              icon: const Icon(Icons.note_add_outlined),
              onPressed: newMeeting,
            ),
          if (widget.menuItems.isNotEmpty)
            MenuAnchor(
              menuChildren: widget.menuItems,
              builder: (BuildContext context, MenuController menu, _) =>
                  IconButton(
                key: const ValueKey<String>('meeting-list-menu'),
                tooltip: l10n.moreActions,
                icon: const Icon(Icons.more_vert),
                onPressed: () => menu.isOpen ? menu.close() : menu.open(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final MeetingListController controller = widget.controller;
    if (controller.isLoading && controller.meetings.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (controller.errorMessage case final String errorMessage) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(errorMessage),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: controller.loadMeetings,
              child: Text(l10n.retry),
            ),
          ],
        ),
      );
    }
    if (controller.meetings.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.event_note,
                  size: 48, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(height: 12),
              Text(l10n.noMeetingsYet, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(l10n.recordingsYouStartAppearHere,
                  textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => HomeShell.openRecorder(context),
                icon: const Icon(Icons.mic),
                label: Text(l10n.recordAMeeting),
              ),
            ],
          ),
        ),
      );
    }
    final List<MeetingSummary> visible = _visible;
    _autoSelect(visible);
    if (visible.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(l10n.noMeetingMatches,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      );
    }
    final List<MeetingGroup> groups = _groups(visible);
    final List<Widget> items = <Widget>[
      for (final MeetingGroup group in groups) ...<Widget>[
        _GroupHeader(label: group.label),
        for (final MeetingSummary meeting in group.meetings)
          widget.rowWrapper(
            context,
            meeting,
            _DesktopMeetingRow(
              meeting: meeting,
              current: meeting.meetingId == controller.selectedMeetingId,
              chosen: widget.selection.contains(meeting.meetingId),
              selecting: widget.selection.isNotEmpty,
              onTap: () => _onRowTap(visible, meeting),
              onToggleSelected: () => widget.onToggleSelected(meeting),
            ),
          ),
      ],
    ];
    return Focus(
      key: desktopMeetingListKey,
      focusNode: _listFocus,
      // The list has the keyboard when the screen opens, so ↑ ↓ work at once.
      autofocus: true,
      onKeyEvent: _onListKey,
      child: ListView(
        controller: _scroll,
        padding: const EdgeInsets.only(bottom: 8),
        children: items,
      ),
    );
  }
}

/// A date group's header ("Today", "November").
final class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SizedBox(
      height: _groupHeaderHeight,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 16, top: 10),
        child: Semantics(
          header: true,
          child: Text(
            label.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

/// A compact meeting row: the title on one line, then when, how long and where.
final class _DesktopMeetingRow extends StatefulWidget {
  const _DesktopMeetingRow({
    required this.meeting,
    required this.current,
    required this.chosen,
    required this.selecting,
    required this.onTap,
    required this.onToggleSelected,
  });

  final MeetingSummary meeting;

  /// Whether this meeting is the one shown (the list's cursor).
  final bool current;

  /// Whether it is in the batch selection.
  final bool chosen;
  final bool selecting;
  final VoidCallback onTap;
  final VoidCallback onToggleSelected;

  @override
  State<_DesktopMeetingRow> createState() => _DesktopMeetingRowState();
}

final class _DesktopMeetingRowState extends State<_DesktopMeetingRow> {
  bool _hovered = false;

  /// The time of day within the recent groups, else the day and the time.
  String _when() {
    final MeetingSummary meeting = widget.meeting;
    final DateTime local = meeting.createdAt.toLocal();
    final String locale = dateLocale();
    final MeetingPeriod period = meetingPeriodOf(
        meeting.createdAt, DateTime.now(),
        firstDayOfWeekIndex:
            MaterialLocalizations.of(context).firstDayOfWeekIndex);
    final String time = DateFormat.jm(locale).format(local);
    return switch (period) {
      TodayPeriod() || YesterdayPeriod() => time,
      ThisWeekPeriod() => '${DateFormat.E(locale).format(local)} $time',
      MonthPeriod() => '${DateFormat.MMMd(locale).format(local)} $time',
    };
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final MeetingSummary meeting = widget.meeting;
    final bool highlighted =
        widget.chosen || (!widget.selecting && widget.current);
    final String meta = <String>[
      _when(),
      // A meeting without a recording (notes, files) shows no "0:00".
      if (meeting.durationMs > 0) formatMeetingDuration(meeting.durationMs),
      if (meeting.recordedOnLabel case final String devices) devices,
    ].join(' · ');
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Material(
          color: highlighted
              ? colors.secondaryContainer
              : _hovered
                  ? colors.onSurface.withValues(alpha: 0.05)
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            canRequestFocus: false,
            onTap: widget.onTap,
            child: SizedBox(
              height: desktopMeetingRowHeight,
              child: Row(
                children: <Widget>[
                  if (widget.selecting)
                    Checkbox(
                      key: ValueKey<String>('select-${meeting.meetingId}'),
                      value: widget.chosen,
                      onChanged: (_) => widget.onToggleSelected(),
                    )
                  else
                    const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Tooltip(
                          message: meeting.title,
                          waitDuration: const Duration(milliseconds: 800),
                          child: Text(
                            meeting.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: highlighted
                                    ? colors.onSecondaryContainer
                                    : null),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: highlighted
                                  ? colors.onSecondaryContainer
                                  : colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  // The row's menu, under the pointer only, so rows stay quiet (#225).
                  if (_hovered && !widget.selecting)
                    Builder(
                      builder: (BuildContext context) => IconButton(
                        key: ValueKey<String>('more-${meeting.meetingId}'),
                        tooltip: l10n.moreActions,
                        icon: const Icon(Icons.more_horiz, size: 20),
                        onPressed: () =>
                            DesktopRowMenu.of(context)?.call(context),
                      ),
                    )
                  else
                    const SizedBox(width: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Hands a row's ⋯ button the row's menu, which the row wrapper (in `meeting_list_screen.dart`)
/// owns.
final class DesktopRowMenu extends InheritedWidget {
  /// Provides `open` to the row below.
  const DesktopRowMenu({required this.open, required super.child, super.key});

  /// Opens the menu under the given context's widget.
  final void Function(BuildContext anchor) open;

  /// The nearest row's menu opener, or `null`.
  static void Function(BuildContext anchor)? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DesktopRowMenu>()?.open;

  @override
  bool updateShouldNotify(DesktopRowMenu oldWidget) => false;
}
