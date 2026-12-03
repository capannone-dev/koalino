// Meeting notes edited in place on computers (#227). The Notes panel shows the notes as Markdown;
// a click, Enter or E turns them into a text field where they are saved by themselves 800 ms
// after typing stops, when the field loses the keyboard, and at once with Ctrl/⌘+S. Escape
// saves and shows them again. Enter in a list item continues the list. A quiet line says
// "Saving…", "Saved", or why not, with Try again.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:note_taker_ui/l10n/l10n.dart';
import 'package:note_taker_ui/presentation/app_commands.dart';
import 'package:note_taker_ui/presentation/markdown_view.dart';

/// How long after the last keystroke the notes are saved.
const Duration notesAutosaveDelay = Duration(milliseconds: 800);

/// The editor's text field, for tests.
const Key inlineNotesFieldKey = ValueKey<String>('inline-notes-field');

/// The notes as shown before editing, for tests.
const Key inlineNotesViewKey = ValueKey<String>('inline-notes-view');

/// Saves the notes: `null` once saved, or why not.
typedef SaveNotes = Future<String?> Function(String text);

/// See the file header.
final class InlineNotesEditor extends StatefulWidget {
  /// Creates the editor.
  ///
  /// Inputs: the saved `notes` and `onSave`. Outputs: The notes, editable in place.
  /// Side effects: Saves through `onSave` while editing.
  const InlineNotesEditor(
      {required this.notes, required this.onSave, super.key});

  final String notes;
  final SaveNotes onSave;

  @override
  State<InlineNotesEditor> createState() => _InlineNotesEditorState();
}

enum _SaveState { idle, saving, saved, failed }

final class _InlineNotesEditorState extends State<InlineNotesEditor> {
  late final TextEditingController _text =
      TextEditingController(text: widget.notes);
  final FocusNode _field = FocusNode(debugLabel: 'notes');
  final FocusNode _view = FocusNode(debugLabel: 'notes view');
  bool _editing = false;
  Timer? _debounce;
  _SaveState _state = _SaveState.idle;
  String? _error;

  /// The text last saved (or loaded), so unchanged text is not saved again.
  late String _saved = widget.notes;

  /// A save in progress, so saves run one after the other.
  Future<void> _saving = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _field.addListener(() {
      if (!_field.hasFocus) unawaited(_saveNow());
    });
  }

  @override
  void didUpdateWidget(InlineNotesEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Notes changed elsewhere (a paired device) show when not being edited.
    if (!_editing && widget.notes != _text.text) {
      _text.text = widget.notes;
      _saved = widget.notes;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    // Leaving with unsaved text saves it.
    if (_text.text != _saved) unawaited(widget.onSave(_text.text));
    _text.dispose();
    _field.dispose();
    _view.dispose();
    super.dispose();
  }

  void _startEditing() {
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _field.requestFocus());
  }

  void _stopEditing() {
    unawaited(_saveNow());
    setState(() => _editing = false);
    _view.requestFocus();
  }

  void _changed(String _) {
    _debounce?.cancel();
    _debounce = Timer(notesAutosaveDelay, () => unawaited(_saveNow()));
  }

  /// Saves the text if it changed. Side effects: Calls `onSave`; updates the status line.
  Future<void> _saveNow() {
    _debounce?.cancel();
    return _saving = _saving.then((_) async {
      final String text = _text.text;
      if (text == _saved) return;
      if (mounted) setState(() => _state = _SaveState.saving);
      final String? error = await widget.onSave(text);
      if (error == null) _saved = text;
      if (!mounted) return;
      setState(() {
        _state = error == null ? _SaveState.saved : _SaveState.failed;
        _error = error;
      });
    });
  }

  /// Enter continues a list; everything else types as usual.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.enter ||
        HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final TextEditingValue? continued = continueMarkdownList(_text.value);
    if (continued == null) return KeyEventResult.ignored;
    _text.value = continued;
    _changed(continued.text);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? quiet = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    if (!_editing) {
      final bool empty = widget.notes.trim().isEmpty;
      return Focus(
        focusNode: _view,
        onKeyEvent: (FocusNode node, KeyEvent event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.keyE)) {
            _startEditing();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.text,
          child: GestureDetector(
            key: inlineNotesViewKey,
            behavior: HitTestBehavior.opaque,
            onTap: _startEditing,
            // The whole width of the panel takes the click, not only the text.
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                  minHeight: 120, minWidth: double.infinity),
              child: empty
                  ? Text(l10n.clickToWriteNotes, style: quiet)
                  : MarkdownView(markdownText: widget.notes, embedded: true),
            ),
          ),
        ),
      );
    }
    final String status = switch (_state) {
      _SaveState.saving => l10n.notesSaving,
      _SaveState.saved => l10n.notesSaved,
      _SaveState.failed => _error ?? '',
      _SaveState.idle => '',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            mod(LogicalKeyboardKey.keyS): () => unawaited(_saveNow()),
            const SingleActivator(LogicalKeyboardKey.escape): _stopEditing,
          },
          child: Focus(
            onKeyEvent: _onKey,
            skipTraversal: true,
            canRequestFocus: false,
            child: TextField(
              key: inlineNotesFieldKey,
              controller: _text,
              focusNode: _field,
              minLines: 8,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              onChanged: _changed,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'Markdown',
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(status,
                  style: _state == _SaveState.failed
                      ? quiet?.copyWith(color: theme.colorScheme.error)
                      : quiet),
            ),
            if (_state == _SaveState.failed)
              TextButton(
                  onPressed: () => unawaited(_saveNow()),
                  child: Text(l10n.tryAgain)),
            TextButton(onPressed: _stopEditing, child: Text(l10n.doneEditing)),
          ],
        ),
      ],
    );
  }
}

/// The list markers Enter continues: `- `, `* `, `+ `, `1. ` (numbered on), and task boxes.
final RegExp _listItem =
    RegExp(r'^(\s*)([-*+]|\d+[.)])(\s+)(\[[ xX]\]\s+)?(.*)$');

/// What Enter does at the caret of `value` inside a Markdown list item.
///
/// Inputs: The field's value. Outputs: The value with a new line starting the next item (`- `,
/// `2. `, `- [ ] `), the empty item removed when Enter is pressed on one (ending the list), or
/// `null` when the caret is not at the end of a list item's text (Enter then types a line break).
/// Side effects: None.
TextEditingValue? continueMarkdownList(TextEditingValue value) {
  final TextSelection selection = value.selection;
  if (!selection.isValid || !selection.isCollapsed) return null;
  final String text = value.text;
  final int caret = selection.baseOffset;
  final int lineStart = text.lastIndexOf('\n', caret - 1) + 1;
  final int lineEnd = text.indexOf('\n', caret);
  final String line =
      text.substring(lineStart, lineEnd < 0 ? text.length : lineEnd);
  if (caret != lineStart + line.length) return null;
  final RegExpMatch? match = _listItem.firstMatch(line);
  if (match == null) return null;
  final String indent = match.group(1)!;
  final String marker = match.group(2)!;
  final String gap = match.group(3)!;
  final String? task = match.group(4);
  final String rest = match.group(5)!;
  if (rest.trim().isEmpty) {
    // Enter on an empty item ends the list.
    final String before = text.substring(0, lineStart);
    final String after = text.substring(caret);
    return TextEditingValue(
      text: '$before$after',
      selection: TextSelection.collapsed(offset: before.length),
    );
  }
  final RegExpMatch? number = RegExp(r'^(\d+)([.)])$').firstMatch(marker);
  final String nextMarker = number == null
      ? marker
      : '${int.parse(number.group(1)!) + 1}${number.group(2)}';
  final String insert = '\n$indent$nextMarker$gap${task == null ? '' : '[ ] '}';
  return TextEditingValue(
    text: text.replaceRange(caret, caret, insert),
    selection: TextSelection.collapsed(offset: caret + insert.length),
  );
}
