// A visible focus ring for keyboard users on computers (#224). Material 3 marks a focused control
// with a faint overlay that is easy to lose; this draws a clear outline around whatever has the
// keyboard focus, but only while the keyboard is being used (Tab, arrows): a mouse click hides it,
// as browsers do with `:focus-visible`.
//
// One overlay serves the whole app (it sits in the desktop frame), so no widget needs changing.
// Text fields keep their own focused border and get no ring.

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Draws the focus ring over `child`. See the file header.
final class FocusRingOverlay extends StatefulWidget {
  /// Creates the overlay.
  ///
  /// Inputs: `child`, the app. Outputs: The app with the ring painted above it.
  /// Side effects: Listens to the focus manager while mounted.
  const FocusRingOverlay({required this.child, super.key});

  final Widget child;

  @override
  State<FocusRingOverlay> createState() => _FocusRingOverlayState();
}

final class _FocusRingOverlayState extends State<FocusRingOverlay> {
  /// The ring's place in this widget's coordinates, or `null` for no ring.
  Rect? _ring;
  bool _checkScheduled = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_scheduleCheck);
    FocusManager.instance.addHighlightModeListener(_onHighlightMode);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_scheduleCheck);
    FocusManager.instance.removeHighlightModeListener(_onHighlightMode);
    super.dispose();
  }

  void _onHighlightMode(FocusHighlightMode mode) => _scheduleCheck();

  /// Measures the focused widget after the next frame, when its layout is final.
  void _scheduleCheck() {
    if (_checkScheduled || !mounted) {
      return;
    }
    _checkScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!mounted) {
        return;
      }
      final Rect? ring = _measure();
      if (ring != _ring) {
        setState(() => _ring = ring);
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Where the ring goes now, or `null` when none should show.
  Rect? _measure() {
    if (FocusManager.instance.highlightMode != FocusHighlightMode.traditional) {
      return null;
    }
    final FocusNode? focus = FocusManager.instance.primaryFocus;
    final BuildContext? focused = focus?.context;
    if (focus == null ||
        focus is FocusScopeNode ||
        focused == null ||
        !focused.mounted ||
        focused.findAncestorWidgetOfExactType<EditableText>() != null) {
      return null;
    }
    final RenderObject? target = focused.findRenderObject();
    final RenderObject? overlay = context.findRenderObject();
    if (target is! RenderBox ||
        overlay is! RenderBox ||
        !target.hasSize ||
        !target.attached) {
      return null;
    }
    final Rect rect = MatrixUtils.transformRect(
        target.getTransformTo(overlay), Offset.zero & target.size);
    final Size area = overlay.size;
    // A focused page, pane or list (a container, taller than any control) needs no ring; a
    // list shows its own selection.
    if (rect.width * rect.height > area.width * area.height * 0.6 ||
        rect.height > 200 ||
        rect.isEmpty) {
      return null;
    }
    return rect;
  }

  @override
  Widget build(BuildContext context) {
    final Rect? ring = _ring;
    return NotificationListener<Notification>(
      // Scrolling or a resize moves the focused widget: measure again.
      onNotification: (Notification notification) {
        if (notification is ScrollNotification ||
            notification is SizeChangedLayoutNotification) {
          _scheduleCheck();
        }
        return false;
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: <Widget>[
          widget.child,
          if (ring != null)
            Positioned.fromRect(
              key: focusRingKey,
              rect: ring.inflate(2),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: Theme.of(context).colorScheme.primary, width: 2),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The focus ring, for tests.
const Key focusRingKey = ValueKey<String>('focus-ring');
