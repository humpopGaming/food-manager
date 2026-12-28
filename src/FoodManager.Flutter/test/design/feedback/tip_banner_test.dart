import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';

const String _long = 'Create your own categories: tap the three dots at the top, then Manage Categories.';

void main() {
  Future<void> pump(WidgetTester tester, {required double width, bool reduceMotion = false, String text = _long}) async {
    await tester.pumpWidget(MaterialApp(
      theme: FmAppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800), disableAnimations: reduceMotion),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(width: width, child: FmTipBanner(text: text, onClose: () {})),
          ),
        ),
      ),
    ));
  }

  double textLeft(WidgetTester tester) => tester.getTopLeft(find.text(_long).first).dx;

  testWidgets('a tip takes a single line, however long it is', (tester) async {
    await pump(tester, width: 360);
    await tester.pump(const Duration(milliseconds: 100));
    final double height = tester.getSize(find.byType(FmTipBanner)).height;
    // Just the one line: no taller than the close button's touch area.
    expect(height, lessThanOrEqualTo(40));
    final RenderParagraph paragraph = tester.renderObject(find.text(_long).first);
    expect(paragraph.text.toPlainText(), _long);
    expect(paragraph.maxLines, 1);
  });

  testWidgets('a tip too long for one line scrolls sideways', (tester) async {
    await pump(tester, width: 360);
    await tester.pump(const Duration(milliseconds: 100));
    final double start = textLeft(tester);
    await tester.pump(const Duration(seconds: 4));
    expect(textLeft(tester), lessThan(start));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a short tip sits still', (tester) async {
    await pump(tester, width: 360, text: 'Short tip.');
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('with reduced motion a long tip does not move', (tester) async {
    await pump(tester, width: 360, reduceMotion: true);
    await tester.pump(const Duration(milliseconds: 100));
    final double start = textLeft(tester);
    await tester.pump(const Duration(seconds: 4));
    expect(textLeft(tester), start);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('screen readers hear the tip once, and the close button is labelled', (tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await pump(tester, width: 360);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.bySemanticsLabel(RegExp('Tip.*Manage Categories')), findsOneWidget);
    expect(find.byTooltip('Hide tip'), findsOneWidget);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a tip is plain text on the page, with no background box', (tester) async {
    await pump(tester, width: 360);
    await tester.pump(const Duration(milliseconds: 100));
    final Iterable<BoxDecoration> boxes = tester
        .widgetList<DecoratedBox>(find.descendant(of: find.byType(FmTipBanner), matching: find.byType(DecoratedBox)))
        .map((DecoratedBox b) => b.decoration)
        .whereType<BoxDecoration>()
        .where((BoxDecoration d) => d.color != null);
    expect(boxes, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
