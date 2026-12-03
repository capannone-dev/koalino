// Actions that show under the pointer or the keyboard focus on computers (#225), so a long list
// (a transcript's play and correct buttons) stays quiet. The actions keep their place, so text
// does not move when they appear, and they stay reachable with Tab: focusing one reveals it.

import 'package:flutter/material.dart';

/// Reveals the `RevealedAction`s inside `child` while the pointer is over it or the focus is
/// inside it.
final class HoverReveal extends StatefulWidget {
  /// Creates the area. Inputs: `child`. Outputs: The child. Side effects: None.
  const HoverReveal({required this.child, super.key});

  final Widget child;

  @override
  State<HoverReveal> createState() => _HoverRevealState();
}

final class _HoverRevealState extends State<HoverReveal> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (bool focused) => setState(() => _focused = focused),
          child: _Revealed(shown: _hovered || _focused, child: widget.child),
        ),
      );
}

final class _Revealed extends InheritedWidget {
  const _Revealed({required this.shown, required super.child});

  final bool shown;

  @override
  bool updateShouldNotify(_Revealed oldWidget) => shown != oldWidget.shown;
}

/// An action shown only while its `HoverReveal` is hovered or focused; always outside one.
final class RevealedAction extends StatelessWidget {
  /// Creates the action. Inputs: `child`, the button. Outputs: It, faded when hidden.
  /// Side effects: None.
  const RevealedAction({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bool shown =
        context.dependOnInheritedWidgetOfExactType<_Revealed>()?.shown ?? true;
    return AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: const Duration(milliseconds: 120),
      child: child,
    );
  }
}
