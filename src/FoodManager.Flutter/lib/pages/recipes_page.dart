import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/entitlement_service.dart';
import '../services/error_reporting_service.dart';
import '../services/recipe_service.dart';
import '../services/settings_service.dart';
import 'coming_soon_page.dart';
import 'recipe_detail_page.dart' show RecipeUrlOpener, openInAppBrowser;
import 'recipes_browse_tab.dart';

/// The Recipes root tab (#76). Free users keep the "Go Premium" upsell; Premium users (gated on
/// [Feature.recipes], constitution Principle V) get two tabs, My recipes and Browse. Browse is
/// online: it says so plainly when the server cannot be reached.
class RecipesPage extends StatelessWidget {
  const RecipesPage({
    required this.entitlement,
    required this.source,
    required this.settings,
    this.hasOwnRecipes = false,
    this.openUrl = openInAppBrowser,
    this.onError,
    super.key,
  });

  final EntitlementService entitlement;
  final RecipeSource source;
  final SettingsService settings;

  /// Whether the user has recipes of their own, which decides the tab they land on: My recipes if
  /// so, otherwise Browse. P4b wires this to the real store; until then nobody has any.
  final bool hasOwnRecipes;
  final RecipeUrlOpener openUrl;
  final ErrorReporter? onError;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(
        builder: (BuildContext context) {
          final FmColorScheme colors = context.fmColors;
          return Scaffold(
            backgroundColor: colors.canvas,
            body: SafeArea(
              child: Column(
                children: <Widget>[
                  const ComingSoonHeader(title: 'Recipes'),
                  Expanded(
                    child: ValueListenableBuilder<bool>(
                      valueListenable: entitlement.isPremiumListenable,
                      builder: (BuildContext context, bool _, Widget? child) {
                        if (!entitlement.has(Feature.recipes)) {
                          return ComingSoonBody(
                            action: GoPremiumButton(entitlement: entitlement),
                            icon: Icons.menu_book,
                            title: 'Recipes are on their way',
                            message: "We're building recipe-to-list meal planning. Your shopping lists work "
                                'exactly as they do today in the meantime.',
                          );
                        }
                        return _RecipesHome(
                          source: source,
                          settings: settings,
                          hasOwnRecipes: hasOwnRecipes,
                          openUrl: openUrl,
                          onError: onError,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RecipesHome extends StatefulWidget {
  const _RecipesHome({
    required this.source,
    required this.settings,
    required this.hasOwnRecipes,
    required this.openUrl,
    required this.onError,
  });

  final RecipeSource source;
  final SettingsService settings;
  final bool hasOwnRecipes;
  final RecipeUrlOpener openUrl;
  final ErrorReporter? onError;

  @override
  State<_RecipesHome> createState() => _RecipesHomeState();
}

class _RecipesHomeState extends State<_RecipesHome> {
  late int _index = widget.hasOwnRecipes ? 0 : 1;

  /// Browse loads from the server, so it is only built once the user has actually looked at it.
  late bool _browseVisited = _index == 1;

  void _select(int index) {
    setState(() {
      _index = index;
      if (index == 1) _browseVisited = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _Segment(
                    key: const Key('recipes-tab-my'),
                    label: 'My recipes',
                    selected: _index == 0,
                    onTap: () => _select(0),
                  ),
                ),
                Expanded(
                  child: _Segment(
                    key: const Key('recipes-tab-browse'),
                    label: 'Browse',
                    icon: Icons.auto_awesome,
                    selected: _index == 1,
                    onTap: () => _select(1),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _index,
            children: <Widget>[
              const _MyRecipesTab(),
              if (_browseVisited)
                RecipesBrowseTab(
                  source: widget.source,
                  settings: widget.settings,
                  openUrl: widget.openUrl,
                  onError: widget.onError,
                )
              else
                const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    );
  }
}

/// One half of the My recipes / Browse switch: a 48dp-tall target, the selected one lifted on white.
class _Segment extends StatelessWidget {
  const _Segment({required this.label, required this.selected, required this.onTap, this.icon, super.key});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.surfaceContainerLowest : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        elevation: selected ? 1 : 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: 18, color: selected ? colors.primary : colors.onSurfaceVariant),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: selected ? colors.primary : colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The user's own recipes. Empty until P4b adds the New recipe form and the local store.
class _MyRecipesTab extends StatelessWidget {
  const _MyRecipesTab();

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Center(
      key: const Key('recipes-my-empty'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.menu_book_outlined, size: 40, color: colors.outline),
            const SizedBox(height: 12),
            Text(
              'No recipes of your own yet',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.onSurface),
            ),
            const SizedBox(height: 6),
            Text(
              'Recipes you save will live here. Browse for ideas in the meantime.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}
