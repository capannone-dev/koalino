// Find in a meeting's transcript (#225): Ctrl/⌘+F opens a bar above it; the passages that contain
// the text are marked, Enter or F3 (⌘G) goes to the next one, Shift+Enter or Shift+F3 to the
// previous one, and Escape closes the bar. Matching ignores case. On computers only; phones use
// the app's search.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:note_taker_ui/infrastructure/meeting_bridge.dart';
import 'package:note_taker_ui/l10n/l10n.dart';
import 'package:note_taker_ui/presentation/app_commands.dart';
import 'package:note_taker_ui/presentation/desktop_platform.dart';

/// What the transcript should mark while the find bar is open.
typedef TranscriptFind = ({
  /// The text looked for, lower-cased; empty marks nothing.
  String query,

  /// The start of the passage with the current match, or `null`.
  int? currentStartMs,

  /// The key to give the passage starting at a time, so it can be scrolled to.
  GlobalKey Function(int startMs) keyFor,
});

/// The find bar's field, for tests.
const Key transcriptFindFieldKey = ValueKey<String>('transcript-find-field');

/// Opens the find bar.
final class OpenFindIntent extends Intent {
  /// Creates the intent.
  const OpenFindIntent();
}

/// Goes to the next (or, with `back`, the previous) match.
final class FindNextIntent extends Intent {
  /// Creates the intent.
  const FindNextIntent({this.back = false});

  /// Whether to go to the previous match.
  final bool back;
}

/// Holds the find bar's state around a transcript. See the file header.
final class TranscriptFindScope extends StatefulWidget {
  /// Creates the scope.
  ///
  /// Inputs: the transcript's `segments`, and `builder`, which builds the transcript with the
  /// marks of `find` (`null` while the bar is closed). Outputs: The bar and the transcript.
  /// Side effects: Scrolls the transcript to the current match.
  const TranscriptFindScope(
      {required this.segments, required this.builder, super.key});

  final List<MeetingTranscriptSegment> segments;
  final Widget Function(BuildContext context, TranscriptFind? find) builder;

  @override
  State<TranscriptFindScope> createState() => _TranscriptFindScopeState();
}

final class _TranscriptFindScopeState extends State<TranscriptFindScope> {
  final TextEditingController _query = TextEditingController();
  final FocusNode _field = FocusNode(debugLabel: 'find in transcript');
  final Map<int, GlobalKey> _keys = <int, GlobalKey>{};
  bool _open = false;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _query.addListener(() {
      setState(() => _current = 0);
      _reveal();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _field.dispose();
    super.dispose();
  }

  String get _needle => _query.text.trim().toLowerCase();

  /// The starts of the passages that contain the text, in order.
  List<int> get _matches {
    final String needle = _needle;
    if (needle.isEmpty) {
      return const <int>[];
    }
    return <int>[
      for (final MeetingTranscriptSegment segment in widget.segments)
        if (segment.text.toLowerCase().contains(needle)) segment.startTimeMs,
    ];
  }

  void _openBar() {
    setState(() => _open = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _field.requestFocus();
      _query.selection =
          TextSelection(baseOffset: 0, extentOffset: _query.text.length);
    });
  }

  void _close() {
    setState(() => _open = false);
  }

  void _step({required bool back}) {
    final int count = _matches.length;
    if (count == 0) {
      return;
    }
    setState(() => _current = (_current + (back ? -1 : 1)) % count);
    if (_current < 0) {
      _current += count;
    }
    _reveal();
  }

  /// Scrolls the current match into view after the next frame.
  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final List<int> matches = _matches;
      if (!mounted || matches.isEmpty) {
        return;
      }
      final BuildContext? passage =
          _keys[matches[_current.clamp(0, matches.length - 1)]]?.currentContext;
      if (passage != null) {
        unawaited(Scrollable.ensureVisible(passage,
            alignment: 0.3, duration: const Duration(milliseconds: 150)));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<int> matches = _open ? _matches : const <int>[];
    final int? current =
        matches.isEmpty ? null : matches[_current.clamp(0, matches.length - 1)];
    final TranscriptFind? find = _open
        ? (
            query: _needle,
            currentStartMs: current,
            keyFor: (int startMs) => _keys.putIfAbsent(startMs, GlobalKey.new),
          )
        : null;
    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_open) _bar(context, matches),
        Expanded(child: widget.builder(context, find)),
      ],
    );
    if (!isDesktopPlatform) {
      return content;
    }
    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        mod(LogicalKeyboardKey.keyF): const OpenFindIntent(),
        const SingleActivator(LogicalKeyboardKey.f3): const FindNextIntent(),
        const SingleActivator(LogicalKeyboardKey.f3, shift: true):
            const FindNextIntent(back: true),
        mod(LogicalKeyboardKey.keyG): const FindNextIntent(),
        mod(LogicalKeyboardKey.keyG, shift: true):
            const FindNextIntent(back: true),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          OpenFindIntent:
              CallbackAction<OpenFindIntent>(onInvoke: (_) => _openBar()),
          FindNextIntent: CallbackAction<FindNextIntent>(
              onInvoke: (FindNextIntent intent) => _step(back: intent.back)),
        },
        child: content,
      ),
    );
  }

  Widget _bar(BuildContext context, List<int> matches) {
    final ThemeData theme = Theme.of(context);
    final String status = _needle.isEmpty
        ? ''
        : matches.isEmpty
            ? l10n.nothingFound
            : l10n.matchOf(
                _current.clamp(0, matches.length - 1) + 1, matches.length);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        child: Row(
          children: <Widget>[
            Expanded(
              child: CallbackShortcuts(
                bindings: <ShortcutActivator, VoidCallback>{
                  const SingleActivator(LogicalKeyboardKey.escape): _close,
                  const SingleActivator(LogicalKeyboardKey.enter, shift: true):
                      () => _step(back: true),
                },
                child: TextField(
                  key: transcriptFindFieldKey,
                  controller: _query,
                  focusNode: _field,
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 20),
                    hintText: l10n.findInTranscript,
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (_) {
                    _step(back: false);
                    _field.requestFocus();
                  },
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(status, style: theme.textTheme.bodySmall),
            IconButton(
              tooltip: l10n.previousMatch,
              icon: const Icon(Icons.keyboard_arrow_up),
              onPressed: matches.isEmpty ? null : () => _step(back: true),
            ),
            IconButton(
              tooltip: l10n.nextMatch,
              icon: const Icon(Icons.keyboard_arrow_down),
              onPressed: matches.isEmpty ? null : () => _step(back: false),
            ),
            IconButton(
              tooltip: l10n.close,
              icon: const Icon(Icons.close),
              onPressed: _close,
            ),
          ],
        ),
      ),
    );
  }
}

/// Splits `text` into spans, marking every case-insensitive occurrence of `needle`.
///
/// Inputs: The text, the lower-cased needle (empty marks nothing), the style of the marks and
/// the base style. Outputs: The spans. Side effects: None.
List<TextSpan> markMatches(String text, String needle, TextStyle mark,
    {TextStyle? style}) {
  if (needle.isEmpty) {
    return <TextSpan>[TextSpan(text: text, style: style)];
  }
  final String lower = text.toLowerCase();
  final List<TextSpan> spans = <TextSpan>[];
  int from = 0;
  while (true) {
    final int at = lower.indexOf(needle, from);
    if (at < 0) {
      break;
    }
    if (at > from) {
      spans.add(TextSpan(text: text.substring(from, at), style: style));
    }
    spans.add(TextSpan(
        text: text.substring(at, at + needle.length),
        style: style?.merge(mark) ?? mark));
    from = at + needle.length;
  }
  if (from < text.length) {
    spans.add(TextSpan(text: text.substring(from), style: style));
  }
  return spans;
}
