import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  // Bug #12 (2026-09-26 QA pass): the "⋮" context menu button measured
  // 36x40dp on a real device, under Android's 48dp minimum tap target.
  testWidgets('the context menu ("⋮") button is at least 48dp in both dimensions', (tester) async {
    final AppServices services = AppServices();
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    final Size size = tester.getSize(find.byIcon(Icons.more_vert));
    // The icon itself is smaller than its tappable ancestor — measure the
    // actual hit-testable footprint, not the glyph.
    final Size buttonSize = tester.getSize(
      find.ancestor(of: find.byIcon(Icons.more_vert), matching: find.byType(SizedBox)).first,
    );
    expect(size.width, greaterThan(0));
    expect(buttonSize.width, greaterThanOrEqualTo(48));
    expect(buttonSize.height, greaterThanOrEqualTo(48));
  });

  // Bug #13 (2026-09-26 QA pass): list cards read as "0, My List..." to a
  // screen reader — a stray index/count value leaking into the accessible
  // label.
  testWidgets('a list card\'s accessible label does not start with a stray index number',
      (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final AppServices services = AppServices();
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    final SemanticsNode node = tester.getSemantics(find.text('My List').first);
    expect(RegExp(r'^\d').hasMatch(node.label), isFalse, reason: 'label was "${node.label}"');

    handle.dispose();
  });
}
