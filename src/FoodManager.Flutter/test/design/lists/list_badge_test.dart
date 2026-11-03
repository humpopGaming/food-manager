import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Future<void> _pump(WidgetTester tester, Widget badge) {
  return tester.pumpWidget(MaterialApp(theme: FmAppTheme.light(), home: Scaffold(body: Center(child: badge))));
}

void main() {
  premiumListSwatchTests();
  group('fmListSwatches', () {
    test('has the 6 colours (max 6, incl. blue and orange) with the pinned exact hex values', () {
      expect(fmListSwatches.map((FmListSwatch s) => s.id), <String>[
        'forest-green',
        'coral',
        'citrus-amber',
        'yellow',
        'sky-blue',
        'lavender-berry',
      ]);
      expect(fmListSwatchById('citrus-amber')!.color.toARGB32(), 0xFFE37505);
      expect(fmListSwatchById('yellow')!.color.toARGB32(), 0xFFFFF000);
      expect(fmListSwatchById('sky-blue')!.color.toARGB32(), 0xFF182254);
      expect(fmListSwatchById('dusty-teal'), isNull);
    });

    test('every background swatch is dark enough to stand out on a white card (luminance <= 0.85)', () {
      // FmListBadge draws no edge around its tile; a lighter swatch would vanish
      // on a white card, so adding one must come with a hairline border.
      for (final FmListSwatch s in fmListSwatches) {
        expect(s.color.computeLuminance(), lessThanOrEqualTo(0.85), reason: s.id);
      }
    });

    test('the letter/outline palette is the 6 plus White and Black, still resolvable by id', () {
      expect(fmListAccentSwatches.map((FmListSwatch s) => s.id), <String>[
        ...fmListSwatches.map((FmListSwatch s) => s.id),
        'white',
        'black',
      ]);
      expect(fmListAccentSwatchById('white')!.color.toARGB32(), 0xFFFFFFFF);
      expect(fmListAccentSwatchById('black')!.color.toARGB32(), 0xFF000000);
      expect(fmListAccentSwatchById('dusty-teal'), isNull);
      // The background lookup does not accept the accent-only colours.
      expect(fmListSwatchById('white'), isNull);
      expect(fmListSwatchById('black'), isNull);
    });

    test('offers at most 6 swatches, keeping a blue and an orange (issue #43)', () {
      expect(fmListSwatches.length, lessThanOrEqualTo(6));
      expect(fmListSwatches.map((FmListSwatch s) => s.id), containsAll(<String>['sky-blue', 'citrus-amber']));
    });
  });

  group('listInitials', () {
    test('one word gives its first letter, upper-cased', () {
      expect(listInitials('Tesco'), 'T');
      expect(listInitials('aldi'), 'A');
    });

    test('two or more words give the first letters of the first two', () {
      expect(listInitials('Whole Foods'), 'WF');
      expect(listInitials('Rewe Markt Berlin'), 'RM');
    });

    test('collapses extra whitespace', () {
      expect(listInitials('  whole   foods  '), 'WF');
    });

    test('skips words that start with an emoji or symbol', () {
      expect(listInitials('🛒 Lidl'), 'L');
      expect(listInitials('BBQ 🔥'), 'B');
    });

    test('keeps digits', () {
      expect(listInitials('7 Eleven'), '7E');
    });

    test('handles non-Latin scripts as whole characters', () {
      expect(listInitials('イオン'), 'イ');
      expect(listInitials('Пятёрочка Магазин'), 'ПМ');
    });

    test('falls back to the first character when no word starts with a letter or digit', () {
      expect(listInitials('🛒'), '🛒');
    });

    test('blank name gives an empty string', () {
      expect(listInitials('   '), '');
    });
  });

  group('fmAutoTextColorOn', () {
    test('picks whichever of white or near-black contrasts more with every swatch', () {
      for (final FmListSwatch swatch in fmListSwatches) {
        final Color text = fmAutoTextColorOn(swatch.color);
        final Color other = text == Colors.white ? fmListBadgeDarkText : Colors.white;
        expect(_contrast(text, swatch.color), greaterThanOrEqualTo(_contrast(other, swatch.color)),
            reason: swatch.label);
      }
    });
  });

  group('FmListBadge', () {
    testWidgets('shows the initials on the chosen background colour', (tester) async {
      await _pump(tester, const FmListBadge(name: 'Whole Foods', color: 'coral'));

      expect(find.text('WF'), findsOneWidget);
      final BoxDecoration box =
          tester.widget<Container>(find.byKey(const Key('fm-list-badge'))).decoration! as BoxDecoration;
      expect(box.color, fmListSwatchById('coral')!.color);
    });

    testWidgets('defaults to the default swatch and auto text colour', (tester) async {
      await _pump(tester, const FmListBadge(name: 'Tesco'));

      final BoxDecoration box =
          tester.widget<Container>(find.byKey(const Key('fm-list-badge'))).decoration! as BoxDecoration;
      expect(box.color, fmDefaultListSwatch.color);
      expect(tester.widget<Text>(find.text('T')).style!.color, fmAutoTextColorOn(fmDefaultListSwatch.color));
      expect(find.byKey(const Key('fm-list-badge-outline')), findsNothing);
    });

    testWidgets('a light background gets dark letters', (tester) async {
      await _pump(tester, const FmListBadge(name: 'Tesco', color: 'yellow'));

      expect(tester.widget<Text>(find.text('T')).style!.color, fmListBadgeDarkText);
    });

    testWidgets('a list saved with white/black letters and outline keeps rendering them', (tester) async {
      await _pump(tester, const FmListBadge(name: 'Tesco', color: 'yellow', textColor: 'black', outlineColor: 'white'));

      expect(tester.widget<Text>(find.text('T').last).style!.color, const Color(0xFF000000));
    });

    testWidgets('a list saved with a white/black background falls back to the default', (tester) async {
      await _pump(tester, const FmListBadge(name: 'Tesco', color: 'white'));

      final BoxDecoration box =
          tester.widget<Container>(find.byKey(const Key('fm-list-badge'))).decoration! as BoxDecoration;
      expect(box.color, fmDefaultListSwatch.color);
    });

    testWidgets('a saved dusty-teal letter colour falls back to auto', (tester) async {
      await _pump(tester, const FmListBadge(name: 'Tesco', color: 'yellow', textColor: 'dusty-teal'));

      expect(tester.widget<Text>(find.text('T')).style!.color, fmListBadgeDarkText);
    });

    testWidgets('a list saved with a removed colour (dusty-teal) falls back to the default', (tester) async {
      await _pump(tester, const FmListBadge(name: 'Tesco', color: 'dusty-teal'));

      final BoxDecoration box =
          tester.widget<Container>(find.byKey(const Key('fm-list-badge'))).decoration! as BoxDecoration;
      expect(box.color, fmDefaultListSwatch.color);
    });

    testWidgets('uses the chosen text colour', (tester) async {
      await _pump(tester, const FmListBadge(name: 'Tesco', color: 'sky-blue', textColor: 'citrus-amber'));

      expect(tester.widget<Text>(find.text('T').last).style!.color, fmListSwatchById('citrus-amber')!.color);
    });

    testWidgets('draws an outline behind the letters in the chosen colour', (tester) async {
      await _pump(tester, const FmListBadge(name: 'Tesco', outlineColor: 'coral'));

      final Text outline = tester.widget<Text>(find.byKey(const Key('fm-list-badge-outline')));
      final Paint stroke = outline.style!.foreground!;
      expect(stroke.style, PaintingStyle.stroke);
      expect(stroke.color.toARGB32(), fmListSwatchById('coral')!.color.toARGB32());
    });

    testWidgets('unknown colour ids fall back to the defaults', (tester) async {
      await _pump(tester, const FmListBadge(name: 'Tesco', color: 'gone', textColor: 'gone', outlineColor: 'gone'));

      final BoxDecoration box =
          tester.widget<Container>(find.byKey(const Key('fm-list-badge'))).decoration! as BoxDecoration;
      expect(box.color, fmDefaultListSwatch.color);
      expect(find.byKey(const Key('fm-list-badge-outline')), findsNothing);
    });

    testWidgets('is announced with the list name, not the letters', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await _pump(tester, const FmListBadge(name: 'Whole Foods'));

      expect(find.bySemanticsLabel('WF'), findsNothing);
      handle.dispose();
    });
  });
}

double _contrast(Color a, Color b) {
  final double la = a.computeLuminance();
  final double lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

void premiumListSwatchTests() {
  group('fmPremiumListSwatches (P2)', () {
    test('are unique, never collide with the free swatches or White/Black, and resolve by id', () {
      final Set<String> free = fmListAccentSwatches.map((FmListSwatch s) => s.id).toSet();
      for (final FmListSwatch s in fmPremiumListSwatches) {
        expect(free, isNot(contains(s.id)));
        expect(fmListSwatchById(s.id), same(s));
        expect(fmListAccentSwatchById(s.id), same(s));
      }
      expect(fmPremiumListSwatches.map((FmListSwatch s) => s.id).toSet(), hasLength(fmPremiumListSwatches.length));
    });
  });
}
