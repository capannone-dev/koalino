// The recorder on computers (#226). Instead of a full-window page:
//
// - Record (the rail's button, Ctrl/⌘+Shift+R, R, the tray) opens a small popover beside the
//   button: the title (typed at once), the language, and Start; Enter starts, Escape closes.
// - While recording, a strip under the content shows the state, the time, the title, the
//   microphone level, Pause or Resume, Stop (asking first after 10 s), Attach files and Mark.
// - The strip opens a side panel with the live transcript and a notes field: each line typed is
//   added to the meeting's notes with the recording time, and Mark (Ctrl/⌘+Shift+M) adds a
//   starred time.
//
// Phones keep the recorder page (`recording_screen.dart`).

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:note_taker_ui/controllers/live_transcript_controller.dart';
import 'package:note_taker_ui/controllers/meeting_attachments_controller.dart';
import 'package:note_taker_ui/controllers/meeting_edit_controller.dart';
import 'package:note_taker_ui/controllers/recording_controller.dart';
import 'package:note_taker_ui/controllers/transcription_language_controller.dart';
import 'package:note_taker_ui/controllers/automatic_model_fetcher.dart';
import 'package:note_taker_ui/infrastructure/desktop_handoff.dart'
    show openWithSystem;
import 'package:note_taker_ui/infrastructure/input_level.dart';
import 'package:note_taker_ui/infrastructure/seen_tips_store.dart';
import 'package:note_taker_ui/infrastructure/meeting_bridge.dart';
import 'package:note_taker_ui/l10n/l10n.dart';
import 'package:note_taker_ui/presentation/app_commands.dart';
import 'package:note_taker_ui/presentation/level_meter.dart';
import 'package:note_taker_ui/presentation/recording_screen.dart';
import 'package:note_taker_ui/presentation/resizable_pane.dart';

/// What the desktop recorder uses besides the recording controller; each part is optional, and
/// what it adds is left out without it (tests pass only some).
final class DesktopRecorderParts {
  /// Creates the parts. Inputs: the controllers the recorder page also uses; `readLevel`, the
  /// microphone level's source. Outputs: The parts. Side effects: None.
  const DesktopRecorderParts({
    this.languageController,
    this.liveTranscriptController,
    this.modelFetcher,
    this.editController,
    this.activeMeetingId,
    this.attachmentsController,
    this.readLevel = readInputLevel,
    this.trayMissing,
    this.tipsStore = const FileSeenTipsStore(),
  });

  final TranscriptionLanguageController? languageController;
  final LiveTranscriptController? liveTranscriptController;
  final AutomaticModelFetcher? modelFetcher;

  /// Writes the notes typed while recording and the marks.
  final MeetingEditController? editController;

  /// Reads the meeting being recorded from the core.
  final Future<String?> Function()? activeMeetingId;
  final MeetingAttachmentsController? attachmentsController;
  final InputLevelReader readLevel;

  /// `true` once the desktop is known to show no tray icon: Linux then suggests GNOME's
  /// AppIndicator extension once (#226).
  final ValueListenable<bool>? trayMissing;

  /// Remembers that the tray hint was dismissed.
  final SeenTipsStore tipsStore;
}

/// The tray hint's name in the tips store.
const String gnomeTrayTip = 'gnome-tray-extension';

/// The extension's page.
const String _appIndicatorExtensionUrl =
    'https://extensions.gnome.org/extension/615/appindicator-support/';

/// Suggests GNOME's AppIndicator extension once, on Linux without a tray (#226).
final class TrayHint extends StatefulWidget {
  /// Creates the hint. Inputs: `missing` and the tips `store`. Outputs: The hint, or nothing.
  /// Side effects: Dismissing it records that in the store; Learn how opens the browser.
  const TrayHint({required this.missing, required this.store, super.key});

  final ValueListenable<bool> missing;
  final SeenTipsStore store;

  @override
  State<TrayHint> createState() => _TrayHintState();
}

final class _TrayHintState extends State<TrayHint> {
  late final Future<bool> _seen = widget.store.seen(gnomeTrayTip);
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: widget.missing,
        builder: (BuildContext context, bool missing, Widget? child) =>
            FutureBuilder<bool>(
          future: _seen,
          builder: (BuildContext context, AsyncSnapshot<bool> seen) {
            if (!missing || _dismissed || seen.data != false) {
              return const SizedBox.shrink();
            }
            final ThemeData theme = Theme.of(context);
            return Card(
              key: const ValueKey<String>('tray-hint'),
              margin: const EdgeInsets.only(bottom: 12),
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 8, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(l10n.gnomeTrayHint, style: theme.textTheme.bodySmall),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        TextButton(
                          onPressed: () => unawaited(
                              openWithSystem(_appIndicatorExtensionUrl)
                                  .catchError((Object _) {})),
                          child: Text(l10n.learnHow),
                        ),
                        TextButton(
                          onPressed: () {
                            setState(() => _dismissed = true);
                            unawaited(widget.store.markSeen(gnomeTrayTip));
                          },
                          child: Text(l10n.gotIt),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
}

/// The popover's title field, for tests.
const Key recordStartTitleKey = ValueKey<String>('record-start-title');

/// The popover's Start button, for tests.
const Key recordStartButtonKey = ValueKey<String>('record-start');

/// The recording strip, for tests.
const Key recordingStripKey = ValueKey<String>('recording-strip');

/// The side panel's notes field, for tests.
const Key quickNoteFieldKey = ValueKey<String>('quick-note');

/// The recording side panel, for tests.
const Key recordingPanelKey = ValueKey<String>('recording-panel');

/// Opens the start popover beside `anchor` (the Record button), or at the top of the window.
///
/// Inputs: The context, the controller, the parts and the anchor in global coordinates.
/// Outputs: Completes when the popover closes. Side effects: May start a recording.
Future<void> showRecordStartPopover(BuildContext context,
        {required RecordingController controller,
        required DesktopRecorderParts parts,
        Rect? anchor}) =>
    Navigator.of(context, rootNavigator: true).push(_PopoverRoute(
      anchor: anchor,
      label: l10n.newRecording,
      child: RecordStartPopover(controller: controller, parts: parts),
    ));

/// A popover placed beside an anchor, closed by Escape or a click outside.
final class _PopoverRoute extends PopupRoute<void> {
  _PopoverRoute(
      {required this.anchor, required this.label, required this.child});

  final Rect? anchor;
  final String label;
  final Widget child;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => label;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 120);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation) =>
      CustomSingleChildLayout(
        delegate: _PopoverLayout(anchor),
        child: FadeTransition(opacity: animation, child: child),
      );
}

/// Places the popover to the right of its anchor, kept inside the window.
final class _PopoverLayout extends SingleChildLayoutDelegate {
  _PopoverLayout(this.anchor);

  final Rect? anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(Size(constraints.maxWidth.clamp(0, 380).toDouble(),
          constraints.maxHeight - 16));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final Rect? at = anchor;
    final Offset wanted = at == null
        ? Offset((size.width - childSize.width) / 2, 48)
        : Offset(at.right + 8, at.top);
    return Offset(
      wanted.dx.clamp(
          8, (size.width - childSize.width - 8).clamp(8, double.infinity)),
      wanted.dy.clamp(
          8, (size.height - childSize.height - 8).clamp(8, double.infinity)),
    );
  }

  @override
  bool shouldRelayout(_PopoverLayout oldDelegate) =>
      anchor != oldDelegate.anchor;
}

/// The start popover's content: title, language, Start. See the file header.
final class RecordStartPopover extends StatefulWidget {
  /// Creates the content. Inputs: the controller and the parts. Outputs: The card.
  /// Side effects: Starts a recording on Start or Enter, then closes its route.
  const RecordStartPopover(
      {required this.controller, required this.parts, super.key});

  final RecordingController controller;
  final DesktopRecorderParts parts;

  @override
  State<RecordStartPopover> createState() => _RecordStartPopoverState();
}

final class _RecordStartPopoverState extends State<RecordStartPopover> {
  final TextEditingController _title = TextEditingController();
  bool _starting = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  /// Starts the recording; closes on success, else shows why.
  Future<void> _start() async {
    if (_starting) return;
    setState(() => _starting = true);
    await widget.controller.startRecording(title: _title.text);
    if (!mounted) return;
    setState(() => _starting = false);
    if (widget.controller.errorMessage == null) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final RecordingController controller = widget.controller;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Material(
        elevation: 8,
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ListenableBuilder(
            listenable: controller,
            builder: (BuildContext context, Widget? child) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(l10n.newRecording, style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                if (widget.parts.trayMissing
                    case final ValueListenable<bool> missing
                    when Platform.isLinux)
                  TrayHint(missing: missing, store: widget.parts.tipsStore),
                if (widget.parts.modelFetcher
                    case final AutomaticModelFetcher fetcher)
                  ModelDownloadBanner(fetcher: fetcher),
                TextField(
                  key: recordStartTitleKey,
                  controller: _title,
                  autofocus: true,
                  enabled: !_starting,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: l10n.meetingTitle,
                    hintText: l10n.enterMeetingTitleOptional,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => unawaited(_start()),
                ),
                if (widget.parts.languageController
                    case final TranscriptionLanguageController
                        languages) ...<Widget>[
                  const SizedBox(height: 12),
                  LanguageSelector(
                      controller: languages, isRecordingActive: false),
                ],
                if (controller.errorMessage
                    case final String message) ...<Widget>[
                  const SizedBox(height: 12),
                  RecordingErrorCard(
                      message: message, detail: controller.errorDetail),
                ],
                const SizedBox(height: 16),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FilledButton.icon(
                    key: recordStartButtonKey,
                    onPressed: _starting ? null : () => unawaited(_start()),
                    icon: _starting
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.fiber_manual_record),
                    label: Text(l10n.startRecordingButton),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The recording time as `12:41`, or `1:02:41` past an hour, for notes and marks.
///
/// Inputs: The time recorded. Outputs: The text. Side effects: None.
String formatMarkTime(Duration recorded) {
  final int seconds = recorded.isNegative ? 0 : recorded.inSeconds;
  final String mm = (seconds ~/ 60 % 60).toString().padLeft(2, '0');
  final String ss = (seconds % 60).toString().padLeft(2, '0');
  return seconds >= 3600 ? '${seconds ~/ 3600}:$mm:$ss' : '$mm:$ss';
}

/// Adds `line` at the end of the meeting's notes.
///
/// Inputs: The edit controller, the meeting and the line. Outputs: `null` once saved, or why not.
/// Side effects: Reads the notes if not loaded, then writes them (they sync to paired devices).
Future<String?> appendToMeetingNotes(
    MeetingEditController edits, String meetingId, String line) async {
  if (edits.notesFor(meetingId) == null) {
    await edits.loadNotes(meetingId);
  }
  if (edits.loadErrorFor(meetingId) case final String error) {
    return error;
  }
  final String current = (edits.notesFor(meetingId) ?? '').trimRight();
  return edits.saveNotes(
      meetingId, current.isEmpty ? line : '$current\n\n$line');
}

/// Marks the current moment in the recorded meeting's notes (`★ **12:41**`) and says so.
///
/// Inputs: A context with a `ScaffoldMessenger`, the controller and the parts.
/// Outputs: Completes when saved. Side effects: Writes the meeting's notes; shows a snack bar.
Future<void> markRecordingMoment(BuildContext context,
    {required RecordingController controller,
    required DesktopRecorderParts parts}) async {
  final MeetingEditController? edits = parts.editController;
  final Future<String?> Function()? activeMeetingId = parts.activeMeetingId;
  if (edits == null || activeMeetingId == null) return;
  final String time = formatMarkTime(controller.recordedTime);
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  final String? meetingId = await activeMeetingId();
  if (meetingId == null) {
    messenger?.showSnackBar(
        SnackBar(content: Text(l10n.theRecordingIsStillStartingTry)));
    return;
  }
  final String? error =
      await appendToMeetingNotes(edits, meetingId, '★ **$time**');
  messenger?.showSnackBar(SnackBar(
      duration: const Duration(seconds: 2),
      content: Text(error ?? l10n.momentMarked(time))));
}

/// Stops the recording, asking first when it is longer than 10 seconds.
///
/// Inputs: The context and the controller. Outputs: Completes when stopped or declined.
/// Side effects: May show a dialog; stops the recording.
Future<void> stopRecordingAsking(
    BuildContext context, RecordingController controller) async {
  if (controller.recordedTime > const Duration(seconds: 10)) {
    final bool? stop = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(l10n.stopRecordingQuestion),
        content: Text(l10n.stopRecordingExplanation),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.cancel)),
          FilledButton(
              autofocus: true,
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.stopRecording)),
        ],
      ),
    );
    if (stop != true) return;
  }
  await controller.stopRecording();
}

/// The strip under the content while recording. See the file header.
final class RecordingStrip extends StatefulWidget {
  /// Creates the strip.
  ///
  /// Inputs: the controller and parts; whether the side panel is open and how to toggle it.
  /// Outputs: The strip. Side effects: Pauses, resumes, stops, marks or attaches when asked.
  const RecordingStrip({
    required this.controller,
    required this.parts,
    required this.panelOpen,
    required this.onTogglePanel,
    super.key,
  });

  final RecordingController controller;
  final DesktopRecorderParts parts;
  final bool panelOpen;
  final VoidCallback onTogglePanel;

  @override
  State<RecordingStrip> createState() => _RecordingStripState();
}

final class _RecordingStripState extends State<RecordingStrip> {
  /// Redraws the time every second.
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.controller.state == RecordingUiState.recording) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _attach() async {
    final MeetingAttachmentsController? attachments =
        widget.parts.attachmentsController;
    final String? meetingId = await widget.parts.activeMeetingId?.call();
    if (attachments == null || meetingId == null || !mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String? message = await attachments.attachFiles(meetingId);
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final RecordingController controller = widget.controller;
    final RecordingUiState state = controller.state;
    final bool paused = state == RecordingUiState.paused;
    final bool stopping = state == RecordingUiState.stopping;
    final bool canEdit = widget.parts.editController != null &&
        widget.parts.activeMeetingId != null;
    final String status = stopping
        ? l10n.finishingTranscription
        : paused
            ? l10n.pausedNow
            : l10n.recordingNow;
    return Material(
      key: recordingStripKey,
      color: paused ? colors.tertiaryContainer : colors.errorContainer,
      child: InkWell(
        onTap: widget.onTogglePanel,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(
            children: <Widget>[
              Icon(paused ? Icons.pause_circle : Icons.fiber_manual_record,
                  size: 18,
                  color: paused ? colors.onTertiaryContainer : colors.error),
              const SizedBox(width: 8),
              Text(status.toUpperCase(),
                  style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700, letterSpacing: 0.8)),
              const SizedBox(width: 12),
              Text(formatRecordedTime(controller.recordedTime),
                  style: theme.textTheme.titleSmall?.copyWith(
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures()
                      ])),
              const SizedBox(width: 16),
              Expanded(
                child: Text(controller.activeTitle ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium),
              ),
              LevelMeter(
                  active: state == RecordingUiState.recording,
                  read: widget.parts.readLevel),
              const SizedBox(width: 8),
              IconButton(
                tooltip: withShortcut(paused ? l10n.resume : l10n.pause,
                    AppCommand.pauseOrResume),
                onPressed: stopping
                    ? null
                    : () => unawaited(paused
                        ? controller.resumeRecording()
                        : controller.pauseRecording()),
                icon: Icon(paused ? Icons.play_arrow : Icons.pause),
              ),
              IconButton(
                tooltip:
                    withShortcut(l10n.stopRecording, AppCommand.stopRecording),
                onPressed: stopping
                    ? null
                    : () => unawaited(stopRecordingAsking(context, controller)),
                icon: const Icon(Icons.stop),
              ),
              if (widget.parts.attachmentsController != null &&
                  widget.parts.activeMeetingId != null)
                IconButton(
                  tooltip: l10n.attachFiles,
                  onPressed: stopping ? null : () => unawaited(_attach()),
                  icon: const Icon(Icons.attach_file),
                ),
              if (canEdit)
                TextButton.icon(
                  onPressed: stopping
                      ? null
                      : () => unawaited(markRecordingMoment(context,
                          controller: controller, parts: widget.parts)),
                  icon: const Icon(Icons.star_outline),
                  label: Tooltip(
                      message:
                          withShortcut(l10n.markMoment, AppCommand.markMoment),
                      child: Text(l10n.mark)),
                ),
              IconButton(
                key: const ValueKey<String>('recording-panel-toggle'),
                tooltip: widget.panelOpen
                    ? l10n.hideLiveTranscriptAndNotes
                    : l10n.showLiveTranscriptAndNotes,
                onPressed: widget.onTogglePanel,
                icon: Icon(widget.panelOpen
                    ? Icons.close_fullscreen
                    : Icons.open_in_full),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The side panel while recording: the live transcript and a notes field.
final class RecordingSidePanel extends StatefulWidget {
  /// Creates the panel. Inputs: the controller, the parts, and `onClose`.
  /// Outputs: A resizable panel. Side effects: Writes notes typed in it to the meeting.
  const RecordingSidePanel({
    required this.controller,
    required this.parts,
    required this.onClose,
    super.key,
  });

  final RecordingController controller;
  final DesktopRecorderParts parts;
  final VoidCallback onClose;

  @override
  State<RecordingSidePanel> createState() => _RecordingSidePanelState();
}

final class _RecordingSidePanelState extends State<RecordingSidePanel> {
  final TextEditingController _note = TextEditingController();
  final FocusNode _noteFocus = FocusNode(debugLabel: 'quick note');
  final ScrollController _scroll = ScrollController();
  int _shownLines = 0;

  /// Notes saved one after the other, so two quick lines never overwrite each other.
  Future<void> _saving = Future<void>.value();

  /// The notes saved from this panel, newest last, with why one was not saved.
  final List<({String line, String? error})> _added =
      <({String line, String? error})>[];

  @override
  void dispose() {
    _note.dispose();
    _noteFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _submit() {
    final String text = _note.text.trim();
    final MeetingEditController? edits = widget.parts.editController;
    final Future<String?> Function()? activeMeetingId =
        widget.parts.activeMeetingId;
    if (text.isEmpty || edits == null || activeMeetingId == null) return;
    final String line =
        '**${formatMarkTime(widget.controller.recordedTime)}** $text';
    _note.clear();
    _noteFocus.requestFocus();
    _saving = _saving.then((_) async {
      final String? meetingId = await activeMeetingId();
      final String? error = meetingId == null
          ? l10n.theRecordingIsStillStartingTry
          : await appendToMeetingNotes(edits, meetingId, line);
      if (mounted) {
        setState(() => _added.add((line: line, error: error)));
      }
    });
  }

  void _followNewest(int lines) {
    if (lines == _shownLines) return;
    _shownLines = lines;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final LiveTranscriptController? live =
        widget.parts.liveTranscriptController;
    final bool canWrite = widget.parts.editController != null &&
        widget.parts.activeMeetingId != null;
    return ResizablePane(
      key: recordingPanelKey,
      id: 'recording-panel',
      defaultWidth: 380,
      minWidth: 300,
      maxWidth: 560,
      handleAtStart: true,
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
              child: Row(
                children: <Widget>[
                  Expanded(
                      child: Text(l10n.liveTranscript,
                          style: theme.textTheme.titleSmall)),
                  IconButton(
                    tooltip: l10n.hideLiveTranscriptAndNotes,
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: live == null
                  ? const SizedBox.shrink()
                  : ListenableBuilder(
                      listenable: live,
                      builder: (BuildContext context, Widget? child) {
                        final List<MeetingTranscriptSegment> segments =
                            live.segments;
                        _followNewest(segments.length);
                        if (segments.isEmpty) {
                          return Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(l10n.theTranscriptAppearsHereAFew,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant)),
                          );
                        }
                        return ListView.separated(
                          controller: _scroll,
                          padding: const EdgeInsets.all(16),
                          itemCount: segments.length,
                          separatorBuilder: (BuildContext context, int _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (BuildContext context, int index) =>
                              LiveTranscriptLine(segment: segments[index]),
                        );
                      },
                    ),
            ),
            if (canWrite) ...<Widget>[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(l10n.notesDuringRecording,
                    style: theme.textTheme.titleSmall),
              ),
              for (final ({String line, String? error}) added
                  in _added.reversed.take(3).toList().reversed)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                  child: Text(
                    added.error ?? added.line.replaceAll('**', ''),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: added.error == null
                            ? theme.colorScheme.onSurfaceVariant
                            : theme.colorScheme.error),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: TextField(
                  key: quickNoteFieldKey,
                  controller: _note,
                  focusNode: _noteFocus,
                  // Opening the panel is for writing: the field has the keyboard at once.
                  autofocus: true,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    hintText: l10n.quickNoteHint,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _submit(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
