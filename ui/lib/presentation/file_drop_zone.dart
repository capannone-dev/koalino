// Files dragged from the file manager onto a meeting or a project (#228), on computers. While
// files are dragged over the zone it shows a dashed outline in the accent colour and says what
// dropping will do ("Drop to attach to 'Weekly sync'"); dropping hands their paths on. Phones get
// the child as it is.

import 'dart:async';
import 'dart:ui' show PathMetric;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:note_taker_ui/presentation/desktop_platform.dart';

/// The highlight shown while files are dragged over a zone, for tests.
const Key fileDropHighlightKey = ValueKey<String>('file-drop-highlight');

/// See the file header.
final class FileDropZone extends StatefulWidget {
  /// Creates the zone around `child`.
  ///
  /// Inputs: `label`, the sentence shown while dragging, and `onDrop`, given the dropped files'
  /// paths. `enabled` turns the zone off (no meeting shown). Side effects: `onDrop`'s.
  const FileDropZone({
    required this.label,
    required this.onDrop,
    required this.child,
    this.enabled = true,
    super.key,
  });

  final String label;
  final Future<void> Function(List<String> paths) onDrop;
  final Widget child;
  final bool enabled;

  @override
  State<FileDropZone> createState() => _FileDropZoneState();
}

final class _FileDropZoneState extends State<FileDropZone> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    if (!isDesktopPlatform) {
      return widget.child;
    }
    return DropTarget(
      enable: widget.enabled,
      onDragEntered: (_) => setState(() => _over = true),
      onDragExited: (_) => setState(() => _over = false),
      onDragDone: (DropDoneDetails details) {
        setState(() => _over = false);
        final List<String> paths = <String>[
          for (final DropItem item in details.files)
            if (item.path.isNotEmpty) item.path,
        ];
        if (paths.isNotEmpty) unawaited(widget.onDrop(paths));
      },
      child: FileDropHighlight(
          showing: _over, label: widget.label, child: widget.child),
    );
  }
}

/// The child, covered by the drop highlight while `showing`. Public so it can be tested without
/// the platform's drag and drop.
final class FileDropHighlight extends StatelessWidget {
  /// Creates the highlight over `child`.
  const FileDropHighlight(
      {required this.showing,
      required this.label,
      required this.child,
      super.key});

  final bool showing;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Stack(
      children: <Widget>[
        Positioned.fill(child: child),
        if (showing)
          Positioned.fill(
            key: fileDropHighlightKey,
            child: IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(8),
                decoration: ShapeDecoration(
                  color: colors.primaryContainer.withValues(alpha: 0.85),
                  shape: _DashedBorder(color: colors.primary),
                ),
                alignment: Alignment.center,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(label,
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(color: colors.onPrimaryContainer)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A 2 px dashed rounded outline.
final class _DashedBorder extends ShapeBorder {
  const _DashedBorder({required this.color});

  final Color color;

  static const double _radius = 10;

  @override
  EdgeInsetsGeometry get dimensions => const EdgeInsets.all(2);

  RRect _shape(Rect rect) =>
      RRect.fromRectAndRadius(rect.deflate(1), const Radius.circular(_radius));

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_shape(rect).deflate(1));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_shape(rect));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final Path outline = Path()..addRRect(_shape(rect));
    for (final PathMetric metric in outline.computeMetrics()) {
      for (double at = 0; at < metric.length; at += 14) {
        canvas.drawPath(metric.extractPath(at, at + 8), paint);
      }
    }
  }

  @override
  ShapeBorder scale(double t) => this;
}
