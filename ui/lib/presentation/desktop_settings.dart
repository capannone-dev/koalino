// Settings on computers (#227): two panes, the categories on the left under a search field and
// the chosen category on the right, left-aligned and no wider than a reading column, so a
// control is never a window's width away from its label. A category that is one page (Devices,
// AI connections, Notes folder, AI assistant access) shows that page in place. The search
// filters the categories by the words of their settings (titles and descriptions).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:note_taker_ui/l10n/l10n.dart';
import 'package:note_taker_ui/presentation/resizable_pane.dart';

/// One category of settings.
typedef SettingsCategory = ({
  /// A stable name, for tests and to keep the choice while the list changes.
  String id,
  IconData icon,
  String label,

  /// The words of its settings, for the search.
  List<String> keywords,

  /// Builds its content: a page, or the list of its settings.
  WidgetBuilder builder,

  /// Whether `builder` builds a whole page (with its own bar), shown as it is.
  bool isPage,
});

/// The search field, for tests.
const Key settingsSearchKey = ValueKey<String>('settings-search');

/// Widest a category's settings grow, in logical pixels.
const double _maxContentWidth = 720;

/// Settings in two panes. See the file header.
final class DesktopSettings extends StatefulWidget {
  /// Creates the panes. Inputs: the `categories`, in order. Outputs: The panes.
  /// Side effects: None; the settings act through their own controllers.
  const DesktopSettings({required this.categories, super.key});

  final List<SettingsCategory> categories;

  @override
  State<DesktopSettings> createState() => _DesktopSettingsState();
}

final class _DesktopSettingsState extends State<DesktopSettings> {
  final TextEditingController _query = TextEditingController();
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// The categories whose label or settings contain the search text.
  List<SettingsCategory> get _shown {
    final String needle = _query.text.trim().toLowerCase();
    if (needle.isEmpty) return widget.categories;
    return <SettingsCategory>[
      for (final SettingsCategory category in widget.categories)
        if (matchesSettingsSearch(category, needle)) category,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<SettingsCategory> shown = _shown;
    final SettingsCategory? selected = shown.isEmpty
        ? null
        : shown.firstWhere((SettingsCategory c) => c.id == _selectedId,
            orElse: () => shown.first);
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ResizablePane(
            id: 'settings-nav',
            defaultWidth: 240,
            minWidth: 200,
            maxWidth: 360,
            child: Material(
              color: theme.colorScheme.surfaceContainerLow,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child:
                        Text(l10n.settings, style: theme.textTheme.titleLarge),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: CallbackShortcuts(
                      bindings: <ShortcutActivator, VoidCallback>{
                        const SingleActivator(LogicalKeyboardKey.escape):
                            _query.clear,
                      },
                      child: TextField(
                        key: settingsSearchKey,
                        controller: _query,
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.search, size: 20),
                          hintText: l10n.searchSettings,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: shown.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(l10n.noSettingMatches,
                                style: theme.textTheme.bodyMedium),
                          )
                        : ListView(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            children: <Widget>[
                              for (final SettingsCategory category in shown)
                                ListTile(
                                  key: ValueKey<String>(
                                      'settings-category-${category.id}'),
                                  dense: true,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24)),
                                  selected: category.id == selected?.id,
                                  selectedTileColor:
                                      theme.colorScheme.secondaryContainer,
                                  leading: Icon(category.icon),
                                  title: Text(category.label),
                                  onTap: () =>
                                      setState(() => _selectedId = category.id),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: selected == null
                ? const SizedBox.shrink()
                : KeyedSubtree(
                    key: ValueKey<String>('settings-content-${selected.id}'),
                    child: selected.isPage
                        ? selected.builder(context)
                        : Align(
                            alignment: AlignmentDirectional.topStart,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                  maxWidth: _maxContentWidth),
                              child: ListView(
                                padding:
                                    const EdgeInsets.fromLTRB(8, 16, 8, 24),
                                children: <Widget>[
                                  Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(16, 0, 16, 8),
                                    child: Text(selected.label,
                                        style: theme.textTheme.headlineSmall),
                                  ),
                                  selected.builder(context),
                                ],
                              ),
                            ),
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Whether `category` matches the lower-cased search text `needle`: its label or one of its
/// settings' words contains it.
///
/// Inputs: The category and the needle. Outputs: Whether it matches. Side effects: None.
bool matchesSettingsSearch(SettingsCategory category, String needle) =>
    category.label.toLowerCase().contains(needle) ||
    category.keywords
        .any((String words) => words.toLowerCase().contains(needle));
