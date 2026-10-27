import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Future<void> _open(
  WidgetTester tester, {
  String currentName = 'Produce',
  String? currentIcon,
  String? currentColor,
  ValueChanged<FmCustomizeCategoryResult>? onSave,
  VoidCallback? onDelete,
  bool premium = false,
  Future<bool> Function()? onLockedTap,
}) async {
  // The sheet's full body (name field, 6-swatch grid, search+chips, 12-icon
  // grid) doesn't fit the default 800x600 test surface — taps below the
  // fold fail hit-testing without scrolling first. Matches
  // `category_management_page_test.dart`'s own precedent for the same
  // reason (its reorderable cards + fixed chrome).
  addTearDown(tester.view.reset);
  tester.view.physicalSize = const Size(1080, 3600);
  tester.view.devicePixelRatio = 1.0;

  await tester.pumpWidget(
    MaterialApp(
      theme: FmAppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: ElevatedButton(
              onPressed: () => showFmCustomizeCategorySheet(
                context,
                currentName: currentName,
                currentIcon: currentIcon,
                currentColor: currentColor,
                onSave: onSave ?? (FmCustomizeCategoryResult r) {},
                onDelete: onDelete ?? () {},
                premium: premium,
                onLockedTap: onLockedTap,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  group('FmCustomizeCategorySheet — header', () {
    // Issue #46: no header X; dismissal is scrim tap / swipe / back.
    testWidgets('shows the title, no close button, and a scrim tap discards changes', (tester) async {
      FmCustomizeCategoryResult? saved;
      await _open(tester, onSave: (FmCustomizeCategoryResult r) => saved = r);

      expect(find.text('Customize Category'), findsOneWidget);
      expect(find.byKey(const Key('fm-customize-category-close')), findsNothing);

      await tester.enterText(find.byKey(const Key('fm-customize-category-name-field')), 'Ignored');
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-customize-category-sheet')), findsNothing);
      expect(saved, isNull);
    });
  });

  group('FmCustomizeCategorySheet — name field', () {
    testWidgets('pre-fills the current name; Save disabled when cleared', (tester) async {
      await _open(tester, currentName: 'Dairy');

      expect(find.text('Dairy'), findsOneWidget);
      final Finder save = find.byKey(const Key('fm-customize-category-save'));
      expect(tester.widget<InkWell>(save).onTap, isNotNull);

      await tester.enterText(find.byKey(const Key('fm-customize-category-name-field')), '');
      await tester.pump();

      expect(tester.widget<InkWell>(save).onTap, isNull);
    });
  });

  group('FmCustomizeCategorySheet — color swatches', () {
    // Issue #45: the picker is capped at 6, keeping blue and orange.
    testWidgets('offers exactly 6 swatches, including Sky Blue and Warm Terracotta', (tester) async {
      await _open(tester);

      expect(fmCategorySwatches, hasLength(6));
      expect(find.byKey(const Key('fm-customize-category-swatch-sky-blue')), findsOneWidget);
      expect(find.byKey(const Key('fm-customize-category-swatch-warm-terracotta')), findsOneWidget);
      expect(find.byKey(const Key('fm-customize-category-swatch-dijon-mustard')), findsNothing);
      expect(find.byKey(const Key('fm-customize-category-swatch-sunny-lemon')), findsNothing);
      expect(
          find.byWidgetPredicate((Widget w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('fm-customize-category-swatch-') &&
              !(w.key! as ValueKey<String>).value.endsWith('-grid')),
          findsNWidgets(6));
    });

    testWidgets('a saved removed colour id starts on the default swatch, not on a missing one', (tester) async {
      await _open(tester, currentColor: 'sunny-lemon');

      final Finder selected = find.byKey(Key('fm-customize-category-swatch-${fmDefaultCategorySwatch.id}'));
      expect(find.descendant(of: selected, matching: find.byIcon(Icons.check)), findsWidgets);
      final Finder other = find.byKey(const Key('fm-customize-category-swatch-sky-blue'));
      expect(find.descendant(of: other, matching: find.byIcon(Icons.check)), findsNothing);
    });

    testWidgets('lays the 6 swatches out without a scroll view, all visible inside the section', (tester) async {
      await _open(tester);

      final Finder grid = find.byKey(const Key('fm-customize-category-swatch-grid'));
      expect(grid, findsOneWidget);
      expect(find.descendant(of: grid, matching: find.byType(Scrollable)), findsNothing);
      final Rect gridRect = tester.getRect(grid);
      for (final FmCategorySwatch swatch in fmCategorySwatches) {
        final Rect tile = tester.getRect(find.byKey(Key('fm-customize-category-swatch-${swatch.id}')));
        expect(gridRect.contains(tile.topLeft) && gridRect.contains(tile.bottomRight - const Offset(1, 1)), isTrue,
            reason: swatch.id);
      }
    });

    test('a removed colour id resolves to the default swatch for display', () {
      expect(fmCategorySwatchById('sunny-lemon'), isNull);
      expect(fmCategorySwatchOrDefault('sunny-lemon'), same(fmDefaultCategorySwatch));
      expect(fmCategorySwatchOrDefault('sky-blue').id, 'sky-blue');
    });

    testWidgets('defaults to the first swatch, or the pre-selected one when given', (tester) async {
      await _open(tester, currentColor: 'sky-blue');

      final Finder selected = find.byKey(const Key('fm-customize-category-swatch-sky-blue'));
      expect(selected, findsOneWidget);
      expect(find.descendant(of: selected, matching: find.byIcon(Icons.check)), findsOneWidget);
    });

    testWidgets('tapping a swatch selects it and is reflected in the saved result', (tester) async {
      FmCustomizeCategoryResult? saved;
      await _open(tester, onSave: (FmCustomizeCategoryResult r) => saved = r);

      await tester.tap(find.byKey(const Key('fm-customize-category-swatch-warm-terracotta')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-customize-category-save')));
      await tester.pumpAndSettle();

      expect(saved?.color, 'warm-terracotta');
    });
  });

  group('FmCustomizeCategorySheet — icon picker', () {
    // Issue #44: the picker offers only the first 12 icons of the catalog.
    final Finder pickerIcons = find.byWidgetPredicate((Widget w) {
      final Key? k = w.key;
      if (k is! ValueKey<String>) return false;
      return k.value.startsWith('fm-customize-category-icon-') &&
          !k.value.endsWith('-grid') &&
          !k.value.endsWith('-search');
    });

    testWidgets('offers exactly 12 icons, none of the other 18 catalog icons', (tester) async {
      await _open(tester);

      expect(pickerIcons, findsNWidgets(12));
      expect(fmCustomizeCategoryPickerIconCount, 12);
      expect(find.byKey(const Key('fm-customize-category-icon-🥫')), findsOneWidget);
      expect(find.byKey(const Key('fm-customize-category-icon-🥩')), findsOneWidget);
      // 13th+ catalog entries are kept in code but not selectable.
      expect(find.byKey(const Key('fm-customize-category-icon-🐟')), findsNothing);
      expect(find.byKey(const Key('fm-customize-category-icon-🍫')), findsNothing);
      expect(find.byKey(const Key('fm-customize-category-icon-☕')), findsNothing);
    });

    testWidgets('group chips only list groups that have an icon among the free 12', (tester) async {
      await _open(tester);

      expect(fmCustomizeCategoryIconGroups, <String>[
        'Pantry & Spices',
        'Produce & Fruit',
        'Bakery & Grains',
        'Dairy',
        'Meat & Seafood',
      ]);
      expect(find.byKey(const Key('fm-customize-category-chip-Beverages')), findsNothing);
      expect(find.byKey(const Key('fm-customize-category-chip-Household')), findsNothing);
      expect(find.byKey(const Key('fm-customize-category-chip-Frozen')), findsNothing);
      expect(find.byKey(const Key('fm-customize-category-chip-Snacks')), findsNothing);
    });

    testWidgets('search filters the icon grid among the 12', (tester) async {
      await _open(tester);

      expect(find.byKey(const Key('fm-customize-category-icon-🥩')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('fm-customize-category-icon-search')), 'bakery');
      await tester.pump();

      expect(find.byKey(const Key('fm-customize-category-icon-🍞')), findsOneWidget);
      expect(find.byKey(const Key('fm-customize-category-icon-🥩')), findsNothing);
      expect(pickerIcons, findsNWidgets(3));
    });

    testWidgets('every example term in the search hint matches at least one picker icon', (tester) async {
      await _open(tester);

      final String? hint =
          tester.widget<TextField>(find.byKey(const Key('fm-customize-category-icon-search'))).decoration?.hintText;
      final RegExpMatch? m = RegExp(r'e\.g\.\s*([^)]*)\)').firstMatch(hint ?? '');
      expect(m, isNotNull, reason: 'hint should list example terms: $hint');
      final List<String> terms = m!
          .group(1)!
          .split(',')
          .map((String t) => t.replaceAll('...', '').trim())
          .where((String t) => t.isNotEmpty)
          .toList();
      expect(terms, isNotEmpty);

      for (final String term in terms) {
        await tester.enterText(find.byKey(const Key('fm-customize-category-icon-search')), term);
        await tester.pump();
        expect(pickerIcons, findsWidgets, reason: 'hint example "$term" matches no picker icon');
      }
    });

    testWidgets('a search with no match shows "No icons match."', (tester) async {
      await _open(tester);

      await tester.enterText(find.byKey(const Key('fm-customize-category-icon-search')), 'zzzz');
      await tester.pump();

      expect(pickerIcons, findsNothing);
      expect(find.text('No icons match.'), findsOneWidget);
    });

    testWidgets('a category saved with an icon outside the 12 keeps it on save unless another is picked',
        (tester) async {
      FmCustomizeCategoryResult? saved;
      await _open(tester, currentIcon: '🦄', onSave: (FmCustomizeCategoryResult r) => saved = r);

      // Not selectable in the picker, but the sheet doesn't crash and the
      // saved icon is preserved.
      expect(find.byKey(const Key('fm-customize-category-icon-🦄')), findsNothing);
      expect(pickerIcons, findsNWidgets(12));
      await tester.tap(find.byKey(const Key('fm-customize-category-save')));
      await tester.pumpAndSettle();
      expect(saved?.icon, '🦄');
    });

    testWidgets('a category saved with an icon outside the 12 shows it as a selected Current preview', (tester) async {
      await _open(tester, currentIcon: '🦄');

      final Finder current = find.byKey(const Key('fm-customize-category-current-icon'));
      expect(current, findsOneWidget);
      expect(find.descendant(of: current, matching: find.text('🦄')), findsOneWidget);
      expect(find.descendant(of: current, matching: find.text('Current')), findsOneWidget);
      // Still not a 13th tile in the 12-icon grid.
      expect(pickerIcons, findsNWidgets(12));

      // Picking a picker icon replaces the selection, so the preview goes away.
      await tester.tap(find.byKey(const Key('fm-customize-category-icon-🥑')));
      await tester.pump();
      expect(current, findsNothing);
    });

    testWidgets('the Current preview is one merged selected Semantics node labelled with the icon', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await _open(tester, currentIcon: '🦄');

      expect(
        tester.getSemantics(find.byKey(const Key('fm-customize-category-current-icon'))),
        matchesSemantics(label: 'Current icon 🦄', hasSelectedState: true, isSelected: true),
      );
      handle.dispose();
    });

    testWidgets('no Current preview when the saved icon is one of the 12 or there is none', (tester) async {
      await _open(tester, currentIcon: '🥑');
      expect(find.byKey(const Key('fm-customize-category-current-icon')), findsNothing);
    });

    testWidgets('the Current preview stays visible while a search filters the grid', (tester) async {
      await _open(tester, currentIcon: '🦄');
      await tester.enterText(find.byKey(const Key('fm-customize-category-icon-search')), 'zzzz');
      await tester.pump();
      expect(find.byKey(const Key('fm-customize-category-current-icon')), findsOneWidget);
    });

    testWidgets('a category saved with an icon outside the 12 can switch to a picker icon', (tester) async {
      FmCustomizeCategoryResult? saved;
      await _open(tester, currentIcon: '🦄', onSave: (FmCustomizeCategoryResult r) => saved = r);

      await tester.tap(find.byKey(const Key('fm-customize-category-icon-🥑')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-customize-category-save')));
      await tester.pumpAndSettle();

      expect(saved?.icon, '🥑');
    });

    testWidgets('a category chip filters the icon grid', (tester) async {
      await _open(tester);

      // "Dairy" is off the initial viewport of the horizontally-scrolling
      // chip row — scroll it into view before tapping.
      final Finder dairyChip = find.byKey(const Key('fm-customize-category-chip-Dairy'));
      await tester.dragUntilVisible(
        dairyChip,
        find.byKey(const Key('fm-customize-category-chips-scroll')),
        const Offset(-80, 0),
      );
      await tester.ensureVisible(dairyChip);
      await tester.pumpAndSettle();
      await tester.tap(dairyChip);
      await tester.pump();

      expect(find.byKey(const Key('fm-customize-category-icon-🧀')), findsOneWidget);
      expect(find.byKey(const Key('fm-customize-category-icon-🍎')), findsNothing);

      final Finder allChip = find.byKey(const Key('fm-customize-category-chip-all'));
      await tester.dragUntilVisible(
        allChip,
        find.byKey(const Key('fm-customize-category-chips-scroll')),
        const Offset(80, 0),
      );
      await tester.ensureVisible(allChip);
      await tester.pumpAndSettle();
      await tester.tap(allChip);
      await tester.pump();

      expect(find.byKey(const Key('fm-customize-category-icon-🍎')), findsOneWidget);
    });

    testWidgets('tapping an icon selects it and is reflected in the saved result', (tester) async {
      FmCustomizeCategoryResult? saved;
      await _open(tester, onSave: (FmCustomizeCategoryResult r) => saved = r);

      // 🥩 is the picker's last icon — scroll it into view before tapping.
      final Finder meatIcon = find.byKey(const Key('fm-customize-category-icon-🥩'));
      await tester.dragUntilVisible(
        meatIcon,
        find.byKey(const Key('fm-customize-category-icon-grid')),
        const Offset(0, -50),
      );
      await tester.ensureVisible(meatIcon);
      await tester.pumpAndSettle();
      await tester.tap(meatIcon);
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-customize-category-save')));
      await tester.pumpAndSettle();

      expect(saved?.icon, '🥩');
    });
  });

  group('FmCustomizeCategorySheet — footer actions', () {
    testWidgets('Cancel closes without saving', (tester) async {
      FmCustomizeCategoryResult? saved;
      await _open(tester, onSave: (FmCustomizeCategoryResult r) => saved = r);

      await tester.enterText(find.byKey(const Key('fm-customize-category-name-field')), 'Renamed');
      await tester.tap(find.byKey(const Key('fm-customize-category-cancel')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-customize-category-sheet')), findsNothing);
      expect(saved, isNull);
    });

    testWidgets('Save Category commits the trimmed name, icon, and color', (tester) async {
      FmCustomizeCategoryResult? saved;
      await _open(tester, currentName: 'Produce', onSave: (FmCustomizeCategoryResult r) => saved = r);

      await tester.enterText(find.byKey(const Key('fm-customize-category-name-field')), '  Fresh Produce  ');
      await tester.tap(find.byKey(const Key('fm-customize-category-icon-🥑')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-customize-category-swatch-fresh-mint')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-customize-category-save')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-customize-category-sheet')), findsNothing);
      expect(saved?.name, 'Fresh Produce');
      expect(saved?.icon, '🥑');
      expect(saved?.color, 'fresh-mint');
    });

    // Bug #8b (2026-09-26 QA pass): Delete Category used to delete
    // immediately with no "Are you sure?" step, unlike every other
    // destructive action in the app.
    testWidgets('Delete Category asks for confirmation first, and does nothing on Cancel', (tester) async {
      FmCustomizeCategoryResult? saved;
      bool deleted = false;
      await _open(
        tester,
        onSave: (FmCustomizeCategoryResult r) => saved = r,
        onDelete: () => deleted = true,
      );

      await tester.tap(find.byKey(const Key('fm-customize-category-delete')));
      await tester.pumpAndSettle();

      // Still open, nothing deleted yet — a confirmation dialog is showing.
      expect(find.byKey(const Key('fm-customize-category-sheet')), findsOneWidget);
      expect(deleted, isFalse);

      await tester.tap(find.text('Keep Category (Cancel)'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-customize-category-sheet')), findsOneWidget);
      expect(deleted, isFalse);
      expect(saved, isNull);
    });

    testWidgets('Delete Category, confirmed, closes the sheet and invokes onDelete, not onSave', (tester) async {
      FmCustomizeCategoryResult? saved;
      bool deleted = false;
      await _open(
        tester,
        onSave: (FmCustomizeCategoryResult r) => saved = r,
        onDelete: () => deleted = true,
      );

      await tester.tap(find.byKey(const Key('fm-customize-category-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yes, Delete Category'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-customize-category-sheet')), findsNothing);
      expect(deleted, isTrue);
      expect(saved, isNull);
    });
  });

  group('FmCustomizeCategorySheet — Premium (P2)', () {
    final Finder moreColours = find.byKey(const Key('fm-customize-category-more-colours'));
    final Finder moreIcons = find.byKey(const Key('fm-customize-category-more-icons'));
    final Finder save = find.byKey(const Key('fm-customize-category-save'));

    testWidgets('free: Premium icons and colours are not shown; More colours and More icons are', (tester) async {
      await _open(tester);

      expect(moreColours, findsOneWidget);
      expect(moreIcons, findsOneWidget);
      expect(find.textContaining('+${fmPremiumCategorySwatches.length} More'), findsOneWidget);
      expect(find.textContaining('+36 More'), findsOneWidget);
      expect(find.byIcon(Icons.lock), findsNothing);
      expect(find.byKey(const Key('fm-customize-category-icon-🍇')), findsNothing);
      expect(find.byKey(Key('fm-customize-category-swatch-${fmPremiumCategorySwatches.first.id}')), findsNothing);
    });

    testWidgets('free: tapping either button calls onLockedTap and changes nothing', (tester) async {
      int taps = 0;
      FmCustomizeCategoryResult? saved;
      await _open(
        tester,
        currentIcon: '🥑',
        onLockedTap: () async {
          taps++;
          return false;
        },
        onSave: (FmCustomizeCategoryResult r) => saved = r,
      );

      await tester.tap(moreColours);
      await tester.pump();
      await tester.ensureVisible(moreIcons);
      await tester.tap(moreIcons);
      await tester.pump();
      expect(taps, 2);

      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved?.icon, '🥑');
      expect(saved?.color, fmDefaultCategorySwatch.id);
    });

    testWidgets('free: subscribing from More icons unlocks the sheet in place', (tester) async {
      await _open(tester, onLockedTap: () async => true);

      await tester.ensureVisible(moreIcons);
      await tester.tap(moreIcons);
      await tester.pumpAndSettle();

      expect(moreColours, findsNothing);
      expect(moreIcons, findsNothing);
      expect(find.byKey(const Key('fm-customize-category-icon-🍇')), findsOneWidget);
      expect(find.byKey(Key('fm-customize-category-swatch-${fmPremiumCategorySwatches.first.id}')), findsOneWidget);
    });

    testWidgets('free: More icons is still offered when a search matches nothing', (tester) async {
      await _open(tester);

      await tester.enterText(find.byKey(const Key('fm-customize-category-icon-search')), 'beverages');
      await tester.pump();

      expect(find.text('No icons match.'), findsOneWidget);
      expect(moreIcons, findsOneWidget);
    });

    testWidgets('premium: every icon and colour is selectable and saved, with no upsell button', (tester) async {
      FmCustomizeCategoryResult? saved;
      await _open(tester, premium: true, onSave: (FmCustomizeCategoryResult r) => saved = r);

      expect(moreColours, findsNothing);
      expect(moreIcons, findsNothing);
      await tester.tap(find.byKey(const Key('fm-customize-category-icon-🍇')));
      await tester.tap(find.byKey(Key('fm-customize-category-swatch-${fmPremiumCategorySwatches.first.id}')));
      await tester.pump();
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(saved?.icon, '🍇');
      expect(saved?.color, fmPremiumCategorySwatches.first.id);
    });

    testWidgets('lapsed: a saved Premium colour stays selected and a saved Premium icon shows as Current', (
      tester,
    ) async {
      FmCustomizeCategoryResult? saved;
      final String premiumColor = fmPremiumCategorySwatches[2].id;
      await _open(
        tester,
        currentIcon: '🍇',
        currentColor: premiumColor,
        onSave: (FmCustomizeCategoryResult r) => saved = r,
      );

      expect(find.byKey(Key('fm-customize-category-swatch-$premiumColor')), findsOneWidget);
      expect(find.byKey(const Key('fm-customize-category-current-icon')), findsOneWidget);
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(saved?.icon, '🍇');
      expect(saved?.color, premiumColor);
    });

    testWidgets('the icon grid grows to hold the full catalog (issue #69)', (tester) async {
      await _open(tester, premium: true);

      final Finder grid = find.byKey(const Key('fm-customize-category-icon-grid'));
      expect(tester.getSize(grid).height, greaterThan(208));
      final Rect gridRect = tester.getRect(grid);
      final Rect last = tester.getRect(find.byKey(const Key('fm-customize-category-icon-🐱')));
      expect(gridRect.contains(last.center), isTrue);
    });

    test('Premium swatch ids are unique, resolve by id, and never collide with the free ones', () {
      final Set<String> ids = fmAllCategorySwatches.map((FmCategorySwatch s) => s.id).toSet();
      expect(ids, hasLength(fmCategorySwatches.length + fmPremiumCategorySwatches.length));
      for (final FmCategorySwatch s in fmPremiumCategorySwatches) {
        expect(fmCategorySwatchById(s.id), same(s));
      }
    });
  });
}
