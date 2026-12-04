// A one-time hint drawn quietly on computers (#230): a thin outline on the page's own surface,
// the bulb in the accent colour, the text in the secondary text colour, and the buttons on the
// same line, so a hint never outweighs the content it explains. Phones keep their tinted cards.

import 'package:flutter/material.dart';

/// See the file header.
final class QuietHint extends StatelessWidget {
  /// Creates the hint.
  ///
  /// Inputs: The `message` (plain or rich text) and the `actions` (text buttons such as Got it).
  /// Outputs: The hint. Side effects: None.
  const QuietHint(
      {required this.message,
      required this.actions,
      this.icon = Icons.lightbulb_outline,
      this.margin = const EdgeInsets.only(bottom: 16),
      super.key});

  final Widget message;
  final List<Widget> actions;
  final IconData icon;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Container(
      margin: margin,
      padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 4, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 18, color: colors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: DefaultTextStyle.merge(
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant),
              child: message,
            ),
          ),
          const SizedBox(width: 8),
          ...actions,
        ],
      ),
    );
  }
}
