// The owner's editing tools in the app (#96): a Markdown editor page with a preview, a meeting's
// notes section, and a wrapper that lets a transcript segment be corrected by a long press (phones),
// the transcript's right-click menu (computers, #223), or the screen reader's "Edit text" action. Edits are saved by the core; these
// widgets only collect the text and show what came back.

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:note_taker_ui/infrastructure/seen_tips_store.dart';
import 'package:flutter/semantics.dart';
import 'package:note_taker_ui/controllers/meeting_edit_controller.dart';
import 'package:note_taker_ui/controllers/meeting_list_controller.dart';
import 'package:note_taker_ui/infrastructure/meeting_bridge.dart';
import 'package:note_taker_ui/presentation/markdown_view.dart';
import 'package:note_taker_ui/l10n/l10n.dart';
import 'package:note_taker_ui/presentation/desktop_platform.dart';
import 'package:note_taker_ui/presentation/quiet_hint.dart';
import 'package:note_taker_ui/presentation/app_commands.dart';
import 'package:note_taker_ui/presentation/inline_notes_editor.dart';

/// Key of the Markdown editor's text field, for tests.
const Key markdownEditorFieldKey = ValueKey<String>('markdown-editor-field');

/// Key of the segment editor's text field, for tests.
const Key segmentEditFieldKey = ValueKey<String>('segment-edit-field');

/// Saves edited text: `null` once saved, or a sentence saying why not.
typedef SaveText = Future<String?> Function(String text);

/// Opens the Markdown editor as a page of its own.
///
/// Inputs: The page title, the text to start from, and `onSave`.
/// Outputs: Whether the text was saved. Side effects: Whatever `onSave` does.
Future<bool> showMarkdownEditor(
  BuildContext context, {
  required String title,
  required String initialText,
  required SaveText onSave,
}) async =>
    await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
      builder: (BuildContext context) => MarkdownEditorScreen(
          title: title, initialText: initialText, onSave: onSave),
    )) ??
    false;

/// Edits Markdown text, with a preview as it will be shown.
final class MarkdownEditorScreen extends StatefulWidget {
  /// Creates the editor.
  const MarkdownEditorScreen({
    required this.title,
    required this.initialText,
    required this.onSave,
    super.key,
  });

  final String title;
  final String initialText;
  final SaveText onSave;

  @override
  State<MarkdownEditorScreen> createState() => _MarkdownEditorScreenState();
}

/// Keeps the text, the chosen view and the save state.
final class _MarkdownEditorScreenState extends State<MarkdownEditorScreen> {
  late final TextEditingController _text =
      TextEditingController(text: widget.initialText);
  bool _preview = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Saves the text and closes the page, or shows why it could not.
  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final String? error = await widget.onSave(_text.text);
    if (!mounted) {
      return;
    }
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  /// Whether the text differs from what the page opened with.
  bool get _dirty => _text.text != widget.initialText;

  /// Asks before a page with unsaved changes closes (#227).
  ///
  /// Side effects: Shows a dialog; closes the page when the owner discards or saves.
  Future<void> _confirmLeave() async {
    final String? choice = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(l10n.discardChangesQuestion),
        content: Text(l10n.discardChangesBody),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(context).pop('keep'),
              child: Text(l10n.keepEditing)),
          TextButton(
              onPressed: () => Navigator.of(context).pop('discard'),
              child: Text(l10n.discard)),
          FilledButton(
              autofocus: true,
              onPressed: () => Navigator.of(context).pop('save'),
              child: Text(l10n.save)),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'discard') {
      Navigator.of(context).pop(false);
    } else if (choice == 'save') {
      await _save();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _text,
      builder: (BuildContext context, Widget? child) => PopScope<bool>(
        canPop: !_dirty || _saving,
        onPopInvokedWithResult: (bool didPop, bool? result) {
          if (!didPop) unawaited(_confirmLeave());
        },
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            mod(LogicalKeyboardKey.keyS): () {
              if (!_saving) unawaited(_save());
            },
          },
          child: child!,
        ),
      ),
      child: _page(context),
    );
  }

  Widget _page(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: <Widget>[
          IconButton(
            tooltip: l10n.save,
            icon: const Icon(Icons.check),
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SegmentedButton<bool>(
                  segments: <ButtonSegment<bool>>[
                    ButtonSegment<bool>(
                        value: false,
                        label: Text(l10n.edit),
                        icon: Icon(Icons.edit_outlined)),
                    ButtonSegment<bool>(
                        value: true,
                        label: Text(l10n.preview),
                        icon: Icon(Icons.visibility_outlined)),
                  ],
                  selected: <bool>{_preview},
                  onSelectionChanged: (Set<bool> chosen) =>
                      setState(() => _preview = chosen.single),
                ),
                if (_error case final String error) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(error,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: theme.colorScheme.error)),
                ],
                const SizedBox(height: 12),
                Expanded(
                  child: _preview
                      ? SingleChildScrollView(
                          child: MarkdownView(
                              markdownText: _text.text, embedded: true),
                        )
                      : TextField(
                          key: markdownEditorFieldKey,
                          controller: _text,
                          // The editor opens to be typed in at once.
                          autofocus: true,
                          maxLines: null,
                          expands: true,
                          textAlignVertical: TextAlignVertical.top,
                          keyboardType: TextInputType.multiline,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            labelText: 'Markdown',
                            alignLabelWithHint: true,
                          ),
                        ),
                ),
                if (_saving) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows a meeting's notes with a button to write or edit them.
final class MeetingNotesSection extends StatefulWidget {
  /// Creates the section. Side effects: Loads the notes when first shown.
  const MeetingNotesSection({
    required this.controller,
    required this.meetingId,
    super.key,
  });

  final MeetingEditController controller;
  final String meetingId;

  @override
  State<MeetingNotesSection> createState() => _MeetingNotesSectionState();
}

/// Loads the notes when a meeting is shown.
final class _MeetingNotesSectionState extends State<MeetingNotesSection> {
  @override
  void initState() {
    super.initState();
    _loadIfNeeded();
  }

  @override
  void didUpdateWidget(MeetingNotesSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.meetingId != widget.meetingId) {
      _loadIfNeeded();
    }
  }

  /// Reads the notes again each time a meeting is shown, since a paired device may have changed
  /// them; the copy read earlier stays on screen meanwhile.
  void _loadIfNeeded() => widget.controller.loadNotes(widget.meetingId);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? child) {
        final String? notes = widget.controller.notesFor(widget.meetingId);
        final String? error = widget.controller.loadErrorFor(widget.meetingId);
        final bool hasNotes = notes != null && notes.trim().isNotEmpty;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(l10n.notes, style: theme.textTheme.titleMedium),
                  ),
                ),
                if (!isDesktopPlatform)
                  TextButton.icon(
                    icon: const Icon(Icons.edit_note),
                    label: Text(hasNotes ? l10n.editNotes : l10n.writeNotes),
                    onPressed: notes == null && error == null
                        ? null
                        : () => showMarkdownEditor(
                              context,
                              title: l10n.notes,
                              initialText: notes ?? '',
                              onSave: (String text) => widget.controller
                                  .saveNotes(widget.meetingId, text),
                            ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (error != null)
              Text(error)
            else if (notes == null)
              Text(l10n.loading)
            // Computers edit the notes in place, saved as they are typed (#227).
            else if (isDesktopPlatform)
              InlineNotesEditor(
                key: ValueKey<String>('inline-notes-${widget.meetingId}'),
                notes: notes,
                onSave: (String text) =>
                    widget.controller.saveNotes(widget.meetingId, text),
              )
            else if (hasNotes)
              SelectionArea(
                  child: MarkdownView(markdownText: notes, embedded: true))
            else
              Text(l10n.noNotesYet,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        );
      },
    );
  }
}

/// Lets the owner correct one transcript segment: long press, right-click, or the "Edit text"
/// screen reader action opens a dialog with its text.
final class EditableSegment extends StatelessWidget {
  /// Creates the wrapper around `child`, the segment as shown.
  const EditableSegment({
    required this.controller,
    required this.meetings,
    required this.meetingId,
    required this.segment,
    required this.child,
    super.key,
  });

  final MeetingEditController controller;
  final MeetingListController meetings;
  final String meetingId;
  final MeetingTranscriptSegment segment;
  final Widget child;

  /// Asks for the new text, saves it, and says what happened (see [correctSegmentAfterAsking]).
  Future<void> _edit(BuildContext context) => correctSegmentAfterAsking(context,
      controller: controller,
      meetings: meetings,
      meetingId: meetingId,
      segment: segment);

  @override
  Widget build(BuildContext context) {
    final Widget gestures = isDesktopPlatform
        // On a computer the text is selectable and a right-click opens the transcript's menu
        // (`TranscriptSelectionArea`), which offers Correct for the passage under the pointer.
        ? Listener(
            onPointerDown: (PointerDownEvent event) {
              if (event.buttons & kSecondaryMouseButton != 0) {
                TranscriptSelectionArea.pointAt(context, segment);
              }
            },
            child: child,
          )
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPress: () => _edit(context),
            onSecondaryTap: () => _edit(context),
            child: child,
          );
    return Semantics(
      customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
        CustomSemanticsAction(label: l10n.editText): () => _edit(context),
      },
      child: gestures,
    );
  }
}

/// Makes a transcript selectable with the mouse and gives it a desktop right-click menu (#223):
/// the usual Copy and Select all, plus actions on the passage under the pointer.
///
/// `EditableSegment` reports the passage a right-click lands on through [pointAt]; on phones it
/// keeps its long press instead and this area adds only selection.
final class TranscriptSelectionArea extends StatefulWidget {
  /// Creates the area around `child`, the transcript list.
  ///
  /// Inputs: `passageActions` builds the extra menu entries for the passage right-clicked (or
  /// none when the click missed every passage). Outputs: The selectable transcript.
  /// Side effects: None until a menu entry is chosen.
  const TranscriptSelectionArea(
      {required this.child, required this.passageActions, super.key});

  final Widget child;

  /// The extra menu entries for `segment`, such as Correct.
  final List<ContextMenuButtonItem> Function(
      BuildContext context, MeetingTranscriptSegment segment) passageActions;

  /// Remembers `segment` as the passage a right-click landed on, for the menu about to open.
  ///
  /// Inputs: A context inside the area and the passage. Outputs: None.
  /// Side effects: Replaces the remembered passage; nothing outside an area.
  static void pointAt(BuildContext context, MeetingTranscriptSegment segment) {
    context.findAncestorStateOfType<_TranscriptSelectionAreaState>()?._pointed =
        segment;
  }

  @override
  State<TranscriptSelectionArea> createState() =>
      _TranscriptSelectionAreaState();
}

final class _TranscriptSelectionAreaState
    extends State<TranscriptSelectionArea> {
  /// The passage the last right-click landed on, or `null`.
  MeetingTranscriptSegment? _pointed;

  @override
  Widget build(BuildContext context) => SelectionArea(
        contextMenuBuilder:
            (BuildContext menuContext, SelectableRegionState region) {
          final MeetingTranscriptSegment? pointed = _pointed;
          _pointed = null;
          final List<ContextMenuButtonItem> items = <ContextMenuButtonItem>[
            ...region.contextMenuButtonItems,
            if (pointed != null)
              for (final ContextMenuButtonItem item
                  in widget.passageActions(context, pointed))
                ContextMenuButtonItem(
                  label: item.label,
                  type: item.type,
                  onPressed: () {
                    ContextMenuController.removeAny();
                    item.onPressed?.call();
                  },
                ),
          ];
          return AdaptiveTextSelectionToolbar.buttonItems(
            anchors: region.contextMenuAnchors,
            buttonItems: items,
          );
        },
        child: widget.child,
      );
}

/// Asks for a transcript passage's new text, saves it, and says what happened. Used by the
/// passage's Correct button (#213) and by long-press or right-click on it.
///
/// Inputs: A mounted context, the edit and meeting controllers, the meeting and the passage.
/// Outputs: Completes when the dialog closes and any save finishes.
/// Side effects: Writes the meeting's segments through the controller and shows a snack bar.
Future<void> correctSegmentAfterAsking(
  BuildContext context, {
  required MeetingEditController controller,
  required MeetingListController meetings,
  required String meetingId,
  required MeetingTranscriptSegment segment,
}) async {
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  final String? text = await showDialog<String>(
    context: context,
    builder: (BuildContext context) => _SegmentEditDialog(
      label: l10n.textAt(formatMeetingDuration(segment.startTimeMs)),
      initialText: segment.text,
    ),
  );
  if (text == null || text == segment.text) {
    return;
  }
  final String? error =
      await controller.editSegment(meetings, meetingId, segment, text);
  messenger?.showSnackBar(SnackBar(
    content: Text(error ??
        (text.trim().isEmpty
            ? l10n.removedThisTranscriptWonTBe
            : l10n.savedThisTranscriptWonTBe)),
  ));
}

/// The tip that explains the transcript the first time one is shown (#213): words in grey
/// italics are ones the transcription was unsure of, and how to correct a passage.
final class TranscriptTip extends StatefulWidget {
  /// Creates the tip; `store` remembers that it was dismissed.
  const TranscriptTip({required this.store, super.key});

  /// The tip's name in the store.
  static const String tipName = 'transcript-corrections';

  final SeenTipsStore store;

  @override
  State<TranscriptTip> createState() => _TranscriptTipState();
}

final class _TranscriptTipState extends State<TranscriptTip> {
  /// Null until the store answers, so a dismissed tip never flashes.
  bool? _show;

  @override
  void initState() {
    super.initState();
    widget.store.seen(TranscriptTip.tipName).then((bool seen) {
      if (mounted) {
        setState(() => _show = !seen);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_show != true) {
      return const SizedBox.shrink();
    }
    final ThemeData theme = Theme.of(context);
    void dismiss() {
      setState(() => _show = false);
      widget.store.markSeen(TranscriptTip.tipName);
    }

    if (isDesktopPlatform) {
      // A quiet line on computers, not a tinted card over the transcript (#230).
      return QuietHint(
        key: transcriptTipKey,
        message: Text.rich(TextSpan(children: <InlineSpan>[
          TextSpan(text: l10n.tipUnsureWordsBefore),
          TextSpan(
            text: l10n.tipUnsureWordsExample,
            style: TextStyle(
                fontStyle: FontStyle.italic, color: theme.colorScheme.outline),
          ),
          TextSpan(text: l10n.tipUnsureWordsAfterDesktop),
        ])),
        actions: <Widget>[
          TextButton(onPressed: dismiss, child: Text(l10n.gotIt)),
        ],
      );
    }
    return Card(
      key: transcriptTipKey,
      margin: const EdgeInsets.only(bottom: 16),
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.lightbulb_outline,
                    color: theme.colorScheme.onSecondaryContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text.rich(
                    TextSpan(children: <InlineSpan>[
                      TextSpan(text: l10n.tipUnsureWordsBefore),
                      TextSpan(
                        text: l10n.tipUnsureWordsExample,
                        style: TextStyle(
                            fontStyle: FontStyle.italic,
                            color: theme.colorScheme.outline),
                      ),
                      TextSpan(
                          text: isDesktopPlatform
                              ? l10n.tipUnsureWordsAfterDesktop
                              : l10n.tipUnsureWordsAfter),
                    ]),
                    style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSecondaryContainer),
                  ),
                ),
              ],
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: () {
                  setState(() => _show = false);
                  widget.store.markSeen(TranscriptTip.tipName);
                },
                child: Text(l10n.gotIt),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The transcript tip, for tests.
const Key transcriptTipKey = ValueKey<String>('transcript-tip');

/// Asks for a segment's new text; returns it, or null when cancelled.
final class _SegmentEditDialog extends StatefulWidget {
  const _SegmentEditDialog({required this.label, required this.initialText});

  final String label;
  final String initialText;

  @override
  State<_SegmentEditDialog> createState() => _SegmentEditDialogState();
}

final class _SegmentEditDialogState extends State<_SegmentEditDialog> {
  late final TextEditingController _text =
      TextEditingController(text: widget.initialText);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(l10n.editTheTranscript),
      content: SizedBox(
        width: 560,
        child: TextField(
          key: segmentEditFieldKey,
          controller: _text,
          autofocus: true,
          minLines: 2,
          maxLines: 8,
          decoration: InputDecoration(
            labelText: widget.label,
            helperText: l10n.leaveItEmptyToRemoveThis,
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_text.text),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
